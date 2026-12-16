# SPDX-License-Identifier: Apache-2.0
# Neno one-line install for Windows 11 (x86-64), in PowerShell:
#
#   irm https://raw.githubusercontent.com/slm4apps/neno/main/install.ps1 | iex
#
# No clone, no Rust, no admin rights. What it does, in order (nothing else):
#   1. downloads the prebuilt bundle from the GitHub release and checks its sha256 (BundleSha256 below)
#   2. unpacks it into %USERPROFILE%\.neno: bin\neno.exe, vendor\ (SQLite), examples\, runtime\ and the licences
#   3. downloads Zig (the C compiler that links your programs) into .neno\tools\zig and checks its sha256
#   4. downloads the model (about 2 MB) from Hugging Face and checks its sha256 (ModelSha256 below)
#   5. puts .neno\bin on your user PATH
# Read the script first: open the URL in a browser.
#
# Settings (environment variables, set before the command):
#   NENO_HOME=folder        install there instead of %USERPROFILE%\.neno
#   NENO_MODEL=file.nmw     use this model file instead of downloading one (still checked)
#   NENO_UNINSTALL=1        remove Neno again (the folders bin tools models cache vendor examples runtime, the PATH entry)
#   NENO_NO_MODIFY_PATH=1   leave your PATH alone
#   NENO_SKIP_MODEL_CHECK=1 skip the model check, only for developing Neno with your own models
# For tests, these point the downloads at another server (every file is still checked against the sha256 below):
#   NENO_RELEASE_BASE (folder that holds neno-VERSION-windows-x86_64.zip), NENO_MODEL_URL, NENO_ZIG_URL

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

function Say($m) { Write-Host "neno: $m" }
function Fail($m) { Write-Host "neno: $m" -ForegroundColor Red; throw "neno install stopped" }

