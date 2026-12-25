// view_through_another_share_across_a_raw_function_handed_the_rc_beside_enums_of_enums: a function whose body uses raw memory gives what an Rc shares a new value; the caller holds a view of the old one through another share. Beside the Rc, in the same parameter, lies a tree of enums with more buffers than the compiler tells apart.
// Past that bound a place stands for all it holds. It has to say so of what a handle in it shares too, which is every share's and not the place's own: the view through the other share was left alive.
// main f49bb6fbc: refused; 0151f65e3, with the bound: accepted (ASan: heap-use-after-free).
// map: §2.10 | A2 | rejected | - | AGORA-1559: a place that stands for all it holds stands for what its handles share
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: K { String s i n }
: | E0 { A0 String B0 }
: | E1 { V1x0 E0 V1x1 E0 V1x2 E0 V1x3 E0 V1x4 E0 V1x5 E0 V1x6 E0 V1x7 E0 }
: | E2 { V2x0 E1 V2x1 E1 V2x2 E1 V2x3 E1 V2x4 E1 V2x5 E1 V2x6 E1 V2x7 E1 }
: | E3 { V3x0 E2 V3x1 E2 V3x2 E2 V3x3 E2 V3x4 E2 V3x5 E2 V3x6 E2 V3x7 E2 }
: W { ( Rc K ) c i n }
: H { E3 tree W w i n }

unsafe @ touch H h → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    : H q h
    : ( Rc K ) c . . h w c
    ( rc_set [K] c @ K { ( string_from `the second text, long enough to be on the heap` ) 2 } )
}

@ main → i {
    : ( Rc K ) mine ( rc_new [K] @ K { ( string_from `the first text, long enough to be on the heap` ) 1 } )
    : s view ( string_data . ( rc_get [K] mine ) s )
    ( touch @ H { @ E3 { V3x7 @ E2 { V2x7 @ E1 { V1x7 @ E0 { B0 } } } } @ W { ( rc_clone [K] mine ) 1 } 1 } )
    ( nurl_println view )
    ^ 0
}
