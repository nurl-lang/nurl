@echo off
REM Copyright (c) 2026 The NURL Project Developers
REM SPDX-License-Identifier: MIT OR Apache-2.0
REM ============================================================
REM  install-toolchain.bat - Windows counterpart of
REM  install-toolchain.sh. Installs the NURL compiler + package
REM  manager + stdlib into a self-contained prefix and wires up
REM  the paths that make them work from any directory.
REM
REM  After running this and adding %NURL_HOME%\bin to PATH, `nurl`,
REM  `nurlc`, and `nurlpkg` are available everywhere, $NURL_STDLIB
REM  points at the shipped stdlib (so the compiler resolves
REM  `$ `stdlib/...`` imports from anywhere), and
REM  `nurlpkg install <name>` can fetch, build, and install
REM  programs from the registry.
REM
REM  Layout (%NURL_HOME%, default %USERPROFILE%\.nurl):
REM    %PREFIX%\build\nurlc.exe          the compiler
REM    %PREFIX%\build\nurlpkg.exe        the package manager
REM    %PREFIX%\stdlib\                  the stdlib tree (+ runtime.o)
REM    %PREFIX%\docs\                    the documentation tree (nurl_docs)
REM    %PREFIX%\build\nurl-cert.exe     the certificate tool (when it was built)
REM    %PREFIX%\formal\                  the proof's Lean sources, which nurl-cert
REM                                      checks a program against
REM    %PREFIX%\nurl.bat                 the .nu -> native build driver
REM    %PREFIX%\bin\{nurl,nurlc,nurlpkg}.bat   PATH shims (set NURL_STDLIB)
REM    %PREFIX%\env.bat                  sets NURL_STDLIB + PATH for a session
REM
REM  Usage:
REM    tools\install-toolchain.bat              install to %USERPROFILE%\.nurl
REM    set NURL_HOME=C:\nurl & tools\install-toolchain.bat
REM    tools\install-toolchain.bat --uninstall
REM
REM  Windows uses copies (not symlinks) and .bat shims; otherwise the
REM  layout and behaviour mirror install-toolchain.sh exactly.
REM ============================================================
setlocal DisableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
REM ROOT is the repo root (parent of tools\).
for %%I in ("%SCRIPT_DIR%\..") do set "ROOT=%%~fI"

if not defined NURL_HOME set "NURL_HOME=%USERPROFILE%\.nurl"
set "PREFIX=%NURL_HOME%"

REM Capture paths before enabling expansion, then expand data only after parsing.
setlocal EnableDelayedExpansion

REM The same directory by identity, not by path text: a file made in the
REM prefix (which an install writes to anyway) is looked for through the
REM source tree, so a junction, a symlink or an 8.3 name cannot make the
REM source tree look like another directory, and the source tree may be
REM read-only.
if exist "!PREFIX!\" (
  set "PROBE=.nurl-install-probe-!RANDOM!!RANDOM!"
  type nul > "!PREFIX!\!PROBE!" || ( echo ERROR: cannot write in !PREFIX! 1>&2 & goto exit_1 )
  set "SAME=0"
  if exist "!ROOT!\!PROBE!" set "SAME=1"
  del /q "!PREFIX!\!PROBE!"
  if "!SAME!"=="1" ( echo ERROR: NURL_HOME is this source tree - install to another directory 1>&2 & goto exit_1 )
)

REM The installer owns build\, stdlib\, docs\, zig\, formal\ and the driver in the
REM prefix: an install replaces them, never overlays them (a file an earlier
REM install left, such as a runtime.mingw.o this build did not produce, would
REM otherwise be linked with this compiler), and --uninstall removes them. It
REM does so only in a NURL prefix: one with the marker an install writes
REM before it publishes anything (so an interrupted install is recognised on
REM retry), or, from before the marker, the compiler beside its driver. In
REM any other prefix these must not exist, so one no NURL install made is
REM never removed.
set "MARK=!PREFIX!\.nurl-toolchain"
set "PRIOR=0"
if exist "!MARK!" set "PRIOR=1"
if exist "!PREFIX!\build\nurlc.exe" if exist "!PREFIX!\nurl.bat" set "PRIOR=1"
if "!PRIOR!"=="0" for %%D in (build stdlib docs zig formal nurl.bat) do if exist "!PREFIX!\%%D" (
  echo ERROR: !PREFIX!\%%D exists, but !PREFIX! holds no NURL install - choose an empty directory or an earlier NURL prefix 1>&2
  exit /b 1
)

