### Performance

- SHA-512 of long messages is 5 to 10 % faster and 2 KiB smaller: the schedules
  of four blocks are worked out in short loops, with AVX-512 where the CPU has
  it (AGORA-2003).
- `inflate` is 5 % faster.
