// raw_function_growing_a_string_in_enums_of_enums_ends_a_view_of_it: a function whose body uses raw memory grows a String eight enums down in its parameter; the caller holds a view of that String across the call.
// Each enum has eight variants over the one below it, so there are eight to the seventh ways down to a String. A summary names the first 256 of them, and the place they stop at stands for the rest: naming each took 44 s and all the memory there was.
// main f49bb6fbc: accepted (ASan: heap-use-after-free).
// map: §2.10 | A2 | rejected | - | AGORA-1559: a raw function's change of a parameter ends what was lent out of it, however many buffers its type has
$ `stdlib/core/string.nu`

: | E0 { A0 String B0 }
: | E1 { V1x0 E0 V1x1 E0 V1x2 E0 V1x3 E0 V1x4 E0 V1x5 E0 V1x6 E0 V1x7 E0 }
: | E2 { V2x0 E1 V2x1 E1 V2x2 E1 V2x3 E1 V2x4 E1 V2x5 E1 V2x6 E1 V2x7 E1 }
: | E3 { V3x0 E2 V3x1 E2 V3x2 E2 V3x3 E2 V3x4 E2 V3x5 E2 V3x6 E2 V3x7 E2 }
: | E4 { V4x0 E3 V4x1 E3 V4x2 E3 V4x3 E3 V4x4 E3 V4x5 E3 V4x6 E3 V4x7 E3 }
: | E5 { V5x0 E4 V5x1 E4 V5x2 E4 V5x3 E4 V5x4 E4 V5x5 E4 V5x6 E4 V5x7 E4 }
: | E6 { V6x0 E5 V6x1 E5 V6x2 E5 V6x3 E5 V6x4 E5 V6x5 E5 V6x6 E5 V6x7 E5 }
: | E7 { V7x0 E6 V7x1 E6 V7x2 E6 V7x3 E6 V7x4 E6 V7x5 E6 V7x6 E6 V7x7 E6 }

unsafe @ touch E7 e → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    ( walk e )
}

@ walk E7 e → v { ?? e { V7x0 d → { ( w6 d ) } _ → {} } }

@ w6 E6 e → v { ?? e { V6x0 d → { ( w5 d ) } _ → {} } }

@ w5 E5 e → v { ?? e { V5x0 d → { ( w4 d ) } _ → {} } }

@ w4 E4 e → v { ?? e { V4x0 d → { ( w3 d ) } _ → {} } }

@ w3 E3 e → v { ?? e { V3x0 d → { ( w2 d ) } _ → {} } }

@ w2 E2 e → v { ?? e { V2x0 d → { ( w1 d ) } _ → {} } }

@ w1 E1 e → v { ?? e { V1x0 d → { ( w0 d ) } _ → {} } }

@ w0 E0 e → v { ?? e { A0 s → { ( string_push_str s `, and a good deal more text so the buffer has to move somewhere else` ) } B0 → {} } }

@ look E7 e → v {
    ?? e { V7x0 d6 → {
            ?? d6 { V6x0 d5 → {
                    ?? d5 { V5x0 d4 → {
                            ?? d4 { V4x0 d3 → {
                                    ?? d3 { V3x0 d2 → {
                                            ?? d2 { V2x0 d1 → {
                                                    ?? d1 { V1x0 d0 → {
                                                            ?? d0 { A0 s → { : s view ( string_data s ) ( touch e ) ( nurl_println view ) } B0 → {} }
                                                        } _ → {} }
                                                } _ → {} }
                                        } _ → {} }
                                } _ → {} }
                        } _ → {} }
                } _ → {} }
        } _ → {} }
}

@ main → i {
    : E7 e @ E7 { V7x0 @ E6 { V6x0 @ E5 { V5x0 @ E4 { V4x0 @ E3 { V3x0 @ E2 { V2x0 @ E1 { V1x0 @ E0 { A0 ( string_from `short` ) } } } } } } } }
    ( look e )
    ^ 0
}
