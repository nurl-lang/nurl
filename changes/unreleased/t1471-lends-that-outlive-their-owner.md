### Fixed

- **A borrowed value given to what outlives its owner is copied where its type
  can be copied, whatever way it was borrowed** (AGORA-1471); one that cannot
  is refused, as before. These compiled in safe code and read or released freed
  memory, or leaked:
  - a payload of an element, `?? ( vec_at v 0 ) { Node t → { ^ t } … }`, and a
    field of a loop's element or of what a call lends, `^ . ( vec_at v 0 ) f`,
    handed back out of the function whose value the Vec is;
  - `= out s` in a block, a loop or an arm, where `s` is an element, a payload,
    a field or what a call lends out of one, and its owner ends before `out`;
  - an `inout` parameter given what a call makes of it, `?? ( step c ) { T n →
    { = c n } … }`: its value was released before `n`, which may be that very
    value, was read;
  - any of those under a name that hides its owner's, another binding's or a
    parameter's, `: String s ( vec_at [String] s 0 )`;
  - a binding that holds a borrowed value on one path and one of its own on
    another, given to a `sink`, stored or returned;
  - in a closure's body, a field of a capture, or one of two captures, under a
    name and given to a `sink`: `: String s . b s ( eat s )`,
    `: String s ? c x z ( eat s )`;
  - an option parameter handed back inside an option, `^ @ ??T { T o }`;
  - a `vec_get` payload of a type with padding, `{ b ok String s }`, given to a
    `sink`: the Vec released it a second time.

  The payload of a captured enum given to a `sink` by a returned closure was
  copied twice, and one copy leaked.

  A field read straight out of a call's result, `. ( f w ) s`, leaked where it
  was stored in a field, put in a returned literal, or read out of a struct with
  a `% Drop` of its own and handed back, assigned or given to a `sink`
  (AGORA-1456).

  Programs of these forms that were refused for a borrow the compiler could not
  explain now compile too. `tools/fuzz/lend_forms.py` builds 20,175 ways to
  borrow a value and take it on, and CI holds each of them clean under the
  sanitizers or refused, except the forms of the two known issues below, each
  listed by name: 121 of the first and 224 of the second.
  One form is newly refused: an option lent by a call given a call's lend, `??
  ( wrap ( vec_at v 0 ) ) { T o → … }`, handed to a `sink` by its name, as a
  value of any other type was. Hand it `( mem_dup o )`.

- **An error in one function says nothing of another's** (AGORA-1471). After a
  declaration with an operand missing, an error further down could name that
  operator, or say that a binding of a different function had swallowed its
  statement.

### Known issues

- A parameter given a second name and then stored, `: String t p` and
  `( vec_push v t )` with `p` a parameter, is released twice or leaks in some
  forms (AGORA-1473). Declare `p` as `sink`, or store `( mem_dup p )`.
- A struct with a field that is an option of an option, `? ?String`, never
  releases that field, and one read out of it and kept can be read after it was
  freed (AGORA-1493). Put the inner option in a field of a struct,
  `: Held { ?String v }`, and make the field a `?Held`.
