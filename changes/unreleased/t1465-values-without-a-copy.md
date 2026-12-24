### Fixed

- **A type of plain numbers with a destructor is a resource** (AGORA-1465).
  A `% Drop` type whose fields are only numbers, such as a file descriptor or
  a handle number, counted as a number: read out of a field, bound to a second
  name or pushed to a `Vec`, one value had two owners in safe code, and its
  destructor ran twice. Such a value now has one owner, as one that holds a
  `String` has: after `: N z a`, `z` is the value and `a` is not read again.
  A read of `a` there compiled before and is refused. Migration: read `a` first,
  or read `z`.
- **The payload of an option read by position drops once** (AGORA-1465).
  `: H x . o 1  ( eat x )`, H a `% Drop` type, left `o` with the payload it
  had handed over: the destructor ran twice, a read after free where H holds
  heap memory. `x` now takes `o` along, as a match's payload does.
- **A payload given a new field is released once** (AGORA-1496). A match's
  payload of a type with no copy, under a `: ~` name, given a new field or
  another value and then handed to a `sink` or a `Vec`, or returned, released
  that field twice, or leaked a value. The fields now go with the value.

- **A field read straight out of a call's result has one owner** (AGORA-1475).
  `: H x . ( mk ) o  ( eat x )`, H with a `% Drop` and no copy, ran the
  destructor twice, a read after free where H holds heap memory. The field now
  leaves the result, so it can be handed on, stored or returned directly too,
  also inside an option or a result. Not out of a struct with a `% Drop` of its
  own, which keeps its fields, or of a result the call only lends, and not a
  field that may view another one: it can be read, and handing it on is an
  error. The result's other fields are dropped at the read, not where the scope
  ends. A `String` field stored so (`= . z s . ( mk ) s`) no longer leaks.
- **A field of a call's result read in a loop** (AGORA-1486), an option or a
  field of a struct with a `% Drop`, no longer frees the round before twice.

### Changed

- **What has no copy is refused inside an option or a result too**
  (AGORA-1465). A result field whose payload or error has a `% Drop`, handed
  to a `sink`, is refused as an option field is, and so is `( eat ? c a b )`
  over two such options: both sides released the value. Match the value and
  hand the payload over, or move the whole struct.
- **A result field follows the rules of an option field** (AGORA-1465). A
  result counted as owning nothing, so a store into a copy of a struct
  (`: ~ Q b c  : !String E v . b o  = . b o new`) was accepted where the same
  store into a `String` or an option field is refused: `c` goes on to release
  the value `v` took over.
- **A borrowed value that has no copy is not stored or captured away**
  (AGORA-1465, AGORA-1492). `@ f H a → i { … = . y f a … }` stored the
  caller's value into a local, and `: H x . r h  : ( @ i ) g \ → i { ^ ( eat
  x ) }` handed on what `r` still held: both released one value twice, and
  both are refused now, as `@ B { a 1 }` and `( eat x )` were. Take the
  parameter as a `sink`, or hand over the owner itself.
- **A payload read by position under a `: ~` name is lent** (AGORA-1496).
  `: ~ H x . o 1`, H with no copy, can be read and given fields, but not
  handed on: `o` still owns the payload, and both released it. Read it under
  a plain name (`: H x . o 1`), or match `o`. Given a value of its own on
  every path, `x` hands that one on.
- **A name that may be either of two payloads given a field can be read, not
  kept** (AGORA-1496). `: ~ H u y  ? c { = u z } {}`, `y` and `z` each given a
  field: a callee that keeps `u` is refused, as which field goes along is known
  only at run time; it was released twice. Hand `y` and `z` over in the arms of
  the condition instead.
