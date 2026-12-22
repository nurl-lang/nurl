### Fixed

- **The payload of an option of a result keeps its type** (AGORA-1453).
  `?? o { T h → h F → r }` of a `?!String i` was refused ("the expression
  produces no value"), or compiled to invalid IR where `h` was handed to
  a function: the payload was named after what the result holds.
