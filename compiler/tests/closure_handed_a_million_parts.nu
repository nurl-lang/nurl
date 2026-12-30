// A closure of unknown body is handed five enums of 16 variants, one in the other: what it
// leaves in `o` may be a view of any of a million parts. A loan on each took the compiler
// 4 GB with half as many variants, and one more of each at every call (AGORA-1936). It may
// change any of them, too: a view that an earlier call left in `o` has ended by the next.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | E0 { A0_0 String A0_1 String A0_2 String A0_3 String A0_4 String A0_5 String A0_6 String A0_7 String A0_8 String A0_9 String A0_10 String A0_11 String A0_12 String A0_13 String A0_14 String A0_15 String Z0 }

: | E1 { A1_0 E0 A1_1 E0 A1_2 E0 A1_3 E0 A1_4 E0 A1_5 E0 A1_6 E0 A1_7 E0 A1_8 E0 A1_9 E0 A1_10 E0 A1_11 E0 A1_12 E0 A1_13 E0 A1_14 E0 A1_15 E0 Z1 }

: | E2 { A2_0 E1 A2_1 E1 A2_2 E1 A2_3 E1 A2_4 E1 A2_5 E1 A2_6 E1 A2_7 E1 A2_8 E1 A2_9 E1 A2_10 E1 A2_11 E1 A2_12 E1 A2_13 E1 A2_14 E1 A2_15 E1 Z2 }

: | E3 { A3_0 E2 A3_1 E2 A3_2 E2 A3_3 E2 A3_4 E2 A3_5 E2 A3_6 E2 A3_7 E2 A3_8 E2 A3_9 E2 A3_10 E2 A3_11 E2 A3_12 E2 A3_13 E2 A3_14 E2 A3_15 E2 Z3 }

: | E4 { A4_0 E3 A4_1 E3 A4_2 E3 A4_3 E3 A4_4 E3 A4_5 E3 A4_6 E3 A4_7 E3 A4_8 E3 A4_9 E3 A4_10 E3 A4_11 E3 A4_12 E3 A4_13 E3 A4_14 E3 A4_15 E3 Z4 }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ first E4 e → s {
    ?? e { A4_0 p4 → { ?? p4 { A3_0 p3 → { ?? p3 { A2_0 p2 → { ?? p2 { A1_0 p1 → { ?? p1 { A0_0 p0 → { ^ ( string_data p0 ) } _ → {} } } _ → {} } } _ → {} } } _ → {} } } _ → {} }
    ^ ``
}

@ go ( @ v E4 ( Vec s ) ) f ( @ s E4 ) g → i {
    : E4 e @ E4 { A4_0 @ E3 { A3_0 @ E2 { A2_0 @ E1 { A1_0 @ E0 { A0_0 ( mk 1 ) } } } } }
    : ( Vec s ) o ( vec_new [s] )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e ( vec_new [s] ) )
    ( f e o )
    ?? ( vec_get [s] o 0 ) { T a → { ( nurl_println a ) } F → {} }
    : i n ( vec_len [s] o )
    ( nurl_println ( g e ) )
    ^ n
}

@ main → i {
    ( nurl_println_int ( go \ E4 e ( Vec s ) o → v { ( vec_push [s] o ( first e ) ) } \ E4 e → s { ^ ( first e ) } ) )
    ^ 0
}
