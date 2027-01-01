// model3d/usd_layer.nu — one USD file as what it says: prims and variants,
// their properties, and fields. Both forms, text and crate, become a `UsLayer`;
// a field's value stays in the file until it is asked for (usd_value.nu).

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `usd_names.nu`
$ `budget.nu`

// What went wrong first, and what the file may still ask for. (Its tables are packed.)
: UsState { String why Budget ask }

@ us_state i size → UsState { ^ @ UsState { ( string_new ) ( budget_from PACKED_LEAST size ) } }

@ us_bad UsState e → b { ^ > ( string_len . e why ) 0 }

@ us_fail inout UsState e s why → v { ? ( us_bad e ) {} { ( string_push_str . e why why ) } }

@ us_fail_at inout UsState e s why i at → v {
    ? ( us_bad e ) { ^ } {}
    ( string_push_str . e why why )
    ( string_push_str . e why `, at byte ` )
    ( string_push_int . e why at )
}

@ us_may inout UsState e i n i width → b {
    ? ( us_bad e ) { ^ F } {}
    ? ( budget_may . e ask n width ) { ^ T } {}
    ( us_fail e `it unfolds to far more than the file holds` )
    ^ F
}

: | UsHow { UsOver UsDef UsClass UsVariant }

// A prim or a variant. 0 is the layer itself. Lists are chains, -1 ends one.
: UsSpec { i path UsHow how i type i kid i last_kid i next i prop i last_prop i field }

: UsProp { i name b rel i type i next i field }

// A value: in a crate file `rep` is its 64-bit representation, in a text file
// `rep` is the byte it starts at and `op` says what a list does (0 is it, 1 is
// added, 2 in front, 3 behind, 4 taken out).
: UsField { i name i op i rep i next }

: UsLayer {
    i file  // where the bytes are, for UsFiles
    b crate
    i version  // of a crate file, major and minor: 8 is 0.8
    ( Vec UsSpec ) specs
    ( Vec UsProp ) props
    ( Vec UsField ) fields
    ( HashMap i i ) by_path
    ( Vec i ) tokens  // of a crate file: the name of each token,
    ( Vec i ) strings  // the token of each string,
    ( Vec i ) paths  // the path of each path
    ( Vec u ) known  // of each spec, once it was looked at: 1, and US_SAYS…
    ( HashMap i i ) far  // properties by spec and name, of the specs that have many
}

