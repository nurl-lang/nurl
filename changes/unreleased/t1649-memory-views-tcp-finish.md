### Added

- **`tcp_finish`** (`stdlib/std/net.nu`): says that no more bytes follow on a
  connection and goes on reading, so a proxy can pass on the end of one
  direction. `tcb_finish`, `tstack_finish` and `sock_finish`
  (`stdlib/net/`) do the same in NURL's own TCP stack, where a close ends
  both directions and answers later data with a reset; in the unikernel
  `tcp_finish` is theirs (AGORA-1649).
- **Runtime primitives for programs that make code or lay out an address
  space** (x86-64 Linux; elsewhere they answer that they are not there):
  `nurl_code_arena`, one memory mapped writable and executable at two
  addresses; `nurl_vmem_shared`, `nurl_vmem_map` and `nurl_vmem_protect`,
  memory shown at several addresses of a reservation; and
  `nurl_guard_code_add_ctx`, a fault that tells its stub the instruction, the
  address and whether it was a write (AGORA-1649).
- **`tools/link_deps.sh`** links a package's path dependencies, theirs
  included, into its `deps/`, for scripts that build it from the checkout
  (AGORA-1649).

### Fixed

- **`path_within`** (`stdlib/std/path.nu`) took a file whose name goes on with
  a backslash where the root's name ends, `www\x` beside `www`, for one below
  that root on systems where `\` is a character like any other. `serve_static`
  asks it about links (AGORA-1649).
