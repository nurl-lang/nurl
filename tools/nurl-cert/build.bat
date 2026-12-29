@echo off
REM Copyright (c) 2026 The NURL Project Developers
REM SPDX-License-Identifier: MIT OR Apache-2.0
REM Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
REM ============================================================
REM  tools\nurl-cert\build.bat - build nurl-cert, the certificate
REM                              tool, on Windows.
REM
REM  Stage:
REM    1. Compile packages/nurl-cert/src/main.nu to LLVM IR using
REM       build\nurlc.exe
REM    2. Link with stdlib\runtime.o -> build\nurl-cert.exe
REM
REM  Requires that build.bat has already run.
REM
REM  Windows counterpart of tools\nurl-cert\build.sh.
REM ============================================================
setlocal enabledelayedexpansion

set "SCRIPT_DIR=%~dp0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
pushd "%SCRIPT_DIR%\..\.." >nul
set "ROOT_DIR=%CD%"
popd >nul
REM nurl-cert is built against this checkout's stdlib\ (AGORA-1050: nurlc
REM resolves `stdlib/...` imports in NURL_STDLIB only), whatever a
REM user-wide NURL_STDLIB names.
set "NURL_STDLIB=%ROOT_DIR%"

set "NURLC=%ROOT_DIR%\build\nurlc.exe"
set "RUNTIME=%ROOT_DIR%\stdlib\runtime.o"
set "SRC=%ROOT_DIR%\packages\nurl-cert\src\main.nu"

if not exist "%NURLC%" (
    echo ERROR: %NURLC% not found. 1>&2
    echo        Run build.bat first to bootstrap the compiler. 1>&2
    exit /b 1
)
if not exist "%RUNTIME%" (
    echo ERROR: %RUNTIME% not found. 1>&2
    echo        Run build.bat first to compile the runtime. 1>&2
    exit /b 1
)

REM ── Locate clang ─────────────────────────────────────────────
if not defined CLANG set "CLANG=clang"
where "%CLANG%" >nul 2>&1
if errorlevel 1 (
    set "CLANG="
    if exist "C:\Program Files\LLVM\bin\clang.exe" set "CLANG=C:\Program Files\LLVM\bin\clang.exe"
    if not defined CLANG if exist "C:\Program Files (x86)\LLVM\bin\clang.exe" set "CLANG=C:\Program Files (x86)\LLVM\bin\clang.exe"
    if not defined CLANG (
        echo ERROR: clang not found 1>&2
        goto exit_1
    )
)

if not exist "%ROOT_DIR%\build" mkdir "%ROOT_DIR%\build"

echo [1/2] %SRC% -^> build\nurl-cert.ll
REM (the package's sources import each other from its own directory)
pushd "%ROOT_DIR%\packages\nurl-cert" >nul
"%NURLC%" "%SRC%" > "%ROOT_DIR%\build\nurl-cert.ll"
set "NURLC_RC=!errorlevel!"
popd >nul
if not "!NURLC_RC!"=="0" (
    echo ERROR: NURL compilation failed 1>&2
    exit /b 1
)

REM The recorded link fragment is kept for any FFI. build.bat records the
REM resolved link fragment in stdlib\runtime.winlibs when they were
REM detected (issue #229).
set "WINLIBS="
if exist "%ROOT_DIR%\stdlib\runtime.winlibs" set /p WINLIBS=<"%ROOT_DIR%\stdlib\runtime.winlibs"
echo [diag] linking with WINLIBS=!WINLIBS!

echo [2/2] build\nurl-cert.ll -^> build\nurl-cert.exe
"%CLANG%" -O2 -Wno-override-module "%ROOT_DIR%\build\nurl-cert.ll" "%RUNTIME%" -lwinhttp !WINLIBS! -o "%ROOT_DIR%\build\nurl-cert.exe"
if errorlevel 1 (
    echo ERROR: clang linking failed 1>&2
    exit /b 1
)

echo.
echo Done: %ROOT_DIR%\build\nurl-cert.exe
endlocal
exit /b 0

REM `exit /b 1` in a block inside another one loses its code under `cmd /c`
REM where the outer block goes on after it: the caller reads 0. So it is done here.
:exit_1
exit /b 1
