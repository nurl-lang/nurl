### Performance

- **nurlc: a compile's peak memory is lower than before the engine decided** (AGORA-1150).
  With the ownership engine deciding (AGORA-877), the stdlib-heavy compiles had peaked 2–3 MB higher. Six changes bring them under main's peak:
  - **Smaller symbol-table buckets.** A symbol table starts with 256 buckets, not 4096. It is rehashed to four times as many once it holds twice as many entries as buckets, as before. Each table zeroed 16 KB it mostly never used, and a compile makes about 80 tables.
  - **Four-byte intern slots.** The interned strings' index holds four bytes a slot, not eight. A slot is the chunk's place in a list of chunk addresses and the string's offset in that chunk. That index is the interner's largest part at a compile's peak, and every page of it is touched.
  - **Walk state released before the module's end.** The address-origin graph and about 60 tables that only the walk reads are released before the engine runs over the module (`walk_release`). That end is where a compile holds the most, with the module's whole IR in the buffer. What it allocates now reuses that memory.
  - **Bounded binding marks.** A binding's `__cv` mark in the symbol table names its builder by nesting level, not by the function's serial. The marks are now a few hundred numbers the whole compile shares; before, every binding made one more interned string that lived for the whole compile (about 12,000 in `pkg_install_e2e`).
  - **Packed engine IR and provenance records.** The engine keeps each function's header words packed two to a slot, like its IR. The raw-provenance records are 4-byte words.
  - **Exact vector growth.** A vector asked for more than twice its room gets exactly that, not the next doubling.

  The branch as a whole against main (2bd2ce3):

  | program | compile instructions | peak RSS |
  |---|---|---|
  | `mem.nu` only | −2.6% | 13.1 → 13.0 MB |
  | a HashMap/Deque program | −1.4% | 13.1 → 13.1 MB |
  | `clone_basic` | −3.3% | 13.1 → 13.1 MB |
  | `container_destructor_reenters` | 0.0% | 13.1 → 13.1 MB |
  | `net_socket` | −2.6% | 16.2 → 15.6 MB |
  | `tls_pq_certificate` | −1.9% | 46.7 → 44.8 MB |
  | `pkg_install_e2e` | −2.3% | 64.1 → 63.2 MB |
  | the self-compile | 26.94 G → 26.12 G (−3.0%) | 186.7 → 176.6 MB |

  The binary is about 400 KB larger, and more of it now runs, so file-backed pages add about 0.9 MB on every compile. The figures above include them.
