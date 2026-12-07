### Performance

- **nurlc: the engine reads the sink and consume answer lists in one pass** (AGORA-869). `__eng_answer_list` took each word off the front of the list by copying the rest, so reading the list was quadratic in its length: about 400 M instructions of a 7.6 G compile of `compiler/tests/pkg_install_e2e.nu`. It now reads with a cursor, as the walk reads the same lists, and copies each word once. The answers are unchanged.

  Measured against main (2bd2ce3), in compile instructions:

  | program | change |
  |---|---|
  | `pkg_install_e2e` | 7.57 G → 7.44 G (−1.7%) |
  | `tls_pq_certificate` | 4.50 G → 4.43 G (−1.5%) |
  | `net_socket` | 862 M → 847 M (−1.7%) |
  | `clone_basic` | 248 M → 242 M (−2.4%) |

- **stdlib: `raw_block`'s null check, in a smaller body.** The check now tests `malloc`'s pointer before the `RawBlock` is built, with no local for the size. That saves 0.4 M instructions on the compile of every program that imports `mem.nu`. A HashMap/Deque program's run is 0.5% fewer instructions. `bench/nbody.nu` is unchanged.
