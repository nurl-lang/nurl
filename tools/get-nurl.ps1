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

# Delete a toolchain-owned path. Anything Windows refuses to delete because
# it is IN USE (the running nurlpkg.exe during `nurl upgrade`) is renamed
# out of the way instead - a rename is permitted where a delete is not -
# and swept the next time the installer runs.
function New-StalePath($p) {
    return ($p + ".old-" + [System.Guid]::NewGuid().ToString("N").Substring(0, 8))
}
function Remove-ToolchainPath($p) {
    if (-not (Test-Path -LiteralPath $p)) { return }
    try { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction Stop; return } catch { }
    # Something under $p is in use. Clear what we can, rename what we can't.
    # A foreach, not ForEach-Object: inside a catch block $_ is the error
    # record, so a pipeline's $_.FullName there is $null - which is how
    # replacing a running bin\nurl.exe used to abort `nurl upgrade`.
    # (For a file, Get-ChildItem yields the file itself.)
    foreach ($item in @(Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        $f = $item.FullName
        try { Remove-Item -LiteralPath $f -Force -ErrorAction Stop }
        catch { Move-Item -LiteralPath $f -Destination (New-StalePath $f) -Force }
    }
    # A lone file is gone by now (deleted or renamed); a directory may
    # still hold the renamed files, so it is renamed aside as a whole.
    if (-not (Test-Path -LiteralPath $p)) { return }
    try { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction Stop }
    catch { Move-Item -LiteralPath $p -Destination (New-StalePath $p) -Force }
}

# Rename $from to $to. A virus scanner that still reads a freshly unpacked
# directory makes Windows refuse the rename for a moment, so it is tried again.
function Move-IntoPlace($from, $to) {
    for ($i = 1; ; $i++) {
        try { Move-Item -LiteralPath $from -Destination $to -Force -ErrorAction Stop; return }
        catch { if ($i -ge 20) { throw } ; Start-Sleep -Milliseconds 250 }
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

$stage = $null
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
        $isNurl  = (Test-Path -LiteralPath (Join-Path $Prefix "bin\nurl.bat")) -or (Test-Path -LiteralPath (Join-Path $Prefix "bin\nurlc.exe"))
        $isEmpty = -not (Get-ChildItem -Force -LiteralPath $Prefix -ErrorAction SilentlyContinue)
        if (-not ($isNurl -or $isEmpty)) {
            throw "'$Prefix' exists, is not empty, and is not a NURL install - refusing to overwrite it. Remove it yourself or set -Prefix to a fresh path."
        }
    }
    New-Item -ItemType Directory -Force -Path $Prefix | Out-Null

    # Unpack into a staging directory INSIDE the prefix, check the result, and
    # only then touch the installed tree: a full disk or a closed terminal
    # leaves the toolchain that is there as it was, and the swap is a handful
    # of renames on one volume. ZipFile, not Expand-Archive, which takes
    # minutes for the bundled zig's 20 000 files in Windows PowerShell 5.1.
    $stage = Join-Path $Prefix (".stage-" + [System.Guid]::NewGuid().ToString("N").Substring(0, 8))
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
    # Windows cannot DELETE a running executable - and `nurl upgrade`
    # is exactly that case: nurlpkg.exe upgrading the tree it runs
    # from. It CAN be renamed, so anything undeletable is moved aside
    # as <name>.old-<id> and swept on the next run. (POSIX needs none
    # of this: unlinking a running binary is legal there.)
    foreach ($d in @($Prefix, (Join-Path $Prefix "bin"), (Join-Path $Prefix "build"))) {
        if (Test-Path -LiteralPath $d) {
            Get-ChildItem -Force -LiteralPath $d -Filter "*.old-*" -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    # (.exe names too: a NURL_HOME that once held them, or a nurl-cert that
    # `nurlpkg install` put there, would be found before the .bat shim.)
    # (And the shims of the tools an archive may come without: left behind,
    # they would call an executable that is gone.)
    foreach ($f in @("nurl.exe", "nurlc.exe", "nurlfmt.exe", "nurlpkg.exe", "nurl-cert.exe",
                     "nurlfmt.bat", "nurl-cert.bat")) {
        Remove-ToolchainPath (Join-Path $Prefix "bin\$f")
    }
    foreach ($d in @("build", "stdlib", "docs", "zig", "formal", "libexec")) {
        Remove-ToolchainPath (Join-Path $Prefix $d)
    }
    # Everything the archive ships takes its place; bin\ is merged file by
    # file, because it also holds what `nurlpkg install` put there.
    foreach ($item in @(Get-ChildItem -Force -LiteralPath $new)) {
        $dest = Join-Path $Prefix $item.Name
        if ($item.Name -eq "bin" -and (Test-Path -LiteralPath $dest)) {
            foreach ($f in @(Get-ChildItem -Force -LiteralPath $item.FullName)) {
                $to = Join-Path $dest $f.Name
                Remove-ToolchainPath $to
                Move-IntoPlace $f.FullName $to
            }
        } else {
            Remove-ToolchainPath $dest
            Move-IntoPlace $item.FullName $dest
        }
    }

    if (-not (Test-Path -LiteralPath (Join-Path $Prefix "bin\nurl.bat"))) {
        throw "install looks incomplete: $Prefix\bin\nurl.bat missing."
    }

    $binDir = Join-Path $Prefix "bin"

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
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    if ($stage) { Remove-Item -Recurse -Force -LiteralPath $stage -ErrorAction SilentlyContinue }
}
