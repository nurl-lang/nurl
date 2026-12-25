// struct_that_holds_a_struct_with_an_enum_that_is_no_handle_is_dropped_runs_clean: `: I { E e i k }  : O { I x i k }`, E an enum with a boxed payload
// Guard: `O` found that it has to be dropped only once `I` had been asked about: bound to a name it leaked, handed to a `sink` its drop was called and never written (LLVM refused the module). Nothing here asks about `I` first (AGORA-1537).
// map: §7.6 | A1 | runs-clean | - | AGORA-1537: whether a type is dropped does not depend on what was compiled before it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: G [T] { T t0 }
: Pt { i a i b }
: | Ea { A0 ? String A1 ( G i ) A2 }
: Ia { Ea e i k }
: Oa { Ia x i k }
: | Eb { B0 Pt B1 String B2 }
: Ib { ( Vec Eb ) e ( @ i i ) f i k }
: Ob { Ib x i k }
: | Ec { C0 Pt C1 String C2 }
: | Jc { D1 Ec D2 }
: Ic { Jc e i k }
: Oc { ( Vec Ic ) x i k }

@ text → String { ^ ( string_from `some text on the heap` ) }

@ mka → Oa { ^ @ Oa { @ Ia { @ Ea { A0 @ ?String { T ( text ) } } 1 } 2 } }

@ mkb → Ob {
    : ( Vec Eb ) v ( vec_new [Eb] )
    ( vec_push [Eb] v @ Eb { B1 ( text ) } )
    ( vec_push [Eb] v @ Eb { B0 @ Pt { 1 2 } } )
    ^ @ Ob { @ Ib { v \ i q → i { ^ q } 1 } 3 }
}

@ mkc → Oc {
    : ( Vec Ic ) v ( vec_new [Ic] )
    ( vec_push [Ic] v @ Ic { @ Jc { D1 @ Ec { C1 ( text ) } } 1 } )
    ^ @ Oc { v 4 }
}

@ eata sink Oa o → i { ^ . o k }

@ eatb sink Ob o → i { ^ . o k }

@ eatc sink Oc o → i { ^ . o k }

@ main → i {
    : Oa a ( mka )
    : Ob b ( mkb )
    : Oc c ( mkc )
    ( nurl_println_int + + . a k . b k . c k )
    ( nurl_println_int + + ( eata ( mka ) ) ( eatb ( mkb ) ) ( eatc ( mkc ) ) )
    ( mka )
    ( mkb )
    ( mkc )
    : ~ Oa z ( mka )
    = z ( mka )
    ( nurl_println_int . z k )
    ^ 0
}