function Install-Neno {
  $Version = '0.1.0'
  $BundleSha256 = '6dbe4389c2e0d5fd81f930740d96639ccc72da72ac64d6661c3a589e27ae1067'
  $ModelSha256 = 'a03bac05624033b03c0d940ca37684090dbdc7531312dcc93ed1af9848a21c17'
  $ZigVersion = '0.15.2'
  $ZigSha256 = '3a0ed1e8799a2f8ce2a6e6290a9ff22e6906f8227865911fb7ddedc3cc14cb0c'
  $ReleaseBase = if ($env:NENO_RELEASE_BASE) { $env:NENO_RELEASE_BASE } else { "https://github.com/slm4apps/neno/releases/download/v$Version" }
  $ModelUrl = if ($env:NENO_MODEL_URL) { $env:NENO_MODEL_URL } else { 'https://huggingface.co/slm4apps/Neno/resolve/v0.1.0/neno.nmw' }
  $ZigUrl = if ($env:NENO_ZIG_URL) { $env:NENO_ZIG_URL } else { "https://ziglang.org/download/$ZigVersion/zig-x86_64-windows-$ZigVersion.zip" }
  $BundleName = "neno-$Version-windows-x86_64.zip"
  $NenoHome = if ($env:NENO_HOME) { $env:NENO_HOME } else { Join-Path $env:USERPROFILE '.neno' }
  $BinDir = Join-Path $NenoHome 'bin'

  function Get-UserPath { [Environment]::GetEnvironmentVariable('Path', 'User') }
  function Get-Hash($file) { (Get-FileHash -Algorithm SHA256 -LiteralPath $file).Hash.ToLower() }
  function Get-File($url, $dest) {
    try { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $dest -TimeoutSec 600 } catch { Fail "could not download $url ($($_.Exception.Message))" }
  }

  if ($env:NENO_UNINSTALL -eq '1') {
    foreach ($d in 'bin', 'tools', 'models', 'cache', 'vendor', 'examples', 'runtime') {
      $p = Join-Path $NenoHome $d
      if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
    }
    foreach ($f in 'LICENSE', 'THIRD_PARTY_NOTICES.md', '.bundle') {
      $p = Join-Path $NenoHome $f
      if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
    }
    if ((Test-Path -LiteralPath $NenoHome) -and -not (Get-ChildItem -LiteralPath $NenoHome -Force)) { Remove-Item -LiteralPath $NenoHome -Force }
    $keep = @((Get-UserPath) -split ';' | Where-Object { $_ -and ($_.TrimEnd('\') -ne $BinDir.TrimEnd('\')) })
    [Environment]::SetEnvironmentVariable('Path', ($keep -join ';'), 'User')
    Say "neno removed: the install in $NenoHome (your model file too) and its PATH entry"
    return
  }

  if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { Fail 'this installer is for Windows on x86-64 (64-bit Intel or AMD); on macOS or Linux use install.sh' }
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ('neno-install-' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $tmp | Out-Null
  try {
    # everything is downloaded and checked before anything is installed
    $model = $null
    $modelFile = Join-Path $NenoHome 'models\default.nmw'
    if ($env:NENO_MODEL) {
      if (-not (Test-Path -LiteralPath $env:NENO_MODEL)) { Fail "model file not found: $($env:NENO_MODEL)" }
      $model = $env:NENO_MODEL
    } elseif (-not (Test-Path -LiteralPath $modelFile)) {
      Say 'downloading the model (about 2 MB) ...'
      $model = Join-Path $tmp 'neno.nmw'
      Get-File $ModelUrl $model
    }
    if ($model -and $env:NENO_SKIP_MODEL_CHECK -ne '1') {
      $got = Get-Hash $model
      if ($got -ne $ModelSha256) { Fail "the model file does not match the published Neno model, so nothing was installed`n  expected sha256 $ModelSha256`n  found    sha256 $got" }
      Say 'model checked: sha256 matches'
    }

    Say "downloading Neno $Version ..."
    $zip = Join-Path $tmp $BundleName
    Get-File "$ReleaseBase/$BundleName" $zip
    $got = Get-Hash $zip
    if ($got -ne $BundleSha256) { Fail "the download does not match the published checksum, so nothing was installed: $BundleName`n  expected sha256 $BundleSha256`n  found    sha256 $got" }
    Say 'bundle checked: sha256 matches'

    $zigDir = Join-Path $NenoHome 'tools\zig'
    $zigZip = $null
    if (-not (Test-Path -LiteralPath (Join-Path $zigDir 'zig.exe'))) {
      Say "downloading Zig $ZigVersion (the C compiler that links your programs, about 90 MB) ..."
      $zigZip = Join-Path $tmp 'zig.zip'
      Get-File $ZigUrl $zigZip
      $got = Get-Hash $zigZip
      if ($got -ne $ZigSha256) { Fail "the Zig download does not match its published checksum, so nothing was installed`n  expected sha256 $ZigSha256`n  found    sha256 $got" }
    }

    $stage = Join-Path $tmp 'bundle'
    Expand-Archive -LiteralPath $zip -DestinationPath $stage
    if (-not (Test-Path -LiteralPath (Join-Path $stage 'bin\neno.exe'))) { Fail 'the bundle is not complete' }

    # install
    New-Item -ItemType Directory -Force -Path $NenoHome, $BinDir, (Join-Path $NenoHome 'models') | Out-Null
    Copy-Item -LiteralPath (Join-Path $stage 'bin\neno.exe') -Destination (Join-Path $BinDir 'neno.exe') -Force
    foreach ($d in 'vendor', 'examples', 'runtime') {
      $dest = Join-Path $NenoHome $d
      New-Item -ItemType Directory -Force -Path $dest | Out-Null
      Copy-Item -Path (Join-Path $stage "$d\*") -Destination $dest -Recurse -Force
    }
    Copy-Item -LiteralPath (Join-Path $stage 'LICENSE'), (Join-Path $stage 'THIRD_PARTY_NOTICES.md') -Destination $NenoHome -Force
    Set-Content -LiteralPath (Join-Path $NenoHome '.bundle') -Value '' -Encoding ascii
    if ($zigZip) {
      $zx = Join-Path $tmp 'zig'
      New-Item -ItemType Directory -Path $zx | Out-Null
      & tar.exe -xf $zigZip -C $zx
      if ($LASTEXITCODE -ne 0) { Fail 'could not unpack Zig' }
      $inner = Get-ChildItem -LiteralPath $zx -Directory | Select-Object -First 1
      New-Item -ItemType Directory -Force -Path (Split-Path $zigDir) | Out-Null
      if (Test-Path -LiteralPath $zigDir) { Remove-Item -LiteralPath $zigDir -Recurse -Force }
      Move-Item -LiteralPath $inner.FullName -Destination $zigDir
      Say "Zig installed: $zigDir"
    }
    if ($model) {
      Copy-Item -LiteralPath $model -Destination $modelFile -Force
      Say "model installed: $modelFile"
    }
    Say "installed in $NenoHome"

    $onPath = (Get-UserPath) -split ';' | Where-Object { $_ -and ($_.TrimEnd('\') -eq $BinDir.TrimEnd('\')) }
    $needNew = $false
    if ($env:NENO_NO_MODIFY_PATH) {
      Say "left your PATH alone (NENO_NO_MODIFY_PATH is set): run $BinDir\neno.exe, or add $BinDir to your PATH"
    } elseif ($onPath) {
      Say "$BinDir is already on your PATH"
    } else {
      $cur = Get-UserPath
      $new = if ($cur) { "$cur;$BinDir" } else { $BinDir }
      [Environment]::SetEnvironmentVariable('Path', $new, 'User')
      Say "added $BinDir to your PATH"
      $needNew = $true
    }
    Write-Host ''
    if ($needNew) { Write-Host 'Open a new PowerShell window, then try:' } else { Write-Host 'Try it:' }
    Write-Host "  neno build $NenoHome\examples\hello.neno"
  } finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }
}

Install-Neno
