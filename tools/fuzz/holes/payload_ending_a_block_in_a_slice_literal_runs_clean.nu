// payload_ending_a_block_in_a_slice_literal_runs_clean: `?? q { T a → { : [G y [G | { a } ] … } … }`, `G` an enum with no copy. The payload was taken out of its option and into the slice, and `y` was read as a borrow of `a`: nobody released it (v0.105.0 refused the program).
// Closed: a slice literal's value is its own, whatever its last element was read out of, as a struct literal's is (`__last_value_borrow__` is clear after it).
// AGORA-1899. LSan: 32 bytes leaked.
// map: §7.6 | B | runs-clean | - | an option's payload, the end of a block that is the last element of a slice literal bound to a name: the slice was taken for a borrow, and released by nobody
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

: | G { Full H Bare i }

@ mk i n → G { ^ @ G { Full @ H { n ( string_from `a text long enough for the heap` ) } } }

@ opt i n → ?G { ^ @ ?G { T ( mk n ) } }

// The payload alone, the last of two, the first of two.
@ one → i { : ?G q ( opt 1 ) ?? q { T a → { : [G y [G | { a }] ^ . y length } F → { ^ 0 } } }

@ last → i { : ?G q ( opt 2 ) ?? q { T a → { : [G y [G | ( mk 3 ) { a }] ^ . y length } F → { ^ 0 } } }

@ first → i { : ?G q ( opt 4 ) ?? q { T a → { : [G y [G | { a } ( mk 5 )] ^ . y length } F → { ^ 0 } } }

// Out of an option that no name has.
@ made → i { ?? ( opt 6 ) { T a → { : [G y [G | { a }] ^ . y length } F → { ^ 0 } } }

@ failed s what i r → i { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) ^ r }

@ main → i {
    : i n + + + ( one ) ( last ) ( first ) ( made )
    ? != n 6 { ^ ( failed `the elements read` 1 ) } {}
    ^ 0
}
