<#
.SYNOPSIS
    Exports entries from the legacy Password Bank (Windows Forms) Access database to a CSV file
    that the new web/mobile apps can import.

.DESCRIPTION
    The legacy app stored its data in "pbdb.mdb" next to the executable, protected by a database
    password that was hard-coded in the old source code (dbcodes.cs). Pass that password with
    -DatabasePassword.

    The Jet 4.0 OLE DB provider only exists as a 32-bit component, so the script re-launches itself
    in 32-bit Windows PowerShell automatically when needed.

    The CSV contains passwords in PLAIN TEXT. Import it right away and then delete it securely.

.PARAMETER DatabasePath
    Path to pbdb.mdb from the legacy installation.

.PARAMETER DatabasePassword
    The legacy database password.

.PARAMETER OutputPath
    Where to write the CSV. Defaults to legacy-export.csv in the current directory.

.PARAMETER IncludeRecycleBin
    Also export entries that were in the legacy recycle bin (their titles get a "[Recycle bin]" prefix).

.EXAMPLE
    .\Export-LegacyVault.ps1 -DatabasePath "C:\Program Files\Password Bank\pbdb.mdb" -DatabasePassword (Read-Host)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$DatabasePath,

    [Parameter(Mandatory = $true)]
    [string]$DatabasePassword,

    [string]$OutputPath = (Join-Path (Get-Location) 'legacy-export.csv'),

    [switch]$IncludeRecycleBin
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$resolvedDatabase = (Resolve-Path -LiteralPath $DatabasePath).ProviderPath
$resolvedOutput = [System.IO.Path]::GetFullPath($OutputPath)
$outputDirectory = [System.IO.Path]::GetDirectoryName($resolvedOutput)
if (-not (Test-Path -LiteralPath $outputDirectory -PathType Container)) {
    throw "Output folder does not exist: $outputDirectory (tip: if Desktop is synced by OneDrive, use [Environment]::GetFolderPath('Desktop'))"
}

if ([Environment]::Is64BitProcess) {
    $powershell32 = Join-Path $env:WINDIR 'SysWOW64\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path $powershell32)) {
        throw '32-bit Windows PowerShell was not found; it is required for the Jet 4.0 OLE DB provider.'
    }
    Write-Host 'Re-launching in 32-bit PowerShell (required by the Jet 4.0 provider)...'
    $arguments = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath,
        '-DatabasePath', $resolvedDatabase,
        '-DatabasePassword', $DatabasePassword,
        '-OutputPath', $resolvedOutput
    )
    if ($IncludeRecycleBin) { $arguments += '-IncludeRecycleBin' }
    & $powershell32 @arguments
    exit $LASTEXITCODE
}

function Open-LegacyConnection {
    $errors = @()
    foreach ($provider in @('Microsoft.Jet.OLEDB.4.0', 'Microsoft.ACE.OLEDB.12.0', 'Microsoft.ACE.OLEDB.16.0')) {
        $builder = New-Object System.Data.OleDb.OleDbConnectionStringBuilder
        $builder['Provider'] = $provider
        $builder['Data Source'] = $resolvedDatabase
        $builder['Jet OLEDB:Database Password'] = $DatabasePassword
        $builder['Mode'] = 'Share Deny None'
        $connection = New-Object System.Data.OleDb.OleDbConnection($builder.ConnectionString)
        try {
            $connection.Open()
            return $connection
        }
        catch {
            $errors += "${provider}: $($_.Exception.Message)"
            $connection.Dispose()
        }
    }
    throw "Could not open the database. Check the path and password.`n$($errors -join "`n")"
}

function Read-Table([System.Data.OleDb.OleDbConnection]$Connection, [string]$Table) {
    $command = $Connection.CreateCommand()
    $command.CommandText = "SELECT * FROM [$Table]"
    $adapter = New-Object System.Data.OleDb.OleDbDataAdapter($command)
    $data = New-Object System.Data.DataTable
    [void]$adapter.Fill($data)
    return , $data
}

function ConvertTo-CsvField([object]$Value) {
    $text = if ($null -eq $Value -or $Value -is [System.DBNull]) { '' } else { [string]$Value }
    if ($text -match '[",\r\n]' -or $text -match '^\s|\s$') {
        return '"' + $text.Replace('"', '""') + '"'
    }
    return $text
}

$connection = Open-LegacyConnection
try {
    $rows = New-Object System.Collections.Generic.List[string]
    $rows.Add('title,username,password,url,notes')
    $count = 0

    $sources = @(@{ Table = 'data'; Prefix = '' })
    if ($IncludeRecycleBin) { $sources += @{ Table = 'recycle'; Prefix = '[Recycle bin] ' } }

    foreach ($source in $sources) {
        $table = Read-Table $connection $source.Table
        foreach ($row in $table.Rows) {
            $title = ([string]$row['description']).Trim()
            if ($title -eq '') { $title = ([string]$row['email']).Trim() }
            if ($title -eq '') { $title = 'Imported' }
            $fields = @(
                ($source.Prefix + $title),
                ([string]$row['email']).Trim(),
                [string]$row['pass'],
                '',
                'Imported from Password Bank (Windows)'
            )
            $rows.Add((($fields | ForEach-Object { ConvertTo-CsvField $_ }) -join ','))
            $count++
        }
    }

    $utf8WithBom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllLines($resolvedOutput, $rows, $utf8WithBom)
    Write-Host "Exported $count entries to $resolvedOutput"
    Write-Warning 'This file contains your passwords in plain text. Import it into Password Bank, then delete it.'
}
finally {
    $connection.Dispose()
}
