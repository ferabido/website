# SPDX-License-Identifier: MIT
# Ferabido installer for Windows (PowerShell 5.1 or newer).
#
#   irm https://ferabido.org/install.ps1 | iex
#
# Downloads the latest release from GitHub, checks it against SHA256SUMS,
# installs ferabido.exe and the short name fer.exe into
# %LOCALAPPDATA%\Programs\Ferabido\bin (FERABIDO_INSTALL_DIR to change it),
# puts that directory into the user PATH, then asks whether Ferabido should
# be the git in PATH (ferabido setup --as-git --ask).
#
# Without asking: set FERABIDO_AS_GIT to yes or no before running it.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$repo = 'https://github.com/ferabido/ferabido'
$dir = if ($env:FERABIDO_INSTALL_DIR) { $env:FERABIDO_INSTALL_DIR } else {
    Join-Path $env:LOCALAPPDATA 'Programs\Ferabido\bin'
}
$asGit = if ($env:FERABIDO_AS_GIT) { $env:FERABIDO_AS_GIT.ToLower() } else { 'ask' }

$arch = $env:PROCESSOR_ARCHITECTURE
if ($env:PROCESSOR_ARCHITEW6432) { $arch = $env:PROCESSOR_ARCHITEW6432 }
if ($arch -notin @('AMD64', 'ARM64')) {
    throw "No prebuilt Ferabido for $arch; see $repo#building"
}
$target = if ($arch -eq 'ARM64') { 'aarch64-pc-windows-msvc' } else { 'x86_64-pc-windows-msvc' }
$url = "$repo/releases/latest/download"

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("ferabido-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -UseBasicParsing "$url/SHA256SUMS" -OutFile (Join-Path $tmp 'SHA256SUMS')
    # Releases before 0.1.1 have no ARM64 build: the x86_64 one runs
    # emulated on Windows on ARM.
    if ($target -like 'aarch64-*' -and -not (Select-String -Quiet -SimpleMatch "ferabido-$target.zip" (Join-Path $tmp 'SHA256SUMS'))) {
        Write-Host 'No ARM64 build in this release; installing the x86_64 build (runs emulated).'
        $target = 'x86_64-pc-windows-msvc'
    }
    $archive = "ferabido-$target.zip"
    Write-Host "Downloading $archive"
    Invoke-WebRequest -UseBasicParsing "$url/$archive" -OutFile (Join-Path $tmp $archive)
    $line = Get-Content (Join-Path $tmp 'SHA256SUMS') | Where-Object { $_ -match " $([regex]::Escape($archive))$" }
    if (-not $line) { throw "$archive is not in SHA256SUMS" }
    $want = ($line -split ' ')[0].ToLower()
    $have = (Get-FileHash -Algorithm SHA256 (Join-Path $tmp $archive)).Hash.ToLower()
    if ($want -ne $have) { throw "checksum mismatch for $archive" }

    Expand-Archive -Path (Join-Path $tmp $archive) -DestinationPath $tmp -Force
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $exe = Join-Path $dir 'ferabido.exe'
    # A running ferabido.exe cannot be overwritten, but it can be renamed.
    if (Test-Path $exe) {
        $old = "$exe.old"
        Remove-Item $old -Force -ErrorAction SilentlyContinue
        Move-Item $exe $old -Force
    }
    Copy-Item (Join-Path $tmp "ferabido-$target\ferabido.exe") $exe
    $fer = Join-Path $dir 'fer.exe'
    Remove-Item $fer -Force -ErrorAction SilentlyContinue
    New-Item -ItemType HardLink -Path $fer -Target $exe | Out-Null
    $version = (& $exe --version | Select-Object -First 1)
    Write-Host "Installed $version to $exe (also as fer.exe)"
} finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}

# The user PATH, with the directory first among the user entries.
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$parts = @($userPath -split ';' | Where-Object { $_ -and ($_.TrimEnd('\') -ne $dir.TrimEnd('\')) })
[Environment]::SetEnvironmentVariable('Path', (@($dir) + $parts) -join ';', 'User')
if (-not (($env:Path -split ';') -contains $dir)) { $env:Path = "$dir;$env:Path" }

Write-Host ''
& $exe setup -h *> $null
if ($LASTEXITCODE -ne 0) {
    # Releases before `ferabido setup`.
    Write-Host 'Update Ferabido later to use it as git (ferabido setup --as-git).'
    $asGit = 'none'
}
switch ($asGit) {
    'none' { }
    'yes' { & $exe setup --as-git }
    'no' { Write-Host 'To use Ferabido as git later: ferabido setup --as-git' }
    default { & $exe setup --as-git --ask }
}

# Windows puts the system PATH (with Git for Windows) before the user PATH:
# say what it takes when another git.exe still comes first.
if (Test-Path (Join-Path $dir 'git.exe')) {
    $first = (Get-Command git.exe -All -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if ($first -and ((Split-Path $first) -ne $dir.TrimEnd('\'))) {
        Write-Host ''
        Write-Host "Another git comes first in PATH: $first (system PATH)."
        Write-Host 'To let Ferabido win, put its directory first in the system PATH (as administrator):'
        Write-Host "    [Environment]::SetEnvironmentVariable('Path', '$dir;' + [Environment]::GetEnvironmentVariable('Path', 'Machine'), 'Machine')"
        Write-Host 'Undo at any time: ferabido setup --as-git --undo'
    }
}
Write-Host ''
Write-Host 'Open a new terminal to use ferabido.'
# Run through `irm | iex`, the script must not `exit` (that would close the
# shell); the exit code of the probes above must not be its result either.
$global:LASTEXITCODE = 0
