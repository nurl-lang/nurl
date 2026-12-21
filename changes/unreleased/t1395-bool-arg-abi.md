### Fixed

- **A match on a `vec_get` result keeps the slots it reads** (AGORA-1395).
  The arm hands the runtime a condition, false when the payload stays in
  the Vec (`nurl_vec_slot_take_if`, `nurl_vec_slot_clear_if`). nurlc
  passed it as a bare `i1`, which defines only bit 0, and the runtime read
  an `int`: at -O0 on Windows the bytes above held part of a stack
  address, the condition read as true, and every element a lookup passed
  was emptied (its String read back empty, then was not freed). nurl-cert,
  built at -O0 by its tests, refused `--formal` after any option with a
  value, because std/args' option table had been emptied. The runtime now
  takes a `_Bool` and nurlc declares the parameter `i1 zeroext`, clang's
  own lowering of a C `bool`.
- **An FFI `b` parameter is declared `zeroext`**: a `b` is a C `bool`, and
  the declaration now says that the caller extends it to a whole byte. A
  `b` result stays a bare `i1`, so the caller masks it. A C function need
  not extend a returned `bool` past its low byte (AAPCS64 leaves the rest
  unspecified).
- **Reinstalling the toolchain over an earlier install replaces it**
  (AGORA-1395). `tools/install-toolchain.sh` and `.bat` copied the new
  `stdlib/` over the old one and kept an earlier bundled zig. A runtime
  object the new build did not produce (`runtime.mingw.o` from a build that
  had zig) stayed behind, and the driver linked it with the new compiler.
  Here that pairs the new `_Bool` slot helpers with the old `int` ones. The
  installers now stage `build/`, `stdlib/`, `docs/`, `zig/` and the driver
  in a scratch directory of their own. They swap them in by rename once every
  copy has succeeded and roll a failed swap back, so a failed install leaves
  the installed toolchain as it was. One install into a prefix runs at a
  time (`.install-lock`). `libexec/` is written after the swap, and its other
  files are kept.
  They replace or uninstall these entries only in a NURL prefix: one with the
  `.nurl-toolchain` marker, written before anything is published so an
  interrupted install is recognised on retry, or an earlier install's
  compiler beside its driver. They refuse a prefix that is the source tree,
  compared by directory identity, so a symlink or junction to it is refused
  too.
