### Added

- `stdlib/std/soa.nu`: `( Soa P )`, a list of records kept field by field. Each
  field of `P` has a column, which is an ordinary slice: a loop over two fields
  of eight reads a quarter of the memory. `soa_push`, `soa_at` and `soa_put` take
  and give whole records; a `SoaMaker` builds a long list twice as fast (AGORA-2003).
- `( mem_field [P] f )`, the number of a field, a constant; and
  `mem_field_bits`, `mem_with_field_bits`, `mem_zero_fields` and
  `mem_field_kinds`, with which a container of records of numbers is written
  once for every such record, in safe code.

### Performance

- A `simd` function with a loop over slices loses its bounds checks where the
  loop runs up to the shorter of two, and is vectorised where it reads one slice
  only if a test of another holds. A filter over two columns takes a quarter of
  the time it took.
- A program on glibc that builds and drops buffers in a loop keeps their memory
  from one round to the next, up to 128 MiB: glibc gave it back each time, and
  every page of it was bought again. A loop that builds eight columns of a million
  numbers takes half of the time. What a program takes at its highest is the same. So does one
  that makes its buffers fit before it drops them.
