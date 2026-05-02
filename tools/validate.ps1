[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$errors = @()
Get-ChildItem -LiteralPath $PSScriptRoot -Filter *.ps1 | ForEach-Object {
    $tokens = $null
    $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$tokens, [ref]$parseErrors) | Out-Null
    if ($parseErrors) {
        $errors += $parseErrors
    }
}

if ($errors.Count -gt 0) {
    $errors | Format-List
    exit 1
}

"PowerShell parser OK"
