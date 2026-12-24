### Changed

- **Breaking: `. xs 0` and `. xs 1` on a slice read the element**
  (AGORA-1379), checked against the length, as `. xs k` and the store
  `= . xs 1 v` do. They read the data pointer and the length.
  Migration: `. xs 0` becomes `. xs ptr`, `. xs 1` becomes `. xs length`.
  **On a slice of integers no message points to it**: `: i n . xs 1` on a
  `[i` compiles as before, and `n` is the second element now, not the
  length. Search for `. xs 1`.
- **Breaking: a member read by number is for tuples of the language**
  (AGORA-1379): `. o 0` and `. o 1` of an option or a result stay. On a
  struct, a closure, an enum or a trait object it is refused.
  Migration: name the field, `. p x`; read an element of a `( Slice T )`
  with `( slice_at [T] xs 0 )`; match the enum, `?? e { … }`, or
  read its tag with `# i e`; call the closure and the trait's methods.
- **Breaking: a pointer is compared with a pointer or with the literal
  `0`** (AGORA-1379). `== p n` with any other number is refused.
  Migration: `== # i p n`.
- **A default value is checked where it is written** (AGORA-1379):
  `@ g f x = 1` is refused at the declaration, with the literal to write
  (`f x = 1.0`), also when no call leaves the argument out.
- **Every type error says what to write** (AGORA-1379), in one form, at
  the value: "argument 2 ('b') to 'take' is 'f', and the parameter is
  'i'. Write '# i x' (it truncates toward zero)." The code uses the
  value's own text, names the import it needs, and compiles where the
  value stands. Bindings, assignments, stores, arguments, literals,
  payloads, returns, casts and globals say it the same way.

### Fixed

- **nurlc refuses type mistakes that LLVM refused** (AGORA-1379). Of the
  140 556 programs that put a value of each type into each construct,
  more than 13 000 passed nurlc and failed in LLVM with "internal
  compiler error"; none does now. Among them: a struct bound to a number
  or to another type, an option given to a parameter that takes its
  payload, a shift of a float, a match on a number with a name that is no
  variant, a literal of a type that is no aggregate, a global whose value
  is of another type.
- **A vector register is held by an enum's payload** (AGORA-1379): the
  variant's slot is 8 bytes wide, and the module was refused.
- **A mutable slice of options, results or slices compiles**
  (AGORA-1379): `: ~ [?String xs [ ?String | … ]` was refused by LLVM.
- **A slice as the value of a result can be matched** (AGORA-1379):
  `?? ( f ) { T xs → … F e → … }` with `f → ![i E` was refused by LLVM.
- **A message spells a nested type as the source does** (AGORA-1379):
  `( Vec ( Pair2 ( Vec i ) s ) )` and `( Vec ?i )`, where it said
  `( Vec Pair2 Vec i s )` and `( Vec opt_i64 )`. The code a message says
  to write repeated the same names.
- **An option of a library handle no longer makes a module LLVM refuses**
  (AGORA-1379). `@ f → ?( Rc i ) { : r \ …  ^ @ ?( Rc i ) { F } }` in a
  program that drops no other `( Rc i )` called `Rc_drop` and never wrote
  it (`use of undefined value`), and so did a nested option, a result or a
  slice of an `Rc`, a `Box`, a `Deque` or an `Arc`.
- **The caret stands under the value it is about** (AGORA-1379): after a
  `→` or another character of several bytes on the line it stood too far
  to the right. The column in `file:line:column` still counts bytes, as
  editors and the language server read it.
- **A global `f32` keeps the sign of a zero** (AGORA-1379): `-0.0`, and a
  negative value too small for the type, was `0.0`.
- **Another name of an enum's payload can be handed to a `sink` and the
  payload read afterwards** (AGORA-1506), and an element of an `inout`
  slice can be handed to one that may panic: both are copied for the
  callee, and the checker no longer takes them for moved.

### Added

- **`tools/fuzz/typematrix.py`** (AGORA-1379) compiles every construct
  with a value of every type in every one of its places, and requires a
  verdict LLVM agrees with, an error with a position and no compiler
  internals in it, and with `--cures` that the code the error says to
  write mends the program. With `--run` it builds the programs with
  AddressSanitizer and runs them. CI compiles a part of it for every
  change, and the fuzz workflow all of it.
