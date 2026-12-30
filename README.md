# NinjaOne Scripts

PowerShell scripts for the NinjaOne automation library. All settings are form fields, the scripts run as System and also work for users who are signed in.

> [!NOTE]
> Try each script on a test device before you roll it out.

## Scripts

| Script | What it does | Fields |
|---|---|---|
| [Display Popup](<scripts/Notifications/Windows - User - Display Popup.ps1>) | Shows a window with one or two buttons to all signed-in users and writes the answer to NinjaOne. With ready-made texts for a restart reminder and an offboarding notice | 13 |
| [Display Notification](<scripts/Notifications/Windows - User - Display Notification.ps1>) | Sends a Windows notification, optionally with an image, snooze times or as important | 9 |
| [Windows 11 UI Customization](<scripts/Settings/Windows - User - Windows 11 UI Customization.ps1>) | Sets the taskbar, Snap and File Explorer for all existing and new users | 11 |
| [Inbox Apps Remover](<scripts/Apps/Windows - Computer - Inbox Apps Remover.ps1>) | Removes selected Microsoft apps for all existing and new users, one field for each app | 20 |
| [Branding](<scripts/Settings/Windows - Computer - Branding.ps1>) | Sets phone, hours and website of the support in the Windows settings | 3 |
| [Fast Startup](<scripts/Settings/Windows - Computer - Fast Startup.ps1>) | Enables or disables Fast Startup | 1 |
| [Windows Image Repair](<scripts/Maintenance/Windows - Computer - Windows Image Repair.ps1>) | Checks or repairs Windows with DISM, optionally with System File Check and cleanup | 3 |
| [Time Sync](<scripts/Maintenance/Windows - Computer - Time Sync.ps1>) | Starts the time service and synchronizes the time | 1 |
| [Secure Boot Certificate Check](<scripts/Reports/Windows - Computer - Secure Boot Certificate Check.ps1>) | Shows if Secure Boot is on and has the new certificates of 2023 | 0 |
| [SSD Health Check](<scripts/Reports/Windows - Computer - SSD Health Check.ps1>) | Reads health, wear and write errors of all SSDs | 2 |
| [Local Admins Report](<scripts/Reports/Windows - Computer - Local Admins Report.ps1>) | Lists all members of the local administrators group | 0 |
| [Remote Access Tools Check](<scripts/Reports/Windows - Computer - Remote Access Tools Check.ps1>) | Finds tools like TeamViewer or AnyDesk that are not allowed | 1 |

Every field is explained in the header of the script and in NinjaOne.

## Messages in two languages

Write both texts in one field, the display language of Windows decides:

```text
Bitte das Notebook heute mitnehmen. {en} Please take the laptop home today.
```

- German Windows shows the first text, every other language the second one. Without `{en}`, everyone gets the same text.
- `{br}` starts a new line. `{date}` is the first day of the next month. `{phone}` and `{email}` are the contact fields.
- Characters that NinjaOne does not allow in text fields: `{amp}` `{pipe}` `{semicolon}` `{dollar}` `{lt}` `{gt}` `{excl}`

## Import into NinjaOne

You need a NinjaOne account that may create automations and a Chromium browser. The importer fills the normal script editor for you.

1. Create an import file with your company name. It is shown as the sender:
   ```powershell
   .\tools\New-ImportBundle.ps1 -All -CompanyName 'Contoso' -NamePrefix 'Contoso - '
   ```
2. Sign in to NinjaOne and open **Administration > Library > Automation**.
3. Open the developer tools (F12), go to **Console**, paste the content of `tools/ninjaone-ui-importer.js` and press Enter. Read the file first, as with any code you paste into a console.
4. Choose `import-bundle.json` in the small window, press **Test first script** and then **Start**.
5. Confirm MFA in NinjaOne when it asks.

With an AI assistant that can control your browser, use the text from [prompts/import.md](prompts/import.md).

You can also create a script by hand: PowerShell, Windows, architecture All, run as System. Set `$CompanyName` at the top of the code and add the fields from `manifests/`.

## Good to know

- **Display Popup:** NinjaOne waits for the answer. Set the timeout of the script longer than "Close After Minutes".
- **Restart Reminder:** a click on the right button restarts the computer after 60 seconds.
- **Offboarding Notice:** it stops when the value `OffboardingDate` (text, `yyyy-MM-dd`) exists in `HKLM\SOFTWARE\NinjaOne-Scripts`. The date counts for 60 days. Your own offboarding script has to write it.
- **Display Notification:** it registers the sender in `HKLM\SOFTWARE\Classes\AppUserModelId` and keeps images in `C:\Windows\NinjaOne-Scripts`.
- **UI Customization:** Taskbar Position needs Windows 11 24H2 or 25H2 with the updates from August 27, 2026 or newer.
- Logs are in `C:\Windows\Logs\NinjaOne-Scripts`.

## Use the reports in conditions

Create a **Script result condition** in a policy and select the script:

| Script | Result code | Output contains |
|---|---|---|
| Secure Boot Certificate Check, certificates are old | any | `[Alert]` |
| Secure Boot Certificate Check, Secure Boot is off | any | `Secure Boot is disabled!` |
| SSD Health Check | any | `[Alert]` |
| Remote Access Tools Check | not equal to 0 | empty |

## Test status

The nine scripts for apps, maintenance, reports, branding and Fast Startup were only tested with simulated Windows commands, not on a real device yet.

As of 2026-12-30, the original versions of the two message scripts and the UI customization ran on one device with Windows 11 Pro 26H2. This edition has other names for company, folders and tasks. It was tested with simulated Windows commands, but not on a real device yet. For the messages, the offboarding notice was tested on the device. Restart reminder, images, snooze and "Important" were not.

The importer comes from [ninjaone-admx-policies](https://github.com/PahatzIT/ninjaone-admx-policies). It has not been run with this repository yet. It depends on the current NinjaOne console, a change there can break it.

## Repository

| Path | Content |
|---|---|
| `scripts/` | The scripts, one folder per category |
| `manifests/` | Name, description, category, fields and checksum of every script |
| `index.json` | All categories and their manifests |
| `tools/` | Import file, importer and repository check |
| `prompts/` | Text for AI assistants |

Check the repository after changes with `.\tools\Test-Repository.ps1`.

## Licence

Licensed under the [GNU General Public License v2.0](LICENSE). There is no warranty.

This is not an official NinjaOne product and is not connected to NinjaOne or Microsoft. All names are trademarks of their owners.

Author: Nico Pahatz, [PahatzIT](https://github.com/PahatzIT)
