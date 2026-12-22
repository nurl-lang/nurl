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
