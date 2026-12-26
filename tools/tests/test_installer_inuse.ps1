# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  The Windows installer must replace a toolchain that is running.
#
#  `nurl upgrade` runs tools/get-nurl.ps1 from bin\nurl.exe, so the
#  installer always meets at least one file Windows will not delete.
#  Switch-ToolchainPath renames what it replaces aside (.nurl-install\run-<id>\old),
#  Remove-StalePath deletes what it can of that after the swap, and
#  Undo-Swap takes a swap back that failed on the way.
#
#  This loads the installer's own helper functions (by AST, so nothing
#  is downloaded) and runs them against a prefix whose bin\nurl.exe and
#  zig\zig.exe are live processes.
#
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\tests\test_installer_inuse.ps1
# ============================================================
$ErrorActionPreference = "Stop"

$installer = Join-Path $PSScriptRoot "..\get-nurl.ps1"
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Resolve-Path $installer), [ref]$null, [ref]$null)
foreach ($name in @("Use-OwnModulePath", "New-Swap", "Move-IntoPlace", "Switch-ToolchainPath",
                    "Undo-Swap", "Get-StagePath", "Get-StalePath", "Remove-StalePath")) {
    $fn = $ast.Find({ param($n)
        $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $n.Name -eq $name }, $true)
    if (-not $fn) { throw "get-nurl.ps1 defines no $name" }
    . ([scriptblock]::Create($fn.Extent.Text))
}

$fail = 0
function Check($cond, $what) {
    if ($cond) { Write-Host "ok: $what" }
    else { Write-Host "FAIL: $what"; $script:fail = 1 }
}

