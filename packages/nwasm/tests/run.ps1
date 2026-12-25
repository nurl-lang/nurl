# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# The runtime on Windows, where it interprets: nwasm builds, and every unit
# suite (tests/*_test.nu) passes, four at a time. run.sh is the full set.
#
# Needs the NURL toolchain (build.bat --no-tests).
#   NWASM_TEST_OUT    where the binaries go (default build\nwasm-tests)
$ErrorActionPreference = 'Stop'
$Pkg = Split-Path -Parent $PSScriptRoot
$Root = (Resolve-Path (Join-Path $Pkg '..\..')).Path
$Out = if ($env:NWASM_TEST_OUT) { $env:NWASM_TEST_OUT } else { Join-Path $Root 'build\nwasm-tests' }
New-Item -ItemType Directory -Force $Out | Out-Null
# the driver of this checkout and its library, whatever is installed
$env:NURL_STDLIB = $Root
$sources = @('src\main.nu') + (Get-ChildItem (Join-Path $Pkg 'tests\*_test.nu') | ForEach-Object { "tests\$($_.Name)" })
$bad = $sources | ForEach-Object -ThrottleLimit 4 -Parallel {
    $src = $_
    $name = if ($src -eq 'src\main.nu') { 'nwasm' } else { [IO.Path]::GetFileNameWithoutExtension($src) }
    $bin = Join-Path $using:Out $name
    Set-Location -LiteralPath $using:Pkg
    if (Test-Path -LiteralPath "$bin.exe") { Remove-Item -LiteralPath "$bin.exe" }
    $log = & cmd /c "call `"$using:Root\nurl.bat`" $src `"$bin`" 2>&1"
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAIL $src does not build`n$($log -join "`n")"
        return $name
    }
    $arg = @(if ($name -eq 'nwasm') { '--version' })
    $res = & "$bin.exe" @arg 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAIL $name (exit $LASTEXITCODE)`n$(($res | Select-Object -Last 20) -join "`n")"
        return $name
    }
    Write-Host "PASS $name"
}
if ($bad) { Write-Host "nwasm: $(@($bad).Count) failed"; exit 1 }
Write-Host 'nwasm: all tests pass'
exit 0
