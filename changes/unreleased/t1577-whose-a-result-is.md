### Fixed

- **What a function hands back does not depend on how the return is written**
  (AGORA-1577, AGORA-1455, AGORA-1494, AGORA-1502, AGORA-1505, AGORA-1603, AGORA-1611, AGORA-1692). Whether a result
  is lent or the caller's own was decided by the ownership check and again by code
  generation, which disagreed. In safe code:
  - a part of a parameter handed back through another call was released by the
    caller, and its owner read it after: `: Bx b p  ^ ( id . b v )`; so was a
    field with no copy through a block, `^ { . h f }`;
  - a value out of a nested block that a function falls off with was released
    first: `@ f b c → String { ? c { { : String a ( mk ) a } } { ( mk ) } }`;
  - a `: ~` name pointed elsewhere handed over what it had held first, or leaked
    it: `= w . z ff  ^ w`, and `: ~ String r l  ? c { = r a } {}  ^ r`;
  - a part of a parameter that the function hands to a `sink` on another path was
    released on the way out: `? z { ( eat r ) ^ ( mk ) } {}  ^ ? c . r s ( mk )`;
  - a copy of a borrowed struct, given a part of its own, was freed twice or
    leaked: `: ~ Rec r p  = . r name ( mk )  : Rec q r  ^ q`;
  - a literal with a value of its own beside a second name of a parameter
    leaked, `: V r p  ^ @ P { r ( mk ) }`, and one whose fields named one value
    twice released it twice, `^ @ Q { p r ( mk ) }`: the later field is a copy;
  - a function that hands back a literal, or a named value of its own, on one path
    and what a call lends on another leaked the first:
    `? c { ^ @ R { ( mk ) } } {}  ^ ( id a )`;
  - a value with no copy, handed back under a name that `=` had pointed at a
    parameter, was released by the caller and by its owner:
    `: ~ N w ( mk )  ? c { = w p } {}  ^ w`;
  - a `: ~` name that held a local's value or a part of one on some runs and a
    parameter on others was whatever the last `=` in the text made it
    (AGORA-1603): `: ~ String m . w s  ? c { = m t } {}  ^ m`.
- **What an `inout` parameter holds stays its caller's** (AGORA-1530). For a type
  that has no copy, a second name of the parameter, `: H y a` or `= z a`, took the
  caller's value over, and `^ ( id a )`, `^ ? c y ( mk )` or `= a ( mk )  ^ a` said
  that the result was the caller's own: the value was released twice.
- **A value taken out of an `inout` field is its taker's, once** (AGORA-1767).
  `@ get inout W w → ?H { : ?H o . w o  = . w o @ ?H { F }  ^ o }`, for a type
  with a destructor: what `get` handed back was never released, or released twice,
  by how the caller used it.
- **A name of a parameter that a closure gave a new value** and that is handed back
  is told per call (AGORA-1777): `: ~ String r x  : ( @ v ) q \ → v { = r ( mk ) }
  ( q )  ^ r` leaked the new value.
- **A program with a type of its own called `String` or `Box` is checked**
  (AGORA-1740), and so is one that reads a slice's `ptr`. The ownership check took
  such a type for the library's, could not read its fields, gave the whole module
  up, and what it had not judged was compiled: a use after a move or after a
  release anywhere in it was not found. A module that the check cannot read is an
  error now.
- **A lend is not silently a copy** (AGORA-1577). `: Bx b p  ^ . b v`,
  `^ ? c ( id b ) y`, `: String s ( vec_at [String] v 0 )  ^ s` and their like
  handed back a copy where `^ . p v` lends, so what the caller changed through
  the result was lost, and a lookup cost the size of what it found.
- **A value nobody takes is released** (AGORA-1577): the last value of an arm of
  a `?` that has none, `? c { ( mk ) } { ( log ) }`, and of a bare block,
  `{ ( mk ) }`, leaked.
- **A local that has no copy, handed back through a `?` and a call, is refused**
  (AGORA-1577), as it is without the `?`: `^ ( id ? c a ( mk ) )` ran `a`'s
  destructor and gave it to the caller.

### Changed

- **More of what is only lent can be handed back of a type that has no copy**
  (AGORA-1577): `: H b . p h  ^ ? c b y`, `: H y ( id a )  ^ y`, `^ ( pick c y z )`
  with `y` a second name, and a payload through a call or a join. They were
  refused as if a copy were needed.
- **What a call lends out of a parameter that the function takes over on another
  path is handed back as a copy** (AGORA-1577), as any other part of such a
  parameter is: `? z { ( eat p ) … } {}  ^ ( vec_at [String] p 0 )`. It was
  refused ("hands back what a call lends out of a parameter it takes over on
  another path"), in some spellings only. A value with no copy is refused still.

### Added

- **`tools/fuzz/handback.py`**: 30502 functions that hand a value back, in 53
  ways, in a literal or under a name given others, of eight types, one of which
  cannot be copied, each pushed into by its caller. Before this change more than
  4,500 of the first 20,963 used freed memory, leaked, copied what they should
  lend, or were refused.

### Changed

- **Less code for what is settled when the module is written** (AGORA-1577). A copy
  whose condition is false on every path, because each arm of a join owns its value or
  because a rule before it made the copy, is not in the module any more; the same for
  an option and a result, whose copy is one call now.
