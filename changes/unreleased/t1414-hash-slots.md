### Performance

- **HashMap and Set find a key in a few steps, whatever the keys have in
  common** (AGORA-1414). Both now take their slots from one module,
  stdlib/std/slots.nu: the key's home slot first, then groups of eight slots
  whose state bytes are compared at once, a step apart that comes from the
  whole hash. Integer keys that share their low bits (ids shifted left,
  addresses, multiples of 4096) no longer pile up behind one another, and
  filling a table from another table's order takes linear time. Lookups of
  20 000 scattered integer keys take about a third less time. Entries are
  walked in another order than before; the order was never specified. Where a
  program's output depends on it, use an `OrdMap` or a `Dict`, or sort the keys.

### Fixed

- **A Set whose elements come and go keeps its capacity** (AGORA-1414).
  `set_add` doubled the table whenever removed elements' slots had used it
  up, so a set of ten live elements reached a capacity of 1 048 576 after a
  million add and remove pairs. It now rebuilds at the same size when the live
  elements fit, as HashMap does.
