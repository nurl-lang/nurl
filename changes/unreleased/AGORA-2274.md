### Changed

- **A value with no copy that is named in a literal argument moves into it where the literal's type
  has a destructor** (AGORA-2274). `( see @ U { l 2 } )` with `% Drop U` ran U's destructor and with
  it `l`'s, and `l` was read and released again after the call. `l` is moved now, and a later use of
  it is refused; a parameter that stays its caller's cannot be given so. To keep `l`, build the
  literal from a value of its own, or hand `see` what it reads. Nothing in this repository had to
  change.
- **A name that a literal argument names cannot be given a new value by a later argument of the
  call** (AGORA-2274). `( see @ P { l 2 } { = l ( text ) 1 } )` read in the literal what the
  assignment had released. It is refused, as an `inout` argument there always was. Assign before the
  call or after it, or make the literal of a value of its own. Nothing in this repository had to
  change.

### Fixed

- **Safe code that used a value after it was released, or released it twice, or never**
  (AGORA-2274), for values with a destructor, a `T_drop` hook or a buffer:
  - an option around a parameter on one arm of a `?`, a block's option given to a `sink`, and an
    option matched out of a choice whose arm hands the parameter back;
  - a struct handed back that shows an `inout` parameter beside a value of its own: what it shows is
    a copy now;
  - a field taken out of a value, `^ . a k`, `( eat . a k )`, `. ( mj ) k`: the field's `T_drop` ran
    again on zeros;
  - a literal argument that names a value, or a block that ends in one, where a later argument
    or the call panics under `recover`; a field or a payload made before a later one that panics;
  - a literal of a type with a destructor whose parts are literals or names;
  - what an arm bound, where the arm's value came by a name that ended in a loop or a block, a
    field, or a match in the arm.

  Refused: what a call lends out of a local of a block in a block, chosen by an arm and handed
  back, `^ ( id { : H z { : H y ( mk ) y } ? c z z } )`; a closure that gives its parameter away by another name of it, or to a function that is
  defined below the closure.

  The message that a function hands back what a call may lend out of a local names the local. Of
  one chosen by an arm it said `'the'`.

### Performance

- The compiler prints the type of a value without a copy of it, and the index of its own literals
  takes half the memory: up to 7 % less peak memory, and up to 0.35 % less work.
