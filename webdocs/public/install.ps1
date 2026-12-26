# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  get-nurl.ps1 - one-line installer for the NURL toolchain on Windows.
#
#  Downloads the matching release archive from GitHub Releases, verifies
#  its SHA-256, and unpacks the relocatable toolchain into $NURL_HOME
#  (default %USERPROFILE%\.nurl). Then add %NURL_HOME%\bin to PATH.
#
#  Usage (PowerShell):
#    irm https://nurl-lang.org/install.ps1 | iex
#    & ([scriptblock]::Create((irm https://nurl-lang.org/install.ps1))) -Version v0.1.0
#
#  Params:
#    -Version <tag>   release tag to install (default: latest)
#    -Prefix  <dir>   install prefix (default: %USERPROFILE%\.nurl)
#
#  Env:
#    $env:NURL_INSTALL_BASE           where the archive is fetched from
#    $env:NURL_NO_MODIFY_PATH = "1"   never prompt / change the User PATH
#    $env:NURL_INSTALL_INSECURE = "1" (or -Insecure) install even without a
#                                     verifiable checksum. OFF by default: a
#                                     missing checksum file ABORTS rather than
#                                     silently trusting unverified bytes.
# ============================================================
param(
    [string]$Version = $env:NURL_VERSION,
    [string]$Prefix  = $(if ($env:NURL_HOME) { $env:NURL_HOME } else { Join-Path $env:USERPROFILE ".nurl" }),
    [switch]$Insecure
)
if ($env:NURL_INSTALL_INSECURE -eq "1") { $Insecure = $true }
$ErrorActionPreference = "Stop"

