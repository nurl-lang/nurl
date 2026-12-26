// Imported by ../import_cycle_main_alias.nu, which it imports back: once plainly, and by
// aliased.nu under an alias.
$ `../import_cycle_main_alias.nu`
$ `aliased.nu`

@ back_twice Point p → Point { ^ ( aliased_moved ( moved p 10 ) ) }

@ back_first i n → i { ^ ( first [i] @ ( Pair i ) { n 0 } ) }
