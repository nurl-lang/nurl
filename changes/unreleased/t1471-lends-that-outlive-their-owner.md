### Fixed

- **A borrowed value given to what outlives its owner is copied where its type
  can be copied, however it was borrowed** (AGORA-1471), but for the forms under
  Known issues; one that cannot is refused, as before. These compiled in safe
  code and read or released freed memory, or leaked:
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
  sanitizers or refused, except the forms of the known issue below, each
  listed by name.
  One form is newly refused: an option lent by a call given a call's lend, `??
  ( wrap ( vec_at v 0 ) ) { T o → … }`, handed to a `sink` by its name, as a
  value of any other type was. Hand it `( mem_dup o )`.

- **An option or a result assigned a join of names borrows what it picked**
  (AGORA-1521). `= a ? c q o` and `= a { ( same o ) }` left `a` and the binding
  picked both releasing the value. `: ?String a { : ?String z …  ( pick z o ) }`
  is copied where the call picks the block's own `z`; it was refused.

- **What a function hands back is its own value or a copy in the forms below**
  (AGORA-1456). These read freed memory in safe code, or leaked, and now hand
  back the value or a copy:
  - a returned literal whose field is a block or a join over a local or a field
    of one: `^ @ B { { a } 1 }`, `^ @ B { ? c a b 1 }`, `^ @ B { ? c . w s . w s
    1 }`;
  - an element of an owned slice, straight, by name, in a literal, through a
    join, or given to a binding that outlives the slice: `: [ String v [ String
    | ( mk ) ] ^ . v k`;
  - a binding of a join of fields, and a second name of one: `: String x ? c .
    w s . u s  ^ x`;
  - `^ ? c p a`, `p` a parameter and `a` a local: the copy of `p` and the value
    of `a` both leaked, since the caller was told it was lent `p`;
  - a `: ~` binding given a field on one path, `: ~ String m ( mk )  ? c { = m .
    p s } {}  ^ m`: on the other, `m`'s own value was released under the caller.

  `= s { : B w ( mk ) . w f }`, whose block ends before `s`, left `s` reading
  what `w` released; the field moves out of `w`, as it does in `: String s { … }`.

- **The owner of what a call lent keeps it when a copy is pushed** (AGORA-1521).
  `: String a ( same o )  ( vec_push v a )` gave the Vec a copy and dropped `o`
  from its scope: `o`'s value leaked. So did `: String x a` given to a `sink`
  or pushed, on the runs `a` was not `o`'s; on the others `o`'s value was
  released under it.

- **What a `: ~` cursor hands on is the value it holds** (AGORA-1521; AGORA-1508,
  under Known issues, is left). `: ~ String a o` given another value by `=`, on
  some path or in some round of a loop, and then passed to a `sink`, pushed,
  stored in a field, put in a literal or given a second name (`: String w a`): it
  hands on the value where it owns it, and a copy where it borrows one. `o` keeps its value. The compiler asked
  whether `o` still owned a value, not whether `a` still held it: `( eat a )`
  released `o`'s value under it, `= a ( id q )` and `( vec_push v a )` gave away
  `q`'s, and after `= a ( mk )` the value `o` went on owning leaked. `= x b` of a
  binding `b` that a call lent an inner owner's value on some runs leaked that
  owner's value on the others.

- **A struct with a field `? ?String` is an owner** (AGORA-1493), and so is one
  with a result in place of either option: it is released once, copied by
  `mem_dup`, and what is read out of it is copied where it outlives it. It was
  never released, and `mem_dup` refused it. A field that is an option, put in a
  returned literal or the value of an arm that ends with its struct, moves out of
  the struct: what else the struct held leaked.

- **A result is an owner to the checker where either side is** (AGORA-1522).
  `?? . w q { T a → { ^ a } … }` with a field `?!H N q` neither side of which can
  be copied handed back what `w` released on the way out; it is refused, as the
  same with `?H` was.

- **An error in one function says nothing of another's** (AGORA-1471). After a
  declaration with an operand missing, an error further down could name that
  operator, or say that a binding of a different function had swallowed its
  statement.

### Known issues

- Forms of the above that still release a value twice, or read it after its
  release, are listed in `docs/LIMITATIONS.md`, each with what to write until it
  is fixed: a cursor over one binding given to another that outlives it
  (AGORA-1488), a returned literal with a closure beside a borrowed `String`
  (AGORA-1494), a binding that an `=` gave an element of a `Vec` on some paths
  and that is then handed to a `sink` (AGORA-1508), and a part of a value that a
  join picks, handed to a `sink` or given to an outer binding (AGORA-1547). In
  each of them a copy, `( mem_dup x )`, is right.

- A parameter given a second name and then stored, `: String t p` and
  `( vec_push v t )` with `p` a parameter, is released twice or leaks in some
  forms (AGORA-1473). Declare `p` as `sink`, or store `( mem_dup p )`.
