### Added

- **formal: phase-B model of `PFile`'s positional I/O loops (B19, `formal/B/PFile.lean`)**. `stdlib/std/pfile.nu`'s `nurl_pread` / `nurl_pwrite` loops, run through a raw data pointer against any kernel that answers at most the count asked, with any bytes. Proven:
  - The read loop never stores outside its range, which fits the buffer. It answers a count within the request, with exactly that prefix written and nothing else changed (`B.PF.rdLoop_ok`, `B.PF.readAt_ok`, `B.PF.readVecAt_ok`).
  - After `vec_reserve`'s room, `pfile_read_vec_into` writes only into the spare capacity. Its `vec_set_len` commits a length within the capacity at which every cell below holds a byte, so no uninitialised cell becomes an element (`B.PF.readVecInto_ok`).
  - The write loop hands the kernel only ranges inside its slice, and it stops (`B.PF.wrLoop_ok`).
  - The reads that call the kernel once and commit with `vec_set_len` meet the same: `file_read_chunk`, `tcp_read_chunk`, `tcp_read_into`, `udp_recv`, `udp_recv_from` and `__udp_recv_into_raw` (`B.PF.once_ok`).
