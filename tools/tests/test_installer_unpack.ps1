# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  The Windows installer must not destroy a working install to make room
#  for one. The Windows counterpart of test_installer_unpack.py: the whole
#  of tools\get-nurl.ps1 runs, in a process of its own, against archives
#  served from this machine ($env:NURL_INSTALL_BASE).
#
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\tests\test_installer_unpack.ps1
# ============================================================
$ErrorActionPreference = "Stop"
$installer = (Resolve-Path (Join-Path $PSScriptRoot "..\get-nurl.ps1")).Path
$version = "v9.9.9"
$name = "nurl-$version-windows-x86_64.zip"
Add-Type -AssemblyName System.IO.Compression.FileSystem

$fail = 0
function Check($cond, $what) {
    if ($cond) { Write-Host "ok: $what" }
    else { Write-Host "FAIL: $what"; $script:fail = 1 }
}
function Write-Tree($root, $entries) {
    foreach ($rel in $entries.Keys) {
        $path = Join-Path $root $rel
        New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
        [System.IO.File]::WriteAllText($path, $entries[$rel])
    }
}
function Read-Text($rel) {
    $path = Join-Path $script:prefix $rel
    if (Test-Path -LiteralPath $path) { [System.IO.File]::ReadAllText($path) } else { $null }
}
function Publish-Release($entries, [switch]$Truncate) {
    $src = Join-Path $tmp ("src-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
    Write-Tree (Join-Path $src "nurl") $entries
    $zip = Join-Path $serve $name
    Remove-Item -Force -ErrorAction SilentlyContinue -LiteralPath $zip
    [System.IO.Compression.ZipFile]::CreateFromDirectory($src, $zip)
    if ($Truncate) {
        $bytes = [System.IO.File]::ReadAllBytes($zip)
        [System.IO.File]::WriteAllBytes($zip, $bytes[0..([int]($bytes.Length / 2))])
    }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $hash = [System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($zip))).Replace("-", "").ToLower()
    [System.IO.File]::WriteAllText("$zip.sha256", "$hash  $name`n")
}
function New-Prefix([switch]$Installed) {
    # A space, letters outside ASCII, and characters that are patterns in a
    # PowerShell path: a user's own directory may have any of them.
    $script:prefix = Join-Path $tmp ("pre fix [" + [char]0xE4 + [char]0xF6 + "] " + [guid]::NewGuid().ToString("N").Substring(0, 6))
    if ($Installed) {
        Write-Tree $script:prefix @{
            "bin\nurl.bat" = "old nurl"; "bin\nurlc.bat" = "old nurlc"
            "bin\nurlfmt.bat" = "old nurlfmt"; "build\nurlfmt.exe" = "old formatter"
            "bin\mytool.exe" = "installed by nurlpkg"; "bin\nurl-cert.exe" = "from the registry"
            "build\nurlc.exe" = "old compiler"; "build\gone-upstream" = "x"
            "stdlib\core\string.nu" = "old stdlib"; "nurl.bat" = "old driver"
            "credentials" = "publish-token"; "models\big.gguf" = "pretend"
        }
    }
}
function Install-Release {
    # (a child's stderr is not an error of this script's)
    $ErrorActionPreference = "Continue"
    $script:out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Version $version -Prefix $script:prefix 2>&1 | Out-String
    return $LASTEXITCODE
}
function Get-Leftover {
    @(Get-ChildItem -Force -LiteralPath $script:prefix -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like ".stage-*" -or $_.Name -like "*.old-*" })
}

