// stdlib/std/baggage.nu — names and values that go along with a request, from
// service to service: OpenTelemetry's baggage, in W3C Baggage's header
// (w3.org/TR/baggage).
//
// The first service knows whose order it is, and the fifth one would like to:
//
//   : BaggageScope _b ( baggage_enter ( baggage_set ( baggage_current ) `shop.tenant` `acme` ) )
//   …                                     // here, in what this starts, and in who it calls
//   ?? ( baggage_get ( baggage_current ) `shop.tenant` ) { T who → … F → … }
//
// Like the current trace it belongs to the running fiber or thread, and what
// that starts begins with it. It is no part of a span: who wants it there
// writes it there.
//
// Everybody a request passes reads it, and anybody may have written it. Keep
// secrets out of it, and do not decide by it who may do what. It leaves the
// program, and a caller's is let in, only where that was turned on:
// packages/otel does (OTEL_PROPAGATORS), or ( baggage_propagate T ).
//
//   ( baggage_none )                        → Baggage
//   ( baggage_get b key )                   → ?String
//   ( baggage_set b key value )             → Baggage   a new one: a Baggage never changes
//   ( baggage_set_with b key value meta )   → Baggage   …with metadata, W3C's properties
//   ( baggage_remove b key )                → Baggage
//   ( baggage_count b )                     → i
//   ( baggage_each b \ s key s value s meta → v { … } )
//
//   ( baggage_current )                     → Baggage
//   ( baggage_enter b )                     → BaggageScope   current until the scope ends
//   ( baggage_with b body )                 → v              …while body runs
//
//   ( baggage_parse header )                → Baggage   what a caller sent
//   ( baggage_text b )                      → String    what to send, empty for none
//   ( baggage_propagate on )                → v
//   ( baggage_crosses )                     → b

$ `stdlib/core/mem.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/utf8.nu`

// What a header may hold: W3C's own limits, which everybody has to pass on.
: i BAGGAGE_MAX_MEMBERS 64
: i BAGGAGE_MAX_BYTES 8192

: BaggageMember { String key String value String meta }

: Baggage { ( Shared ( Vec BaggageMember ) ) ctl }

// SAFETY: (of both) nothing changes the members once they are made, and what is
// read of them is copied out; the count of owners is changed atomically.
unsafe % Send Baggage {}

// SAFETY: as Send, above.
unsafe % Sync Baggage {}

@ Baggage_share Baggage b → Baggage { ^ @ Baggage { ( shared_clone [( Vec BaggageMember )] . b ctl ) } }

@ Baggage_drop sink Baggage b → v {}

@ baggage_none → Baggage { ^ @ Baggage { ( shared_null [( Vec BaggageMember )] ) } }

inline @ baggage_is_empty Baggage b → b { ^ == 0 ( shared_addr [( Vec BaggageMember )] . b ctl ) }

@ __members Baggage b → ( Vec BaggageMember ) {
    ^ ? ( baggage_is_empty b ) ( vec_new [BaggageMember] ) ( mem_dup . ( shared_ptr [( Vec BaggageMember )] . b ctl ) 0 )
}

@ __of sink ( Vec BaggageMember ) all → Baggage {
    ? == 0 ( vec_len [BaggageMember] all ) { ^ ( baggage_none ) } {}
    ^ @ Baggage { ( shared_new [( Vec BaggageMember )] all ) }
}

@ baggage_count Baggage b → i { ^ ( vec_len [BaggageMember] ( __members b ) ) }

@ baggage_get Baggage b s key → ?String {
    : ( Vec BaggageMember ) all ( __members b )
    ~ m all { ? != 0 ( nurl_str_eq ( string_data . m key ) key ) { ^ @ ?String { T ( string_clone . m value ) } } {} }
    ^ @ ?String { F }
}

@ baggage_each Baggage b ( @ v s s s ) f → v {
    : ( Vec BaggageMember ) all ( __members b )
    ~ m all { ( f ( string_data . m key ) ( string_data . m value ) ( string_data . m meta ) ) }
}

