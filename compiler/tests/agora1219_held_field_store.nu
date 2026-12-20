// agora1219_held_field_store.nu — a store into an option or result field
// whose old value was read out into a binding first (the field is "held",
// __fheld) remembered ZERO in the field's orig slot (AGORA-1219, found in
// CodeRabbit review of #3127): a zero result is the error arm, so the
// write-back ran the error payload's destructor on never-stored data
// (E-DROP 0 below), and a zero option is `none`, so the write-back dropped
// nothing and the real payload leaked (leaked: 2 below).
//
// The zero was sound only for handle-typed fields, where the reader takes
// the old value over through a runtime identity comparison
// (__fs_viewers_take at the store, mem_take's mem_zero_field) — a handle's
// pointer key makes that comparison sound. An option or a result field has
// no identity to compare (two independent results can be bitwise equal),
// so no reader takes its old value over and the replaced value must be
// remembered as it stands. The orig-slot save is now gated on the field
// being handle-typed; handle-field IR is unchanged.
//
// The result-field shapes need the raw-pointer route: a borrow-copy of a
// struct holding a result with a % Drop payload is refused (it cannot be
// copied), so the held-field store is reachable only through a pointer,
// as in fresh_into_borrowed_copy.nu. Each unsafe block below is that
// route and nothing else: vec_data hands back the element pointer, and
// the write-back stores through it. r1 reads the field out first, r3 does
// not (control): both must drop the real old value exactly once. o1 is the
// option field (heap payload, so the leak is countable), s1 the handle
// field (control, unchanged).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

& `libc` @ nurl_alloc_count → i

& `libc` @ nurl_free_count → i

// (FFI allocation counters: the leak measurement, no safe source.)
unsafe @ live → i { ^ - ( nurl_alloc_count ) ( nurl_free_count ) }

: E { i n }

% Drop E { @ drop E e → v { ( nurl_print `E-DROP ` ) ( nurl_println_int . e n ) } }

: RecR { ! i E r i k }

: RecO { ? String opt i k }

: RecS { String name i k }

// (raw-pointer route: no safe source of the element pointer; see header.)
unsafe @ r1 ( Vec RecR ) rs → v {
    : *RecR p ( vec_data [RecR] rs )
    : ~ RecR item . p 0
    : !i E old . item r
    = . item r @ !i E { T 7 }
    = . p 0 item
}

// (raw-pointer route: no safe source of the element pointer; see header.)
unsafe @ r3 ( Vec RecR ) rs → v {
    : *RecR p ( vec_data [RecR] rs )
    : ~ RecR item . p 0
    = . item r @ !i E { T 7 }
    = . p 0 item
}

// (raw-pointer route: the safe vec_get/vec_set route puts the write-back through a helper and does not exercise the held-field orig slot.)
unsafe @ o1 ( Vec RecO ) rs → v {
    : *RecO p ( vec_data [RecO] rs )
    : ~ RecO item . p 0
    : ?String old . item opt
    = . item opt @ ?String { T ( string_from `new` ) }
    = . p 0 item
}

// (raw-pointer route: control shape, same route as r1/o1 for comparability.)
unsafe @ s1 ( Vec RecS ) rs → v {
    : *RecS p ( vec_data [RecS] rs )
    : ~ RecS item . p 0
    : String old . item name
    = . item name ( string_from `new` )
    = . p 0 item
}

@ t_r1 → v {
    : ( Vec RecR ) rs ( vec_new [RecR] )
    ( vec_push [RecR] rs @ RecR { @ !i E { F @ E { 3 } } 1 } )
    ( r1 rs )
}

@ t_r3 → v {
    : ( Vec RecR ) rs ( vec_new [RecR] )
    ( vec_push [RecR] rs @ RecR { @ !i E { F @ E { 3 } } 1 } )
    ( r3 rs )
}

@ t_o1 → v {
    : ( Vec RecO ) rs ( vec_new [RecO] )
    ( vec_push [RecO] rs @ RecO { @ ?String { T ( string_from `old` ) } 1 } )
    ( o1 rs )
}

@ t_s1 → v {
    : ( Vec RecS ) rs ( vec_new [RecS] )
    ( vec_push [RecS] rs @ RecS { ( string_from `old` ) 1 } )
    ( s1 rs )
}

@ main → i {
    : i l0 ( live )
    ( t_r1 ) ( t_r3 ) ( t_o1 ) ( t_s1 )
    ( nurl_print `leaked: ` ) ( nurl_println_int - ( live ) l0 )
    ^ 0
}
