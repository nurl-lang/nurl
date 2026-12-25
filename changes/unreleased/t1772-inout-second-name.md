### Fixed

- **Breaking: a `: ~` second name of a plain struct is no owner to give a new
  value through** (AGORA-1772). `: ~ Mm h m  ( set h )`, `set` replacing a
  field of its `inout` parameter, released the old field, which `m` released
  again. It is refused, as it was for a copy of a parameter or of a field.
  Give `h` a value of its own, `: ~ Mm h ( mem_dup m )`, or hand `m` itself
  over. A value with a `% Drop` of its own still moves to the second name.
