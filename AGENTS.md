# Instructions for AI assistants

This repository contains PowerShell scripts for the NinjaOne automation library. The usual task is to import them into the NinjaOne tenant of the user.

## Rules

- Never ask for, enter, read or store passwords, MFA codes, tokens or API keys. The user signs in and confirms MFA in the browser.
- Do not bypass or shorten MFA and do not change security settings of NinjaOne.
- Only create categories and scripts. Do not run scripts, do not assign them to devices, policies or scheduled tasks, and do not change or delete existing scripts, unless the user asks for exactly that.
- Recommend a test device for the first run of every script.
- Do not change the code during the import. Use the parameters of `tools/New-ImportBundle.ps1`.
- Use the script editor through the importer. Do not write to internal addresses of the NinjaOne console directly.

## Import

1. **Ask the user** in one message: which categories (`index.json`), the company name that is shown as the sender, and a prefix for the script names (default: none).
2. **Create the import file:**
   ```powershell
   .\tools\New-ImportBundle.ps1 -All -CompanyName 'Contoso' -NamePrefix 'Contoso - '
   ```
3. **Open NinjaOne** at **Administration > Library > Automation**. If it is not signed in, ask the user to sign in and wait.
4. **Load the importer.** Run the content of `tools/ninjaone-ui-importer.js` in the page, or ask the user to paste it into the console (F12).
5. **Load the import file** with the file field in the importer window.
6. **Test:** press "Test first script" or call `ScriptImporter.start({ dryRun: true, limit: 1 })`. Nothing is saved. Compare name, category, fields and code with the manifest.
7. **Get a clear yes** from the user, then call `ScriptImporter.start()`.
8. **Watch** with `ScriptImporter.status()`. With `waitingForMfa: true`, ask the user to confirm MFA. With entries in `failed`, find the reason first. Existing names are skipped.
9. **Report** how many scripts were created, skipped and failed.

## Working on this repository

- Texts, comments and output are in English. Only the built-in messages for users are in German and English. German umlauts are written as HTML codes, all scripts stay plain ASCII.
- `manifests/` and `index.json` must fit the scripts. Run `.\tools\Test-Repository.ps1` after every change, it must report 0 problems.
- Every script starts with the existing comment header. Update version, date and changelog when you change a script.
- Limits of NinjaOne: 20 fields per script, 1,000 characters for a description.
