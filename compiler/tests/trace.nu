// trace.nu — W3C Trace Context (stdlib/std/trace_context.nu), its way
// through HTTP headers (stdlib/ext/http_trace.nu) and the current trace of
// the running code (stdlib/std/trace.nu).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http_trace.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/trace.nu`

@ yes s label b v → v { ( nurl_print label ) ( nurl_println ? v ` yes` ` no` ) }

@ parent s v → v {
    ( nurl_print v ) ( nurl_print ` → ` )
    ?? ( traceparent_parse ( slice_of_str v ) ) {
        T c → {
            : String out ( string_new )
            ( traceparent_push out c )
            ( nurl_println ( string_data out ) )
        }
        F → { ( nurl_println `none` ) }
    }
}

@ state s v → v {
    ( nurl_print v ) ( nurl_print ` → [` )
    ( nurl_print ( tracestate_text ( tracestate_parse ( slice_of_str v ) ) ) )
    ( nurl_println `]` )
}

@ repeated s unit i n → String { ^ ( string_repeat ( string_from unit ) n ) }

// Sixteen members, the last value `last` bytes long and the others 253.
@ half_list i last → String {
    : String out ( string_new )
    : ~ i k 1
    ~ <= k 16 {
        ( string_push_str out ? == k 1 `a=` `,a=` )
        ( string_append out ( repeated `v` ? == k 16 last 253 ) )
        = k + k 1
    }
    ^ out
}

@ keeps s label String v → v {
    ( yes label ( string_eq v ( string_from ( tracestate_text ( tracestate_parse ( string_bytes v ) ) ) ) ) )
}

// A member `key=vvv…` of `n` bytes at the end of `list`.
@ add String list s key i n → v {
    ? > ( string_len list ) 0 { ( string_push_char list 44 ) } {}
    ( string_push_str list key )
    ( string_push_char list 61 )
    ( string_append list ( repeated `v` - - n ( nurl_str_len key ) 1 ) )
}

// Each member's key and length, and the whole list's.
@ members s label TraceState t → v {
    ( nurl_print label )
    : ( Vec String ) all ( string_split ( string_from ( tracestate_text t ) ) `,` )
    ~ m all {
        ( nurl_print ` ` )
        ( nurl_print ( string_data ( string_substr m 0 1 ) ) )
        ( nurl_print ( nurl_str_int ( string_len m ) ) )
    }
    ( nurl_print `, in all ` )
    ( nurl_println_int ( nurl_str_len ( tracestate_text t ) ) )
}

@ parsed String list → TraceState { ^ ( tracestate_parse ( string_bytes list ) ) }

@ header s name s value → Header { ^ @ Header { ( string_from name ) ( string_from value ) } }

@ carried s label ( Vec Header ) hs → v {
    ( nurl_print label ) ( nurl_print `: ` )
    : String out ( http_trace_headers ( http_trace_context hs ) )
    ( nurl_print ? > ( string_len out ) 0 ( string_data out ) `none\r\n` )
}

