### Fixed

- **An option or a result field moves as a `String` field does**
  (AGORA-1446). Handed to a `sink`, taken by a match's payload, read by
  position (`^ . r 1`), returned, bound across a store, or put in a literal,
  it stayed in its struct, whose own drop freed it again: a read after free
  and a double free in safe code. The value now leaves the field empty.
- **The payload of a call's option result is dropped once** (AGORA-1446).
  `. ( mk ) 0` left the whole result behind and `: H x . ( mk ) 1` left `x`
  with no owner: a leak, and the `% Drop` of the payload never ran. So did
  an option field of a literal passed as an argument.
- **A field with no copy handed back out of an `inout` parameter is lent**
  (AGORA-1446). `^ . l o` was answered as the caller's own, so the
  caller's variable and the result both ran the field's destructor.
- **A result whose error has a `% Drop` leaves an empty place when it moves
  out** (AGORA-1392). The place was left as zeros, which read as the error
  arm, so the destructor ran on an error nobody made. Reached by taking a
  field over with `mem_take` through a pointer. Not where both sides have a
  destructor of their own (`!Db Db`): no value of that type drops nothing.

### Changed

- **An option field whose payload cannot be copied is refused where a plain
  field of that type is** (AGORA-1446): read into a literal or stored into
  another field, and `^ . ( mk ) 1` of a call's result. Both sides held the
  value, or no one did. Bind it first: `: H x . ( mk ) 1  ^ x`.
