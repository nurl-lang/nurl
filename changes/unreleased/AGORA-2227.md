### Fixed

- **A returned literal is not copied because one of its fields owns nothing** (AGORA-2227).
  `: String t ( mks n ) : ?s o @ ?s { F } ^ @ Q { o t }` handed back a copy of the whole
  literal, and the String it was copied from was released by nobody. So did every option or
  result of a raw string, a slice, or a struct of those, given by a name, and one of a number
  read out of a field or chosen by a `?`. Nothing is copied now, and nothing leaks.
