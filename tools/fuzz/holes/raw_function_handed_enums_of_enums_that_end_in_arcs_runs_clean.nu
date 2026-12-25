// raw_function_handed_enums_of_enums_that_end_in_arcs_runs_clean: a function whose body uses raw memory grows a String of its parameter, and names it whole; beside the String lies a tree of ten enums of eight variants each, with an Arc at the end of every way down.
// The compiler looks for the buffers such a function may move. What an Arc shares is none, so none of the 134 million ways down counted against the bound on buffers, and every one was walked: it did not come to an end. It looks at 4096 parts at most.
// map: §2.10 | A2 | runs-clean | - | AGORA-1559: the search for a raw function's buffers is bounded by what it looks at, too
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`

: K { String s i n }

: | E0 { A0 ( Arc K ) B0 }

: | E1 { V1x0 E0 V1x1 E0 V1x2 E0 V1x3 E0 V1x4 E0 V1x5 E0 V1x6 E0 V1x7 E0 }

: | E2 { V2x0 E1 V2x1 E1 V2x2 E1 V2x3 E1 V2x4 E1 V2x5 E1 V2x6 E1 V2x7 E1 }

: | E3 { V3x0 E2 V3x1 E2 V3x2 E2 V3x3 E2 V3x4 E2 V3x5 E2 V3x6 E2 V3x7 E2 }

: | E4 { V4x0 E3 V4x1 E3 V4x2 E3 V4x3 E3 V4x4 E3 V4x5 E3 V4x6 E3 V4x7 E3 }

: | E5 { V5x0 E4 V5x1 E4 V5x2 E4 V5x3 E4 V5x4 E4 V5x5 E4 V5x6 E4 V5x7 E4 }

: | E6 { V6x0 E5 V6x1 E5 V6x2 E5 V6x3 E5 V6x4 E5 V6x5 E5 V6x6 E5 V6x7 E5 }

: | E7 { V7x0 E6 V7x1 E6 V7x2 E6 V7x3 E6 V7x4 E6 V7x5 E6 V7x6 E6 V7x7 E6 }

: | E8 { V8x0 E7 V8x1 E7 V8x2 E7 V8x3 E7 V8x4 E7 V8x5 E7 V8x6 E7 V8x7 E7 }

: | E9 { V9x0 E8 V9x1 E8 V9x2 E8 V9x3 E8 V9x4 E8 V9x5 E8 V9x6 E8 V9x7 E8 }

: H { E9 tree String text }

unsafe @ grow H h → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    : H q h
    ( string_push_str . q text `, and a good deal more text so the buffer has to move somewhere else` )
}

@ main → i {
    : H h @ H { @ E9 { V9x0 @ E8 { V8x0 @ E7 { V7x0 @ E6 { V6x0 @ E5 { V5x0 @ E4 { V4x0 @ E3 { V3x0 @ E2 { V2x0 @ E1 { V1x0 @ E0 { A0 ( arc_new [K] @ K { ( string_from `shared` ) 1 } ) } } } } } } } } } } ( string_from `short` ) }
    ( grow h )
    ( nurl_println ( string_data . h text ) )
    ^ 0
}
