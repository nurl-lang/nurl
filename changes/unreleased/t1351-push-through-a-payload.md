### Fixed

- **`nurl-cert` accepts a function that pushes into a match's payload** (AGORA-1351). `?? o { T v → { ( vec_push [i] v 1 ) } … }` changes the option `v` is a part of, through the borrow `v` is. The term wrote it as a change of an owner, which the checker refuses, so every function with such a push was refused. So was a push through a cursor (`: ~ ( Vec i ) cur v`).
- **`nurl-cert`: a lent result of a type that holds no view holds none**, in every program (AGORA-1351). It was so only where a function changes a parameter in place, and a part looked up and handed on to such code was refused elsewhere.
