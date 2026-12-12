// A `: ~` binding of a call that lends the caller's argument whole, given a
// value of its own on some runs (`= s ( mk )`) and then given on to an owner
// by `=` (`= r s`), whose wrap is handed back: the function keeps the
// caller's argument on every run and hands back what it made (AGORA-1241).
// Read as a lend still, s made the function take the caller's argument over
// on entry and release it on every run: the caller's later read was a use
// after free.
$ `stdlib/core/string.nu`

@ pick_s String a → String { ^ a }

@ ws String a i e i d → ?String {
    : ~ String r ( string_from `made in ws, long enough for the heap, r` )
    : ~ String s ( pick_s a )
    ? == e 1 { = s ( string_from `fresh s in ws, long enough for the heap!!` ) } {}
    ? == d 1 { = r s } {}
    ^ @ ?String { T r }
}

// (…given its own value on every run: no lend is left in it)
@ wall String a i d → ?String {
    : ~ String r ( string_from `made in wall, long enough for the heap, r` )
    : ~ String s ( pick_s a )
    = s ( string_from `fresh s in wall, long enough for the heap!!` )
    ? == d 1 { = r s } {}
    ^ @ ?String { T r }
}

// (…a struct that owns a String, the same shape)
: R { String name i n }

@ pick_r R a → R { ^ a }

@ mk_r s t → R { ^ @ R { ( string_from t ) 1 } }

@ wr R a i e i d → ?R {
    : ~ R r ( mk_r `made in wr, long enough for the heap, r` )
    : ~ R s ( pick_r a )
    ? == e 1 { = s ( mk_r `fresh s in wr, long enough for the heap!!` ) } {}
    ? == d 1 { = r s } {}
    ^ @ ?R { T r }
}

@ show ? String o → v {
    ?? o {
        T v → { ( puts ( string_data v ) ) }
        F → { ( puts `none` ) }
    }
}

@ show_r ? R o → v {
    ?? o {
        T v → { ( puts ( string_data . v name ) ) }
        F → { ( puts `none` ) }
    }
}

@ main → i {
    : String a ( string_from `the caller's a, long enough for the heap, kept` )
    ( show ( ws a 0 0 ) )
    ( show ( ws a 1 0 ) )
    ( show ( ws a 0 1 ) )
    ( show ( ws a 1 1 ) )
    ( show ( wall a 0 ) )
    ( show ( wall a 1 ) )
    ( puts ( string_data a ) )
    : R ra ( mk_r `the caller's R, long enough for the heap, kept` )
    ( show_r ( wr ra 0 0 ) )
    ( show_r ( wr ra 1 0 ) )
    ( show_r ( wr ra 0 1 ) )
    ( show_r ( wr ra 1 1 ) )
    ( puts ( string_data . ra name ) )
    ^ 0
}
