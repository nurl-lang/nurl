### Added

- **The toolchain comes with `nurl-cert`** (AGORA-1388). The release archives carry it and the proof's sources (`<prefix>/formal`), so `install.sh`, `install.ps1` and `nurl upgrade` deliver it, and `nurl --certify prog.nu` and `nurl verify prog.cert` work right after an install. Lean itself is not in the archive; where it is missing, `nurl-cert` says how to get it. On Windows, a `nurl-cert` that `nurlpkg install` once put in place is found before the toolchain's, and the installer of v0.105.0 and older leaves it there: delete `%USERPROFILE%\.nurl\bin\nurl-cert.exe` after upgrading from one of them.
- **`nurl --certify` and `nurl verify` on Windows** (AGORA-1388). `nurl.bat` knew neither. A certificate of a program built with clang is bound to its binary there, too: the object no longer carries the time it was made.
- **The Windows archive has `nurlfmt`** (AGORA-1388), as the others do.

### Fixed

- **`install.ps1` and `nurl upgrade` on Windows take seconds, not minutes** (AGORA-1388). Unpacking the 20 000 files went through `Expand-Archive`, and the download redrew a progress bar for every buffer: 10 min 44 s on a busy laptop, 31 s now. The archive is unpacked beside the installed toolchain and checked before anything is replaced, so a full disk or a closed window leaves the old one working. `$env:NURL_INSTALL_BASE` names a mirror, as in `install.sh`.
