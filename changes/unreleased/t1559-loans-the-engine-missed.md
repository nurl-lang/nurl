### Fixed

- **A raw function that grows a field of its parameter ends the caller's views of it** (AGORA-1559). `unsafe @ grow
  Res r → v` that uses a raw pointer and pushes to `. r name`: a view of `. r name` held across the call was accepted,
  and a use after free. The change is taken for the buffers in the fields the body names, so a view of another field
  stays good.
- **A view stored through one name of a buffer is seen by a whole read through another** (AGORA-1560). `: ~ P k . o p
  : ~ P y . o p`, a view of a local put into `. k v`, the local gone: `( show y )` read freed memory, though `. y v`
  and `k` were refused.
- **A slice's length is a read of the slice** (AGORA-1587). `. a length` after a `sink` parameter took `a` is the error
  `. a 0` is there: `'a' is used after it was moved`.
