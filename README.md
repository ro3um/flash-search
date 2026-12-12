# DiskAudit

DiskAudit uses a portable PowerShell script and does not require administrator rights. It combines information from:

- WMI `Win32_DiskDrive`
- Device Manager through `Win32_PnPEntity`
- Registry `HKLM\SYSTEM\CurrentControlSet\Enum\USBSTOR`

## Script version

No build is required. Keep these files together:

- `DiskAudit.ps1`
- `DiskAudit.cmd`
- `DiskAudit_*.cmd` mode-specific launchers
- `allowed_disks.csv`
- `blocked_disks.csv`

Double-click any of these launchers to run a common mode; each keeps the console open until a key is pressed:

- `DiskAudit_All.cmd`: scan all disks against the allowed list
- `DiskAudit_USBOnly.cmd`: scan USB disks only
- `DiskAudit_CheckBlocked.cmd`: scan all disks and check the blocked list
- `DiskAudit_USB_CheckBlocked.cmd`: scan USB disks and check the blocked list
- `DiskAudit_JSON.cmd`: output the all-disk scan as JSON

Run from PowerShell or Command Prompt:

```powershell
.\DiskAudit.cmd
.\DiskAudit.cmd --usb-only
.\DiskAudit.cmd --json
.\DiskAudit.cmd --usb-only --json
.\DiskAudit.cmd --check
.\DiskAudit.cmd --check --usb-only --json
```

Direct PowerShell execution is also supported:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\DiskAudit.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\DiskAudit.ps1 -UsbOnly
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\DiskAudit.ps1 -Json
```

The script writes logs to `logs\scan_yyyy-MM-dd_HH-mm-ss_COMPUTERNAME_MOTHERBOARDSERIAL.log` next to the script. If Windows does not report a motherboard serial number, the filename uses `UNKNOWN`.

Each normalized model and serial-number pair is a separate record. Duplicate discoveries of that same pair from WMI, Device Manager, and USBSTOR are merged, while different serial numbers for the same model remain separate rows. USBSTOR's trailing `&0` instance suffix is removed, and malformed generated instance IDs are ignored. For `TDK LoR TF10 USB Device`, a 16-character hexadecimal serial ending in the device-specific extra `3` is reduced to its 15-character form.

Exit codes:

- `0`: all detected disks are allowed
- `1`: at least one disk is unknown
- `2`: an error occurred

## Graphical interface

Run the HTML application from Command Prompt:

```cmd
DiskAuditGui.cmd
```

Or open `DiskAuditGui.html` with:

```cmd
mshta.exe DiskAuditGui.html
```

Keep `DiskAudit.ico` in the same folder as `DiskAuditGui.html`; it is used for the window title bar and taskbar icon.

The interface adapts to the window size: the list panels have equal heights on wide windows, stack on narrow windows, and the results table scrolls horizontally when needed. Each list has row-level add/delete controls, an optional note limited to 15 characters, and its own save button that activates when that list changes. Result rows are filled light green for allowed disks, light red for blocked disks, and pale yellow for unidentified disks. The results show notes from matching list entries; click a column heading to sort, or use `Знайти у списках` to scroll to and highlight matching entries. The GUI reads existing single-column `SerialNumber` CSVs and writes `SerialNumber,Note` when saved. It also controls USB-only mode and blocked-list checks (enabled by default), runs the PowerShell script, and synchronizes displayed statuses with the current lists. Use the journal selector and `Сканувати вибраний журнал` to load historical results without starting another scan; those results are classified using the currently loaded lists and update when the lists are reloaded. While scanning, repeat launches and list edits are disabled; an animated indeterminate progress bar is shown because WMI does not report a reliable percentage. The interface also provides expandable log and JSON output panels.

If ESET blocks PowerShell when it is launched by `mshta.exe`, use one of the console launchers above; the GUI's live scan still uses that child-process launch path. Do not disable ESET protection to run the application.
