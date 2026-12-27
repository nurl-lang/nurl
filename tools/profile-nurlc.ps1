# tools/profile-nurlc.ps1 — the Windows twin of tools/profile-nurlc.sh: links the
# build\nurlc.exe that is shipped with its runtime inlined and with a profile of
# itself compiling compiler\nurlc.nu and an example (AGORA-1930).
#
#   pwsh tools/profile-nurlc.ps1        after build.bat
#
# Both the compiler with the counters and the one that is shipped must write
# build\nurlc_self2.ll, build.bat's fixed point, again.
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot
Set-Location $root
[Environment]::CurrentDirectory = $root
$llvm = "C:\Program Files\LLVM\bin"
$clang = if ($env:CLANG) { $env:CLANG } elseif (Test-Path "$llvm\clang.exe") { "$llvm\clang.exe" } else { "clang" }
$profdata = & $clang -print-prog-name=llvm-profdata
$ir = "build\nurlc_self2.ll"
foreach ($f in $ir, "stdlib\nurl_version_gen.h") { if (-not (Test-Path $f)) { throw "profile-nurlc: $f missing - run build.bat first" } }

$tmp = Join-Path $root "build\profile-nurlc"
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory $tmp | Out-Null

$flags = "-O2", "-flto=full", "-Wno-override-module"
function Invoke-Clang { & $clang @flags @args; if ($LASTEXITCODE) { throw "profile-nurlc: clang failed" } }
# (the stack reserve build.bat links the compiler with)
function Invoke-Link { Invoke-Clang -fuse-ld=lld "-Wl,/STACK:8388608" @args $ir "$tmp\runtime.o" -lwinhttp }
# What `exe` makes of `src`, byte for byte: PowerShell's own `>` would decode it.
function Invoke-Nurlc($exe, $src, $out) {
    $p = Start-Process $exe $src -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError "$tmp\err.txt"
    $null = $p.Handle
    $p.WaitForExit()
    if ($p.ExitCode) { Get-Content "$tmp\err.txt" -TotalCount 5; throw "profile-nurlc: $exe $src exited $($p.ExitCode)" }
}
function Assert-FixedPoint($exe) {
    Invoke-Nurlc $exe "compiler\nurlc.nu" "$tmp\out.ll"
    if ((Get-FileHash "$tmp\out.ll").Hash -ne (Get-FileHash $ir).Hash) { throw "profile-nurlc: $exe does not write $ir" }
}

$env:NURL_STDLIB = $root
Invoke-Clang -Wno-deprecated-declarations -c stdlib\runtime.c -o "$tmp\runtime.o"
Write-Host "Profiling nurlc"
Invoke-Link -fprofile-generate -o "$tmp\counting.exe"
$env:LLVM_PROFILE_FILE = "$tmp\%p.profraw"
Assert-FixedPoint "$tmp\counting.exe"
Invoke-Nurlc "$tmp\counting.exe" "examples\http_basic.nu" "$tmp\out.ll"
Remove-Item Env:LLVM_PROFILE_FILE
& $profdata merge -o "$tmp\nurlc.profdata" (Get-ChildItem "$tmp\*.profraw").FullName
if ($LASTEXITCODE) { throw "profile-nurlc: llvm-profdata failed" }

Write-Host "Linking nurlc with its profile"
Invoke-Link "-fprofile-use=$tmp\nurlc.profdata" -o "$tmp\nurlc.exe"
Assert-FixedPoint "$tmp\nurlc.exe"
Copy-Item "$tmp\nurlc.exe" build\nurlc.exe -Force
Copy-Item "$tmp\nurlc.exe" nurlc.exe -Force
Remove-Item $tmp -Recurse -Force
