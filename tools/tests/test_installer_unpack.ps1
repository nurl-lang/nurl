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
# The installer killed at its $At-th rename: nothing of it runs after that, no
# `finally` either, as when a terminal is closed or the power goes.
$killer = @'
param($installer, $version, $prefix, $at, $how)
$global:killAt = [int]$at; $global:killHow = $how; $global:moves = 0
function global:Move-Item {
    param([string]$LiteralPath, [string]$Destination, [switch]$Force)
    $global:moves++
    if ($global:moves -ge $global:killAt) {
        if ($global:killHow -eq "kill") { [Environment]::Exit(99) }
        # ("fail": one rename, each of its 20 tries. "stuck": every one from there
        # on, those that take the swap back too.)
        if ($global:killHow -eq "stuck" -or $global:moves -lt $global:killAt + 20) { throw "the file is open in another program" }
    }
    Microsoft.PowerShell.Management\Move-Item -LiteralPath $LiteralPath -Destination $Destination -Force -ErrorAction Stop
}
function global:Start-Sleep { }
& $installer -Version $version -Prefix $prefix
'@
function Stop-Release($prefix, [int]$at, $how) {
    $ErrorActionPreference = "Continue"
    $script:out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $killerFile $installer $version $prefix $at $how 2>&1 | Out-String
    return $LASTEXITCODE
}
function Get-Leftover {
    @(Get-ChildItem -Force -LiteralPath $script:prefix -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq ".nurl-install" -or $_.Name -like "*.old-*" })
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
$killerFile = Join-Path $tmp "killer.ps1"
[System.IO.File]::WriteAllText($killerFile, $killer)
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

    # Stopped at any rename of the swap, the prefix is still a NURL install
    # and the next run ends the job (AGORA-1909). A rename that fails instead
    # takes the ones before it back.
    $stops = 0; $unrepaired = @(); $lost = @(); $undone = @(); $gone = @(); $mixed = @(); $kept = 0
    for ($k = 1; ; $k++) {
        New-Prefix -Installed
        $rc = Stop-Release $prefix $k "kill"
        if ($rc -eq 0) { break }
        if ($rc -ne 99 -or $k -gt 60) { Write-Host $out; throw "the installer stopped at rename $k in another way (exit $rc)" }
        $stops++
        if ((Read-Text "credentials") -ne "publish-token" -or (Read-Text "bin\mytool.exe") -ne "installed by nurlpkg") { $lost += $k }
        # (`nurl upgrade` reads the version in build\: the new one is there when
        # all the rest is, the old commands gone.)
        if ((Read-Text "build\nurlc.exe") -eq "new compiler" -and ((Read-Text "stdlib\core\string.nu") -ne "new stdlib" -or
            (Read-Text "bin\nurl.bat") -ne "new nurl" -or (Read-Text "nurl.bat") -ne "new driver" -or
            $null -ne (Read-Text "bin\nurl-cert.exe"))) { $mixed += $k }
        $rc = Install-Release
        if ($rc -ne 0 -or (Read-Text "build\nurlc.exe") -ne "new compiler" -or (Read-Text "bin\nurl.bat") -ne "new nurl" -or
            (Read-Text "stdlib\core\string.nu") -ne "new stdlib" -or $null -ne (Read-Text "bin\nurl-cert.exe") -or
            (Read-Text "credentials") -ne "publish-token" -or (Get-Leftover).Count -ne 0) { $unrepaired += $k; Write-Host $out }

        New-Prefix -Installed
        $rc = Stop-Release $prefix $k "fail"
        if ($rc -eq 0 -or (Read-Text "build\nurlc.exe") -ne "old compiler" -or (Read-Text "bin\nurl.bat") -ne "old nurl" -or
            (Read-Text "bin\nurlc.bat") -ne "old nurlc" -or (Read-Text "build\gone-upstream") -ne "x" -or
            (Read-Text "bin\nurl-cert.exe") -ne "from the registry" -or (Read-Text "nurl.bat") -ne "old driver" -or
            $null -ne (Read-Text "libexec\get-nurl.ps1") -or (Get-Leftover).Count -ne 0) { $undone += $k; Write-Host $out }

        # The renames that would take it back fail too: the old files are the
        # only copy there is, and the next run ends the job.
        New-Prefix -Installed
        $rc = Stop-Release $prefix $k "stuck"
        $texts = @(Get-ChildItem -Recurse -Force -File -LiteralPath $prefix | ForEach-Object { [System.IO.File]::ReadAllText($_.FullName) })
        $missing = @("old nurl", "old nurlc", "old compiler", "old stdlib", "old driver", "from the registry", "publish-token") |
            Where-Object { $texts -notcontains $_ }
        if ((Get-Leftover).Count -ne 0) { if ($out -match "are kept") { $kept++ } else { $gone += $k } }
        if ($rc -eq 0 -or $missing) { $gone += $k; Write-Host $out }
        $rc = Install-Release
        if ($rc -ne 0 -or (Read-Text "build\nurlc.exe") -ne "new compiler" -or (Get-Leftover).Count -ne 0) { $gone += $k; Write-Host $out }
    }
    Check ($stops -ge 10) "the installer was stopped at each of its $stops renames"
    Check ($lost.Count -eq 0) "  no file of the user's is lost ($lost)"
    Check ($mixed.Count -eq 0) "  the version it shows is new when all of it is ($mixed)"
    Check ($unrepaired.Count -eq 0) "  and running it again ends the job ($unrepaired)"
    Check ($undone.Count -eq 0) "a rename that fails leaves the old toolchain whole ($undone)"
    Check ($gone.Count -eq 0 -and $kept -ge 5) "what cannot be put back is kept ($gone)"

    # The first install, a rename failing: nothing is left, so the next is a first one.
    $left = @()
    for ($k = 1; ; $k++) {
        New-Prefix
        if ((Stop-Release $prefix $k "fail") -eq 0) { break }
        if ($k -gt 60) { throw "the first install never got past its renames" }
        if (Get-ChildItem -Force -LiteralPath $prefix) { $left += $k; Write-Host $out }
        # (And where the renames that take it back fail too, it can be run again.)
        New-Prefix
        $rc = Stop-Release $prefix $k "stuck"
        if ($rc -eq 0 -or (Install-Release) -ne 0 -or (Get-Leftover).Count -ne 0) { $left += $k; Write-Host $out }
    }
    Check ($k -gt 5 -and $left.Count -eq 0) "a first install that fails leaves nothing, or can be run again ($left)"

    # Stopped while it unpacks into a prefix that had nothing in it.
    New-Prefix
    Write-Tree $prefix @{ ".nurl-install\owner" = "NURL installer`n"; ".nurl-install\run-0123abcd\nurl\zig\half.zig" = "half" }
    $rc = Install-Release
    Check ($rc -eq 0 -and (Read-Text "bin\nurl.bat") -eq "new nurl" -and (Get-Leftover).Count -eq 0) "a first install stopped while unpacking is no obstacle"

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
    # (Whatever a name in it looks like.)
    foreach ($theirs in @("notes.txt", "notes.old-deadbeef", "docs.old-deadbeef", ".nurl-install", ".nurl-install\photo.jpg",
            ".nurl-install\run-deadbeef\old\photo.jpg", ".stage-deadbeef\nurl\photo.jpg")) {
        New-Prefix
        Write-Tree $prefix @{ "docs\thesis.txt" = "not a toolchain"; $theirs = "mine" }
        $rc = Install-Release
        Check ($rc -ne 0 -and (Read-Text "docs\thesis.txt") -eq "not a toolchain" -and (Read-Text $theirs) -eq "mine" -and
            $null -eq (Read-Text "nurl.bat")) "a directory that is not a NURL install is refused, with a $theirs in it"
    }
    foreach ($theirs in @("bin\nurlc.bat", "bin\nurlc.exe", "nurl.bat")) {
        New-Prefix -Installed
        Remove-Item -Force -ErrorAction SilentlyContinue -LiteralPath (Join-Path $prefix $theirs)
        Write-Tree $prefix @{ "$theirs\photo.jpg" = "mine" }
        $rc = Install-Release
        Check ($rc -ne 0 -and $out -match "is a directory" -and (Read-Text "$theirs\photo.jpg") -eq "mine" -and
            (Read-Text "build\nurlc.exe") -eq "old compiler" -and (Get-Leftover).Count -eq 0) "a directory named $theirs is not deleted"
    }
    New-Prefix -Installed
    Write-Tree $prefix @{ "notes.old-deadbeef" = "mine"; "bin\mytool.exe.old-deadbeef" = "mine"; ".nurl-install\photo.jpg" = "mine"; ".nurl-install\owner" = "NURL installer`n"
        ".nurl-install\run-deadbeef\old\nurl.bat" = "of a run that was stopped";         "zig.old-deadbeef\zig.exe" = "was running"; "bin\nurl.exe.old-deadbeef" = "was running" }
    $rc = Install-Release
    Check ($rc -eq 0 -and (Read-Text "notes.old-deadbeef") -eq "mine" -and (Read-Text "bin\mytool.exe.old-deadbeef") -eq "mine" -and
        (Read-Text ".nurl-install\photo.jpg") -eq "mine") "and what is not the installer's own stays"
    Check ($null -eq (Read-Text ".nurl-install\run-deadbeef\old\nurl.bat")) "what a run that was stopped left goes"
    Check ($null -eq (Read-Text "zig.old-deadbeef\zig.exe") -and $null -eq (Read-Text "bin\nurl.exe.old-deadbeef")) `
        "what an older installer left behind goes"
    $rc = Install-Release
    Check ($rc -eq 0 -and (Read-Text ".nurl-install\photo.jpg") -eq "mine") "and somebody's file there does not stop the next one"

    # One run at a time: while one has `owner` open, another replaces nothing.
    New-Prefix -Installed
    Write-Tree $prefix @{ ".nurl-install\owner" = "NURL installer`n"; ".nurl-install\run-deadbeef\old\build\nurlc.exe" = "the only copy" }
    $held = [System.IO.File]::Open((Join-Path $prefix ".nurl-install\owner"), "OpenOrCreate", "ReadWrite", "None")
    try { $rc = Install-Release } finally { $held.Close() }
    Check ($rc -ne 0 -and $out -match "another installer is at work" -and (Read-Text "build\nurlc.exe") -eq "old compiler" -and
        (Read-Text ".nurl-install\run-deadbeef\old\build\nurlc.exe") -eq "the only copy") "a second installer replaces nothing while one is at work"
    $rc = Install-Release
    Check ($rc -eq 0 -and (Read-Text "build\nurlc.exe") -eq "new compiler" -and (Get-Leftover).Count -eq 0) "and can be run once that has ended"

    # A file of somebody's in the place of the installer's own directory.
    New-Prefix -Installed
    Write-Tree $prefix @{ ".nurl-install" = "mine" }
    $rc = Install-Release
    Check ($rc -ne 0 -and $out -match "move it away" -and (Read-Text ".nurl-install") -eq "mine" -and
        (Read-Text "build\nurlc.exe") -eq "old compiler") "a file named .nurl-install is left alone, with a word on it"

    # Somebody's files in a directory of that name, beside a toolchain and beside nothing.
    foreach ($prior in @($true, $false)) {
        if ($prior) { New-Prefix -Installed } else { New-Prefix }
        Write-Tree $prefix @{ ".nurl-install\run-deadbeef\old\photo.jpg" = "mine" }
        $rc = Install-Release
        Check ($rc -ne 0 -and $out -match "move it away" -and (Read-Text ".nurl-install\run-deadbeef\old\photo.jpg") -eq "mine") "somebody's files in .nurl-install are left alone (beside a toolchain: $prior)"
    }

    New-Prefix
    Write-Tree $prefix @{ "docs\thesis.txt" = "mine"; ".nurl-install\owner" = "" }
    $rc = Install-Release
    Check ($rc -ne 0 -and (Read-Text "docs\thesis.txt") -eq "mine") "nor is an empty file named owner a proof"
    Remove-Item -LiteralPath (Join-Path $prefix "docs") -Recurse
    $rc = Install-Release
    Check ($rc -eq 0 -and (Get-Leftover).Count -eq 0) "and beside nothing else it is no obstacle"
    # What owner says is read when nobody else can write it: somebody's, that is
    # open while the prefix is looked at and let go just before it is opened (the
    # directory is made between the two).
    New-Prefix
    Write-Tree $prefix @{ "docs\thesis.txt" = "mine"; ".nurl-install\owner" = "mine" }
    $owner = Join-Path $prefix ".nurl-install\owner"
    $said = & {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$null, [ref]$null)
        $parts = $ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -or "$_" -like "*OwnerText = *" }
        . ([scriptblock]::Create(($parts | ForEach-Object { "$_" }) -join "`n"))
        $held = [System.IO.File]::Open($owner, "Open", "ReadWrite", "None")
        $stopped = Test-Stopped $prefix
        function New-Item { $held.Close(); Microsoft.PowerShell.Management\New-Item @args }
        try { (Enter-Prefix $prefix).Close(); "entered" } catch { "$stopped $_" }
        # (…and it was closed again)
        [System.IO.File]::Open($owner, "Open", "ReadWrite", "None").Close()
    }
    Check ($said -match "^True .*move it away" -and (Read-Text ".nurl-install\owner") -eq "mine") "owner is read through the handle that is held"
    foreach ($mine in @(@{ "docs\thesis.txt" = "mine"; ".nurl-install\owner" = "mine" }, @{ ".nurl-install\owner" = "mine" })) {
        New-Prefix
        Write-Tree $prefix $mine
        $rc = Install-Release
        Check ($rc -ne 0 -and (Read-Text ".nurl-install\owner") -eq "mine" -and
            (-not $mine["docs\thesis.txt"] -or (Read-Text "docs\thesis.txt") -eq "mine")) "a file named owner with something in it is somebody's"
    }

    # An empty directory of that name says nothing of whose the prefix is.
    New-Prefix
    Write-Tree $prefix @{ "docs\thesis.txt" = "mine" }
    New-Item -ItemType Directory -Force -Path (Join-Path $prefix ".nurl-install") | Out-Null
    $rc = Install-Release
    Check ($rc -ne 0 -and (Read-Text "docs\thesis.txt") -eq "mine") "an empty .nurl-install is no proof"

    # A bin\ that was made for the first install and will not go again.
    New-Prefix
    New-Item -ItemType Directory -Force -Path (Join-Path $prefix ".nurl-install") | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $prefix ".nurl-install\owner"), "NURL installer`n")
    New-Item -ItemType Directory -Force -Path (Join-Path $prefix "bin") | Out-Null
    $rc = Stop-Release $prefix 3 "fail"
    Check ($rc -ne 0 -and -not (Get-ChildItem -Force -LiteralPath (Join-Path $prefix "bin"))) "a second try that fails too leaves bin\ empty"
    $rc = Install-Release
    Check ($rc -eq 0 -and (Get-Leftover).Count -eq 0) "an empty bin\ a first install could not take back is no obstacle"
}
finally {
    foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    Stop-Job $server; Remove-Job $server -Force
    Remove-Item -Recurse -Force -LiteralPath $tmp -ErrorAction SilentlyContinue
}
exit $fail
