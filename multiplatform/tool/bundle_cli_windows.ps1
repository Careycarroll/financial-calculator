param(
    [ValidateSet("Debug", "Release")]
    [string]$Config = "Release"
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = (Resolve-Path (Join-Path $ScriptDir "..")).Path
Push-Location $RootDir

try {
    Write-Host "==> Building native CLI via dart build cli..."
    dart build cli -t bin/financial_calc_cli.dart
    if ($LASTEXITCODE -ne 0) { throw "dart build cli failed" }

    $CliBundle = Get-ChildItem -Path (Join-Path $RootDir "build\cli") -Directory -Recurse -Filter "bundle" |
        Select-Object -First 1 -ExpandProperty FullName
    if (-not $CliBundle -or -not (Test-Path (Join-Path $CliBundle "bin\financial_calc_cli.exe"))) {
        throw "Could not locate built CLI bundle under build\cli"
    }

    $AppDir = Join-Path $RootDir "build\windows\x64\runner\$Config"
    if (-not (Test-Path $AppDir)) {
        throw "Windows app output not found at $AppDir (run flutter build windows first)"
    }

    $Dest = Join-Path $AppDir "cli"
    Write-Host "==> Copying CLI bundle to $Dest"
    if (Test-Path $Dest) { Remove-Item -Recurse -Force $Dest }
    New-Item -ItemType Directory -Force -Path (Join-Path $Dest "bin") | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $Dest "lib") | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $Dest "assets\data") | Out-Null

    Copy-Item -Recurse -Force (Join-Path $CliBundle "bin\*") (Join-Path $Dest "bin\")
    $LibDir = Join-Path $CliBundle "lib"
    if (Test-Path $LibDir) {
        Copy-Item -Recurse -Force (Join-Path $LibDir "*") (Join-Path $Dest "lib\")
    }
    Copy-Item -Force (Join-Path $RootDir "assets\data\factor_data.json") (Join-Path $Dest "assets\data\factor_data.json")

    $CliExe = Join-Path $Dest "bin\financial_calc_cli.exe"
    Write-Host "==> Smoke-testing bundled CLI from $env:TEMP..."
    Push-Location $env:TEMP
    try {
        & $CliExe list | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Bundled CLI list failed" }
        & $CliExe run monte_carlo | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Bundled CLI run monte_carlo failed" }
    } finally {
        Pop-Location
    }

    Write-Host "OK: Bundled CLI verified at $CliExe"
} finally {
    Pop-Location
}
