### Security

- **An element of a slice handed to a `sink` parameter is no longer
  released twice** (AGORA-1506). `( eat . xs k )`, a part of an element
  (`( eat . . xs k s )`), and either through a binding (`: String z . xs
  k`, then `( eat z )`; `: P z . xs k`, then `( eat . z s )`), gave the
  callee what the slice still owned, and the slice released it again; the
  program compiled in safe code. The callee now gets a copy, as it does of
  `( vec_at v k )`, and a value that cannot be copied (its type has a
  `% Drop`) is refused. Migration: declare the parameter without `sink`,
  or keep the elements in a Vec and take this one out with `vec_remove` or
  `vec_pop`.
- **Another name of a loop's element handed to a `sink` parameter is a
  copy** (AGORA-1506). `~ x xs { : String y x  ( eat y ) }`, over a Vec or
  a slice, gave the callee the element its container released again, and
  so did another name of an arm's payload of a `vec_get`, of an enum or of
  an option field, and a part read out of the element (`: String y . x s`).
  The callee now gets a copy and the container keeps its element; a value
  that cannot be copied is refused. `( eat x )`, the loop's own name, takes
  the element out of its container as before.
