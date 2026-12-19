// A misspelt generic behind an import alias (CodeRabbit on github#3080):
// the diagnostic names the generic as written, `Geo::Piar`, not its
// lowered spelling `Geo__Piar`, and offers no library import for it.
$ `compiler/tests/generic_struct_aliased_import_mod.nu` Geo

: A { i x }
: Holder { ( Geo::Piar A ) p }

@ main → i { ^ 0 }
