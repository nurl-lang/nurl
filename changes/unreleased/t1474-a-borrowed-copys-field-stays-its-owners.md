### Security

- **A binding read out of a borrowed copy's field no longer takes what the
  copy's owner still holds** (AGORA-1474). `: ~ P b p  : ~ String v . b a
  = . b a new  = v other`, `p` a parameter, released `p`'s own text, and the
  caller read freed memory.

### Fixed

- A field of a plain copy of a parameter may be given a new value while a
  binding reads the old one (AGORA-1474): `: ~ P b p  : String r . b a
  = . b a new` was refused, for `r` was taken to own what `p` still holds.
