### Fixed

- **The payload of an option that a call lends on some runs only is lent on those
  runs** (AGORA-1774). For a type with a destructor and no copy, `: ?H o ( pick v c )
  ?? o { T x → { ( eat x ) } … }`, where `pick` hands back an element of `v` or a
  value it made, released the element twice; so did a push, a store or a literal in
  the arm, and `^ y` of `: H y ?? o { T x → x … }`. The return is right now, and
  answers per call; the takers are refused, as they are for the value itself: hand
  the option on as it is, or take the value out of its owner (`vec_remove`).