# Windows PowerShell must load its own modules, not PowerShell 7's.
# `nurl upgrade` runs this file with powershell.exe (5.1), and when the
# user's shell is pwsh 7 the child inherits pwsh's PSModulePath: its
# Documents\PowerShell\Modules, Program Files\PowerShell\Modules and
# $PSHOME\Modules come first. 5.1 strips them only when pwsh starts it
# directly - not through cmd or nurl.exe - so it autoloads PowerShell 7's
# Microsoft.PowerShell.Utility, which it cannot import, and Get-FileHash
# "is not recognized". Drop those entries; in a plain 5.1 session there
# are none and this changes nothing. (Pure .NET: no module cmdlets yet.)
function Use-OwnModulePath {
    if ($PSVersionTable.PSEdition -eq "Core" -or -not $env:PSModulePath) { return }
    $keep = foreach ($d in ($env:PSModulePath -split ';')) {
        if (-not $d) { continue }
        $trim = $d.TrimEnd('\')
        if ($trim -match '\\PowerShell\\Modules$') { continue }  # not ...\WindowsPowerShell\Modules
        $parent = [System.IO.Path]::GetDirectoryName($trim)
        if ($parent -and [System.IO.File]::Exists([System.IO.Path]::Combine($parent, "pwsh.exe"))) { continue }
        $d
    }
    $env:PSModulePath = @($keep) -join ';'
}
Use-OwnModulePath

# Everything this installer replaces is RENAMED: the old path aside, to the
# same place under .nurl-install\run-<id>\old, then the new one into its place. Nothing
# is deleted before the whole of the new toolchain stands. A delete takes
# seconds for zig's 20 000 files, and a terminal closed in them left a prefix
# with no compiler in it; and Windows refuses to delete what is running
# (bin\nurl.exe during `nurl upgrade`), where it allows the rename.
#
# .nurl-install is this installer's own directory in the prefix, there while a
# run is at work and after one that was stopped. A run makes it first and
# deletes it last, so it says that the prefix is ours, where a name could only
# be guessed at; and a run has its file `owner` open, which nobody else can
# then open: one run at a time, and Windows closes it for one that is killed.
# The new toolchain is unpacked to the run's nurl\.
function New-Swap($prefix, $stage) {
    return @{ Prefix = $prefix; Aside = (Join-Path $stage "old"); Steps = (New-Object System.Collections.ArrayList) }
}

# Rename $from to $to. A virus scanner that still reads a freshly unpacked
# directory makes Windows refuse the rename for a moment, so it is tried again.
function Move-IntoPlace($from, $to) {
    for ($i = 1; ; $i++) {
        try { Move-Item -LiteralPath $from -Destination $to -Force -ErrorAction Stop; return }
        catch { if ($i -ge 20) { throw } ; Start-Sleep -Milliseconds 250 }
    }
}

# One step of the swap: $rel of the prefix aside, and $new (when there is one)
# in its place. What is done is noted first, so Undo-Swap can take it back.
function Switch-ToolchainPath($swap, $rel, $new) {
    $path = Join-Path $swap.Prefix $rel
    $step = @{ Path = $path; Old = $null; New = $new }
    if (Test-Path -LiteralPath $path) {
        $step.Old = Join-Path $swap.Aside $rel
        New-Item -ItemType Directory -Force -Path ([System.IO.Path]::GetDirectoryName($step.Old)) | Out-Null
        [void]$swap.Steps.Add($step)
        try { Move-IntoPlace $path $step.Old }
        catch { throw "$path is in use, close what has it open and run the installer again: $($_.Exception.Message)" }
    } else { [void]$swap.Steps.Add($step) }
    if ($new) { Move-IntoPlace $new $path }
}

# The swap failed on the way: each step back, the last one first. Returns what
# would not go: an old path still where it was put aside, or a new one still in
# its place.
function Undo-Swap($swap) {
    $kept = @()
    for ($i = $swap.Steps.Count - 1; $i -ge 0; $i--) {
        $step = $swap.Steps[$i]
        try {
            if ($step.New -and -not (Test-Path -LiteralPath $step.New) -and (Test-Path -LiteralPath $step.Path)) {
                Move-IntoPlace $step.Path $step.New
            }
            if ($step.Old -and (Test-Path -LiteralPath $step.Old) -and -not (Test-Path -LiteralPath $step.Path)) {
                Move-IntoPlace $step.Old $step.Path
            }
        } catch { }
        if ($step.Old -and (Test-Path -LiteralPath $step.Old)) { $kept += $step.Old }
        elseif ($step.New -and -not (Test-Path -LiteralPath $step.New)) { $kept += $step.Path }
    }
    return $kept
}

# Is the prefix ours by what else is in it, the toolchain or nothing?
function Test-Install($prefix) {
    (Test-Path -LiteralPath (Join-Path $prefix "bin\nurl.bat")) -or (Test-Path -LiteralPath (Join-Path $prefix "bin\nurlc.exe")) -or
        -not (Get-ChildItem -Force -LiteralPath $prefix -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne ".nurl-install" })
}
$OwnerText = "NURL installer`n"
# Has a run made the directory $work? By what its owner says; one that cannot be
# read is open: a run is at work.
function Test-Owner($work) {
    $owner = Join-Path $work "owner"
    if (-not (Test-Path -LiteralPath $owner -PathType Leaf)) { return $false }
    try { [System.IO.File]::ReadAllText($owner) -ceq $OwnerText } catch [System.IO.IOException] { $true }
}
# Is there a .nurl-install a run has made? (An empty one is no proof.)
function Test-Stopped($prefix) {
    $work = Get-Item -Force -LiteralPath (Join-Path $prefix ".nurl-install") -ErrorAction SilentlyContinue
    [bool]$work -and $work.PSIsContainer -and -not ($work.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -and
        (Test-Owner $work.FullName)
}
# This run's turn: returns the open `owner`.
function Enter-Prefix($prefix) {
    $work = Join-Path $prefix ".nurl-install"
    $owner = Join-Path $work "owner"
    $notOurs = "$work is not this installer's, or holds files that are not: move it away and run the installer again. Nothing in $prefix was replaced."
    for ($i = 1; ; $i++) {
        $is = Get-Item -Force -LiteralPath $work -ErrorAction SilentlyContinue
        if ($is -and (-not $is.PSIsContainer -or $is.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { throw $notOurs }
        # (A run's first file there is owner, and that goes last.)
        if ((Get-ChildItem -Force -LiteralPath $work -ErrorAction SilentlyContinue) -and -not (Test-Path -LiteralPath $owner -PathType Leaf)) {
            if ($i -lt 3) { Start-Sleep -Milliseconds 200; continue }
            throw $notOurs
        }
        New-Item -ItemType Directory -Force -Path $work | Out-Null
        try { $lock = [System.IO.File]::Open($owner, "OpenOrCreate", "ReadWrite", "None") }
        catch {
            # (a run that ends deletes the directory between the two)
            if ($i -lt 3 -and -not (Test-Path -LiteralPath $owner)) { continue }
            throw "another installer is at work in ${prefix}: wait for it, or close it, and run this again ($($_.Exception.InnerException.Message))"
        }
        # What it says is read now that nobody else can write it.
        $entered = $false
        try {
            $text = [System.Text.Encoding]::ASCII.GetBytes($OwnerText)
            if ($lock.Length -eq 0) {
                # (New, or of a run that was stopped before it had written it:
                # then nothing else is there.)
                if (Get-ChildItem -Force -LiteralPath $work | Where-Object { $_.Name -ne "owner" }) { throw $notOurs }
                $lock.Write($text, 0, $text.Length)
                $lock.Flush()
            } else {
                $said = New-Object byte[] ($text.Length + 1)
                $n = $lock.Read($said, 0, $said.Length)
                if ([System.Text.Encoding]::ASCII.GetString($said, 0, $n) -cne $OwnerText) { throw $notOurs }
            }
            $entered = $true
            return $lock
        } finally { if (-not $entered) { $lock.Dispose() } }
    }
}
# The turn given up. .nurl-install goes too, but for $keep, and where a run's
# directory is still needed or in use: the next run takes that.
function Exit-Prefix($prefix, $lock, $keep) {
    $lock.Close()
    $work = Join-Path $prefix ".nurl-install"
    # (Somebody's files in there: by owner the next run knows the directory.)
    if ($keep -or @(Get-ChildItem -Force -LiteralPath $work -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne "owner" }).Count) { return }
    # (Not recursive: nothing but what a run makes is deleted.)
    try { [System.IO.File]::Delete((Join-Path $work "owner")); [System.IO.Directory]::Delete($work) } catch { }
}
# The staging directories, of this run and of any that was stopped.
function Get-StagePath($prefix) {
    Get-ChildItem -Force -LiteralPath (Join-Path $prefix ".nurl-install") -ErrorAction SilentlyContinue |
        Where-Object { $_.PSIsContainer -and $_.Name -match '^run-[0-9a-f]{8}$' }
}
# Those, and what the installers up to v0.106.0 left beside the toolchain's own
# paths, <name>.old-<id>, when it was running.
function Get-StalePath($prefix) {
    Get-StagePath $prefix
    foreach ($d in @("", "bin", "build")) {
        $names = if ($d) { '(nurl|nurlc|nurlfmt|nurlpkg|nurl-cert)\.(exe|bat)' } else { '(build|stdlib|docs|zig|formal|libexec)' }
        Get-ChildItem -Force -LiteralPath (Join-Path $prefix $d) -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match "^$names\.old-[0-9a-f]{8}$" }
    }
}
# (What is still running cannot go: the next run takes it.)
function Remove-StalePath($prefix) {
    foreach ($item in @(Get-StalePath $prefix)) {
        Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$repo = "nurl-lang/nurl"
$target = "windows-x86_64"

# -- Resolve version (latest release tag if unset) ----------------------
# "latest" is read from github.com's releases/latest redirect: its Location
# names the tag (.../releases/tag/vX.Y.Z), and it is not under the REST
# API's rate limit. The API allows 60 unauthenticated requests an hour per
# IP and answers 403 past that, and CI runners, cloud sandboxes and NAT
# gateways share their IP: an install there used to die on the 403. The API
# is now the fallback, asked once, for when the redirect names no tag.
function Get-LatestFromRedirect {
    $loc = $null
    try {
        $req = [System.Net.WebRequest]::Create("https://github.com/$repo/releases/latest")
        $req.Method = "HEAD"
        $req.AllowAutoRedirect = $false
        $resp = $req.GetResponse()
        try { $loc = $resp.Headers["Location"] } finally { $resp.Close() }
    } catch {
        # Some .NET versions report the unfollowed 302 as an exception that
        # still carries the response.
        $e = $_.Exception
        while ($e -and -not ($e -is [System.Net.WebException])) { $e = $e.InnerException }
        if ($e -and $e.Response) { $loc = $e.Response.Headers["Location"]; $e.Response.Close() }
    }
    if ("$loc" -match '/releases/tag/([^/?#\s]+)') { return $Matches[1] }
    return $null
}
function Get-LatestFromApi {
    try { return (Invoke-RestMethod "https://api.github.com/repos/$repo/releases/latest").tag_name }
    catch { return $null }
}
if (-not $Version) {
    Write-Host "resolving latest release..."
    $Version = Get-LatestFromRedirect
    if ("$Version" -notmatch '^v[0-9]') { $Version = Get-LatestFromApi }
    if ("$Version" -notmatch '^v[0-9]') {
        throw ("could not determine the latest release tag: neither github.com/$repo/releases/latest nor the GitHub API (which answers 403 when this IP is over its rate limit) named one. " +
               "Pass a tag instead: -Version vX.Y.Z (or `$env:NURL_VERSION = 'vX.Y.Z'); the tags are listed at https://github.com/$repo/releases.")
    }
}

# GitHub answers an occasional 5xx for a release asset (seen right after a
# release was published): the archive fetch is tried three times.
# No progress bar: Windows PowerShell 5.1 redraws it for every buffer it
# reads, which takes longer than the download itself.
function Get-WithRetry([string]$Uri, [string]$OutFile) {
    $ProgressPreference = "SilentlyContinue"
    for ($i = 1; $i -le 3; $i++) {
        try { Invoke-WebRequest $Uri -OutFile $OutFile -UseBasicParsing; return }
        catch { if ($i -eq 3) { throw } ; Start-Sleep -Seconds (2 * $i) }
    }
}

$archive = "nurl-$Version-$target.zip"
# $env:NURL_INSTALL_BASE overrides the download base (internal mirror / test).
$base = if ($env:NURL_INSTALL_BASE) { $env:NURL_INSTALL_BASE } else { "https://github.com/$repo/releases/download/$Version" }
# An absolute prefix: the unpacking below and NURL_STDLIB both need one.
$Prefix = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Prefix)
$tmp = Join-Path $env:TEMP ("nurl-" + [System.Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

$lock = $null
$stage = $null
$swap = $null
$madeBin = $false
try {
    Write-Host "downloading $archive ($Version)..."
    $zip = Join-Path $tmp $archive
    Get-WithRetry "$base/$archive" $zip

    # -- Verify checksum (fail-CLOSED unless -Insecure) -----------------
    # A checksum MISMATCH always aborts. Only the *inability* to fetch the
    # checksum file is what -Insecure downgrades to a warning. (Same-release
    # checksum defends against corruption, not a compromised release.)
    $sumFile = "$zip.sha256"
    $haveSum = $false
    try { Invoke-WebRequest "$base/$archive.sha256" -OutFile $sumFile -UseBasicParsing; $haveSum = $true } catch { }
    if ($haveSum) {
        $want = ((Get-Content $sumFile) -split '\s+')[0].ToLower()
        $got = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
        if (-not $want) {
            if ($Insecure) { Write-Host "warning: empty checksum file - continuing (-Insecure)." }
            else { throw "the published checksum file is empty/malformed. Refusing; use -Insecure to override." }
        } elseif ($want -ne $got) {
            throw "checksum mismatch (expected $want, got $got) - refusing to install."
        } else {
            Write-Host "checksum OK"
        }
    } elseif ($Insecure) {
        Write-Host "warning: no checksum file for $Version - continuing (-Insecure)."
    } else {
        throw "no checksum file published for $Version ($archive.sha256). Refusing to install unverified bytes; use -Insecure to override."
    }

    # -- Signature (defense-in-depth beyond the same-release checksum) --
    # If minisign is on PATH, verify the detached signature against the pinned
    # release key, fail-closed. If it isn't, we don't force an install of it -
    # checksum + HTTPS stay the root of trust (nurl's pure-NURL verifier covers
    # the package layer, where nurl is present).
    $minisignPub = "RWQT5WWtjTnEyaYAG5X4HKCRtb7rFT5psjJVGB5Q9kVQBI71F5jfPWUf"
    if (Get-Command minisign -ErrorAction SilentlyContinue) {
        $sig = "$zip.minisig"
        $haveSig = $false
        try { Invoke-WebRequest "$base/$archive.minisig" -OutFile $sig -UseBasicParsing; $haveSig = $true } catch { }
        if ($haveSig) {
            & minisign -Vm $zip -P $minisignPub | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "signature verification FAILED - refusing to install." }
            Write-Host "signature OK"
        } elseif ($Insecure) {
            Write-Host "warning: no signature for $Version - continuing (-Insecure)."
        } else {
            throw "no signature (.minisig) published for $Version, and minisign is available to check it. Use -Insecure to override."
        }
    } else {
        Write-Host "note: minisign not installed - skipping signature check (checksum + HTTPS enforced)."
    }

    # -- Unpack (archive has a top-level nurl\ dir) ---------------------
    # Guard the wipe: never delete the user profile root or a directory that
    # isn't ours. Only clear an empty dir or a prior NURL install.
    $userRoot = $env:USERPROFILE.TrimEnd('\', '/')
    $pfxNorm  = "$Prefix".TrimEnd('\', '/')
    if ([string]::IsNullOrWhiteSpace($pfxNorm) -or $pfxNorm -eq $userRoot) {
        throw "refusing to install into '$Prefix' - pick a dedicated directory (e.g. `$env:USERPROFILE\.nurl)."
    }
    Write-Host "installing to $Prefix..."
    if (Test-Path -LiteralPath $Prefix) {
        # (A run that was stopped leaves .nurl-install, and bin\nurl.bat may be
        # in there: ours, and this run ends the job.)
        if (-not ((Test-Install $Prefix) -or (Test-Stopped $Prefix))) {
            throw "'$Prefix' exists, is not empty, and is not a NURL install - refusing to overwrite it. Remove it yourself or set -Prefix to a fresh path."
        }
    }
    New-Item -ItemType Directory -Force -Path $Prefix | Out-Null

    # Unpack into a staging directory INSIDE the prefix, check the result, and
    # only then touch the installed tree: a full disk or a closed terminal
    # leaves the toolchain that is there as it was, and the swap is a handful
    # of renames on one volume. ZipFile, not Expand-Archive, which takes
    # minutes for the bundled zig's 20 000 files in Windows PowerShell 5.1.
    $lock = Enter-Prefix $Prefix
    $stage = Join-Path $Prefix (".nurl-install\run-" + [System.Guid]::NewGuid().ToString("N").Substring(0, 8))
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try { [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $stage) }
    catch { throw "unpacking $archive failed - the existing install in $Prefix was not touched: $($_.Exception.Message)" }
    $new = Join-Path $stage "nurl"
    if (-not (Test-Path -LiteralPath (Join-Path $new "bin\nurl.bat"))) {
        throw "the downloaded archive looks incomplete (no bin\nurl.bat) - the existing install in $Prefix was not touched."
    }

    # Preserve USER state in the prefix across an upgrade: the
    # registry token (credentials), the model cache (models\), tool
    # assets (share\), and any program installed with `nurlpkg install`
    # (bin\<other>). Only the toolchain's own paths are replaced. build\,
    # stdlib\, docs\, zig\, formal\ and libexec\ go wholesale so a file
    # deleted upstream cannot linger.
    #
    # The new tree goes in by renames alone, and what was there is deleted
    # after the last of them: stopped anywhere in between, the prefix has every
    # old and new file still, and a second run finishes the job. A step that
    # fails (a file somebody holds open) takes back the ones before it.
    $binDir = Join-Path $Prefix "bin"
    $newBin = Join-Path $new "bin"
    $shipped = @(Get-ChildItem -Force -LiteralPath $new | ForEach-Object { $_.Name })
    $shippedBin = @(Get-ChildItem -Force -LiteralPath $newBin | ForEach-Object { $_.Name })
    # Command names that go though nothing takes their place. (.exe names: a
    # NURL_HOME that once held them, or a nurl-cert that `nurlpkg install` put
    # there, would be found before the .bat shim. And the shims of the tools an
    # archive may come without: left behind, they would call an executable that
    # is gone.)
    $retired = @(@("nurl.exe", "nurlc.exe", "nurlfmt.exe", "nurlpkg.exe", "nurl-cert.exe",
                   "nurlfmt.bat", "nurl-cert.bat") | Where-Object { $shippedBin -notcontains $_ })
    # A directory where the toolchain has a file is somebody's own.
    $files = @(Get-ChildItem -Force -File -LiteralPath $new | ForEach-Object { $_.Name }) +
        @($shippedBin + $retired | ForEach-Object { Join-Path "bin" $_ })
    foreach ($f in $files) {
        $path = Join-Path $Prefix $f
        if (Test-Path -LiteralPath $path -PathType Container) {
            throw "$path is a directory, and the toolchain has a file of that name: move it away and run the installer again. Nothing in $Prefix was replaced."
        }
    }
    $swap = New-Swap $Prefix $stage
    $madeBin = -not (Test-Path -LiteralPath $binDir)
    New-Item -ItemType Directory -Force -Path $binDir | Out-Null
    foreach ($d in @("build", "stdlib", "docs", "zig", "formal", "libexec")) {
        if ($shipped -notcontains $d) { Switch-ToolchainPath $swap $d $null }
    }
    foreach ($name in $shipped) {
        if (@("bin", "build") -notcontains $name) { Switch-ToolchainPath $swap $name (Join-Path $new $name) }
    }
    # bin\ is merged file by file, because it also holds what `nurlpkg install`
    # put there.
    foreach ($name in $shippedBin) {
        Switch-ToolchainPath $swap (Join-Path "bin" $name) (Join-Path $newBin $name)
    }
    foreach ($f in $retired) { Switch-ToolchainPath $swap (Join-Path "bin" $f) $null }
    # build\ last. `nurl upgrade` runs from there and reads the version there,
    # so until all the rest is in place it does not say there is nothing to do.
    if ($shipped -contains "build") { Switch-ToolchainPath $swap "build" (Join-Path $new "build") }

    if (-not (Test-Path -LiteralPath (Join-Path $binDir "nurl.bat"))) {
        throw "install looks incomplete: $binDir\nurl.bat missing."
    }
    $swap = $null
    $stage = $null
    Remove-StalePath $Prefix
    Exit-Prefix $Prefix $lock $false
    $lock = $null

    # This session: `iex` evaluates in the caller's session, so we can put
    # NURL on PATH right now - no separate command to copy-paste.
    if (($env:Path -split ';') -notcontains $binDir) {
        $env:Path = "$binDir;$env:Path"
    }
    $env:NURL_STDLIB = $Prefix

    Write-Host ""
    Write-Host "NURL $Version installed -> $Prefix"
    Write-Host "This session is ready - 'nurlc' and 'nurlpkg' are on PATH now."
    Write-Host ""

    # Offer to persist to the User environment so new terminals inherit it.
    $persist = $false
    if ($env:NURL_NO_MODIFY_PATH -eq "1") {
        $persist = $false
    } elseif ([Environment]::UserInteractive) {
        $ans = Read-Host "Add NURL to your PATH permanently (User environment)? [Y/n]"
        if ($ans -eq "" -or $ans -match '^[Yy]') { $persist = $true }
    }

    if ($persist) {
        $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
        if (-not $userPath) { $userPath = "" }
        if (($userPath -split ';') -contains $binDir) {
            Write-Host "PATH already contains $binDir (User environment)."
        } else {
            $newPath = if ($userPath) { "$binDir;$userPath" } else { $binDir }
            [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
            Write-Host "Added $binDir to your User PATH - new terminals will have it."
        }
        [Environment]::SetEnvironmentVariable("NURL_STDLIB", $Prefix, "User")
    } else {
        Write-Host "Left your permanent PATH untouched. For future terminals, run:"
        Write-Host "    [Environment]::SetEnvironmentVariable('Path', `"$binDir;`" + [Environment]::GetEnvironmentVariable('Path','User'), 'User')"
    }

    Write-Host ""
    Write-Host "Then:  nurl --version   |   nurlpkg install nq   |   nurl upgrade  (later)"
}
finally {
    # (also after Ctrl+C, which ends a script here)
    $keep = $false
    if ($swap) {
        $kept = @(Undo-Swap $swap)
        if ($kept) {
            # (An old file aside is the only copy there is: it stays, and so
            # does .nurl-install, that says the prefix is ours.)
            Write-Host "The swap could not be taken back whole. These are kept where they are:"
            foreach ($k in $kept) { Write-Host "    $k" }
            Write-Host "Close what has files in $Prefix open and run the installer again."
            $stage = $null
            $keep = $true
        } elseif ($madeBin -and -not (Get-ChildItem -Force -LiteralPath $binDir -ErrorAction SilentlyContinue)) {
            Remove-Item -Force -LiteralPath $binDir -ErrorAction SilentlyContinue
        }
    }
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    if ($stage) { Remove-Item -Recurse -Force -LiteralPath $stage -ErrorAction SilentlyContinue }
    # (.nurl-install stays too where nothing else says whose the prefix is.)
    if ($lock) { Exit-Prefix $Prefix $lock ($keep -or -not (Test-Install $Prefix)) }
}
