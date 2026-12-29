@echo off
setlocal DisableDelayedExpansion

REM Take the script's own directory NOW, before anything shifts. SHIFT
REM replaces %0 with %1, so after the flag loop below %~dp0 is no longer
REM this file's directory but the directory of whichever argument has
REM arrived at position 0 -- the source file. Reading it afterwards sent
REM every flagged build looking for nurlc.exe and runtime.o beside the
REM SOURCE, which is why `nurl.bat -g x.nu out` could not find a toolchain
REM that `nurl.bat x.nu out` found perfectly well.
set "SCRIPTDIR=%~dp0"

REM Copyright (c) 2026 The NURL Project Developers
REM SPDX-License-Identifier: MIT OR Apache-2.0
REM Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
REM ============================================================
REM  nurl.bat — compile a .nu file to a native executable
REM
REM  Usage:  nurl.bat [flags] <file.nu> [output_name]
REM
REM  Flags (all must come before the source file):
REM    --emit-ir            Stop after stage 1, leave only the .ll
REM    --emit-asm           Emit .s (native assembly) next to the .ll
REM    -O0 / -O1 / -O2 / -O3   Clang optimisation level (default -O2)
REM    -g / --debug         Pass -g to clang (DWARF/CodeView line tables)
REM    --no-borrowck        Deprecated, forwarded to nurlc (which warns)
REM    --strict-borrowck    Forwarded to nurlc: the opt-in extra checks
REM    --strict-arity /     Forwarded to nurlc: n-ary `&`/`|` arity trap
REM    --no-strict-arity      as error (default) / warning
REM    --no-dce             Forwarded to nurlc: emit unreachable
REM                           functions too (what a coverage build
REM                           needs, so that a function nothing
REM                           calls is reported rather than removed)
REM    --keep=a,b           Forwarded to nurlc: keep these functions
REM                           even when nothing in the module calls them
REM    --certify            After the build, write a memory-safety
REM                           certificate beside the binary (<output>.cert\,
REM                           docs/dev/CERTIFICATE.md) with nurl-cert. The
REM                           exit code is then the certificate's (0 accepted:
REM                           its claims say what is proved and what assumed,
REM                           2 unsupported, 3 refused).
REM                           `nurl verify <output>.cert` checks it again.
REM
REM  Examples:
REM    nurl.bat hello.nu               → hello.exe
REM    nurl.bat src\myprog.nu prog     → prog.exe
REM    nurl.bat --emit-ir hello.nu     → hello.ll  (skip link)
REM    nurl.bat --emit-asm hello.nu    → hello.s   (skip link)
REM    nurl.bat -O0 -g hello.nu        → hello.exe with debug info, no opt
REM
REM  Note: cmd.exe splits on `=`, so `--emit-ir` is the canonical form.
REM  `--emit=ir` also works if quoted: nurl.bat "--emit=ir" file.nu
REM
REM  Requires nurlc.exe and stdlib\runtime.o in the same
REM  directory as this script (or nurlc.exe in PATH).
REM ============================================================

REM ── Parse leading flags ──────────────────────────────────────
set "EMIT_IR=0"
set "EMIT_ASM=0"
set "DEBUG_INFO=0"
set "CLI_OPT="
set "NURLC_DIAG="
set "STDIN_NAME="
set "CERTIFY=0"

REM -- version / upgrade: whole-toolchain commands, no source file --
REM `nurl upgrade` is the canonical name for a toolchain upgrade (it is
REM what the "a newer NURL toolchain is available" notice prints). The
REM implementation lives in nurlpkg; every spelling a user might guess
REM lands there. `nurlpkg update` is NOT one of them - that moves a
REM project's dependency requirements.
if /i "%~1"=="--version"    goto show_version
if /i "%~1"=="-v"           goto show_version
if /i "%~1"=="version"      goto show_version
if /i "%~1"=="upgrade"      goto do_upgrade
if /i "%~1"=="update"       goto do_upgrade
if /i "%~1"=="self-update"  goto do_upgrade
if /i "%~1"=="self-upgrade" goto do_upgrade
REM `nurl verify prog.cert [--binary prog.exe]`: check a certificate bundle
REM again (docs/dev/CERTIFICATE.md). No compiler is involved.
if /i "%~1"=="verify"       goto do_verify

