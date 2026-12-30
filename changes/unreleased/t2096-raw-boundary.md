### Fixed

- **Three ways round the raw boundary in checked code are closed**
  (AGORA-2096):
  - a field of a `raw` struct was changed by a library function that a list of
    names did not have (`vec_put`, `vec_truncate`, `slice_put`), or through an
    element or a Slice of it. What a function changes is asked of its body now;
  - a raw pointer became a raw string, which checked code reads, with no cast;
  - `mmio_write64` wrote to any address.

  In this repository checked code wrote the words of a recorded GPU launch,
  addresses among them, and a device register of the unikernel.
