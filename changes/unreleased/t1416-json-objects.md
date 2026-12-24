### Added

- **`stdlib/std/dict.nu`: `Dict[V]`, values under text keys in insertion
  order** (AGORA-1416). The entries lie in one buffer. A lookup among fewer than
  thirty-two compares the keys, one among more goes through hash chains kept in
  the entries themselves, with no buckets beside them, under the process's
  random key (`stdlib/std/hash_keyed.nu`). Where the operating system has no
  randomness for a key, every lookup compares.
- **`rand_try_bytes n`** (`stdlib/std/random.nu`) gives none where `rand_bytes`
  panics, and **`hash_untrusted_ready`** (`stdlib/std/hash_keyed.nu`) says
  whether the process has a hash key.

### Changed

- **Breaking: a JSON object is a `( Dict Json )`** (AGORA-1416), where it was a
  `( Vec Json )` of keys and values in turn. Code that matches `JObj v`
  walks it with `dict_len [Json] v`, `dict_key_at [Json] v k` (a `String`) and
  `dict_val_at [Json] v k`; `json_obj` takes a Dict
  (`dict_new`, `dict_set`, or `dict_from_entries` for a Vec of entries).
  Migration, with `stdlib/std/dict.nu` imported: where a program pushed a key
  and a value into a Vec, `( dict_set [Json] d key val )`; where it read
  `( vec_at [Json] v * k 2 )` and the one after it, `dict_key_at` and
  `dict_val_at` with `k`.
  The functions that take a `Json` are the same.
- **The name of a JSON object's member is all of its bytes** (AGORA-1416,
  AGORA-1569). `json_obj_get`, `json_obj_has` and `json_obj_set` took a member
  `a\u0000b` for `a`, so `{"a\u0000b":1,"a":2}` answered 1 for `a` and a set
  changed the wrong pair, and a copy had the name cut. `dict_get_bytes` finds a
  name that no `s` can spell. `json_eq` compares strings whole, where it stopped
  at a zero byte.

### Performance

- **Reading, writing and building a JSON object with many members takes
  linear time** (AGORA-1416). `json_obj_get`, `json_obj_set` and `json_obj_has`
  compared every key, so an object of n members took n² comparisons to build,
  and so did one read from CBOR, MessagePack or YAML. At 2 000 members a member
  is found in 350 instructions instead of 49 100 and set in 1 100 instead of
  55 200; decoding CBOR falls from 57 600 per member to 2 400, YAML from 57 100
  to 4 200. Objects of a few members gain as well: finding one of fourteen or
  copying a small document takes a quarter less, setting a member a fifth less,
  and parsing a document of small objects 5 percent less. Parsing an object of
  32 members or more takes some 180 instructions more per member, for the table
  that finds them. nurlc spends 30 to 90 million instructions more on a program
  that uses JSON objects, for the code of the table: 11 percent on
  `compiler/tests/json_basic.nu`, 1.8 percent on `packages/hub`.
- **The XML and YAML parsers hand a finished value up instead of copying it at
  every level** (AGORA-1478). A value nested d deep was copied d times. At 200
  levels an XML document parses in 0.62 M instructions instead of 33.2 M, YAML
  flow lists in 0.31 M instead of 13.1 M.
- **`hash_untrusted` and its relatives read a key a word at a time**
  (AGORA-1416), the last bytes of it too: a key of fifteen bytes hashes in a
  third fewer instructions. The hashes are the same.
- **What a call lent to a `: ~` binding in an arm is handed back lent**
  (AGORA-1593): `: ~ ?T found … ?? j { Arr v → { = found ( get v k ) } … }  ^
  found` made a deep copy of what it had found.

### Fixed

- **A `BTree`, an `OrdMap`, an `LruCache` and a `Heap` are known to hold what
  a value put into them views** (AGORA-1490). `( btree_set d 1 @ V { o (
  string_data t ) } cmp )` with `t` released before `d` was read compiled, and
  read freed memory; it is refused now, as it was for a `Vec` or a `HashMap`.
- **An enum holding a map or a set, given as the value of a `?` or `??` arm,
  releases what the arm's own locals hold** (AGORA-1416). The compiler took
  such an enum for one that may lend from them, and leaked them.
- **A parameter stored in a field of a local struct is the field's own copy to
  the checker, as it is in the code** (AGORA-1490). `= . a router r  ( vec_push
  v a )`, `r` a parameter, was taken to keep a view of the caller's argument in
  `v`, and a caller that passed a temporary was refused.
