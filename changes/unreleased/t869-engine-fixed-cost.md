### Performance

- **nurlc: the engine's fixed cost per compile is cut** (AGORA-869).
  - A declared summary (`eng_prims`, 129 of them) is read on the engine's first question about that function, not all of them up front. The first pass notes only which entry declares each name.
  - The sequence memo comes zeroed from the allocator (`nurl_zalloc`) instead of being cleared with a `memset`.
  - Together these save about 0.5 M instructions on every compile: a program that imports only `mem.nu` drops from 38.2 M to 37.7 M.

  The whole branch against main (2bd2ce3), in compile instructions:

  | program | change |
  |---|---|
  | `mem.nu` only | +1.6% |
  | a HashMap/Deque program | +0.2% |
  | `clone_basic` | −2.5% |
  | `net_socket` | −1.8% |
  | `tls_pq_certificate` | −1.5% |
  | `pkg_install_e2e` | −1.7% |
  | the self-compile | 26.94 G → 26.09 G, peak RSS unchanged (187 MB) |

  The stdlib-heavy compiles peak 2–3 MB higher (about 4%), for the engine's IR kept to the module's end.