@ baggage_remove Baggage b s key → Baggage {
    : ( Vec BaggageMember ) all ( __members b )
    ( vec_retain [BaggageMember] all \ BaggageMember m → b { ^ == 0 ( nurl_str_eq ( string_data . m key ) key ) } )
    ^ ( __of all )
}

@ baggage_set Baggage b s key s value → Baggage { ^ ( baggage_set_with b key value `` ) }

@ baggage_set_with Baggage b s key s value s meta → Baggage {
    : ( Vec BaggageMember ) all ( __members b )
    ? == 0 ( nurl_str_len key ) { ^ ( __of all ) } {}
    ( __put all ( string_from key ) ( string_from value ) ( string_from meta ) )
    ^ ( __of all )
}

@ __put ( Vec BaggageMember ) all sink String key sink String value sink String meta → v {
    : BaggageMember now @ BaggageMember { key value meta }
    : ~ i k 0
    ~ < k ( vec_len [BaggageMember] all ) {
        ? ( string_eq . ( vec_at [BaggageMember] all k ) key . now key ) { ( vec_put [BaggageMember] all k now ) ^ } {}
        = k + k 1
    }
    ( vec_push [BaggageMember] all now )
}

// ── the running code's ─────────────────────────────────────────────

: ~ i g_baggage 0

