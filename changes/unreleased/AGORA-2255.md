### Fixed

- **A panic that `recover` catches could lose what a closure holds** (AGORA-2255). A closure's environment was nobody's where it captures what an earlier run of the enclosing one gave away (the check panics), where it is stored into a struct field, a slice or a container, or handed back by a closure, and the `_clone` of something it captures panics, and where a later of its captures' copies panics. An argument copied or made for a call was nobody's while a name behind it, a closure's capture, was copied for the call. (One with a closure literal behind it, which copies what it captures, still is where that copy panics.) And in a closure with an `inout` parameter, a field of it given to a call before such a copy panicked was released twice. And at `-O2` the last call of a function, `^ ( f g )`, was marked `tail`, by which LLVM dropped what the panic journal reads of the caller's frame: a closure that the frame owned was lost. Each is let go now. No change to a program's source.

### Changed

- **nurlc is a little faster**: 0.3 % fewer instructions on itself, 0.2 % on a large test program. A type's name is hashed only where a large struct's could be meant, and what waits for a call's arguments is looked for only where something waits.
