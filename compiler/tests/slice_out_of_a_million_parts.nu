// A slice read out of five enums of 16 variants, one in the other: it may be any one of a
// million parts of the parameter, and is read as any slice is. Told apart, they took the
// compiler 16 GB (AGORA-1929).
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: | E0 { A0_0 ( Slice i ) A0_1 ( Slice i ) A0_2 ( Slice i ) A0_3 ( Slice i ) A0_4 ( Slice i ) A0_5 ( Slice i ) A0_6 ( Slice i ) A0_7 ( Slice i ) A0_8 ( Slice i ) A0_9 ( Slice i ) A0_10 ( Slice i ) A0_11 ( Slice i ) A0_12 ( Slice i ) A0_13 ( Slice i ) A0_14 ( Slice i ) A0_15 ( Slice i ) Z0 }

: | E1 { A1_0 E0 A1_1 E0 A1_2 E0 A1_3 E0 A1_4 E0 A1_5 E0 A1_6 E0 A1_7 E0 A1_8 E0 A1_9 E0 A1_10 E0 A1_11 E0 A1_12 E0 A1_13 E0 A1_14 E0 A1_15 E0 Z1 }

: | E2 { A2_0 E1 A2_1 E1 A2_2 E1 A2_3 E1 A2_4 E1 A2_5 E1 A2_6 E1 A2_7 E1 A2_8 E1 A2_9 E1 A2_10 E1 A2_11 E1 A2_12 E1 A2_13 E1 A2_14 E1 A2_15 E1 Z2 }

: | E3 { A3_0 E2 A3_1 E2 A3_2 E2 A3_3 E2 A3_4 E2 A3_5 E2 A3_6 E2 A3_7 E2 A3_8 E2 A3_9 E2 A3_10 E2 A3_11 E2 A3_12 E2 A3_13 E2 A3_14 E2 A3_15 E2 Z3 }

: | E4 { A4_0 E3 A4_1 E3 A4_2 E3 A4_3 E3 A4_4 E3 A4_5 E3 A4_6 E3 A4_7 E3 A4_8 E3 A4_9 E3 A4_10 E3 A4_11 E3 A4_12 E3 A4_13 E3 A4_14 E3 A4_15 E3 Z4 }

@ idv ( Slice i ) x → ( Slice i ) { ^ x }

@ look E4 e → i {
    : ~ i n 0
    ?? e { A4_0 p4 → {
            ?? p4 { A3_0 p3 → {
                    ?? p3 { A2_0 p2 → {
                            ?? p2 { A1_0 p1 → {
                                    ?? p1 { A0_0 p0 → {
                                            : ( Slice i ) s ( idv p0 )
                                            = n ?? ( slice_get [i] s 0 ) { T x → x F → 7 }
                                        } _ → {} }
                                } _ → {} }
                        } _ → {} }
                } _ → {} }
        } _ → {} }
    ^ n
}

@ part E4 e → ( Slice i ) {
    ?? e { A4_0 p4 → {
            ?? p4 { A3_0 p3 → {
                    ?? p3 { A2_0 p2 → {
                            ?? p2 { A1_0 p1 → {
                                    ?? p1 { A0_0 p0 → {
                                            ^ ( idv p0 )
                                        } _ → {} }
                                } _ → {} }
                        } _ → {} }
                } _ → {} }
        } _ → {} }
    ^ ( slice_empty [i] )
}

@ main → i {
    : ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w 1 )
    : E4 e @ E4 { A4_0 @ E3 { A3_0 @ E2 { A2_0 @ E1 { A1_0 @ E0 { A0_0 ( slice_from_vec [i] w ) } } } } }
    ( nurl_println_int ( look e ) )
    ( nurl_println_int ( slice_len [i] ( part e ) ) )
    ^ 0
}
