# Legacy export tool

Moves your entries from the old **Password Bank for Windows** (WinForms, 2020) into the new apps.

The old app kept everything in `pbdb.mdb` (an Access database) next to `Password Bank.exe`, with the
passwords stored **unencrypted**. This script reads that database and writes a CSV file that the new
web and mobile apps can import.

## Usage (Windows)

```powershell
cd tools\legacy-export
.\Export-LegacyVault.ps1 -DatabasePath "C:\path\to\Password Bank\pbdb.mdb" -DatabasePassword "<legacy db password>"
```

- `-DatabasePassword` — the database password that was hard-coded in the old source code
  (`dbcodes.cs`, the `Jet OLEDB:Database Password` value).
- `-IncludeRecycleBin` — also export items from the old recycle bin.
- `-OutputPath` — defaults to `legacy-export.csv` in the current folder.

The Jet 4.0 driver is 32-bit only; the script automatically restarts itself in 32-bit PowerShell.
If Jet is unavailable it falls back to the Microsoft Access Database Engine (ACE) provider.

If PowerShell blocks the script, run it with
`powershell -ExecutionPolicy Bypass -File .\Export-LegacyVault.ps1 ...`.

If your Desktop is synced by OneDrive, `$env:USERPROFILE\Desktop` does not exist — use
`[Environment]::GetFolderPath('Desktop')` or a local folder outside OneDrive, so the plain-text CSV
is not uploaded to the cloud.

## Then

1. Open your vault in Password Bank (web or mobile) → **Settings → Import & export → Import CSV** →
   choose the CSV. Then export the vault file and import it on your other devices.
2. Check the imported items.
3. **Delete the CSV** (and empty the Windows recycle bin) — it contains plain-text passwords.
4. Consider changing important passwords: the old database was not encrypted and its email-sending
   credentials were embedded in the old executable.
