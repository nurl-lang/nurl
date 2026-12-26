### Fixed

- **Programs that released a value twice, or read one that was
  released, are refused.** Each could be written without `unsafe`; the type
  has no copy unless said otherwise.
  - A literal that is read where it stands, `( string_len . @ S { s 1 } t )`
    or `?? @ ?B { T @ B { o 1 } } { … }`, has taken what it names: reading `s`
    after it is an error, and a borrowed value with no copy cannot be named in
    it. This one took nothing but a `String` (AGORA-1906).
  - What a call lends through an arm of its argument,
    `: ?H k ( id ? c a ( mk ) )`, goes into no literal, and a second name of it
    to no function that keeps it; a name of a join that selected a borrowed
    parameter goes into no literal (AGORA-1906).
  - The payload of an option that a join or an `=` gave a borrowed parameter
    on some runs is lent on those runs (AGORA-1845).
  - A literal over a borrowed value, as an arm of an argument:
    `( use ? c @ B { p 1 } ( mk ) )`. Write
    `? c ( use @ B { p 1 } ) ( use ( mk ) )` (AGORA-1861).
  - The payload read by its number that a block ends in, `{ . q 1 }`, given
    away (AGORA-1897).
  - An element of a `Vec` that `vec_get` lent, given to a `sink` or a literal
    where the place left in the `Vec` would hold no value of its type: a
    `Vec`, or an enum whose first variant holds something that needs one. Take
    it out with `vec_remove` or `vec_pop`. Nor does a literal take an element
    of a `Vec` that its closure captured (AGORA-1903).
  - The payload of an enum that a match keeps in a temporary, given to a
    `sink` or a literal by a second name, or a part of it by any. Have the
    `??` answer the payload, and hand that on (AGORA-1904).
- **`^ ?? q { T a → a F → ( mk ) }` of an option that borrows a parameter on
  some runs released the caller's value.** The result answers per call now
  (AGORA-1845).
