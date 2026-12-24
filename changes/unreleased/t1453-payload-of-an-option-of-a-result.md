### Fixed

- **The payload of an option of a result keeps its type** (AGORA-1453).
  `?? o { T h → h F → r }` of a `?!String i` was refused ("the expression
  produces no value"), or compiled to invalid IR where `h` was handed to
  a function: the payload was named after what the result holds. So was
  what a `??` binds of any option or result inside another.
- **A literal handed over by name, out of the declared order, is released once**
  (AGORA-1519). `( look k: 1 o: @ ?Conn { T a } )` leaked what a `String` in the
  literal owned, or ran the destructor of `a` for each such call.

### Security

- **An option or a result written in a call's argument over a name with no
  copy releases it once** (AGORA-1519). `( show @ ?Conn { T a } )`, `Conn` a
  type with a `% Drop`, released `a` after the call and again at the end of
  its scope.
- **A closure bound to a function's name takes over what its own body does**
  (AGORA-1519). `( eat @ ?Conn { T a } )`, `eat` a closure that only reads,
  released `a` twice where a function `eat` with a `sink` was in the program.
