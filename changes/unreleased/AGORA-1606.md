### Fixed

- **A standard library module imported under an alias is held to every rule of the memory model** (AGORA-1606). An alias renamed the module's declarations (`` $ `stdlib/std/rc.nu` r `` made `Rc` an `r__Rc`), and the rules that know the library by name saw a type of the program's own. Safe code could read a view of an `Rc`'s payload after `r::rc_set` had released it, hand an `Rc` to another thread, or grow the `Vec` in an `Arc` from two threads (a double free). A library module now keeps its names, and `r::Rc` is a second spelling of `Rc`.
- **`( th::Locked i )` may be a global set at start**, as `( Locked i )` may, and a file may import a library module plainly after another file has imported it under an alias.

### Changed

- **BREAKING: a program that imports a standard library module under an alias cannot declare a type or function of a name that module has** (AGORA-1606). It could before, as the alias renamed the library's. Both cannot be named by one word now, as with a plain import. Migration: rename the program's own declaration; `alias::name` goes on naming the library's.
