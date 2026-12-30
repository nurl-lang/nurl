### Performance

- `json_doc` reads an array of two numbers, a map's point, in one step: a
  GeoJSON of 2 MB in 0.90 of the time (AGORA-2086).
- `deflate_at` at levels 1 and 2 takes a short match only from as near as it is
  shorter than its bytes by themselves, by what they took in the block before:
  a file of coordinates comes out 8 % smaller and 6 % sooner, text as before. Long
  matches are compared by 32 bytes: a JSON of like records takes 0.91 of the
  time (AGORA-2086).
- How fast short decimals are read no longer depends on where the link puts the
  runtime's functions for them: 7 % between the best place and others (AGORA-2086).

### Fixed

- `inflate`, and what reads gzip, zlib, ZIP and PNG through it, panicked with `index
  out of bounds` on a valid stream whose code of distances needs more than 1,048
  entries in its table; 1,074 is the most, and there is room for that now. Since
  v0.107.0 (AGORA-2086).
