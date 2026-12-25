### Fixed

- **A second name of a raw string ends with the text** (AGORA-1771). After
  ``: ~ s x `a` `` a name `: s y x`, a struct, a `Vec` or a closure that holds
  `x` could be read after `` = x `b` ``, and freed memory was read. Each is
  refused, as it was where the text came from a call. Read the view before the
  change, or make the name a copy: `: ~ s y x`. A function that hands back a
  second name of its `sink s` parameter, or a join of one (`: s y x
  ^ ? c y `z``), a local's too, gave its caller a freed text: the text leaves
  with that name now, as it does with its own.