@ main → i {
    // The two examples of the Recommendation, and what it refuses.
    ( parent `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01` )
    ( parent `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-00` )
    ( parent `00-ffffffffffffffffffffffffffffffff-ffffffffffffffff-ff` )
    ( parent `00-0123456789abcdeffedcba9876543210-08192a3b4c5d6e7f-02` )
    ( parent `00-00000000000000000000000000000000-00f067aa0ba902b7-01` )
    ( parent `00-4bf92f3577b34da6a3ce929d0e0e4736-0000000000000000-01` )
    ( parent `00-0000000000000000a3ce929d0e0e4736-00f067aa0ba902b7-01` )
    ( parent `00-4BF92F3577B34DA6A3CE929D0E0E4736-00f067aa0ba902b7-01` )
    ( parent `00-4bf92f3577b34da6a3ce929d0e0e473-00f067aa0ba902b7-01` )
    ( parent `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01-more` )
    ( parent `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-1` )
    ( parent `00_4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01` )
    ( parent `ff-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01` )
    ( parent `cc-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01` )
    ( parent `cc-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01-more` )
    ( parent `cc-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01.more` )
    ( parent `` )

    ( state `congo=t61rcWkgMzE,rojo=00f067aa0ba902b7` )
    ( state ` a=1 ,\tb=2,, c=x y ,` )
    ( state `a=1,a=2` )
    ( state `tenant@vendor=1` )
    ( state `0a@v=1` )
    ( state `0a=1` )
    ( state `a@0=1` )
    ( state `a@b@c=1` )
    ( state `@v=1` )
    ( state `A=1` )
    ( state `a` )
    ( state `a=` )
    ( state `=1` )
    ( state `a=1=2` )
    ( state `a=1,b,c=3` )
    : String k256 ( repeated `z` 256 )
    : String k257 ( repeated `z` 257 )
    ( string_push_str k256 `=1` ) ( string_push_str k257 `=1` )
    ( keeps `a key of 256:` k256 )
    ( keeps `a key of 257:` k257 )
    : String v256 ( string_from `a=` )
    ( string_append v256 ( repeated `v` 256 ) )
    ( keeps `a value of 256:` v256 )
    ( string_push_str v256 `v` )
    ( keeps `a value of 257:` v256 )
    : String m32 ( string_from `a=1` )
    : ~ i k 1
    ~ < k 32 { ( string_push_str m32 `,b=1` ) = k + k 1 }
    ( keeps `32 members:` m32 )
    : TraceState full ( tracestate_put ( tracestate_parse ( string_bytes m32 ) ) `new` `1` )
    ( yes `the 33rd pushes the last out:` == ( string_len m32 ) - ( nurl_str_len ( tracestate_text full ) ) 2 )
    ( string_push_str m32 `,b=1` )
    ( keeps `33 members:` m32 )

    // A list is 512 bytes long at most. A longer one loses whole members:
    // those over 128 bytes first, each time the last.
    : String fits ( string_new )
    ( add fits `a` 128 ) ( add fits `b` 128 ) ( add fits `c` 128 ) ( add fits `d` 125 )
    ( members `512 bytes:` ( parsed fits ) )
    ( members `…and one put in it:` ( tracestate_put ( parsed fits ) `n` `1` ) )
    ( members `…and a long one:` ( tracestate_put ( parsed fits ) `n` ( string_data ( repeated `v` 127 ) ) ) )
    ( string_push_str fits `v` )
    ( members `513 bytes:` ( parsed fits ) )
    : String mixed ( string_new )
    ( add mixed `a` 200 ) ( add mixed `b` 100 ) ( add mixed `c` 200 ) ( add mixed `d` 100 )
    ( members `long and short ones:` ( parsed mixed ) )
    : String front ( string_new )
    ( add front `a` 129 ) ( add front `b` 128 ) ( add front `c` 128 ) ( add front `d` 128 )
    ( members `the first one long:` ( parsed front ) )
    // (The longest member there may be is one byte too long to be alone.)
    : String one ( repeated `k` 256 )
    ( string_push_char one 61 )
    ( string_append one ( repeated `v` 256 ) )
    ( yes `one of 513 bytes, an empty list:` ( tracestate_is_empty ( parsed one ) ) )

    // An entry changed goes first; a bad one changes nothing.
    : TraceState t ( tracestate_parse ( slice_of_str `a=1,b=2,c=3` ) )
    ( nurl_println ( tracestate_text ( tracestate_put t `b` `9` ) ) )
    ( nurl_println ( tracestate_text ( tracestate_put t `d` `4` ) ) )
    ( nurl_println ( tracestate_text ( tracestate_put t `D` `4` ) ) )
    ( nurl_println ( tracestate_text ( tracestate_put t `d` `4,e=5` ) ) )
    ( nurl_println ( tracestate_text ( tracestate_del t `a` ) ) )
    ( nurl_println ( tracestate_text ( tracestate_del t `x` ) ) )
    ( yes `the last one gone, empty:` ( tracestate_is_empty ( tracestate_del ( tracestate_parse ( slice_of_str `a=1` ) ) `a` ) ) )
    : TraceState twice ( tracestate_parse ( slice_of_str `a=1,ab=0,a=2,b=3,a=4` ) )
    ( nurl_println ( tracestate_text ( tracestate_put twice `a` `9` ) ) )
    ( nurl_println ( tracestate_text ( tracestate_del twice `a` ) ) )
    ?? ( tracestate_get t `c` ) { T v → { ( nurl_println ( string_data v ) ) } F → {} }
    ( yes `no such key:` ?? ( tracestate_get t `cc` ) { T _ → F F → T } )

    // Headers: any case, one parent, states in order.
    : s tp `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01`
    : ( Vec Header ) hs ( vec_new [Header] )
    ( carried `no headers` hs )
    ( vec_push [Header] hs ( header `Host` `example.org` ) )
    ( vec_push [Header] hs ( header `tracestate` `a=1` ) )
    ( carried `a state alone` hs )
    ( vec_push [Header] hs ( header `TraceParent` tp ) )
    ( carried `both` hs )
    ( vec_push [Header] hs ( header `TraceState` `b=2` ) )
    ( carried `two states` hs )
    ( vec_push [Header] hs ( header `tracestate` `B=2` ) )
    ( carried `a bad state` hs )
    ( vec_push [Header] hs ( header `traceparent` tp ) )
    ( carried `two parents` hs )

    // The longest that is looked at, 8192 bytes, in one header and in two; a
    // byte more, and there is no list.
    : ( Vec Header ) long ( vec_new [Header] )
    ( vec_push [Header] long ( header `traceparent` tp ) )
    : String whole ( half_list 253 )
    ( string_push_char whole 44 )
    ( string_append whole ( half_list 254 ) )
    ( vec_push [Header] long ( header `tracestate` ( string_data whole ) ) )
    ( members `8192 bytes in one header:` . ( http_trace_context long ) state )
    : ?Header _one ( vec_pop [Header] long )
    ( vec_push [Header] long ( header `tracestate` ( string_data ( half_list 253 ) ) ) )
    ( vec_push [Header] long ( header `tracestate` ( string_data ( half_list 254 ) ) ) )
    ( members `and in two:` . ( http_trace_context long ) state )
    ( vec_push [Header] long ( header `tracestate` `` ) )
    ( yes `one byte more, no list:` ( tracestate_is_empty . ( http_trace_context long ) state ) )

    // New ids, and a child's.
    : SpanContext root ( span_context_root )
    : SpanContext child ( span_context_child root )
    ( yes `a root is valid and sampled:` & ( span_context_valid root ) ( span_context_sampled root ) )
    ( yes `a child is in its trace:` & & == . root hi . child hi == . root lo . child lo ! ( span_context_same root child ) )
    ( yes `two roots differ:` ! ( span_context_same root ( span_context_root ) ) )
    ( yes `the ids have their digits:` & == 32 ( string_len ( trace_id_hex root ) ) == 16 ( string_len ( span_id_hex root ) ) )

    // The current trace, put back on every way out.
    ( yes `none at first:` ! ( trace_active ) )
    {
        : TraceScope _a ( trace_enter root )
        ( yes `root is current:` ( span_context_same ( trace_current ) root ) )
        ( trace_with child \ → v { ( yes `child is current:` ( span_context_same ( trace_current ) child ) ) } )
        : !v PanicInfo r ( recover \ → v {
            : TraceScope _b ( trace_enter child )
            ( panic `out` )
        } )
        ( yes `root again after a panic:` ( span_context_same ( trace_current ) root ) )
    }
    ( yes `none at the end:` ! ( trace_active ) )
    ^ 0
}