$good = @{
    "bin\nurl.bat" = "new nurl"; "bin\nurlc.bat" = "new nurlc"; "bin\nurl-cert.bat" = "new nurl-cert"
    "build\nurlc.exe" = "new compiler"; "build\nurl-cert.exe" = "new cert"
    "stdlib\core\string.nu" = "new stdlib"; "formal\lean-toolchain" = "lean"
    "libexec\get-nurl.ps1" = "new installer"; "nurl.bat" = "new driver"
}

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("nurl-unpack-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
$serve = Join-Path $tmp "serve"
New-Item -ItemType Directory -Force -Path $serve | Out-Null
$probe = New-Object System.Net.Sockets.TcpListener ([System.Net.IPAddress]::Loopback), 0
$probe.Start(); $port = $probe.LocalEndpoint.Port; $probe.Stop()
$server = Start-Job -ArgumentList $port, $serve {
    param($port, $dir)
    $l = New-Object System.Net.HttpListener
    $l.Prefixes.Add("http://127.0.0.1:$port/"); $l.Start()
    while ($true) {
        # (waited for in short steps: Stop-Job cannot end a blocked call)
        $w = $l.BeginGetContext($null, $null)
        while (-not $w.AsyncWaitHandle.WaitOne(200)) { }
        $c = $l.EndGetContext($w)
        $f = Join-Path $dir ([System.IO.Path]::GetFileName($c.Request.Url.LocalPath))
        if ([System.IO.File]::Exists($f)) {
            $b = [System.IO.File]::ReadAllBytes($f)
            $c.Response.ContentLength64 = $b.Length
            $c.Response.OutputStream.Write($b, 0, $b.Length)
        } else { $c.Response.StatusCode = 404 }
        $c.Response.Close()
    }
}
$saved = @{}
foreach ($k in "NURL_INSTALL_BASE", "NURL_NO_MODIFY_PATH", "NURL_HOME") { $saved[$k] = [Environment]::GetEnvironmentVariable($k) }
try {
    $env:NURL_INSTALL_BASE = "http://127.0.0.1:$port"
    $env:NURL_NO_MODIFY_PATH = "1"
    $env:NURL_HOME = ""
    foreach ($i in 1..50) {
        try { $t = New-Object System.Net.Sockets.TcpClient "127.0.0.1", $port; $t.Close(); break }
        catch { Start-Sleep -Milliseconds 200 }
    }

    Publish-Release $good
    New-Prefix
    $rc = Install-Release
    Check ($rc -eq 0) "a fresh install succeeds"
    if ($rc -ne 0) { Write-Host $out }
    Check ((Read-Text "build\nurlc.exe") -eq "new compiler") "its compiler is the archive's"
    Check ((Get-Leftover).Count -eq 0) "no staging directory is left"

    New-Prefix -Installed
    $rc = Install-Release
    Check ($rc -eq 0) "an upgrade succeeds"
    if ($rc -ne 0) { Write-Host $out }
    Check ((Read-Text "build\nurlc.exe") -eq "new compiler" -and (Read-Text "bin\nurl.bat") -eq "new nurl" -and
        (Read-Text "stdlib\core\string.nu") -eq "new stdlib" -and (Read-Text "nurl.bat") -eq "new driver") "it replaces the toolchain"
    Check ($null -eq (Read-Text "build\gone-upstream")) "a file the release dropped does not linger"
    Check ($null -eq (Read-Text "bin\nurlfmt.bat")) "nor does the command of a tool it came without"
    Check ((Read-Text "credentials") -eq "publish-token" -and (Read-Text "models\big.gguf") -eq "pretend" -and
        (Read-Text "bin\mytool.exe") -eq "installed by nurlpkg") "the user's own files stay"
    Check ((Read-Text "bin\nurl-cert.bat") -eq "new nurl-cert" -and $null -eq (Read-Text "bin\nurl-cert.exe")) `
        "nurl-cert is the toolchain's, not one installed from the registry before"
    Check ((Get-Leftover).Count -eq 0) "nothing is left beside it"

    $broken = @{ "the archive is cut short" = $null; "the archive has no bin\nurl.bat" = @{ "build\nurlc.exe" = "new compiler" } }
    foreach ($what in $broken.Keys) {
        if ($broken[$what]) { Publish-Release $broken[$what] } else { Publish-Release $good -Truncate }
        New-Prefix -Installed
        $rc = Install-Release
        Check ($rc -ne 0 -and $out -match "was not touched") "$what`: the installer says so and fails"
        Check ((Read-Text "build\nurlc.exe") -eq "old compiler" -and (Read-Text "bin\nurl.bat") -eq "old nurl" -and
            (Read-Text "build\gone-upstream") -eq "x" -and (Read-Text "credentials") -eq "publish-token") "  and the old toolchain is whole"
        Check ((Get-Leftover).Count -eq 0) "  and no staging directory is left"
    }

    Publish-Release $good
    New-Prefix
    Write-Tree $prefix @{ "thesis.txt" = "not a toolchain" }
    $rc = Install-Release
    Check ($rc -ne 0 -and (Read-Text "thesis.txt") -eq "not a toolchain" -and $null -eq (Read-Text "nurl.bat")) `
        "a directory that is not a NURL install is refused"
}
finally {
    foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    Stop-Job $server; Remove-Job $server -Force
    Remove-Item -Recurse -Force -LiteralPath $tmp -ErrorAction SilentlyContinue
}
exit $fail
