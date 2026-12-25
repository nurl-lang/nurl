### Fixed

- **A returned enum variant owns all of its payloads, or lends all of them**
  (AGORA-1707). `^ @ E { Two ( id p ) ( mk ) }`, with one payload lent and one its own,
  leaked its own: the lent one is copied now, as a struct's field is.
- **A returned variant around a parameter with no copy frees its box** (AGORA-1805).
  `@ q K h → U { ^ @ U { One h } }`, K with a `% Drop`, takes `h` over: a variant keeps
  a struct in a block of its own, and a lend of it left that block to nobody. A part of
  a parameter (`^ @ U { One . x k }`) is refused.
- **A copy a call makes of what it lends is released where the result has no name**
  (AGORA-1708): `( show ( f x ( mk ) ) )`, `f` handing back a part of `x` beside its
  other argument.
- **A literal argument over a local struct, handed back by the callee, is released**
  (AGORA-1809): `: S s ( keep @ S { c 1 } )`. So is an option or a result literal that
  the call did not hand back, and a literal inside a block in such an argument is not
  released twice any more.
- **A temporary that a call may hand back is released on the runs it does not, also
  where the result's error is an `s`** (AGORA-1695): `!String s`, `!Held s`.
- **A field of a call's result goes once to a function declared further down**
  (AGORA-1531): `( late . ( mkb ) f )`. An option, and any field of a struct with a
  `% Drop`, was taken out of the result and copied besides. A function that keeps such
  a field was given a copy too, wherever it is declared.
- **A container keeps what a call lent out of it on some runs** (AGORA-1807,
  AGORA-1510). `: ?K o ( pick v c )  : K y ?? o { T e → e F → ( mk ) }`, K with a
  `% Drop`, made `v` forget its elements; where the call lends out of an option, or two
  options' payloads meet in one join, the wrong one was released, or none.
- **What a call lends through several names of its own is copied out of a temporary**:
  with `@ part S m → String { : S q m : String z . q c ^ z }`, `( part @ S { ( mk ) 1 } )`
  read freed memory.
- **A temporary that a call's result views is released wherever that result goes**
  (AGORA-1833): `?? ( f ( mk ) ) { … }`, `( f ( mk ) )` as a statement, at the end of a
  block or of an arm, or handed on out of one.
- **A parameter with no copy in a literal argument is released once** (AGORA-1831):
  `( look @ W { p 1 } )`, p with a `% Drop`. Where `look` only reads the literal, p stays
  the caller's; its temporary leaked. A variant's literal that the callee hands back,
  `( same @ U { One p } )`, takes p over, and `( look @ V { Bk @ B { l 1 } } )` releases
  the variant's box only: both were released twice.
- **A returned variant out of a block or a join's arm** (AGORA-1805), `^ { @ U { One p } }`
  and `^ ?? o { T x → @ U { One p } … }`, takes its parameter over as one without the
  block does: it leaked its box, or was released twice.
- **The payload of an option that a call lends on some runs is refused by a taker also
  where the option has no name** (AGORA-1832): `?? ( pick w c ) { T e → ( eat e ) … }`,
  or a name for a join of it pushed, stored or put in a literal, released `w`'s value twice.
