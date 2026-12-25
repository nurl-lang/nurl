// dump.nu — compiled functions as strings, and back.
//
// A dump starts as the reference implementation's do; what follows is this interpreter's own.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/floatbits.nu`
$ `value.nu`
$ `code.nu`

: i DUMP_FORMAT 1

@ __header String o → v {
    // The reference implementation's header, byte for byte …
    ( string_push_char o 27 )
    ( string_push_str o `Lua` )
    ( string_push_char o 0x54 )
    ( string_push_char o 0 )
    ( string_push_char o 0x19 )
    ( string_push_char o 0x93 )
    ( string_push_str o `\r\n` )
    ( string_push_char o 0x1A )
    ( string_push_str o `\n` )
    ( string_push_char o 4 )
    ( string_push_char o 8 )
    ( string_push_char o 8 )
    ( __word o 0x5678 )
    ( __word o ( f64_to_bits 370.5 ) )
    // … and the mark of this one's instructions.
    ( string_push_str o `NURL` )
    ( string_push_char o DUMP_FORMAT )
}

@ __word String o i v → v {
    : ~ i k 0
    ~ < k 8 { ( string_push_char o & 255 # i >> # u64 v * 8 k ) = k + k 1 }
}

// Small numbers take few bytes: seven bits each, a sign in the first.
@ __num String o i v → v {
    : ~ u64 x ? < v 0 | << # u64 ~ v 1 # u64 1 << # u64 v 1
    ~ > x # u64 127 {
        ( string_push_char o | 128 & 127 # i x )
        = x >> x 7
    }
    ( string_push_char o # i x )
}

@ __text String o String t → v {
    ( __num o ( string_len t ) )
    ( string_append o t )
}

@ dump_function ( Rc Proto ) p b strip → String {
    : String o ( string_new )
    ( __header o )
    // (Every function of a chunk has the chunk's name.)
    : Proto top ( rc_get [Proto] p )
    ( __text o ? strip ( string_from `=?` ) ( string_clone . ( rc_get [LStr] . top source ) text ) )
    ( __text o ? strip ( string_from `?` ) ( string_clone . ( rc_get [LStr] . top short ) text ) )
    ( __dump_proto o top strip )
    ^ o
}

@ __dump_proto String o Proto p b strip → v {
    ( __num o . p nparams )
    ( __num o ? . p vararg 1 0 )
    ( __num o . p nregs )
    ( __num o . p line )
    ( __num o . p last_line )
    ( __num o ( vec_len [Ins] . p code ) )
    ~ q . p code {
        ( string_push_char o # i . q op )
        ( __num o . q a )
        ( __num o . q b )
        ( __num o . q c )
        ( __num o . q d )
    }
    ( __num o ( vec_len [Value] . p ks ) )
    ~ k . p ks {
        ?? k {
            Bool x → { ( string_push_char o ? x 1 2 ) }
            Int x → { ( string_push_char o 3 ) ( __num o x ) }
            Num x → { ( string_push_char o 4 ) ( __word o ( f64_to_bits x ) ) }
            Str x → { ( string_push_char o 5 ) ( __text o . ( rc_get [LStr] x ) text ) }
            _ → { ( string_push_char o 0 ) }
        }
    }
    ( __num o ( vec_len [UpDesc] . p ups ) )
    ~ x . p ups {
        ( string_push_char o ? . x in_stack 1 0 )
        ( __num o . x idx )
        ( __text o ? strip ( string_new ) ( string_clone . x name ) )
    }
    ? strip { ( __num o 0 ) ( __num o 0 ) } {
        ( __num o ( vec_len [i] . p lines ) )
        : ~ i last 0
        ~ l . p lines { ( __num o - l last ) = last l }
        ( __num o ( vec_len [LocVar] . p locs ) )
        ~ x . p locs {
            ( __text o . x name )
            ( __num o . x reg )
            ( __num o . x from )
            ( __num o . x to )
        }
    }
    ( __num o ( vec_len [( Rc Proto )] . p protos ) )
    ~ q . p protos { ( __dump_proto o ( rc_get [Proto] q ) strip ) }
}

// ── Reading ─────────────────────────────────────────────────────────

: Undump { ( Slice u ) t i at b short }

@ __byte inout Undump d → i {
    ? >= . d at ( slice_len [u] . d t ) { = . d short T ^ 0 } {}
    = . d at + . d at 1
    ^ ( slice_byte . d t - . d at 1 )
}

@ __get_num inout Undump d → i {
    : ~ u64 x # u64 0
    : ~ i shift 0
    ~ < shift 64 {
        : i c ( __byte d )
        = x | x << # u64 & c 127 shift
        = shift + shift 7
        ? < c 128 { break } {}
    }
    : i v # i >> x 1
    ^ ? == # i & x # u64 1 1 ~ v v
}

@ __get_count inout Undump d → i {
    : i n ( __get_num d )
    // Everything counted takes a byte at least.
    ? | < n 0 > n - ( slice_len [u] . d t ) . d at { = . d short T ^ 0 } {}
    ^ n
}

@ __get_word inout Undump d → i {
    ? > + . d at 8 ( slice_len [u] . d t ) { = . d short T ^ 0 } {}
    = . d at + . d at 8
    ^ ( slice_u64_le . d t - . d at 8 )
}

@ __get_text inout Undump d → String {
    : i n ( __get_count d )
    = . d at + . d at n
    ^ ( string_from_slice . d t - . d at n n )
}

@ is_dump ( Slice u ) t → b { ^ == ( slice_byte t 0 ) 27 }

@ undump_function ( Slice u ) t String name → !( Rc Proto ) String {
    : String head ( string_new )
    ( __header head )
    : i nh ( string_len head )
    : ~ i k 0
    ~ < k nh {
        ? >= k ( slice_len [u] t ) { ^ ( __bad_dump name `truncated chunk` ) } {}
        ? != ( slice_byte t k ) ( string_get head k ) {
            ^ ( __bad_dump name ? < k 4 `not a binary chunk` ? == k 4 `version mismatch` ? == k 5 `format mismatch` `corrupted chunk` )
        } {}
        = k + k 1
    }
    : ~ Undump d @ Undump { t nh F }
    : ( Rc LStr ) source ( lstr_new ( __get_text d ) )
    : ( Rc LStr ) short ( lstr_new ( __get_text d ) )
    : ( Rc Proto ) p ( __get_proto d source short )
    ? . d short { ^ ( __bad_dump name `truncated chunk` ) } {}
    ^ @ !( Rc Proto ) String { T p }
}

@ __bad_dump String name s why → !( Rc Proto ) String {
    : String m ( string_clone name )
    ( string_push_str m `: bad binary format (` )
    ( string_push_str m why )
    ( string_push_char m 41 )
    ^ @ !( Rc Proto ) String { F m }
}

@ __get_proto inout Undump d ( Rc LStr ) source ( Rc LStr ) short → ( Rc Proto ) {
    : i nparams ( __get_num d )
    : b vararg != 0 ( __get_num d )
    : i nregs ( __get_num d )
    : i line ( __get_num d )
    : i last_line ( __get_num d )
    : ( Vec Ins ) code ( vec_new [Ins] )
    : ~ i n ( __get_count d )
    ~ & > n 0 ! . d short {
        : Op op ( op_at ( __byte d ) )
        : i a ( __get_num d )
        : i b2 ( __get_num d )
        : i c ( __get_num d )
        : i e ( __get_num d )
        ( vec_push [Ins] code @ Ins { op a b2 c e } )
        = n - n 1
    }
    : ( Vec Value ) ks ( vec_new [Value] )
    = n ( __get_count d )
    ~ & > n 0 ! . d short {
        : i kind ( __byte d )
        : ~ Value v @ Value { Nil }
        ? == kind 1 { = v @ Value { Bool T } } {}
        ? == kind 2 { = v @ Value { Bool F } } {}
        ? == kind 3 { = v @ Value { Int ( __get_num d ) } } {}
        ? == kind 4 { = v @ Value { Num ( bits_to_f64 ( __get_word d ) ) } } {}
        ? == kind 5 { = v ( str_of ( __get_text d ) ) } {}
        ( vec_push [Value] ks v )
        = n - n 1
    }
    : ( Vec UpDesc ) ups ( vec_new [UpDesc] )
    = n ( __get_count d )
    ~ & > n 0 ! . d short {
        : b in_stack == 1 ( __byte d )
        : i idx ( __get_num d )
        ( vec_push [UpDesc] ups @ UpDesc { ( __get_text d ) in_stack idx } )
        = n - n 1
    }
    : ( Vec i ) lines ( vec_new [i] )
    = n ( __get_count d )
    : ~ i last 0
    ~ & > n 0 ! . d short {
        = last + last ( __get_num d )
        ( vec_push [i] lines last )
        = n - n 1
    }
    : ( Vec LocVar ) locs ( vec_new [LocVar] )
    = n ( __get_count d )
    ~ & > n 0 ! . d short {
        : String lname ( __get_text d )
        : i reg ( __get_num d )
        : i from ( __get_num d )
        ( vec_push [LocVar] locs @ LocVar { lname reg from ( __get_num d ) } )
        = n - n 1
    }
    : ( Vec ( Rc Proto ) ) protos ( vec_new [( Rc Proto )] )
    = n ( __get_count d )
    ~ & > n 0 ! . d short {
        ( vec_push [( Rc Proto )] protos ( __get_proto d source short ) )
        = n - n 1
    }
    ^ ( rc_new [Proto] @ Proto { code ks protos ups lines locs ( rc_clone [LStr] source ) ( rc_clone [LStr] short ) nparams vararg nregs line last_line } )
}
