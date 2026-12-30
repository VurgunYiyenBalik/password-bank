<#
.SYNOPSIS
  Creates the Android upload keystore for Password Bank and (optionally) stores it as the GitHub
  Actions secrets the "Mobile builds" workflow signs with.

.DESCRIPTION
  - Generates a 4096-bit RSA key in a new PKCS12 keystore with a random 32-character password.
  - Prints the certificate's SHA-256 fingerprint: compare it once with the APK you install
    (apksigner verify --print-certs) to be sure it is signed with YOUR key.
  - With -SetGitHubSecrets, sets ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_PASSWORD,
    ANDROID_KEY_ALIAS and ANDROID_KEY_PASSWORD with the GitHub CLI (values go through stdin,
    never on a command line).

  BACK UP the keystore file and its password (e.g. as an entry in your vault, plus an offline
  copy). Without them, future builds can't update the installed app.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\New-UploadKeystore.ps1 -SetGitHubSecrets
#>
[CmdletBinding()]
param(
  # Not Documents/Desktop: those are often synced to OneDrive. Back the files up offline yourself.
  [string]$OutputDirectory = (Join-Path $env:USERPROFILE 'PasswordBank-keystore'),
  [string]$Alias = 'upload',
  [switch]$SetGitHubSecrets,
  [string]$Repository = 'VurgunYiyenBalik/password-bank'
)

$ErrorActionPreference = 'Stop'

function Find-Tool([string]$name) {
  $candidates = @()
  if ($env:JAVA_HOME) { $candidates += Join-Path $env:JAVA_HOME "bin\$name.exe" }
  $candidates += Get-ChildItem 'C:\Program Files\Android\openjdk\*\bin', 'C:\Program Files\Java\*\bin', 'C:\Program Files\Eclipse Adoptium\*\bin' -ErrorAction SilentlyContinue |
    ForEach-Object { Join-Path $_.FullName "$name.exe" }
  $found = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
  if (-not $found) {
    $command = Get-Command $name -ErrorAction SilentlyContinue
    if ($command) { $found = $command.Source }
  }
  if (-not $found) { throw "$name not found. Install a JDK (e.g. Eclipse Temurin) and try again." }
  return $found
}

$keytool = Find-Tool 'keytool'
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$keystore = Join-Path $OutputDirectory 'upload.jks'
if (Test-Path $keystore) { throw "$keystore already exists. Never overwrite an upload key that is in use." }

# 32 random characters from a URL-safe alphabet (192 bits).
$bytes = New-Object byte[] 24
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$password = [Convert]::ToBase64String($bytes).Replace('+', '-').Replace('/', '_')

& $keytool -genkeypair -storetype PKCS12 -keystore $keystore -alias $Alias `
  -keyalg RSA -keysize 4096 -validity 10000 `
  -dname 'CN=Password Bank upload key' `
  -storepass $password -keypass $password | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'keytool failed' }

$fingerprint = (& $keytool -list -v -keystore $keystore -storepass $password -alias $Alias |
  Select-String 'SHA256:').ToString().Trim()

# The password goes into a file next to the keystore, not onto the screen (terminal scrollback and
# transcripts would keep it).
$passwordFile = Join-Path $OutputDirectory 'upload-keystore-password.txt'
Set-Content -Path $passwordFile -Value "Keystore: upload.jks`r`nAlias: $Alias`r`nPassword (store and key): $password`r`nCertificate $fingerprint" -Encoding ascii

Write-Host ''
Write-Host "Keystore:  $keystore"
Write-Host "Password:  saved in $passwordFile"
Write-Host "Alias:     $Alias"
Write-Host "Cert       $fingerprint"
Write-Host ''
Write-Host 'Back up the keystore and the password file offline now (not next to your vault file), then delete the password file from this PC.' -ForegroundColor Yellow

if ($SetGitHubSecrets) {
  $gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
  if (-not $gh) { $gh = 'C:\Program Files\GitHub CLI\gh.exe' }
  if (-not (Test-Path $gh)) { throw 'GitHub CLI (gh) not found.' }
  # Piping a string to a program in Windows PowerShell appends CRLF, which would end up in the
  # secret. Feed each value from a temporary file without a line break instead.
  function Set-Secret([string]$name, [string]$value) {
    $file = [IO.Path]::GetTempFileName()
    try {
      [IO.File]::WriteAllText($file, $value)
      cmd /c "`"$gh`" secret set $name --repo $Repository < `"$file`""
      if ($LASTEXITCODE -ne 0) { throw "Setting $name failed" }
    } finally {
      Remove-Item $file -Force
    }
  }
  Set-Secret 'ANDROID_KEYSTORE_BASE64' ([Convert]::ToBase64String([IO.File]::ReadAllBytes($keystore)))
  Set-Secret 'ANDROID_KEYSTORE_PASSWORD' $password
  Set-Secret 'ANDROID_KEY_ALIAS' $Alias
  Set-Secret 'ANDROID_KEY_PASSWORD' $password
  Write-Host "GitHub secrets set for $Repository." -ForegroundColor Green
}
