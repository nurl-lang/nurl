### Security

- **A package's own `stdlib/` is no longer the library** (AGORA-1050).
  - **The hole.** nurlc tried a `stdlib/…` import in the working directory before `$NURL_STDLIB`, and it trusted the working directory's `stdlib/` as the library whenever that directory held `core/vec.nu`. Every build compiles from the package's root, so a package that shipped a `stdlib/` of its own could:
    - replace any library function, for itself and for its dependencies;
    - with a `stdlib/core/vec.nu` there, also run raw memory that no ownership rule checked and `--unsafe-report` did not list.
  - **The fix: one selected library.** The library is `stdlib/` under `$NURL_STDLIB`, or under the working directory only when `$NURL_STDLIB` is not set.
    - A `stdlib/…` import (also written `./stdlib/…`, or `stdlib\…` on Windows) resolves there and nowhere else: not beside the importer, not in the working directory.
    - A miss is an error naming the library's path. It never falls back to another file.
    - Only that tree is trusted, and a build-time FFI sentinel (`stdlib/runtime.<lib>`) counts only there.
    - Under `--emit-core`, `--list-sources` and `--unsafe-report`, a file outside the library whose name would read `stdlib/…` stops the compile.
  - **Test.** `compiler/tests/lib_root.sh` builds from the root of a package that holds poisoned `stdlib/core/vec.nu` and `stdlib/core/string.nu`. It passes on Linux and on Windows.

### Changed

- **`nurl.sh` and `nurl.bat` set `NURL_STDLIB` to their own toolchain** (AGORA-1050). They used to keep any `NURL_STDLIB` already set: nurl.sh did not set it at all, and nurl.bat only when unset.
  - A driver links its own `stdlib/runtime.o`, so its library is now its own `stdlib/`, whatever a user-wide `NURL_STDLIB` names.
  - `build.sh`, `build.bat` and `tools/nurlpkg/build.bat` set it to the checkout, and `wasmnurl.sh` hands it to the guest when run outside the checkout's root.
  - Calling `nurlc` directly still honours `NURL_STDLIB`, so the installed shims are unchanged.
  - **Migration:** to compile against another library, call that toolchain's driver, or run `nurlc` with `NURL_STDLIB` naming it.
  - A program that kept a `stdlib/` of its own and imported it as `stdlib/…` must import it by another name, for example `lib/…`.
- **A missing `stdlib/…` import has its own message**: "no such file in the library", naming where the library was looked for.