if /i "%~1"=="--uninstall" goto :uninstall

REM ── Preconditions ─────────────────────────────────────────────
if not exist "!ROOT!\build\nurlc.exe"   ( echo ERROR: build\nurlc.exe missing - run build.bat first 1>&2 & exit /b 1 )
if not exist "!ROOT!\build\nurlpkg.exe" ( echo ERROR: build\nurlpkg.exe missing - run tools\nurlpkg\build.bat first 1>&2 & exit /b 1 )
if not exist "!ROOT!\stdlib\runtime.o"  ( echo ERROR: stdlib\runtime.o missing - run build.bat first 1>&2 & exit /b 1 )
if not exist "!ROOT!\nurl.bat"          ( echo ERROR: nurl.bat missing 1>&2 & exit /b 1 )

echo Installing NURL toolchain -^> !PREFIX!
REM One install into a prefix at a time: the lock is a directory, made
REM atomically. The new tree is staged in a directory of this run's own,
REM beside the installed one, and swapped in by rename once every copy has
REM succeeded. A failed copy leaves the installed toolchain as it was; a
REM failed swap is rolled back. (An install killed during the swap leaves the
REM earlier entries in a .install-old.* directory; the marker lets the next
REM run proceed.)
if not exist "!PREFIX!\" mkdir "!PREFIX!" || exit /b 1
set "LOCK=!PREFIX!\.install-lock"
mkdir "!LOCK!" 2>nul || ( echo ERROR: another install into !PREFIX! is running - or one stopped: remove !LOCK! if none is 1>&2 & exit /b 1 )
set "STAGE="
set "RETIRED="
set "PUBLISHED="
set "SCRATCH=.install-new"
call :mkscratch || goto :stage_failed
set "STAGE=!SCRATCH_DIR!"
if not exist "!PREFIX!\bin" mkdir "!PREFIX!\bin" || goto :stage_failed
mkdir "!STAGE!\build" || goto :stage_failed
mkdir "!STAGE!\stdlib" || goto :stage_failed

REM Compiler + package manager.
copy /y "!ROOT!\build\nurlc.exe"   "!STAGE!\build\nurlc.exe"   >nul || goto :stage_failed
copy /y "!ROOT!\build\nurlpkg.exe" "!STAGE!\build\nurlpkg.exe" >nul || goto :stage_failed

REM Formatter (best-effort: installed when present; without it nurlfmt and the
REM nurl-mcp nurl_fmt tool are unavailable).
set "HAVE_NURLFMT=0"
if exist "!ROOT!\build\nurlfmt.exe" (
  copy /y "!ROOT!\build\nurlfmt.exe" "!STAGE!\build\nurlfmt.exe" >nul || goto :stage_failed
  set "HAVE_NURLFMT=1"
) else (
  echo Note: build\nurlfmt.exe absent - skipping ^(run tools\nurlfmt\build.bat to build it^).
)

REM The certificate tool, with what it checks programs against: formal\'s Lean
REM sources and the files that pin how they are built. Exactly the files a
REM certificate's tree hash is over (packages\nurl-cert\src\lean.nu,
REM __lt_wanted). Lean itself is not bundled: nurl-cert says how to get it
REM when it is missing. (robocopy: 8 and above is a failure.)
set "HAVE_NURL_CERT=0"
if exist "!ROOT!\build\nurl-cert.exe" (
  copy /y "!ROOT!\build\nurl-cert.exe" "!STAGE!\build\nurl-cert.exe" >nul || goto :stage_failed
  robocopy "!ROOT!\formal" "!STAGE!\formal" *.lean lakefile.toml lean-toolchain lake-manifest.json /s /xd .lake /njh /njs /ndl /nfl /np >nul
  if errorlevel 8 goto :stage_failed
  set "HAVE_NURL_CERT=1"
) else (
  echo Note: build\nurl-cert.exe absent - skipping ^(run tools\nurl-cert\build.bat to build it^).
)

REM Stdlib tree (incl. runtime.o, runtime.<feature> link sentinels, canvas.o).
xcopy /e /i /y /q "!ROOT!\stdlib" "!STAGE!\stdlib" >nul || goto :stage_failed

