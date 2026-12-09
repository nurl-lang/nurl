// A `?` / `??` join each of whose arms hands back a call's own answer
// answers as `^ ( g … )` would: owned on every call when every callee
// owns (no per-call answer, no run-time publish), per call only where one
// arm's callee lends and another's owns (AGORA-1191). The values are
// checked here; join_retdyn_ir.sh checks how each function answers.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// every arm a fresh String
@ tern i id → String { ^ ? == id 0 ( string_from `a` ) ( string_from `bb` ) }

// nested: an arm that is itself such a join
@ nested i id → String {
    ^ ? == id 0 ( string_from `zero` )
    ? == id 1 ( string_from `one` )
    ( string_from `many` )
}

// a `??` whose arms are calls
@ matched i id → String {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v id )
    ^ ?? ( vec_get [i] v 0 ) { T x → ( string_from ? == x 0 `some0` `some` ) F → ( string_from `none` ) }
}

// one arm lends its parameter, the other owns: per call
@ lend String s → String { ^ s }

@ mixed i id String s → String { ^ ? == id 0 ( lend s ) ( string_from `own` ) }

// …and with the lending callee compiled after it: its answer is a call's,
// decided per call at the module's end
@ fwd_mixed i id String s → String { ^ ? == id 1 ( lend_later s ) ( string_from `own` ) }

@ lend_later String s → String { ^ s }

// no join at all: a lending call's result returned on one path and a
// fresh value on another is per call at the module's end, and the core
// IR's sum line says so (AGORA-1205)
@ ret_mixed i id String s → String {
    ? == id 0 { ^ ( lend_later s ) } {}
    ^ ( string_from `fresh` )
}

@ main → i {
    : String p ( string_from `param` )
    : ~ i k 0
    : ~ i n 0
    ~ < k 3 {
        : String a ( tern k )
        : String b ( nested k )
        : String c ( matched k )
        : String d ( mixed k p )
        : String e ( fwd_mixed k p )
        : String r ( ret_mixed k p )
        ( nurl_println ( string_data a ) )
        ( nurl_println ( string_data b ) )
        ( nurl_println ( string_data c ) )
        ( nurl_println ( string_data d ) )
        ( nurl_println ( string_data e ) )
        = n + n + + + + ( string_len a ) ( string_len b ) ( string_len c ) ( string_len d ) ( string_len e )
        = k + k 1
    }
    ( nurl_println ( string_data p ) )
    ^ n
}
