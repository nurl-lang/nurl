### Fixed

- **A closure whose body falls off with a `?` or `??` hands back a value of its
  own** (AGORA-1673). `\ b k → String { : String a ( mk ) ? k a ( mk ) }` released
  `a` and gave its caller the released String; the same went for a Vec, an option
  and a struct, and for a function that ends so with a slice. With `^` before the
  join it was right. Of 4 648 generated bodies 709 read freed memory; 42 do now,
  all of them slices named at the end of a block in an arm (AGORA-1659).
