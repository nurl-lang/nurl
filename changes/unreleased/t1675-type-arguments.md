### Fixed

- **What stands in a call's type arguments and begins no type is refused where it is written** (AGORA-1675, AGORA-1873). A slice literal of calls as a function's first argument, `( total [E | ( mk 7 ) ( mk 70 )] )`, was answered with "unknown generic type '( mk … )'", a type the program does not have, and a stray `}` in `( vec_new [}] )` with a place in a text of the compiler's own. Both are reported at their own line, with the way out: name the literal first.
- **A default value on a parameter of a generic function is refused at the parameter** (AGORA-1819), not at `<gsig>:1:9`.
