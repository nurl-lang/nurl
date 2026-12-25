// slice_payload_of_a_try_whose_element_goes_into_a_literal_runs_clean: `: [i e \ ( mk n )  ^ @ ?i { T . e 0 }`: the number is a copy, and e is released on the way out
// main ec5b67431: the slice leaked (so it did bound from a call, `: [i e ( mk n )`).
// map: §7.6 | A2 | runs-clean | - | AGORA-1818: an element read into a returned literal kept its slice from being released
@ mk i n → ?[i { ^ ? > n 2 @ ?[i { T [i | n 2 3] } @ ?[i { F } }
@ g i n → ?i { : [i e \ ( mk n ) ^ @ ?i { T . e 0 } }
@ main → i { ?? ( g 3 ) { T v → ( nurl_println_int v ) F → {} } ?? ( g 1 ) { T v → ( nurl_println_int v ) F → {} } ^ 0 }
