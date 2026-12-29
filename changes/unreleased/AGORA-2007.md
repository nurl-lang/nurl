### Fixed

- **A second name of a struct that was given a field of its own is handed on right in a closure too** (AGORA-2007). After `: ~ E x g  = . x t ( … )` the field is `x`'s and the rest is `g`'s, so what takes `x` by value gets a copy. In a closure it got `x` itself, and the field was released twice: a read of freed memory in safe code. The same held in functions for a third name, `: E y x`, handed on as an argument.
