// A generic struct of a module imported under a capitalised alias, as a
// struct field (CodeRabbit on github#3080): `( Geo::Pair i )` is spelled
// `Geo__Pair__i` and its template `Geo__Pair`. The check for instances of
// undeclared generics (AGORA-1367) takes every prefix that ends where a
// `__` begins for the template, so it is known.
$ `compiler/tests/generic_struct_aliased_import_mod.nu` Geo

: Holder { ( Geo::Pair i ) p i n }

@ main → i {
    : Holder h @ Holder { @ ( Geo::Pair i ) { 2 3 } 4 }
    ( nurl_println_int + ( Geo::pair_sum . h p ) . h n )
    ^ 0
}
