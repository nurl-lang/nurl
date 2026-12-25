### Changed

- **BREAKING: a slice `[T` is an owner, as a `( Vec T )` is** (AGORA-1512, AGORA-1204, AGORA-1509, AGORA-1428, AGORA-1818, AGORA-1557, AGORA-1659, AGORA-1724). It was tracked in lists of its own beside every other owner, and what a rule said of a `Vec` held for a slice in some places only. There is one rule now: it moves, is lent, is copied and is released as a `Vec` is, in a binding, a field, an option, a slice of slices or a closure. What changes for a program that was right:
  - A `?` or `??` over a slice's name, bound with `:`, moves it, as it does any owner: `: [i x ? c a ( mk )` and then `a` is refused. Migration: `? c ( mem_dup a ) ( mk )`, or read `a` first.
  - In `unsafe` code a slice made of an address and a length, `@ [T { p n }`, owns the buffer. Migration: delete the `( nurl_free # s . xs ptr )` that released it by hand; the compiler names the line.

### Added

- An `inout` slice parameter can be given a slice it does not own whose elements own values (`= p q` with `[String`): it gets a copy, as an `inout` `Vec` does. It was refused.
- A closure hands on a slice it captured to a `sink`, once, as it does a `String`. It was refused.

### Fixed

- The rows of a slice of slices were released by nobody, and one handed to a `sink` twice was released twice (AGORA-1204, AGORA-1509).
- An element of a slice replaced while a binding of it lives, and a slice read out of its holder that is given another, were read after they were freed (AGORA-1428).
- The slice payload of an option or a result given to a `sink` and read again was released twice (AGORA-1818), and so was a slice that a block bound and handed on by its tail's join (AGORA-1659).
- `( eat . . x sl k )` in a loop `~ x ts` read a null handle (AGORA-1557).
- A slice given a new value in a closure, one that is the error of a result, a slice literal as an argument, and one whose element was read into a returned literal leaked (AGORA-1512).
- A field of a parameter given away through a name of it (`: ~ ( Vec i ) z . w f  ( eat z )`) could be read again and was empty; it is refused, as for a local (AGORA-1724).
- `[*H` and a slice of a type named `HP` had one drop function (AGORA-1512).
- Use after free, every type: `?? ( mke ) { V a → { : ~ String v a  = v a  : String z v  ^ z } … }`, an enum's payload that a name took over and a second name handed back (AGORA-1512).
