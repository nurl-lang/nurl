// fixture: module; import_library_alias_mod.nu — the module import_library_alias.nu shares an
// alias with: it reads rc.nu under an alias of its own.

$ `stdlib/std/rc.nu` q

: Bag { ( q::Rc i ) r i n }

@ rc_mine i k → Bag { ^ @ Bag { ( q::rc_new [i] k ) k } }
