### Added

- **libc's `puts` is a proved primitive** (AGORA-1187). It writes the text's bytes and a newline on stdout, as `nurl_println` does (`B.puts_refines`, the same model). nurl-cert and C.Elab translate the call; C.Elab has a family of its own for it.
