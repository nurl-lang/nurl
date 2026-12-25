### Fixed

- **A name given the result of a call that lends on some calls owns it on the
  others** (AGORA-1834). `: ~ ( Vec String ) v p  = v ( pick c p )  ^ ( vec_at [String] v 0 )`,
  `pick` handing back `p` or a Vec of its own: on the calls that made a Vec the
  function released it and handed its element back uncopied, a use after free.
  An assignment leaves in the name what a binding of the same call leaves.
