/*
 * NinjaOne Scripts - importer for the NinjaOne web console
 * Author: Nico Pahatz (gipahani), PahatzIT e.U. - Version 26.12.1
 *
 * Fills the normal script editor of NinjaOne, the same way a person would:
 * it creates missing categories, enters name, description, category, fields
 * and code, and clicks "Save". It never enters or reads passwords or MFA
 * codes. When NinjaOne asks for MFA, it waits until you have confirmed it.
 *
 * It does not run scripts, does not assign them to devices or policies and
 * does not change or delete existing scripts. A script name that already
 * exists is skipped.
 *
 * Use: sign in to NinjaOne, open Administration > Library > Automation, run
 * this file in the console of the browser, choose the import file and start.
 * Read the file before you run it, as with every code for a console.
 *
 * The page structure of NinjaOne is not a public interface. If NinjaOne
 * changes the editor, the importer stops with an error.
 */
(() => {
  if (window.ScriptImporter) { window.ScriptImporter.show(); return; }

  const LIBRARY = '#/administration/library/scripting/scripts';
  const CATEGORIES = '#/administration/library/scripting/categories';
  const state = { bundle: null, status: 'idle', done: [], skipped: [], failed: [], current: '', stop: false, dryRun: false };

  // ---- helpers -----------------------------------------------------------
  const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
  const until = async (test, timeout = 8000) => {
    const end = Date.now() + timeout;
    for (;;) {
      const value = test();
      if (value) return value;
      if (Date.now() > end) return null;
      await wait(50);
    }
  };
  const all = (selector, root = document) => [...root.querySelectorAll(selector)];
  const text = element => element.textContent.trim();
  const outside = element => !element.closest('[data-script-importer]');
  const dialog = () => all('[role=dialog]').find(d => d.innerText.trim());
  const button = (label, root = document) => all('button', root).filter(outside).find(b => text(b) === label);
  const mfaOpen = () => all('[role=dialog]').some(d => /\bMFA\b|multi-factor/i.test(d.innerText));
  const setValue = (element, value) => {
    const type = element.tagName === 'TEXTAREA' ? HTMLTextAreaElement : HTMLInputElement;
    Object.getOwnPropertyDescriptor(type.prototype, 'value').set.call(element, value);
    element.dispatchEvent(new Event('input', { bubbles: true }));
    element.dispatchEvent(new Event('change', { bubbles: true }));
  };
  const press = element => {
    for (const name of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) {
      const Type = name.startsWith('pointer') ? PointerEvent : MouseEvent;
      element.dispatchEvent(new Type(name, { bubbles: true, cancelable: true, button: 0 }));
    }
  };
  const key = (element, name) => element.dispatchEvent(new KeyboardEvent('keydown', { key: name, code: name, bubbles: true, cancelable: true }));

  // ---- read-only requests with the session of the page -------------------
  const base = () => {
    for (const entry of performance.getEntriesByType('resource')) {
      const match = /^https:\/\/[^/]+\/swb\/[^/]+\//.exec(entry.name);
      if (match && match[0].startsWith(location.origin)) return match[0];
    }
    throw new Error('Open Administration > Library > Automation first.');
  };
  let baseUrl = '';
  const read = async path => {
    baseUrl = baseUrl || base();
    const response = await fetch(baseUrl + 'scripting/' + path);
    if (!response.ok) throw new Error('NinjaOne answered with status ' + response.status + '.');
    return response.json();
  };
  const decode = code => new TextDecoder().decode(Uint8Array.from(atob(code), c => c.charCodeAt(0)));

  // ---- categories --------------------------------------------------------
  const createCategories = async names => {
    for (const name of names) {
      if ((await read('categories')).some(c => c.name.toLowerCase() === name.toLowerCase())) continue;
      if (state.dryRun) { log('Dry run: category would be created: ' + name); continue; }
      state.current = 'Category ' + name;
      location.hash = CATEGORIES;
      const create = await until(() => button('Create category'), 15000);
      if (!create) throw new Error('Button "Create category" not found.');
      create.click();
      const open = () => all('[role=dialog]').find(d => /Create category/.test(d.innerText));
      const box = await until(open);
      if (!box) throw new Error('The dialog for the category did not open.');
      await wait(200);
      setValue(box.querySelector('input'), name);
      await wait(150);
      button('Create', box).click();
      const end = Date.now() + 2 * 3600000;
      let exists = false;
      while (!exists) {
        await wait(700);
        exists = (await read('categories')).some(c => c.name === name);
        if (!exists && Date.now() > end) throw new Error('Category was not created: ' + name);
        if (state.stop) return;
      }
      await until(() => !open(), 4000);
      log('Category created: ' + name);
    }
  };

  // ---- script editor -----------------------------------------------------
  const combo = index => all('div[role=combobox]').filter(outside)[index];
  const pick = async (index, label) => {
    const find = () => all('[role=option]').find(o => text(o) === label);
    combo(index).focus();
    press(combo(index));
    let option = await until(find, 1500);
    if (!option) { key(combo(index), 'ArrowDown'); option = await until(find, 2000); }
    if (!option) throw new Error('Option not found: ' + label);
    press(option);
    await wait(250);
  };
  const pickCategory = async name => {
    const search = () => all('[role=dialog] input').find(e => /^Search/.test(e.placeholder));
    combo(0).focus();
    press(combo(0));
    if (!await until(search, 2500)) throw new Error('The category list did not open.');
    setValue(search(), name); // the list only renders visible entries
    await wait(300);
    const option = await until(() => all('[role=option]').find(o => text(o) === name), 3000);
    if (!option) throw new Error('Category not found: ' + name);
    press(option);
    await wait(300);
    key(document.activeElement || document.body, 'Escape');
    await wait(200);
    if (document.querySelector('[role=option]')) { key(combo(0), 'Escape'); await wait(200); }
    if (document.querySelector('[role=option]')) { press(combo(0)); await wait(300); }
    if (text(combo(0)) !== name) throw new Error('Category was not selected: ' + name);
  };
  const addField = async field => {
    const add = all('button[aria-haspopup=menu]').filter(outside).find(b => text(b) === 'Add' && b.id !== 'add-menu-trigger');
    if (!add) throw new Error('Button for new fields not found.');
    let item = null;
    for (let i = 0; i < 3 && !item; i++) {
      add.focus();
      key(add, 'Enter');
      item = await until(() => all('[role=menuitem]').find(m => text(m) === field.type), 1500);
    }
    if (!item) throw new Error('Field type not found: ' + field.type);
    item.click();
    const box = await until(dialog);
    const input = label => all('input,textarea', box).find(e => e.placeholder === label);
    if (!box || !await until(() => input('Enter name'))) throw new Error('The dialog for the field did not open.');
    setValue(input('Enter name'), field.name);
    await wait(50);
    setValue(input('Enter description'), field.description);
    await wait(50);
    for (const option of field.options) {
      setValue(input('Enter value'), option);
      const addOption = () => all('button', box).find(b => text(b) === 'Add');
      await until(() => !addOption().disabled, 1500);
      addOption().click();
      if (!await until(() => input('Enter value').value === '', 1500)) throw new Error('Option was not added: ' + option);
    }
    await wait(60);
    const calculated = all('input', box).find(e => e.readOnly);
    if (!calculated || calculated.value.toLowerCase() !== field.parameter.toLowerCase()) {
      throw new Error('Calculated name does not fit the script: ' + field.name);
    }
    all('button', box).filter(b => text(b) === 'Add').pop().click();
    if (!await until(() => !dialog(), 6000)) throw new Error('Field was not added: ' + field.name);
    await wait(80);
  };
  const fill = async script => {
    location.hash = LIBRARY;
    await wait(400);
    location.hash = '#/editor/script/new';
    const name = await until(() => all('input').filter(outside).find(e => e.placeholder === 'Enter name'), 15000);
    if (!name) throw new Error('The script editor did not open.');
    await until(() => document.querySelector('.ace_editor') && combo(3), 8000);
    await wait(300);
    if (name.value) throw new Error('The editor is not empty.');
    setValue(name, script.name);
    setValue(all('textarea').find(e => e.placeholder === 'Enter description'), script.description);
    if (!state.dryRun || (await read('categories')).some(c => c.name === script.category)) await pickCategory(script.category);
    await pick(1, 'PowerShell');
    await pick(2, 'Windows');
    await pick(3, 'All');
    for (const field of script.variables) await addField(field);
    const editor = window.ace.edit(document.querySelector('.ace_editor'));
    editor.setValue(script.code, -1);
    await wait(400);
    if (editor.getValue() !== script.code) throw new Error('The code in the editor is different.');
  };
  const save = async script => {
    const saveButton = () => all('button').filter(outside).find(b => text(b) === 'Save' && !b.closest('[role=dialog]'));
    const find = async () => (await read('scripts')).find(s => s.name === script.name);
    const end = Date.now() + 2 * 3600000;
    saveButton().click();
    let clicked = Date.now();
    while (Date.now() < end) {
      const match = /#\/editor\/script\/(\d+)$/.exec(location.hash);
      if (match) return Number(match[1]);
      await wait(300);
      // Sometimes a click on Save has no effect. Look first, then try again.
      if (!mfaOpen() && !dialog() && Date.now() - clicked > 10000) {
        const found = await find();
        if (found) return found.id;
        if (/script\/new$/.test(location.hash) && saveButton()) saveButton().click();
        clicked = Date.now();
      }
    }
    throw new Error('Not saved within two hours.');
  };
  const verify = async (script, id) => {
    const saved = await read('scripts/' + id);
    const wrong = [];
    if (saved.name !== script.name) wrong.push('name');
    if (saved.description !== script.description) wrong.push('description');
    if (decode(saved.code) !== script.code) wrong.push('code');
    // NinjaOne leaves the list out for scripts without fields.
    saved.scriptVariables = saved.scriptVariables || [];
    if (saved.scriptVariables.length !== script.variables.length) wrong.push('number of fields');
    script.variables.forEach((field, i) => {
      const other = saved.scriptVariables[i] || {};
      if (other.name !== field.name || (other.calculatedName || '').toLowerCase() !== field.parameter.toLowerCase() ||
        JSON.stringify(other.valueList || []) !== JSON.stringify(field.options)) wrong.push('field ' + field.name);
    });
    if (wrong.length) throw new Error('Saved, but different (id ' + id + '): ' + wrong.join(', '));
  };

  // ---- run ---------------------------------------------------------------
  const check = bundle => {
    if (!bundle || bundle.schema !== 1 || !Array.isArray(bundle.scripts) || !bundle.scripts.length) throw new Error('This is not an import file.');
    for (const s of bundle.scripts) {
      if (![s.name, s.category, s.description, s.code].every(v => typeof v === 'string' && v) || !Array.isArray(s.variables)) throw new Error('Incomplete script: ' + s.name);
      if (s.name.length > 150 || s.description.length > 1000 || s.category.length > 50 || s.variables.length > 20) throw new Error('A limit of NinjaOne is exceeded: ' + s.name);
      s.variables.forEach(v => { v.options = v.options ? [].concat(v.options) : []; });
    }
    return bundle;
  };
  const load = data => { state.bundle = check(typeof data === 'string' ? JSON.parse(data) : data); log(state.bundle.scripts.length + ' scripts loaded.'); return state.bundle.scripts.length; };
  const start = async ({ dryRun = false, limit = Infinity } = {}) => {
    if (!state.bundle) throw new Error('Choose an import file first.');
    if (state.status === 'running') return;
    Object.assign(state, { status: 'running', stop: false, dryRun, failed: [] });
    try {
      const existing = new Set((await read('scripts')).map(s => s.name.toLowerCase()));
      const open = state.bundle.scripts.filter(s => !existing.has(s.name.toLowerCase()));
      state.skipped = state.bundle.scripts.filter(s => existing.has(s.name.toLowerCase()) && !state.done.some(d => d.name === s.name)).map(s => s.name);
      log(open.length + ' scripts to create, ' + state.skipped.length + ' names already exist.');
      const work = open.slice(0, limit);
      await createCategories([...new Set(work.map(s => s.category))]);
      let errorsInRow = 0;
      for (const script of work) {
        if (state.stop) break;
        state.current = script.name;
        render();
        try {
          await fill(script);
          if (dryRun) { log('Test finished, nothing was saved. Compare the editor, then press Start: ' + script.name); continue; }
          const id = await save(script);
          state.done.push({ name: script.name, id });
          await verify(script, id);
          errorsInRow = 0;
        } catch (error) {
          state.failed.push({ name: script.name, error: error.message || String(error) });
          log('Error: ' + script.name + ': ' + (error.message || error));
          const cancel = dialog() && button('Cancel', dialog());
          if (cancel) cancel.click();
          if (++errorsInRow >= 3) { log('Three errors in a row, stopped.'); break; }
          await wait(1500);
        }
        render();
      }
      state.status = state.stop ? 'stopped' : state.failed.length ? 'finished with errors' : 'finished';
    } catch (error) {
      state.status = 'error';
      log('Error: ' + (error.message || error));
    }
    state.current = '';
    render();
  };

  // ---- small window ------------------------------------------------------
  const lines = [];
  const panel = document.createElement('div');
  panel.setAttribute('data-script-importer', '');
  panel.style.cssText = 'position:fixed;right:16px;bottom:16px;width:380px;z-index:99999;background:#1b1f24;color:#e8eaed;border:1px solid #4a5058;border-radius:8px;padding:12px;font:13px/1.45 sans-serif';
  const element = (tag, content, style = '') => { const e = document.createElement(tag); if (content) e.textContent = content; e.style.cssText = style; panel.append(e); return e; };
  element('strong', 'NinjaOne Scripts');
  const info = element('div', '', 'margin:6px 0');
  const file = element('input', '', 'display:block;margin:6px 0;color:inherit');
  file.type = 'file';
  file.accept = '.json';
  const action = (label, run) => { const b = element('button', label, 'margin:0 6px 6px 0;padding:4px 10px;color:#fff;background:#337ab7;border:0;border-radius:4px;cursor:pointer'); b.addEventListener('click', run); };
  action('Test first script', () => start({ dryRun: true, limit: 1 }).catch(e => log(e.message)));
  action('Start', () => start().catch(e => log(e.message)));
  action('Stop', () => { state.stop = true; log('Stops after the current script.'); });
  action('Hide', () => { panel.style.display = 'none'; });
  const output = element('pre', '', 'margin:0;max-height:140px;overflow:auto;white-space:pre-wrap;font-size:12px');
  const render = () => {
    const total = state.bundle ? state.bundle.scripts.length : 0;
    info.textContent = 'Status: ' + state.status + (total ? ' - ' + (state.done.length + state.skipped.length) + ' of ' + total + ', errors: ' + state.failed.length : '') + (state.current ? ' - ' + state.current : '');
    output.textContent = lines.slice(-40).join('\n');
    output.scrollTop = output.scrollHeight;
  };
  function log(message) { lines.push(new Date().toTimeString().slice(0, 8) + ' ' + message); render(); }
  file.addEventListener('change', async () => { try { load(await file.files[0].text()); } catch (e) { log('Error: ' + e.message); } });
  document.body.append(panel);
  render();

  window.ScriptImporter = {
    load, start,
    stop: () => { state.stop = true; },
    show: () => { panel.style.display = ''; },
    status: () => ({ status: state.status, total: state.bundle ? state.bundle.scripts.length : 0, done: state.done.length, skipped: state.skipped.length, failed: state.failed, current: state.current, waitingForMfa: mfaOpen() }),
  };
})();