@ __baggage_local → ( FiberLocal Baggage ) { ^ ( fiber_local_once [Baggage] # *u ( mem_addr g_baggage ) ) }

@ baggage_current → Baggage { ^ ?? ( fiber_local_get [Baggage] ( __baggage_local ) ) { T b → b F → ( baggage_none ) } }

: BaggageScope { ? ( FiberLocalHold Baggage ) hold }

% NotSend BaggageScope {}

@ baggage_enter Baggage b → BaggageScope {
    ^ @ BaggageScope { @ ?( FiberLocalHold Baggage ) { T ( fiber_local_enter [Baggage] ( __baggage_local ) ( mem_dup b ) ) } }
}

// A scope that changes nothing.
inline @ baggage_stay → BaggageScope { ^ @ BaggageScope { @ ?( FiberLocalHold Baggage ) { F } } }

@ baggage_with Baggage b ( @ v ) body → v {
    : BaggageScope _b ( baggage_enter b )
    ( body )
}

// ── to and from other services ─────────────────────────────────────

: ~ b g_baggage_crosses F

@ baggage_propagate b on → v { = g_baggage_crosses on }

inline @ baggage_crosses → b { ^ g_baggage_crosses }

@ __find ( Slice u ) v i c i from → i {
    : ~ i k from
    ~ && < k . v len != c ( slice_byte v k ) { = k + k 1 }
    ^ k
}

// RFC 7230's token, which a key has to be.
@ __token ( Slice u ) w → b {
    ? == . w len 0 { ^ F } {}
    : ( Slice u ) others ( slice_of_str `(),/:;<=>?@[\\]{}"` )
    : ~ i k 0
    ~ < k . w len {
        : i c ( slice_byte w k )
        ? || || <= c 32 >= c 127 < ( __find others c 0 ) . others len { ^ F } {}
        = k + k 1
    }
    ^ T
}

// v[from..to) without the blanks around it.
@ __trimmed ( Slice u ) v i from i to → ( Slice u ) {
    : ~ i a from
    : ~ i z to
    ~ && < a z | == ( slice_byte v a ) 32 == ( slice_byte v a ) 9 { = a + a 1 }
    ~ && < a z | == ( slice_byte v - z 1 ) 32 == ( slice_byte v - z 1 ) 9 { = z - z 1 }
    ^ ( slice_window [u] v a - z a )
}

@ __hex i c → i {
    ^ ? & >= c 48 <= c 57 - c 48 ? & >= c 65 <= c 70 - c 55 ? & >= c 97 <= c 102 - c 87 -1
}

@ __decoded ( Slice u ) v → String {
    : String out ( string_with_cap . v len )
    : ~ i k 0
    ~ < k . v len {
        : i c ( slice_byte v k )
        : i high ? && == c 37 < + k 2 . v len ( __hex ( slice_byte v + k 1 ) ) -1
        : i low ? >= high 0 ( __hex ( slice_byte v + k 2 ) ) -1
        : i byte ? >= low 0 | << high 4 low c
        // (A NUL would end the value for everybody who reads it as text.)
        ? == byte 0 { ( utf8_push_cp out UTF8_REPLACEMENT ) } { ( string_push_char out byte ) }
        = k + k ? >= low 0 3 1
    }
    ^ ? ( _text_is_ascii ( string_bytes out ) ) out ( _text_repaired ( string_bytes out ) -1 )
}

// A caller's `baggage` header; several are one list, joined with commas. What
// is not well formed is left out, and so is what is over the limits.
@ baggage_parse ( Slice u ) header → Baggage {
    : ( Vec BaggageMember ) all ( vec_new [BaggageMember] )
    : ~ i at 0
    : ~ i bytes 0
    ~ && < at . header len < ( vec_len [BaggageMember] all ) BAGGAGE_MAX_MEMBERS {
        : i end ( __find header 44 at )
        : ( Slice u ) member ( __trimmed header at end )
        = at + end 1
        = bytes + + bytes . member len 1
        ? > - bytes 1 BAGGAGE_MAX_BYTES { ^ ( __of all ) } {}
        : i semi ( __find member 59 0 )
        : i eq ( __find member 61 0 )
        ? < eq semi {
            : ( Slice u ) key ( __trimmed member 0 eq )
            : ( Slice u ) value ( __trimmed member + eq 1 semi )
            : ( Slice u ) meta ? < semi . member len ( __trimmed member + semi 1 . member len ) ( slice_empty [u] )
            ? && ( __token key ) ( __printable value ) {
                ( __put all ( string_from_slice key 0 . key len ) ( __decoded value ) ? ( __printable meta ) ( string_from_slice meta 0 . meta len ) ( string_new ) )
            } {}
        } {}
    }
    ^ ( __of all )
}

// (A header's value is that already, one from elsewhere may not be.)
@ __printable ( Slice u ) v → b {
    : ~ i k 0
    ~ < k . v len {
        : i c ( slice_byte v k )
        ? | & < c 32 != c 9 >= c 127 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __push_encoded String out String value → v {
    : ( Slice u ) v ( string_bytes value )
    : ~ i k 0
    ~ < k . v len {
        : i c ( slice_byte v k )
        : b plain & & > c 32 < c 127 & & & & != c 34 != c 44 != c 59 != c 92 != c 37
        ? plain { ( string_push_char out c ) } {
            : s digits `0123456789ABCDEF`
            ( string_push_char out 37 )
            ( string_push_char out ( nurl_str_get digits >> c 4 ) )
            ( string_push_char out ( nurl_str_get digits & c 15 ) )
        }
        = k + k 1
    }
}

// The header's value. A member whose key cannot stand in one stays here, and
// so do those past the limits.
@ baggage_text Baggage b → String {
    : String out ( string_new )
    : ( Vec BaggageMember ) all ( __members b )
    : ~ i n 0
    ~ m all {
        ? && < n BAGGAGE_MAX_MEMBERS ( __token ( string_bytes . m key ) ) {
            : String one ( string_clone . m key )
            ( string_push_char one 61 )
            ( __push_encoded one . m value )
            ? && > ( string_len . m meta ) 0 ( __meta_ok . m meta ) {
                ( string_push_char one 59 )
                ( string_append one . m meta )
            } {}
            ? <= + + ( string_len out ) ? > n 0 1 0 ( string_len one ) BAGGAGE_MAX_BYTES {
                ? > n 0 { ( string_push_char out 44 ) } {}
                ( string_append out one )
                = n + n 1
            } {}
        } {}
    }
    ^ out
}

// (It goes out as it is, so it must not begin a member, or a header, of its own.)
@ __meta_ok String meta → b {
    : ( Slice u ) v ( string_bytes meta )
    ^ && ( __printable v ) == . v len ( __find v 44 0 )
}
