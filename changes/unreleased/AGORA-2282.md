### Fixed

- **nurl-cert proves a read of one field of a struct after a function changed
  another field of it** (AGORA-2282): `: s v ( string_data . p a )`, then
  `( grow p )`, which pushes into `. p b` alone, then a read of `v`. It was
  refused, though it is correct.