:parse_flags
if /i "%~1"=="--emit-ir"  ( set "EMIT_IR=1"     & shift & goto parse_flags )
if /i "%~1"=="--emit=ir"  ( set "EMIT_IR=1"     & shift & goto parse_flags )
if /i "%~1"=="--emit-asm" ( set "EMIT_ASM=1"    & shift & goto parse_flags )
if /i "%~1"=="--emit=asm" ( set "EMIT_ASM=1"    & shift & goto parse_flags )
if /i "%~1"=="-g"         ( set "DEBUG_INFO=1"  & shift & goto parse_flags )
if /i "%~1"=="--debug"    ( set "DEBUG_INFO=1"  & shift & goto parse_flags )
if /i "%~1"=="-O0"        ( set "CLI_OPT=-O0"   & shift & goto parse_flags )
if /i "%~1"=="-O1"        ( set "CLI_OPT=-O1"   & shift & goto parse_flags )
if /i "%~1"=="-O2"        ( set "CLI_OPT=-O2"   & shift & goto parse_flags )
if /i "%~1"=="-O3"        ( set "CLI_OPT=-O3"   & shift & goto parse_flags )
REM Diagnostic flags forwarded verbatim — `--no-borrowck` is what the
REM compiler's own borrow-checker error tells the user to re-run with,
REM and without this it was read as the source file name.
if /i "%~1"=="--no-borrowck"     ( set "NURLC_DIAG=%NURLC_DIAG% --no-borrowck"     & shift & goto parse_flags )
if /i "%~1"=="--strict-borrowck" ( set "NURLC_DIAG=%NURLC_DIAG% --strict-borrowck" & shift & goto parse_flags )
if /i "%~1"=="--strict-arity"    ( set "NURLC_DIAG=%NURLC_DIAG% --strict-arity"    & shift & goto parse_flags )
if /i "%~1"=="--no-strict-arity" ( set "NURLC_DIAG=%NURLC_DIAG% --no-strict-arity" & shift & goto parse_flags )
if /i "%~1"=="--certify"         ( set "CERTIFY=1" & shift & goto parse_flags )
if /i "%~1"=="--no-dce"          ( set "NURLC_DIAG=%NURLC_DIAG% --no-dce"          & shift & goto parse_flags )
REM `--keep=a,b` carries a value, so it is matched by prefix. Delayed
REM expansion is still off here (see the setlocal at the top), so the
REM substring test has to use %%-expansion, on its own line.
set "NURLC_ARG=%~1"
if /i "%NURLC_ARG:~0,7%"=="--keep=" ( set "NURLC_DIAG=%NURLC_DIAG% %NURLC_ARG%" & shift & goto parse_flags )
REM `--stdin NAME`: the program arrives on stdin and nurlc knows it as NAME
REM (its diagnostics read NAME:6:12, not a temp file's path). The one
REM positional argument left, if any, is the output.
if /i "%~1"=="--stdin" ( set "STDIN_NAME=%~2" & shift & shift & goto parse_flags )
REM (A certificate says what it rests on; of an object linked in it would say
REM nothing.)
if "%CERTIFY%%EMIT_IR%%EMIT_ASM%"=="100" if defined NURL_EXTRA_OBJS (
    echo ERROR: --certify does not see the objects and libraries in NURL_EXTRA_OBJS, so the certificate could not say that the program rests on them. Build without one of the two. 1>&2
    exit /b 1
)
if "%CERTIFY%"=="1" if defined STDIN_NAME (
    echo ERROR: --certify needs the source as a file ^(a certificate hashes the files it rests on^). 1>&2
    exit /b 1
)
if defined STDIN_NAME goto stdin_names

if "%~1"=="" (
    echo Usage: nurl.bat [flags] ^<file.nu^> [output_name]
    echo.
    echo  Flags: --emit-ir ^| --emit-asm ^| -O0..-O3 ^| -g ^| --debug
    echo         --no-borrowck ^| --strict-borrowck ^| --strict-arity ^| --no-strict-arity
    echo         --no-dce ^| --keep=a,b ^| --stdin NAME ^(source on stdin, known as NAME^)
    echo         --certify ^(a memory-safety certificate, ^<output^>.cert\, beside the binary^)
    echo.
    echo  Compiles a NURL source file to a native Windows executable.
    echo.
    echo  nurl --version ^| -v         Print the toolchain version.
    echo  nurl upgrade [--check]      Upgrade the toolchain in place.
    echo  nurl verify ^<prog.cert^> [--binary prog.exe]   Check a certificate again.
    echo  The intermediate .ll file is kept alongside the output.
    exit /b 1
)

set "SRCFILE=%~f1"

REM ── Derive output names ──────────────────────────────────────
REM Read the output path with %~f2 / %~dp2 / %~nx2, not with a FOR over
REM %OUTBASE%. A path may hold % or &, and %VAR% puts its value on the line
REM BEFORE the line is parsed: the & then ends the command and a %NAME%
REM inside the value is read as a variable. A parameter modifier never does
REM that -- cmd resolves it from the argument it is already holding.
REM Measured on the runner: with a TEMP whose name carried a % the package
REM gate failed, with an & it failed, with a ! it passed. That is this
REM signature and no other.
if "%~2"=="" (
    set "OUTBASE=%~n1"
) else (
    set "OUTBASE=%~f2"
    set "EXEDIR=%~dp2"
    set "OUTNAME=%~nx2"
)
REM Only the defaulted name still needs qualifying, and it is a bare name
REM beside the source rather than a caller's path.
if "%~2"=="" for %%I in ("%OUTBASE%") do set "OUTBASE=%%~fI"
if "%~2"=="" for %%I in ("%OUTBASE%") do set "EXEDIR=%%~dpI"
if "%~2"=="" for %%I in ("%OUTBASE%") do set "OUTNAME=%%~nxI"
goto names_done

:stdin_names
set "SRCFILE=%STDIN_NAME%"
if "%~1"=="" (
    for %%I in ("%STDIN_NAME%") do set "OUTBASE=%%~dpnI"
) else (
    set "OUTBASE=%~f1"
)
for %%I in ("%OUTBASE%") do set "EXEDIR=%%~dpI"
for %%I in ("%OUTBASE%") do set "OUTNAME=%%~nxI"

:names_done
REM Values inserted through delayed expansion are not parsed as command
REM operators and their embedded ! characters are not expanded again.
setlocal EnableDelayedExpansion
REM The library is this driver's own toolchain's: the runtime objects it
REM links lie beside it in stdlib\, so the stdlib it compiles against must
REM too. nurlc resolves every `stdlib/...` import in NURL_STDLIB and trusts
REM no other tree; a package's own stdlib\ is neither reached nor trusted
REM (AGORA-1050). Set, not defaulted, so a user-wide NURL_STDLIB naming
REM another toolchain cannot pair its library with this one's runtime.
set "NURL_STDLIB=!SCRIPTDIR!"
if not defined STDIN_NAME if not exist "!SRCFILE!" (
    echo ERROR: Source file not found: !SRCFILE!
    exit /b 1
)
set "LLFILE=!OUTBASE!.ll"
set "SFILE=!OUTBASE!.s"
set "EXEFILE=!OUTBASE!.exe"

REM ── Locate nurlc.exe ─────────────────────────────────────────
set "NURLC=!SCRIPTDIR!build\nurlc.exe"
if not exist "!NURLC!" (
    REM Fall back to old location for backwards compatibility
    set "NURLC=!SCRIPTDIR!nurlc.exe"
    if not exist "!NURLC!" (
        REM Fall back to nurlc.exe on PATH
        where nurlc.exe >nul 2>&1
        REM Leave the block before failing: `exit /b` from inside nested
        REM parentheses reported success to the caller, so a driver that had
        REM just said it could not find its compiler exited 0 and the caller
        REM went looking for output that was never built.
        if !errorlevel! neq 0 goto nurlc_missing
        set "NURLC=nurlc.exe"
    )
)
goto nurlc_found

:nurlc_missing
REM Name the directory that was searched. "not found in build\" describes a
REM layout, not a location, and the two differ exactly when this fails: the
REM install is where it should be and the driver is looking somewhere else.
echo ERROR: nurlc.exe not found in build\, next to this script, or in PATH
REM Quoted: an unquoted & in the value ends the echo, and the line then
REM reports a prefix of the path as if it were the whole of it.
echo        searched: "!SCRIPTDIR!"
echo        Run build.bat first to build nurlc.exe
exit /b 1

:nurlc_found

REM ── Pick the compiler: bundled zig (preferred) or system clang ──
REM The Windows archive ships a zig at <prefix>\zig\zig.exe, exactly as
REM the Linux one does, but this driver used to look only for clang — so
REM a blank Windows box with no system LLVM could not build a program
REM natively even though the compiler it needed was sitting in the
REM install. Prefer the bundled zig, fall back to clang.
REM
REM CC_OPT_FIX: `zig cc` drops the -O level for LLVM IR inputs. It
REM forwards it for C (`zig cc -O2 -c x.c` reaches cc1 as -O2) but for a
REM `.ll` it passes nothing and cc1 defaults to -O0 — and NURL compiles
REM to `.ll`. `-Xclang <level>` goes straight to cc1 and survives. See
REM the same handling in nurl.sh.
REM
REM -mcpu=baseline: without a -target or -mcpu, `zig cc` compiles for the CPU
REM it runs on, where clang's default is plain x86-64. An .exe built on an
REM AVX-512 machine used its registers, and died on a machine without them.
set "CLANG=clang"
if exist "C:\Program Files\LLVM\bin\clang.exe" (
    set "CLANG=C:\Program Files\LLVM\bin\clang.exe"
)
set "ZIG_BIN=!NURL_ZIG!"
if "!ZIG_BIN!"=="" set "ZIG_BIN=!SCRIPTDIR!zig\zig.exe"
set "USING_ZIG=0"
REM The quotes live INSIDE the variable: an install path with a space
REM (C:\Users\First Last\.nurl\) otherwise splits the command.
if exist "!ZIG_BIN!" (
    set "USING_ZIG=1"
    set "CC="!ZIG_BIN!" cc -mcpu=baseline"
) else (
    set "CC="!CLANG!""
)

REM ── Locate the runtime object matching that compiler's ABI ───
REM Windows has two, and they are not interchangeable. runtime.o is
REM clang-built, so MSVC-ABI: it references _setjmp, __chkstk and
REM _fltused, none of which MinGW's CRT provides. The zig above targets
REM x86_64-windows-gnu, so linking it against runtime.o fails on exactly
REM those three. build.bat builds stdlib\runtime.mingw.o with zig for
REM this path; pick whichever object matches the compiler chosen above.
set "RUNTIME=!SCRIPTDIR!stdlib\runtime.o"
set "MINGW_ABI=0"
if "!USING_ZIG!"=="1" (
    if exist "!SCRIPTDIR!stdlib\runtime.mingw.o" (
        set "RUNTIME=!SCRIPTDIR!stdlib\runtime.mingw.o"
        set "MINGW_ABI=1"
    ) else (
        REM Built on a box with no zig, so no MinGW runtime was produced.
        REM clang's ABI matches the object we do have — use it rather than
        REM emitting a link that cannot possibly resolve.
        "!CLANG!" --version >nul 2>&1
        if errorlevel 1 (
            echo ERROR: the bundled zig needs stdlib\runtime.mingw.o, which this
            echo        toolchain does not carry, and no clang was found either.
            echo        Rebuild with build.bat on a box that has zig, or install
            echo        LLVM ^(https://releases.llvm.org^) to link with clang.
            goto exit_1
        )
        set "USING_ZIG=0"
        set "CC="!CLANG!""
    )
)
if not exist "!RUNTIME!" (
    echo ERROR: !RUNTIME! not found
    echo        Run build.bat to build the NURL stdlib first.
    exit /b 1
)

REM ── Step 1: .nu → LLVM IR ────────────────────────────────────
if "!EMIT_IR!"=="1" (
    echo [1/1] !SRCFILE! → !LLFILE!
) else (
    echo [1/2] !SRCFILE! → !LLFILE!
)
set "NURLC_G="
if "!DEBUG_INFO!"=="1" set "NURLC_G=--g"
REM --certify: each binding's slot is named in a comment of the IR, as
REM nurl-cert's own nurlc run does; without it the two IRs differ.
if "!CERTIFY!"=="1" set "NURLC_G=!NURLC_G! --slot-names"
if defined STDIN_NAME (
    "!NURLC!" !NURLC_G!!NURLC_DIAG! --stdin "!SRCFILE!" > "!LLFILE!"
) else (
    "!NURLC!" !NURLC_G!!NURLC_DIAG! "!SRCFILE!" > "!LLFILE!"
)
if !errorlevel! neq 0 (
    if exist "!LLFILE!" del "!LLFILE!"
    echo ERROR: NURL compilation failed
    exit /b 1
)

if "!EMIT_IR!"=="1" (
    echo.
    echo Done: !LLFILE!
    endlocal
    exit /b 0
)

REM ── Step 2: LLVM IR → native binary (or .s with --emit-asm) ──
REM nurlc emits `alloca` inside loop bodies (not entry blocks), so at -O0
REM each loop iteration leaks a stack slot and long-running programs
REM overflow the default stack. -O2 runs mem2reg which hoists them out;
REM override with `set NURL_OPT=-O0` or `-O0` CLI flag when debugging.
if defined CLI_OPT (
    set "NURL_OPT=!CLI_OPT!"
) else if "!NURL_OPT!"=="" (
    set "NURL_OPT=-O2"
)

REM zig needs the level restated for cc1 (see the CC selection above).
REM nurlc names no target triple, so the C compiler says that it fills one in.
set "CC_OPT_FIX=-Wno-override-module"
if "!USING_ZIG!"=="1" set "CC_OPT_FIX=-Wno-override-module -Xclang !NURL_OPT!"

REM The frontend emits source locations above; clang preserves them in
REM the native object when debug information was requested.
set "DEBUG_FLAG="
if "!DEBUG_INFO!"=="1" set "DEBUG_FLAG=-g"

REM --emit-asm: stop after clang -S, skip linking.
if "!EMIT_ASM!"=="1" (
    echo [2/2] !LLFILE! → !SFILE!  ^(!NURL_OPT! !DEBUG_FLAG! -S^)
    !CC! !NURL_OPT! !CC_OPT_FIX! !DEBUG_FLAG! -S "!LLFILE!" -o "!SFILE!"
    if !errorlevel! neq 0 (
        echo ERROR: -S step failed
        goto exit_1
    )
    echo.
    echo Done: !SFILE!
    endlocal
    exit /b 0
)

REM Auto-link the canvas when the program references canvas_* FFI: on
REM user32 + gdi32, or on SDL2 where build.bat found it.
set "EXTRA_OBJS="
set "EXTRA_LIBS="
REM Objects and libraries of the program's own, as nurl.sh takes them:
REM     set NURL_EXTRA_OBJS=mine.obj "C:\my libs\other.lib" -lgdi32
REM The link runs in a directory of its own, so a name is made whole here.
REM (Read with delayed expansion off: it would take a ! out of a name. On again
REM in a scope inside that one, which the script's end closes with the others.)
setlocal DisableDelayedExpansion
set "XGONE="
set "XFLAG="
if defined NURL_EXTRA_OBJS for %%O in (%NURL_EXTRA_OBJS%) do (
    set "XOBJ=%%~O"
    set "XFULL=%%~fO"
    call :extra_obj
)
if defined XGONE (
    echo ERROR: NURL_EXTRA_OBJS names "%XGONE%", and there is no such file.
    goto exit_1
)
setlocal EnableDelayedExpansion
set "SDL2_LIBDIR="
set "SDL2_BINDIR="
findstr /R /C:"@nurl_canvas_[a-z]" "!LLFILE!" >nul 2>&1
if not errorlevel 1 (
    REM canvas.o is clang-built and SDL2.lib an MSVC import lib, so neither
    REM can go into the MinGW image the bundled zig links. There the canvas
    REM goes in as SOURCE, on user32 and gdi32, as the CUDA stubs do below.
    set "CANVAS_O=!SCRIPTDIR!stdlib\canvas.o"
    if "!MINGW_ABI!"=="1" set "CANVAS_O=!SCRIPTDIR!stdlib\canvas.c"
    if not exist "!CANVAS_O!" (
        echo ERROR: program uses canvas FFI but !CANVAS_O! is missing.
        echo        Run build.bat to build the NURL stdlib first.
        goto exit_1
    )
    set EXTRA_OBJS=!EXTRA_OBJS! "!CANVAS_O!"
    set "EXTRA_LIBS=-luser32 -lgdi32"
    REM build.bat drops a marker next to canvas.o when it compiled the SDL2
    REM back-end.
    set "CANVAS_SDL2="
    if not "!MINGW_ABI!"=="1" if exist "!SCRIPTDIR!stdlib\canvas.sdl2" set "CANVAS_SDL2=1"
    if defined CANVAS_SDL2 (
        REM Locate SDL2.lib + SDL2.dll. vcpkg's x64-windows triplet keeps the
        REM import library under `lib\` and the DLL under `bin\`.
        if exist "C:\SDL2\lib\SDL2.lib" (
            set "SDL2_LIBDIR=C:\SDL2\lib"
            if exist "C:\SDL2\lib\SDL2.dll"  set "SDL2_BINDIR=C:\SDL2\lib"
            if exist "C:\SDL2\bin\SDL2.dll"  set "SDL2_BINDIR=C:\SDL2\bin"
        )
        if not defined SDL2_LIBDIR if exist "!VCPKG_ROOT!\installed\x64-windows\lib\SDL2.lib" (
            set "SDL2_LIBDIR=!VCPKG_ROOT!\installed\x64-windows\lib"
            set "SDL2_BINDIR=!VCPKG_ROOT!\installed\x64-windows\bin"
        )
        if not defined SDL2_LIBDIR if exist "C:\vcpkg\installed\x64-windows\lib\SDL2.lib" (
            set "SDL2_LIBDIR=C:\vcpkg\installed\x64-windows\lib"
            set "SDL2_BINDIR=C:\vcpkg\installed\x64-windows\bin"
        )
        if not defined SDL2_LIBDIR (
            echo ERROR: canvas.o was built with SDL2 but SDL2.lib is no longer
            echo        available. Re-install SDL2 or re-run build.bat.
            goto exit_1
        )
        set "EXTRA_LIBS=-L"!SDL2_LIBDIR!" -lSDL2"
    )
)

REM ── Auto-link the CUDA Driver API + NVRTC ────────────────────
REM Mirrors nurl.sh §"Auto-link the CUDA Driver API (libcuda) and NVRTC".
REM packages\gpu binds the driver (& `cuda` @ cu…) and NVRTC
REM (& `nvrtc` @ nvrtc…) directly, with no runtime.c bridge, so those ~40
REM symbols must come from somewhere at link time or lld reports every one
REM as undefined. Two sources:
REM   - a CUDA Toolkit (cuda.lib + nvrtc.lib under !CUDA_PATH!\lib\x64) —
REM     GPU compute runs for real. Both are needed: packages\gpu has no
REM     precompiled kernels, it feeds CUDA-C through NVRTC at runtime
REM     (cuda_compile → PTX/CUBIN → cuModuleLoadData), so the driver alone
REM     buys nothing. The driver's own nvcuda.dll is NOT a substitute: it
REM     ships no NVRTC, and its export directory names itself
REM     `nvcuda_loader.dll`, so linking the DLL directly yields an import of
REM     a file that does not exist and the exe dies at load with a missing-
REM     DLL error rather than anything diagnosable.
REM   - the fallback stubs (stdlib\{cuda,nvrtc}_stubs.c) otherwise: the
REM     program links and loads, every CUDA call returns a non-zero
REM     CUresult, and gpu_open falls back to the CPU backend
REM     (packages\gpu\src\cpu.nu). This is the path a package that only
REM     pulls in gpu transitively — anomaly → tensor → gpukit → gpu — takes,
REM     and it wants no GPU at all.
REM The stubs go in as SOURCE rather than a prebuilt object because this
REM script links MSVC-ABI under clang and MinGW-ABI under the bundled zig;
REM handing !CC! the .c compiles the translation unit with whichever ABI
REM this particular link is using, so one file serves both.
REM `set NURL_GPU_STUBS=1` forces the stub path (same knob as nurl.sh).
set "CUDA_LIBDIR="
if not defined NURL_GPU_STUBS if defined CUDA_PATH if exist "!CUDA_PATH!\lib\x64\nvrtc.lib" (
    REM Those are MSVC import libs, so they can only go into an MSVC-ABI
    REM image — the same constraint SDL2.lib carries above. Under
    REM the bundled zig, say so and fall through to the stubs rather than
    REM emit a link the user cannot act on.
    if "!MINGW_ABI!"=="1" (
        echo [info] CUDA Toolkit found, but its import libs are MSVC-ABI and the
        echo        bundled zig links MinGW — using the CPU-fallback stubs. For real
        echo        GPU compute, build with clang instead: install LLVM and re-run
        echo        with NURL_ZIG pointing at a path that does not exist, e.g.
        echo            set NURL_ZIG=none
    ) else (
        set "CUDA_LIBDIR=!CUDA_PATH!\lib\x64"
    )
)
findstr /R /C:"@cu[A-Z]" "!LLFILE!" >nul 2>&1
if not errorlevel 1 (
    if defined CUDA_LIBDIR (
        set EXTRA_LIBS=!EXTRA_LIBS! -L"!CUDA_LIBDIR!" -lcuda
        echo [info] CUDA driver linked from "!CUDA_LIBDIR!"
    ) else (
        if not exist "!SCRIPTDIR!stdlib\cuda_stubs.c" (
            echo ERROR: program uses the CUDA FFI but !SCRIPTDIR!stdlib\cuda_stubs.c
            echo        is missing. Run build.bat to build the NURL stdlib first.
            goto exit_1
        )
        set EXTRA_OBJS=!EXTRA_OBJS! "!SCRIPTDIR!stdlib\cuda_stubs.c"
        echo [info] no linkable CUDA Toolkit - cu* uses stubs; packages\gpu runs on the CPU
    )
)
findstr /R /C:"@nvrtc[A-Z]" "!LLFILE!" >nul 2>&1
if not errorlevel 1 (
    if defined CUDA_LIBDIR (
        set EXTRA_LIBS=!EXTRA_LIBS! -lnvrtc
    ) else (
        if not exist "!SCRIPTDIR!stdlib\nvrtc_stubs.c" (
            echo ERROR: program uses the NVRTC FFI but !SCRIPTDIR!stdlib\nvrtc_stubs.c
            echo        is missing. Run build.bat to build the NURL stdlib first.
            goto exit_1
        )
        set EXTRA_OBJS=!EXTRA_OBJS! "!SCRIPTDIR!stdlib\nvrtc_stubs.c"
    )
)

REM ── SQLite: the one that is part of Windows ──────────────────
REM stdlib\ext\sqlite.nu declares sqlite3_* and Windows has them in
REM System32\winsqlite3.dll. clang finds the import library in the Windows
REM SDK; the bundled zig has none, and its linker takes the DLL itself.
findstr /R /C:"@sqlite3_[a-z]" "!LLFILE!" >nul 2>&1
if not errorlevel 1 (
    if "!MINGW_ABI!"=="1" (
        set EXTRA_LIBS=!EXTRA_LIBS! "!SystemRoot!\System32\winsqlite3.dll"
    ) else (
        set EXTRA_LIBS=!EXTRA_LIBS! -lwinsqlite3
    )
)

REM ── Win32 dynamic-loader shims (dlopen / dlsym / dlclose) ────
REM packages\gpu's CPU backend binds the POSIX loader (& `c` @ dlopen …) to
REM load the host object it JIT-builds its kernels into. Those three symbols
REM are in libdl/libc on any POSIX host, so nurl.sh needs no equivalent of
REM this block; Windows has none of them, and a program that merely IMPORTS
REM packages\gpu — anomaly → tensor → gpukit → gpu, none of which asks for a
REM GPU — died with "undefined symbol: dlopen" out of cpu_compile. Compile
REM the LoadLibraryA forwarders in when the IR reaches for them. Source, not
REM an object, for the same ABI reason as the CUDA stubs above.
findstr /R /C:"@dlopen\>" /C:"@dlsym\>" /C:"@dlclose\>" "!LLFILE!" >nul 2>&1
if not errorlevel 1 (
    if not exist "!SCRIPTDIR!stdlib\dl_win32.c" (
        echo ERROR: program uses the POSIX dynamic loader ^(dlopen/dlsym/dlclose^)
        echo        but !SCRIPTDIR!stdlib\dl_win32.c is missing. Run build.bat
        echo        to build the NURL stdlib first.
        goto exit_1
    )
    set EXTRA_OBJS=!EXTRA_OBJS! "!SCRIPTDIR!stdlib\dl_win32.c"
)

REM Auto-link the FFI libs build.bat detected (issue #229). These are for
REM programs whose own IR declares an FFI; the runtime itself no longer
REM needs them, since gzip/deflate became pure NURL in §8 P6 and zstd in
REM stdlib\std\zstd.nu.
REM   - A shipped toolchain carries the static libs in stdlib\winlib\ plus a
REM     relocatable fragment (winlibs.reloc) whose $NURL_LIB$ placeholder is
REM     resolved against THIS prefix — self-contained, no vcpkg on the box.
REM   - An in-repo build with no winlib\ falls back to the build-time
REM     runtime.winlibs (its vcpkg -L"<dir>" paths are valid locally).
set "WINLIBS="
set "WINLIBDIR="
if exist "!SCRIPTDIR!stdlib\winlib\winlibs.reloc" (
    set /p WINLIBS=<"!SCRIPTDIR!stdlib\winlib\winlibs.reloc"
    REM The link runs inside its staging directory (below), so the libs'
    REM directory is given to the compiler as an argument of its own, -L
    REM with the prefix quoted: a delayed expansion holds any character a
    REM prefix may contain, where substituting it into the fragment with
    REM !VAR:x=y! could not. The fragment's -L keeps a harmless ".".
    REM NOT through the LIB variable: clang adds the Windows SDK and MSVC
    REM library directories it finds itself only while LIB is unset, so
    REM setting it here on a machine outside a developer prompt, the usual
    REM one, left winhttp.lib, ws2_32.lib, bcrypt.lib and advapi32.lib
    REM unfound and every clang link of the shipped toolchain failed.
    set "WINLIBDIR=-L"!SCRIPTDIR!stdlib\winlib""
    set "WINLIBS=!WINLIBS:$NURL_LIB$=.!"
) else if exist "!SCRIPTDIR!stdlib\runtime.winlibs" (
    set /p WINLIBS=<"!SCRIPTDIR!stdlib\runtime.winlibs"
)
REM Those are vcpkg's MSVC static libs, which cannot go into a MinGW
REM image. Nothing in the runtime references them (gzip/deflate have been
REM pure NURL since §8 P6 — stdlib\std\deflate.nu, and zstd likewise in
REM stdlib\std\zstd.nu), so dropping them leaves no dangling symbol here.
REM A program that declares some OTHER vcpkg FFI itself still needs the
REM import lib, and so still needs clang.
if "!MINGW_ABI!"=="1" set "WINLIBS="
if defined WINLIBS set "EXTRA_LIBS=!EXTRA_LIBS! !WINLIBDIR! !WINLIBS!"

REM System import libs. The whole of runtime.o is linked in, so every
REM program needs the libraries behind every OS bridge it contains, even
REM one that imports none of them:
REM   winhttp  — the HTTP client (stdlib/runtime.c §14)
REM   ws2_32   — the TCP/socket layer
REM   bcrypt, advapi32 — the OS-entropy bridge (BCryptGenRandom)
REM Under clang's MSVC target the last three arrive on their own, via the
REM `#pragma comment(lib, ...)` directives in runtime_ffi.c. Under MinGW —
REM which is what `zig cc` targets — those directives cannot be satisfied
REM (they name bcrypt.lib, and lld-link goes looking for libbcrypt.a), so
REM they are compiled out there and the libs must be named here instead.
REM Naming them is harmless for clang: they are all in the Windows SDK.
REM This is the same set, for the same reason, as the mingw-w64 cross link
REM in nurlapi/main.nu.
echo [2/2] !LLFILE! → !EXEFILE!  (!NURL_OPT! !DEBUG_FLAG! !EXTRA_LIBS!)
set "LINK_TRIES=0"
:allocate_link_dir
set /a LINK_TRIES+=1 >nul
if !LINK_TRIES! gtr 16 (
    echo ERROR: could not create an exclusive link directory
    exit /b 1
)
set "LINK_DIR=!OUTBASE!.link.!RANDOM!.!RANDOM!"
mkdir "!LINK_DIR!" >nul 2>&1
if errorlevel 1 goto allocate_link_dir
REM The linker writes the staged files under fixed names, from INSIDE the
REM staging directory, so the path it is handed is relative and holds
REM none of the caller's characters. lld-link creates each output as a
REM temporary named after the whole path it was given, with every `%`
REM in it standing for a random character (LLVM's unique-file model):
REM handed `C:\out %X%.link.1.2\out %X%.exe` it wrote into a directory
REM that does not exist and failed "cannot open output file". The moves
REM below give the files their real names.
set "LINK_OUTPUT=!LINK_DIR!\nurl-link.exe"
set "LINK_PDB=!LINK_DIR!\nurl-link.pdb"
set "FINAL_PDB=!OUTBASE!.pdb"
set "DEBUG_LINK_FLAGS="
REM The binary records the stable adjacent PDB name, not the staging one:
REM the final name, spelled out (it is the staged file's name no longer).
if "!DEBUG_INFO!"=="1" if "!MINGW_ABI!"=="0" set DEBUG_LINK_FLAGS=-Xlinker "/PDBALTPATH:!OUTNAME!.pdb"
pushd "!LINK_DIR!"
if errorlevel 1 (
    rmdir /s /q "!LINK_DIR!"
    exit /b 1
)
REM --certify with clang: compile the module by itself, from stdin, into an
REM object whose bytes `nurl-cert verify --binary` can make again from the
REM bundle's Program.ll, and link that. (Clang writes the time of day into a
REM Windows object unless told not to: -mno-incremental-linker-compatible.) zig's cc is not a compiler that
REM verify replays, so a binary it built is certified without this binding.
set "CERT_OBJ="
set "CERT_CC_FLAGS=!NURL_OPT! -Wno-override-module -mno-incremental-linker-compatible"
set "LINK_IN=!LLFILE!"
if "!CERTIFY!"=="1" if "!USING_ZIG!"=="0" if "!DEBUG_INFO!"=="0" if not defined NURLC_DIAG set "CERT_OBJ=!LINK_DIR!\cert.o"
if defined CERT_OBJ (
    !CC! !CERT_CC_FLAGS! -c -x ir - -o cert.o < "!LLFILE!"
    if errorlevel 1 (
        popd
        rmdir /s /q "!LINK_DIR!"
        echo ERROR: clang could not compile !LLFILE!
        goto exit_1
    )
    set "LINK_IN=cert.o"
)
!CC! !NURL_OPT! !CC_OPT_FIX! !DEBUG_FLAG! !DEBUG_LINK_FLAGS! "!LINK_IN!" "!RUNTIME!" !EXTRA_OBJS! -o nurl-link.exe !EXTRA_LIBS! -lwinhttp -lws2_32 -lbcrypt -ladvapi32
set "LINK_RC=!errorlevel!"
popd
if not "!LINK_RC!"=="0" (
    rmdir /s /q "!LINK_DIR!"
    echo ERROR: clang linking failed
    exit /b 1
)
if not exist "!LINK_OUTPUT!" (
    rmdir /s /q "!LINK_DIR!"
    echo ERROR: linker did not produce an executable
    exit /b 1
)
REM MOVE accepts directories as operands/destinations. Only regular files
REM may enter this transaction: otherwise cleanup could remove caller data.
REM %%~a answers what a path IS, and reports an empty string for anything
REM it declines to stat -- a path that is not there. That must read as
REM "nothing here to refuse", and the test below cannot say so on its own:
REM substring substitution needs a DEFINED variable, and on an undefined
REM one `!VAR:d=!` is left standing as literal text, which never compares
REM equal to the expansion of !VAR!. Every absent path therefore rejected
REM itself. Give the variable a value that is neither d nor l instead, so
REM the comparison means what it reads as. (`if exist "path\"` is not the
REM way out: with a trailing backslash cmd answered yes for a destination
REM that had just been deleted.)
set "PUB_ATTRIBUTES="
set "PUB_SUBJECT=staged executable !LINK_OUTPUT!"
for %%I in ("!LINK_OUTPUT!") do set "PUB_ATTRIBUTES=%%~aI"
if not defined PUB_ATTRIBUTES set "PUB_ATTRIBUTES=absent"
if not "!PUB_ATTRIBUTES:d=!"=="!PUB_ATTRIBUTES!" goto invalid_link_artifact
if not "!PUB_ATTRIBUTES:l=!"=="!PUB_ATTRIBUTES!" goto invalid_link_artifact
set "PUB_ATTRIBUTES="
set "PUB_SUBJECT=staged debug symbols !LINK_PDB!"
for %%I in ("!LINK_PDB!") do set "PUB_ATTRIBUTES=%%~aI"
if not defined PUB_ATTRIBUTES set "PUB_ATTRIBUTES=absent"
if not "!PUB_ATTRIBUTES:d=!"=="!PUB_ATTRIBUTES!" goto invalid_link_artifact
if not "!PUB_ATTRIBUTES:l=!"=="!PUB_ATTRIBUTES!" goto invalid_link_artifact
set "PUB_ATTRIBUTES="
set "PUB_SUBJECT=destination executable !EXEFILE!"
for %%I in ("!EXEFILE!") do set "PUB_ATTRIBUTES=%%~aI"
if not defined PUB_ATTRIBUTES set "PUB_ATTRIBUTES=absent"
if not "!PUB_ATTRIBUTES:d=!"=="!PUB_ATTRIBUTES!" goto invalid_link_artifact
if not "!PUB_ATTRIBUTES:l=!"=="!PUB_ATTRIBUTES!" goto invalid_link_artifact
set "PUB_ATTRIBUTES="
set "PUB_SUBJECT=destination debug symbols !FINAL_PDB!"
for %%I in ("!FINAL_PDB!") do set "PUB_ATTRIBUTES=%%~aI"
if not defined PUB_ATTRIBUTES set "PUB_ATTRIBUTES=absent"
if not "!PUB_ATTRIBUTES:d=!"=="!PUB_ATTRIBUTES!" goto invalid_link_artifact
if not "!PUB_ATTRIBUTES:l=!"=="!PUB_ATTRIBUTES!" goto invalid_link_artifact
REM Publish the companion before its binary and restore it if either move
REM fails. A linker failure above never touches the prior binary or PDB.
set "HAD_PDB=0"
if exist "!FINAL_PDB!" (
    move /Y "!FINAL_PDB!" "!LINK_DIR!\.previous-pdb" >nul
    if errorlevel 1 (
        rmdir /s /q "!LINK_DIR!"
        echo ERROR: could not preserve prior debug symbols
        goto exit_1
    )
    set "HAD_PDB=1"
)
if exist "!LINK_PDB!" (
    move /Y "!LINK_PDB!" "!FINAL_PDB!" >nul
    if errorlevel 1 goto restore_link_pdb
)
move /Y "!LINK_OUTPUT!" "!EXEFILE!" >nul
if errorlevel 1 goto restore_link_pdb
REM nurl-cert still reads the object: --certify removes the directory itself.
if not defined CERT_OBJ rmdir /s /q "!LINK_DIR!"
goto link_published

:invalid_link_artifact
rmdir /s /q "!LINK_DIR!"
echo ERROR: executable and debug symbol paths must be regular files
echo ERROR: rejected !PUB_SUBJECT! ^(attributes "!PUB_ATTRIBUTES!"^)
exit /b 1

:restore_link_pdb
REM Recheck before DEL: unlike a file unlink, DEL on a directory removes
REM its contents. Preserve recovery state if a publication path changed.
set "PUB_ATTRIBUTES="
for %%I in ("!FINAL_PDB!") do set "PUB_ATTRIBUTES=%%~aI"
if not defined PUB_ATTRIBUTES set "PUB_ATTRIBUTES=absent"
if not "!PUB_ATTRIBUTES:d=!"=="!PUB_ATTRIBUTES!" goto unsafe_pdb_restore
if not "!PUB_ATTRIBUTES:l=!"=="!PUB_ATTRIBUTES!" goto unsafe_pdb_restore
if exist "!FINAL_PDB!" del /q "!FINAL_PDB!"
if "!HAD_PDB!"=="1" (
    move /Y "!LINK_DIR!\.previous-pdb" "!FINAL_PDB!" >nul
    if errorlevel 1 (
        echo ERROR: could not restore debug symbols; prior copy retained in !LINK_DIR!
        goto exit_1
    )
)
rmdir /s /q "!LINK_DIR!"
echo ERROR: could not publish executable and debug symbols
exit /b 1

:unsafe_pdb_restore
echo ERROR: debug symbol path changed type; recovery files retained in !LINK_DIR!
exit /b 1

:link_published
REM Copy SDL2.dll next to the produced exe so it runs without PATH tweaks.
if defined SDL2_BINDIR if exist "!SDL2_BINDIR!\SDL2.dll" (
    REM EXEDIR was captured before delayed expansion was enabled.
    if not exist "!EXEDIR!SDL2.dll" copy /Y "!SDL2_BINDIR!\SDL2.dll" "!EXEDIR!" >nul
)

echo.
echo Done: !EXEFILE!
if "!CERTIFY!"=="0" (
    endlocal
    goto :eof
)

call :find_nurl_cert
if errorlevel 1 (
    if defined CERT_OBJ rmdir /s /q "!LINK_DIR!"
    exit /b 1
)
echo Certifying: !OUTBASE!.cert
if defined CERT_OBJ (
    "!CERT_BIN!" certify "!SRCFILE!" --binary "!EXEFILE!" --llvm-ir "!LLFILE!" --obj "!CERT_OBJ!" --cc clang --cc-flags "!CERT_CC_FLAGS!" --out "!OUTBASE!.cert" --nurlc "!NURLC!"
) else (
    "!CERT_BIN!" certify "!SRCFILE!" --binary "!EXEFILE!" --out "!OUTBASE!.cert" --nurlc "!NURLC!"
)
set "CERT_RC=!errorlevel!"
if defined CERT_OBJ rmdir /s /q "!LINK_DIR!"
exit /b !CERT_RC!

REM The certificate tool (packages/nurl-cert), in CERT_BIN: %NURL_CERT%, else
REM this toolchain's own, else the one on PATH. NURL_FORMAL, the proof it
REM checks against, defaults to this toolchain's.
:find_nurl_cert
set "CERT_BIN=!NURL_CERT!"
if not defined CERT_BIN if exist "!SCRIPTDIR!build\nurl-cert.exe" set "CERT_BIN=!SCRIPTDIR!build\nurl-cert.exe"
if not defined CERT_BIN for %%I in (nurl-cert.exe) do set "CERT_BIN=%%~$PATH:I"
if not defined CERT_BIN (
    echo ERROR: nurl-cert not found ^(%%NURL_CERT%%, this toolchain's build\, or PATH^). 1>&2
    echo        In a source checkout, build it: tools\nurl-cert\build.bat 1>&2
    exit /b 1
)
if not defined NURL_FORMAL if exist "!SCRIPTDIR!formal\lakefile.toml" set "NURL_FORMAL=!SCRIPTDIR!formal"
REM A bundle names its compiler `clang`, and verify makes the object again with
REM the one it finds: let that be the clang this driver builds with, also when
REM another (Lean brings one) comes first on PATH.
if exist "C:\Program Files\LLVM\bin\clang.exe" set "PATH=C:\Program Files\LLVM\bin;!PATH!"
exit /b 0

:do_verify
REM The arguments go to a child through %*, whole, so none is parsed again.
setlocal EnableDelayedExpansion
call :find_nurl_cert
if errorlevel 1 exit /b 1
setlocal DisableDelayedExpansion
"%CERT_BIN%" %*
exit /b %ERRORLEVEL%

:show_version
set "SDIR=%~dp0"
setlocal EnableDelayedExpansion
if exist "!SDIR!build\nurlc.exe" (
    "!SDIR!build\nurlc.exe" --version
) else (
    nurlc.exe --version
)
exit /b !ERRORLEVEL!

:do_upgrade
set "SDIR=%~dp0"
shift
set "PKGARGS="
:collect_upgrade_args
if not "%~1"=="" (
    set PKGARGS=%PKGARGS% "%~1"
    shift
    goto collect_upgrade_args
)
if exist "%SDIR%bin\nurlpkg.bat" (
    "%SDIR%bin\nurlpkg.bat" self-update %PKGARGS%
) else if exist "%SDIR%build\nurlpkg.exe" (
    "%SDIR%build\nurlpkg.exe" self-update %PKGARGS%
) else (
    nurlpkg self-update %PKGARGS%
)
exit /b %ERRORLEVEL%

REM One name of NURL_EXTRA_OBJS, XOBJ (whole: XFULL), goes to EXTRA_OBJS; the first
REM that is no file is XGONE. XFLAG is the flag before it whose operand it is.
:extra_obj
if "%XFLAG%"=="-L" set "XOBJ=%XFULL%\."
if "%XFLAG%"=="-Xlinker" if exist "%XFULL%" set "XOBJ=%XFULL%"
if defined XFLAG goto extra_flag
REM (A directory of -L is relative to the caller too. The dot: a last \ would
REM take the quote after it.)
if "%XOBJ:~0,2%"=="-L" if not "%XOBJ:~2%"=="" for %%D in ("%XOBJ:~2%") do set "XOBJ=-L%%~fD\."
if "%XOBJ:~0,1%"=="-" goto extra_flag
if exist "%XFULL%" (
    set EXTRA_OBJS=%EXTRA_OBJS% "%XFULL%"
) else if not defined XGONE set "XGONE=%XOBJ%"
exit /b 0
:extra_flag
set EXTRA_OBJS=%EXTRA_OBJS% "%XOBJ%"
if defined XFLAG (
    set "XFLAG="
    exit /b 0
)
for %%F in (-L -l -Xlinker -u -z) do if "%XOBJ%"=="%%F" set "XFLAG=%%F"
exit /b 0

REM `exit /b 1` in a block inside another one loses its code under `cmd /c`
REM where the outer block goes on after it: the caller reads 0. So it is done here.
:exit_1
exit /b 1
