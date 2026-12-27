### Fixed

- **A module with an enum whose variants have payloads can be imported under an
  alias** (AGORA-1779). `` $ `lib.nu` g `` over `: | Num { NI i NF f }` said "unknown
  type 'g__i'": every word of the enum's body was taken for a variant and renamed in
  the module, a library type (`JS String`) too. The body is read now as the enum is.
  The same for the type of a global, `: ~ String gs 0`, and for a trait bound.

### Changed

- **An import's alias renames the module's globals of every type** (AGORA-1779), not
  only those of a base type: `: ~ String gs 0` is `g::gs`. It kept its bare name, or
  broke the module. Migration: write the alias before the name of such a global.