@ us_layer i file b crate → UsLayer {
    : ~ UsLayer l @ UsLayer {
        file crate 0 ( vec_new [UsSpec] ) ( vec_new [UsProp] ) ( vec_new [UsField] ) ( map_new [i i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [u] ) ( map_new [i i] )
    }
    : i _r ( us_spec l US_ROOT )
    ^ l
}

@ us_spec_at UsLayer l i path → i {
    ^ ?? ( map_get [i i] . l by_path path \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) { T v → v F → -1 }
}

// The spec at a path, a new one where there is none.
@ us_spec inout UsLayer l i path → i {
    : i had ( us_spec_at l path )
    ? >= had 0 { ^ had } {}
    : i k ( vec_len [UsSpec] . l specs )
    ( vec_push [UsSpec] . l specs @ UsSpec { path @ UsHow { UsOver } 0 -1 -1 -1 -1 -1 -1 } )
    : ?i _o ( map_set [i i] . l by_path path k \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
    ^ k
}

@ us_add_kid inout UsLayer l i parent i kid → v {
    : ~ UsSpec p ( vec_at [UsSpec] . l specs parent )
    ? < . p last_kid 0 { = . p kid kid } {
        : ~ UsSpec b ( vec_at [UsSpec] . l specs . p last_kid )
        = . b next kid
        ( vec_put [UsSpec] . l specs . p last_kid b )
    }
    = . p last_kid kid
    ( vec_put [UsSpec] . l specs parent p )
}

@ us_add_prop inout UsLayer l i spec i name b rel i type → i {
    : i k ( vec_len [UsProp] . l props )
    ( vec_push [UsProp] . l props @ UsProp { name rel type -1 -1 } )
    : ~ UsSpec p ( vec_at [UsSpec] . l specs spec )
    ? < . p last_prop 0 { = . p prop k } {
        : ~ UsProp b ( vec_at [UsProp] . l props . p last_prop )
        = . b next k
        ( vec_put [UsProp] . l props . p last_prop b )
    }
    = . p last_prop k
    ( vec_put [UsSpec] . l specs spec p )
    ^ k
}

@ us_add_field inout UsLayer l i spec i name i op i rep → v {
    : ~ UsSpec p ( vec_at [UsSpec] . l specs spec )
    ( vec_push [UsField] . l fields @ UsField { name op rep . p field } )
    = . p field - ( vec_len [UsField] . l fields ) 1
    ( vec_put [UsSpec] . l specs spec p )
}

@ us_add_prop_field inout UsLayer l i prop i name i op i rep → v {
    : ~ UsProp p ( vec_at [UsProp] . l props prop )
    ( vec_push [UsField] . l fields @ UsField { name op rep . p field } )
    = . p field - ( vec_len [UsField] . l fields ) 1
    ( vec_put [UsProp] . l props prop p )
}

// What the properties of a spec are found to say. (Asked of a layer that is
// read: nothing is added to it any more.)
: i US_KNOWN 1  // it was looked at
: i US_FAR 2  // its properties are in `far`
: i US_SAYS 4  // something besides where the prim stands and what it wears
: i US_TIMED 8  // …for times
: i US_SAMPLED 16  // anything for times

@ us_known UsLayer l i spec → i { ^ ?? ( vec_get [u] . l known spec ) { T x → # i x F → 0 } }

@ us_know UsLayer l i spec i what → v {
    ~ < ( vec_len [u] . l known ) ( vec_len [UsSpec] . l specs ) { ( vec_push [u] . l known # u 0 ) }
    ( vec_put [u] . l known spec # u | ( us_known l spec ) what )
}

@ us_prop_of UsLayer l i spec i name → i {
    : ~ i k . ( vec_at [UsSpec] . l specs spec ) prop
    : ~ i steps 0
    ~ & >= k 0 < steps 24 {
        : UsProp p ( vec_at [UsProp] . l props k )
        ? == . p name name { ^ k } {}
        = k . p next
        = steps + steps 1
    }
    ? < k 0 { ^ -1 } {}
    // (each prim that refers to it asks for the same names)
    ? == 0 & US_FAR ( us_known l spec ) {
        ~ >= k 0 {
            : UsProp p ( vec_at [UsProp] . l props k )
            : i key | << spec 32 . p name
            ? < ( __far l key ) 0 { : ?i _o ( map_set [i i] . l far key k \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) } {}
            = k . p next
        }
        ( us_know l spec US_FAR )
    } {}
    ^ ( __far l | << spec 32 name )
}

@ __far UsLayer l i key → i {
    ^ ?? ( map_get [i i] . l far key \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) { T v → v F → -1 }
}

// The first field of that name in a chain, -1 for none.
@ us_field UsLayer l i first i name → i {
    : ~ i k first
    ~ >= k 0 {
        : UsField f ( vec_at [UsField] . l fields k )
        ? == . f name name { ^ k } {}
        = k . f next
    }
    ^ -1
}

@ us_spec_field UsLayer l i spec i name → i { ^ ( us_field l . ( vec_at [UsSpec] . l specs spec ) field name ) }

@ us_prop_field UsLayer l i prop i name → i { ^ ( us_field l . ( vec_at [UsProp] . l props prop ) field name ) }

// ── files ──

// The bytes of every file that was opened. File -1 is the one that is read, k a
// file beside it; a file inside a usdz is a stretch of its archive.
: UsPlace { i whole i from i len }

: UsFiles { ( Slice u ) main ( Vec ( Vec u ) ) beside ( Vec UsPlace ) places }

@ us_bytes UsFiles f i file → ( Slice u ) {
    : UsPlace p ( vec_at [UsPlace] . f places file )
    ^ ? < . p whole 0 ( slice_window [u] . f main . p from . p len ) ( slice_window [u] ( slice_from_vec [u] ( vec_at [( Vec u )] . f beside . p whole ) ) . p from . p len )
}
