### Performance

- **A 64-bit variable that a mask keeps below 2^32 is computed in 32 bits**
  (AGORA-1701): `= state & + * state a c 0xffffffff`, as in a random number
  generator or a hash. LLVM did not find out that the upper half is empty, and ran
  the steps of an unrolled loop one after another. `prefix_scan` takes 10.6 ms
  instead of 24.4, `packet_classifier` 51.9 instead of 61.1; nothing changes in
  the source, and a compile costs the same.
