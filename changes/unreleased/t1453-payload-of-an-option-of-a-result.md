### Fixed

- **The payload of an option of a result keeps its type** (AGORA-1453).
  `?? o { T h → h F → r }` of a `?!String i` was refused ("the expression
  produces no value"), or compiled to invalid IR where `h` was handed to
  a function: the payload was named after what the result holds.
  An option literal over a result that cannot be copied
  (`@ ?!Conn Err { T … }`) takes it from a call, a literal, a join of those,
  or a name that owns it. Over a block or a join that may yield a name's
  value, or over a name in a call's argument, bind it first; the message
  says how.