REM Documentation tree - what the nurl-mcp nurl_docs tool serves
REM (!NURL_STDLIB!\docs, i.e. right here). Text only, a few hundred KB.
xcopy /e /i /y /q "!ROOT!\docs" "!STAGE!\docs" >nul || goto :stage_failed
REM ...and the mechanized proof's prose + probe table (nurl_docs formal/).
if not exist "!STAGE!\docs\formal\corpus" mkdir "!STAGE!\docs\formal\corpus"
copy /y "!ROOT!\formal\*.md" "!STAGE!\docs\formal\" >nul || goto :stage_failed
REM The probe table is generated from the probes, not committed (Agora #307).
REM tools\fuzz\holes\map.sh writes it, through Git for Windows' bash. A
REM checkout where it was already written (build.sh, map.sh) ships that one.
set "NURL_MAPSH_BASH="
if exist "%ProgramFiles%\Git\bin\bash.exe" set "NURL_MAPSH_BASH=%ProgramFiles%\Git\bin\bash.exe"
if not defined NURL_MAPSH_BASH for /f "delims=" %%b in ('where bash 2^>nul') do if not defined NURL_MAPSH_BASH set "NURL_MAPSH_BASH=%%b"
if defined NURL_MAPSH_BASH (
  "!NURL_MAPSH_BASH!" "!ROOT!/tools/fuzz/holes/map.sh" --write "!STAGE!/docs/formal/corpus/map.tsv" || goto :stage_failed
) else if exist "!ROOT!\formal\corpus\map.tsv" (
  copy /y "!ROOT!\formal\corpus\map.tsv" "!STAGE!\docs\formal\corpus\" >nul || goto :stage_failed
) else (
  echo Note: no bash and no formal\corpus\map.tsv - docs\formal ships without the probe table ^(tools\fuzz\holes\map.sh makes it^).
)

REM ── Bundled zig backend (optional but recommended) ─────────────
REM Mirrors install-toolchain.sh: point NURL_BUNDLE_ZIG at an extracted
REM zig dist (the dir with zig.exe + lib\) and it is staged at
REM !PREFIX!\zig\. The wasmbuilder package uses it for local wasm32-wasi
REM builds (zig carries wasi-libc + wasm-ld); without it, wasmbuilder's
REM first build downloads zig on demand instead.
set "ZIG_SRC=!NURL_BUNDLE_ZIG!"
if not defined ZIG_SRC set "ZIG_SRC=!ROOT!\vendor\zig"
if exist "!ZIG_SRC!\zig.exe" (
  echo Bundling zig backend from !ZIG_SRC!
  xcopy /e /i /y /q "!ZIG_SRC!" "!STAGE!\zig" >nul || goto :stage_failed
) else (
  echo Note: no bundled zig ^(!ZIG_SRC!\zig.exe absent^) - wasm builds will fetch zig on first use.
  REM (an earlier install's zig is retired below with the rest: it would
  REM pair with a runtime this build did not make)
)

REM Build driver (resolves build\nurlc.exe + stdlib\runtime.o relative to itself).
copy /y "!ROOT!\nurl.bat" "!STAGE!\nurl.bat" >nul || goto :stage_failed

REM Swap: mark the prefix as a NURL one, then retire each owned entry and
REM rename the staged one into place.
type nul > "!MARK!" || goto :stage_failed
set "SCRATCH=.install-old"
call :mkscratch || goto :stage_failed
set "RETIRED=!SCRATCH_DIR!"
for %%D in (build stdlib docs zig formal nurl.bat) do (
  if exist "!PREFIX!\%%D" move "!PREFIX!\%%D" "!RETIRED!\%%D" >nul || goto :swap_failed
  if exist "!STAGE!\%%D" (
    move "!STAGE!\%%D" "!PREFIX!\%%D" >nul || goto :swap_failed
    set "PUBLISHED=!PUBLISHED! %%D"
  )
)
set "RT_BASE=!RETIRED!" & call :rmowned
set "RT_BASE=!STAGE!" & call :rmowned

REM -- Bundled installer - this is what `nurl upgrade` runs ------
REM (Written after the swap, into libexec\, which the installer does not
REM own: other files there are kept.)
REM Shipping it means an in-place upgrade executes the script that came
REM WITH the toolchain you already trust, instead of downloading one and
REM piping it to a shell. Mirrors install-toolchain.sh.
if not exist "!PREFIX!\libexec" mkdir "!PREFIX!\libexec"
if exist "!ROOT!\tools\get-nurl.ps1" (
  copy /y "!ROOT!\tools\get-nurl.ps1" "!PREFIX!\libexec\get-nurl.ps1" >nul
) else (
  echo Note: tools\get-nurl.ps1 absent - "nurl upgrade" will not be available.
)


REM ── PATH shims (RELOCATABLE) ──────────────────────────────────
REM Each shim resolves the prefix from its OWN location (%%~dp0..) at
REM runtime, so the extracted tree works wherever it lands. It defaults
REM NURL_STDLIB to the prefix so the compiler finds the shipped stdlib
REM from any directory. The nurlpkg shim also points NURL at the driver.
> "!PREFIX!\bin\nurl.bat" (
  echo @echo off
  echo setlocal DisableDelayedExpansion
  echo for %%%%I in ^("%%~dp0.."^) do set "NURL_PREFIX=%%%%~fI"
  echo if not defined NURL_STDLIB set "NURL_STDLIB=%%NURL_PREFIX%%"
  echo "%%NURL_PREFIX%%\nurl.bat" %%*
)
> "!PREFIX!\bin\nurlc.bat" (
  echo @echo off
  echo setlocal DisableDelayedExpansion
  echo for %%%%I in ^("%%~dp0.."^) do set "NURL_PREFIX=%%%%~fI"
  echo if not defined NURL_STDLIB set "NURL_STDLIB=%%NURL_PREFIX%%"
  echo "%%NURL_PREFIX%%\build\nurlc.exe" %%*
)
> "!PREFIX!\bin\nurlpkg.bat" (
  echo @echo off
  echo setlocal DisableDelayedExpansion
  echo for %%%%I in ^("%%~dp0.."^) do set "NURL_PREFIX=%%%%~fI"
  echo if not defined NURL_STDLIB set "NURL_STDLIB=%%NURL_PREFIX%%"
  echo if not defined NURL set "NURL=%%NURL_PREFIX%%\bin\nurl.bat"
  echo "%%NURL_PREFIX%%\build\nurlpkg.exe" %%*
)
if "!HAVE_NURLFMT!"=="1" (
  > "!PREFIX!\bin\nurlfmt.bat" (
    echo @echo off
    echo setlocal DisableDelayedExpansion
    echo for %%%%I in ^("%%~dp0.."^) do set "NURL_PREFIX=%%%%~fI"
    echo if not defined NURL_STDLIB set "NURL_STDLIB=%%NURL_PREFIX%%"
    echo "%%NURL_PREFIX%%\build\nurlfmt.exe" %%*
  )
)

if "!HAVE_NURL_CERT!"=="1" (
  > "!PREFIX!\bin\nurl-cert.bat" (
    echo @echo off
    echo setlocal DisableDelayedExpansion
    echo for %%%%I in ^("%%~dp0.."^) do set "NURL_PREFIX=%%%%~fI"
    echo if not defined NURL_STDLIB set "NURL_STDLIB=%%NURL_PREFIX%%"
    echo if not defined NURLC set "NURLC=%%NURL_PREFIX%%\build\nurlc.exe"
    echo if not defined NURL_FORMAL set "NURL_FORMAL=%%NURL_PREFIX%%\formal"
    echo "%%NURL_PREFIX%%\build\nurl-cert.exe" %%*
  )
)

REM A .exe of a shim's name (a nurl-cert that `nurlpkg install` put there)
REM would be found before the shim: Windows tries .exe before .bat.
for %%T in (nurl nurlc nurlpkg nurlfmt nurl-cert) do (
  if exist "!PREFIX!\bin\%%T.bat" if exist "!PREFIX!\bin\%%T.exe" del /f /q "!PREFIX!\bin\%%T.exe"
)

REM ── Sourceable session env (RELOCATABLE) ──────────────────────
> "!PREFIX!\env.bat" (
  echo @echo off
  echo for %%%%I in ^("%%~dp0"^) do set "NURL_HOME=%%%%~fI"
  echo set "NURL_STDLIB=%%NURL_HOME%%"
  echo set "PATH=%%NURL_HOME%%\bin;%%PATH%%"
)

echo Done.
echo.
set "TOOLS=nurl, nurlc, nurlpkg"
if "!HAVE_NURLFMT!"=="1" set "TOOLS=!TOOLS!, nurlfmt"
if "!HAVE_NURL_CERT!"=="1" set "TOOLS=!TOOLS!, nurl-cert"
echo   installed:  !TOOLS!  -^> !PREFIX!\bin
echo   stdlib:     %%NURL_STDLIB%%        -^> !PREFIX!\stdlib
echo   docs:                             -^> !PREFIX!\docs
echo.
echo Activate it in this shell:
echo     call "!PREFIX!\env.bat"
echo.
echo Make it permanent (adds the bin dir + NURL_STDLIB to your user env):
echo     setx NURL_STDLIB "!PREFIX!"
echo     setx PATH "!PREFIX!\bin;%%PATH%%"
echo.
echo Then, from anywhere:
echo     nurlpkg install nq
rmdir "!LOCK!" 2>nul
exit /b 0

:stage_failed
echo ERROR: copying the new toolchain into !STAGE! failed - the installed toolchain is unchanged 1>&2
if defined STAGE ( set "RT_BASE=!STAGE!" & call :rmowned )
rmdir "!LOCK!" 2>nul
exit /b 1

:swap_failed
REM Undo the swap: remove what it published, put back what it retired.
REM Kept: the retired entries, if putting one back fails.
set "RB_OK=1"
for %%D in (!PUBLISHED!) do (
  if exist "!PREFIX!\%%D\" ( rmdir /s /q "!PREFIX!\%%D" ) else ( del /q "!PREFIX!\%%D" )
  if exist "!PREFIX!\%%D" set "RB_OK=0"
)
for %%D in (build stdlib docs zig formal nurl.bat) do if exist "!RETIRED!\%%D" (
  move "!RETIRED!\%%D" "!PREFIX!\%%D" >nul || set "RB_OK=0"
)
if "!RB_OK!"=="1" (
  set "RT_BASE=!RETIRED!" & call :rmowned
  echo ERROR: the swap failed and was rolled back - the installed toolchain is unchanged 1>&2
) else (
  echo ERROR: the swap failed and could not be rolled back - the earlier toolchain's entries are in !RETIRED! 1>&2
)
set "RT_BASE=!STAGE!" & call :rmowned
rmdir "!LOCK!" 2>nul
exit /b 1

REM A new scratch directory of this run's own in the prefix, named
REM !SCRATCH!.<random>: mkdir fails on a name that exists, so a directory
REM someone else made is never taken over. Sets SCRATCH_DIR.
:mkscratch
for /l %%N in (1,1,20) do (
  set "SCRATCH_DIR=!PREFIX!\!SCRATCH!.!RANDOM!!RANDOM!"
  mkdir "!SCRATCH_DIR!" 2>nul && exit /b 0
)
echo ERROR: cannot make a scratch directory in !PREFIX! 1>&2
exit /b 1

REM Remove the staging or retired directory named by RT_BASE. The path is
REM read from the variable, never passed through call, which would expand a
REM percent sign in it a second time. An owned directory in it that is a
REM junction or a directory symlink is removed itself (rmdir without /s),
REM never the tree it points at.
:rmowned
if not exist "!RT_BASE!\" exit /b 0
for %%D in (build stdlib docs zig formal nurl.bat) do (
  set "RT_ATTR="
  for %%P in ("!RT_BASE!\%%D") do set "RT_ATTR=%%~aP"
  if defined RT_ATTR if not "!RT_ATTR:l=!"=="!RT_ATTR!" rmdir "!RT_BASE!\%%D"
)
rmdir /s /q "!RT_BASE!"
exit /b 0

:uninstall
if exist "!PREFIX!\bin"      rmdir /s /q "!PREFIX!\bin"
if exist "!PREFIX!\build"    rmdir /s /q "!PREFIX!\build"
if exist "!PREFIX!\stdlib"   rmdir /s /q "!PREFIX!\stdlib"
if exist "!PREFIX!\docs"     rmdir /s /q "!PREFIX!\docs"
if exist "!PREFIX!\zig"      rmdir /s /q "!PREFIX!\zig"
if exist "!PREFIX!\formal"   rmdir /s /q "!PREFIX!\formal"
if exist "!PREFIX!\nurl.bat" del /q "!PREFIX!\nurl.bat"
if exist "!PREFIX!\env.bat"  del /q "!PREFIX!\env.bat"
if exist "!MARK!"            del /q "!MARK!"
echo Removed NURL toolchain from !PREFIX!
exit /b 0

REM `exit /b 1` in a block inside another one loses its code under `cmd /c`
REM where the outer block goes on after it: the caller reads 0. So it is done here.
:exit_1
exit /b 1