# -- Module path: run from pwsh 7 through cmd (as `nurl upgrade` is, and
#    as CI runs this file) the inherited PSModulePath names PowerShell 7's
#    modules first, and Get-FileHash does not load until they are gone.
$inherited = $env:PSModulePath
$fromPwsh = $PSVersionTable.PSEdition -ne "Core" -and
    (($inherited -split ';') | Where-Object { $_.TrimEnd('\') -match '\\PowerShell\\Modules$' })
Use-OwnModulePath
$after = $env:PSModulePath -split ';'
Check (-not ($after | Where-Object { $_.TrimEnd('\') -match '\\PowerShell\\Modules$' })) `
    "no PowerShell 7 module directory is left on PSModulePath"
Check ($after | Where-Object { $_ -match '\\WindowsPowerShell\\' }) `
    "Windows PowerShell's own module directories stay"
$hashOk = $true
try { $null = Get-FileHash -LiteralPath $installer -Algorithm SHA256 } catch { $hashOk = $false }
Check $hashOk "Get-FileHash loads$(if ($fromPwsh) { ' (started from pwsh 7)' } else { '' })"
if ($env:NURL_TEST_EXPECT_PWSH_PARENT -eq "1") {
    Check $fromPwsh "the test really ran with pwsh 7's module path inherited"
}

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("nurl-inuse-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
$prefix = Join-Path $tmp "pre fix"
$procs = @()
try {
    foreach ($d in @("bin", "zig\lib")) {
        New-Item -ItemType Directory -Force -Path (Join-Path $prefix $d) | Out-Null
    }
    # A running image can be renamed but not deleted - exactly the state
    # bin\nurl.exe is in during `nurl upgrade`.
    $ping = Join-Path $env:SystemRoot "System32\PING.EXE"
    $nurlExe = Join-Path $prefix "bin\nurl.exe"
    $zigExe = Join-Path $prefix "zig\zig.exe"
    Copy-Item $ping $nurlExe
    Copy-Item $ping $zigExe
    Set-Content -Path (Join-Path $prefix "bin\nurlc.bat") -Value "@echo off"
    Set-Content -Path (Join-Path $prefix "zig\lib\std.zig") -Value "// std"
    foreach ($exe in @($nurlExe, $zigExe)) {
        $procs += Start-Process -FilePath $exe -ArgumentList "-n", "60", "127.0.0.1" `
            -WindowStyle Hidden -PassThru
    }
    Start-Sleep -Milliseconds 500
    try { Remove-Item -LiteralPath $nurlExe -Force -ErrorAction Stop; $locked = $false }
    catch { $locked = $true }
    if (-not $locked) { throw "test setup: a running exe was deletable, nothing is exercised" }

    # A running file on its own (the bin\*.exe entries).
    $stage = Join-Path $prefix ".nurl-install\run-0123abcd"
    $swap = New-Swap $prefix $stage
    Switch-ToolchainPath $swap "bin\nurl.exe" $null
    Check (-not (Test-Path -LiteralPath $nurlExe)) "a running bin\nurl.exe is moved out of the way"
    Check (Test-Path -LiteralPath (Join-Path $stage "old\bin\nurl.exe")) "it is kept as .nurl-install\run-<id>\old\bin\nurl.exe"

    # A directory holding a running file (zig\, stdlib\, ...).
    Switch-ToolchainPath $swap "zig" $null
    Check (-not (Test-Path -LiteralPath (Join-Path $prefix "zig"))) "a directory with a running exe in it is moved out of the way"
    Check (Test-Path -LiteralPath (Join-Path $stage "old\zig\zig.exe")) "it is kept as .nurl-install\run-<id>\old\zig"

    # A new file in the place of an idle one.
    $bat = Join-Path $prefix "bin\nurlc.bat"
    $newBat = Join-Path $tmp "nurlc.bat"
    Set-Content -Path $newBat -Value "new"
    Switch-ToolchainPath $swap "bin\nurlc.bat" $newBat
    Check ((Get-Content -LiteralPath $bat) -eq "new" -and -not (Test-Path -LiteralPath $newBat)) "a new file takes an old one's place"

    # A path that is not there is not an error.
    Switch-ToolchainPath $swap "docs" $null
    Check $true "a missing path is a no-op"

    # Taken back: everything stands as it did, the running files too.
    $kept = @(Undo-Swap $swap)
    Check ((Get-Content -LiteralPath $bat) -eq "@echo off" -and (Get-Content -LiteralPath $newBat) -eq "new") "undone, the old file is back"
    Check ((Test-Path -LiteralPath $nurlExe) -and (Test-Path -LiteralPath $zigExe) -and
        (Test-Path -LiteralPath (Join-Path $prefix "zig\lib\std.zig"))) "and so are the running ones"
    Check ($kept.Count -eq 0 -and -not (Get-ChildItem -Recurse -File -LiteralPath $stage)) "and nothing is left aside"

    # The sweep: what is idle goes, what runs stays for the next run, and
    # nothing that is not the installer's own is touched.
    Set-Content -Path (Join-Path $prefix "notes.old-fashioned") -Value "mine"
    foreach ($p in @("bin\nurl.exe", "bin\nurlc.bat", "zig")) { Switch-ToolchainPath $swap $p $null }
    Remove-StalePath $prefix
    Check (-not (Test-Path -LiteralPath (Join-Path $stage "old\bin\nurlc.bat"))) "an idle file leaves no stale copy"
    Check (Test-Path -LiteralPath (Join-Path $stage "old\bin\nurl.exe")) "a running one stays"
    Check (Test-Path -LiteralPath (Join-Path $prefix "notes.old-fashioned")) "a user's file with '.old-' in its name stays"
    foreach ($p in $procs) { Stop-Process -Id $p.Id -Force; $p.WaitForExit() }
    $procs = @()
    foreach ($i in 1..20) { Remove-StalePath $prefix; if (-not (Get-StalePath $prefix)) { break } ; Start-Sleep -Milliseconds 250 }
    Check (@(Get-StalePath $prefix).Count -eq 0) "and goes with the next sweep, once it has ended"
}
finally {
    foreach ($p in $procs) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop; $p.WaitForExit() } catch { } }
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
exit $fail
