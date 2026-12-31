// stdlib/std/otel_attrs.nu — attributes: the named values a span, a metric
// or a log record carries (OpenTelemetry's common attribute collection).
//
//   : ~ OtelAttrs a ( otel_attrs )
//   ( otel_attr_str a `cache.name` `users` )
//   ( otel_attr_int a `cache.size` 512 )
//
//   ( otel_attrs )                       → OtelAttrs  an empty collection
//   ( otel_attrs_limited max max_chars ) → OtelAttrs  at most `max`, texts cut to `max_chars`
//                                                     and byte strings to as many bytes
//   ( otel_attr_str   a key s )          → v
//   ( otel_attr_text  a key slice )      → v          text given as a view
//   ( otel_attr_int   a key i )          → v
//   ( otel_attr_float a key f )          → v
//   ( otel_attr_bool  a key b )          → v
//   ( otel_attr_bytes a key slice )      → v          bytes, sent as bytes
//   ( otel_attr_strs  a key vec )        → v          a list; and otel_attr_ints,
//                                                     otel_attr_floats, otel_attr_bools
//   ( otel_attr_map   a key attrs )      → v          a collection as a value
//   ( otel_attrs_count a ) ( otel_attrs_dropped a ) → i
//
// A key given again replaces its value. An attribute past the limit is not
// kept, only counted. Text that is not UTF-8 gets U+FFFD for its bad bytes:
// what a stranger puts in a URL must not spoil what a backend receives.
//
// The collection is held as the bytes OTLP sends: KeyValue messages one
// after another (opentelemetry/proto/common/v1/common.proto), each a field of
// the message around them. An attribute is written once, when it is given,
// and exporting it is a copy: no list, no string and no object in between.

$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/utf8.nu`

: i OTEL_ATTRS_MAX 128

// No collection, and no span, outgrows this, whatever it is given: what
// would make it is counted as dropped.
: i OTEL_ATTRS_MAX_BYTES 1048576

// `tag`: the field each KeyValue is of the message around it, a tag byte.
// `max_chars` < 0: no limit. `keys`: a bit a key, by __attr_bit: a key whose
// bit is clear has not been given.
: OtelAttrs { ( Vec u ) bytes i tag i count i dropped i max i max_chars u64 keys }

// KeyValueList.values, where nothing else is asked for.
: i __ATTR_TAG 10

@ _attrs_new i tag i max i max_chars i room → OtelAttrs {
    ^ ( _attrs_over ( vec_with_cap [u] room ) tag max max_chars )
}

// A collection that goes on at the end of `bytes`.
inline @ _attrs_over sink ( Vec u ) bytes i tag i max i max_chars → OtelAttrs {
    ^ @ OtelAttrs { bytes tag 0 0 max max_chars # u64 0 }
}

// The buffer of a collection that was given away and read goes to the next one
// its thread makes (core/vec.nu's stash).
: i __ATTRS_STASH 6
: i __ATTRS_KEEP 4096

@ otel_attrs → OtelAttrs { ^ ( _attrs_over ( vec_unstash [u] __ATTRS_STASH 0 ) __ATTR_TAG OTEL_ATTRS_MAX -1 ) }

@ _attrs_done sink OtelAttrs a → v { ( vec_stash [u] __ATTRS_STASH . a bytes __ATTRS_KEEP ) }

@ otel_attrs_limited i max i max_chars → OtelAttrs { ^ ( _attrs_new __ATTR_TAG max max_chars 0 ) }

@ otel_attrs_count OtelAttrs a → i { ^ . a count }

@ otel_attrs_dropped OtelAttrs a → i { ^ . a dropped }

// ── one key, one value ─────────────────────────────────────────────

// A bit of each byte of a word that is 128 or more.
: i __NOT_ASCII -9187201950435737472

// The bit all keys share that are not ASCII.
: i __OTHER_KEYS -9223372036854775808

// A key's bit, from its length, its first byte and its last eight. The
// factor gives the attributes of an HTTP, an RPC and a database span (the
// semantic conventions') a bit each, so adding one looks at no other. 0: the
// key is not ASCII, and __attr_open_any looks at it more closely.
// (Nearly every key is a constant, and its bit then is one: so not
// slice_u64_le, whose load LLVM leaves to the program.)
inline @ _attr_bit s key i n → u64 {
    : ( Slice u ) k ( slice_from_raw [u] # *u key n )
    : ~ i last 0
    : ~ i seen 0
    : ~ i j 0
    ? >= n 8 {
        = last ( _utf8_ld64 # *u key - n 8 )
        ~ < j - n 8 {
            = seen | seen ( _utf8_ld64 # *u key j )
            = j + j 8
        }
    } {
        ~ < j n {
            = last | last << ( slice_byte k j ) * j 8
            = j + j 1
        }
    }
    ? != 0 & | seen last __NOT_ASCII { ^ # u64 0 } {}
    : i mix ^^ ^^ last << n 56 << ( slice_byte k 0 ) 40
    ^ << # u64 1 >> * # u64 mix # u64 3790533972295231021 58
}

// The attribute `key` is taken out. (Its bit stays set: another key may
// have it.)
@ __attr_remove inout OtelAttrs a * u key i n → v {
    : *u p ( vec_data [u] . a bytes )
    : i total ( vec_len [u] . a bytes )
    : ( Slice u ) all ( slice_from_raw [u] p total )
    : ~ i at 0
    ~ < at total {
        : i tag ( slice_byte all at )
        : ~ i body + at 1
        : i len ( _wire_varint_at all body )
        : i end + body len
        ? == tag . a tag {
            : ~ i k + body 1
            : i kn ( _wire_varint_at all k )
            ? & == kn n ( slice_bytes_eq ( slice_from_raw [u] # *u + # i p k n ) ( slice_from_raw [u] key n ) ) {
                ( nurl_memmove # s + # i p at # s + # i p end - total end )
                : b _ok ( vec_set_len [u] . a bytes - total - end at )
                = . a count - . a count 1
                ^
            } {}
        } {}
        = at end
    }
}

// The writers below take a key with its length and its bit: where the key is
// a literal, both are worked out when the program is compiled.
//
// The attribute is written up to its value, whose `any` bytes (an
// AnyValue) are counted already: they go where this returns. Null: the
// attribute is not kept. A new key in ASCII whose attribute is shorter than
// 128 bytes, with room for it, is written here: no length in it takes a
// second byte.
inline @ __attr_open inout OtelAttrs a s key i kn u64 bit i any → *u {
    : i body + + kn any 4
    : i len ( vec_len [u] . a bytes )
    ? | | | | | | == kn 0 >= body 128 < - ( vec_cap [u] . a bytes ) len + body 2 > + len body - OTEL_ATTRS_MAX_BYTES 2
    == 0 # i bit != 0 # i & . a keys bit >= . a count . a max { ^ ( __attr_open_any a key kn bit any ) } {}
    // (The length first: it is checked against what was read just now.)
    : b _ok ( vec_set_len [u] . a bytes + + len body 2 )
    = . a keys | . a keys bit
    = . a count + . a count 1
    : *u p # *u + # i ( vec_data [u] . a bytes ) len
    = . p 0 # u . a tag
    = . p 1 # u body
    = . p 2 # u 10
    = . p 3 # u kn
    ( nurl_memcpy # s + # i p 4 key kn )
    = . p + kn 4 # u 18
    = . p + kn 5 # u any
    ^ # *u + # i p + kn 6
}

@ __attr_open_any inout OtelAttrs a s key i kn u64 bit i any → *u {
    ? == kn 0 { ^ # *u 0 } {}
    ? == 0 # i bit {
        : String good ( _text_repaired ( slice_from_raw [u] # *u key kn ) -1 )
        ^ ( __attr_open_any a ( string_data good ) ( string_len good ) # u64 __OTHER_KEYS any )
    } {}
    ? != 0 # i & . a keys bit { ( __attr_remove a # *u key kn ) } {}
    : i body + ( _wire_field_len kn ) ( _wire_field_len any )
    : i total ( _wire_field_len body )
    ? | >= . a count . a max > total - OTEL_ATTRS_MAX_BYTES ( vec_len [u] . a bytes ) {
        = . a dropped + . a dropped 1
        ^ # *u 0
    } {}
    = . a keys | . a keys bit
    = . a count + . a count 1
    : *u p ( _wire_room . a bytes total )
    : ~ i at ( _wire_put_tag_len p 0 . a tag body )
    = at ( _wire_put_bytes p at 10 # *u key kn )
    = at ( _wire_put_tag_len p at 18 any )
    ( _wire_wrote . a bytes total )
    ^ # *u + # i p at
}

inline @ __attr_delimited inout OtelAttrs a s key i kn u64 bit i any_tag ( Slice u ) v → v {
    : *u p ( __attr_open a key kn bit ( _wire_field_len . v len ) )
    ? != 0 # i p { : i _end ( _wire_put_bytes p 0 any_tag . v data . v len ) } {}
}

// …for a value put together here: a list, a map, a byte string.
@ __attr_built inout OtelAttrs a s key i any_tag ( Slice u ) v → v {
    : i kn ( nurl_str_len key )
    ( __attr_delimited a key kn ( _attr_bit key kn ) any_tag v )
}

// ── text ───────────────────────────────────────────────────────────

// Every byte below 128?
inline @ _text_is_ascii ( Slice u ) v → b {
    : i n . v len
    ? < n 8 {
        : ~ i seen 0
        : ~ i k 0
        ~ < k n {
            = seen | seen ( slice_byte v k )
            = k + k 1
        }
        ^ < seen 128
    } {}
    // The last word overlaps the one before it.
    : ~ i seen ( slice_u64_le v - n 8 )
    : ~ i k 0
    ~ < k - n 8 {
        = seen | seen ( slice_u64_le v k )
        = k + k 8
    }
    ^ == 0 & seen __NOT_ASCII
}

// `v` as UTF-8 of at most `max_chars` characters (< 0: any number), each bad
// byte U+FFFD.
@ _text_repaired ( Slice u ) v i max_chars → String {
    : String out ( string_with_cap . v len )
    : ~ i chars 0
    : ~ i at 0
    ~ & < at . v len | < max_chars 0 < chars max_chars {
        : Utf8Dec d ( utf8_decode_at v at )
        ? != . d ok 0 { ( string_push_window out v at . d width ) } { ( utf8_push_cp out UTF8_REPLACEMENT ) }
        = at + at . d width
        = chars + chars 1
    }
    ^ out
}

inline @ _attr_text inout OtelAttrs a s key i kn u64 bit ( Slice u ) v → v {
    ? & | < . a max_chars 0 <= . v len . a max_chars ( _text_is_ascii v ) { ( __attr_delimited a key kn bit 10 v ) ^ } {}
    ( __attr_text_repaired a key kn bit v )
}

@ __attr_text_repaired inout OtelAttrs a s key i kn u64 bit ( Slice u ) v → v {
    : String clean ( _text_repaired v . a max_chars )
    ( __attr_delimited a key kn bit 10 ( string_bytes clean ) )
}

inline @ otel_attr_text inout OtelAttrs a s key ( Slice u ) v → v {
    : i kn ( nurl_str_len key )
    ( _attr_text a key kn ( _attr_bit key kn ) v )
}

inline @ otel_attr_str inout OtelAttrs a s key s v → v { ( otel_attr_text a key ( slice_of_str v ) ) }

// ── numbers, flags, bytes ──────────────────────────────────────────

inline @ _attr_int inout OtelAttrs a s key i kn u64 bit i v → v {
    : *u p ( __attr_open a key kn bit + 1 ( _wire_varint_len v ) )
    ? != 0 # i p { : i _end ( _wire_put_tag_len p 0 24 v ) } {}
}

inline @ otel_attr_int inout OtelAttrs a s key i v → v {
    : i kn ( nurl_str_len key )
    ( _attr_int a key kn ( _attr_bit key kn ) v )
}

inline @ _attr_bool inout OtelAttrs a s key i kn u64 bit b v → v {
    : *u p ( __attr_open a key kn bit 2 )
    ? != 0 # i p { : i _end ( _wire_put_tag_len p 0 16 ? v 1 0 ) } {}
}

inline @ otel_attr_bool inout OtelAttrs a s key b v → v {
    : i kn ( nurl_str_len key )
    ( _attr_bool a key kn ( _attr_bit key kn ) v )
}

inline @ _attr_float inout OtelAttrs a s key i kn u64 bit f v → v {
    : *u p ( __attr_open a key kn bit 9 )
    ? != 0 # i p {
        = . p 0 # u 33
        : i _end ( _wire_put_le p 1 ( f64_to_bits v ) 8 )
    } {}
}

inline @ otel_attr_float inout OtelAttrs a s key f v → v {
    : i kn ( nurl_str_len key )
    ( _attr_float a key kn ( _attr_bit key kn ) v )
}

@ otel_attr_bytes inout OtelAttrs a s key ( Slice u ) v → v {
    ( __attr_built a key 58 ? & >= . a max_chars 0 > . v len . a max_chars ( slice_prefix [u] v . a max_chars ) v )
}

// ── lists and maps ─────────────────────────────────────────────────

// One element of an ArrayValue: a field 1 holding an AnyValue of `any`
// bytes, which go where this returns.
@ __elem_open ( Vec u ) out i any → *u {
    : *u p ( _wire_room out ( _wire_field_len any ) )
    : i at ( _wire_put_tag_len p 0 10 any )
    ( _wire_wrote out + at any )
    ^ # *u + # i p at
}

@ otel_attr_strs inout OtelAttrs a s key ( Vec String ) vs → v {
    : ( Vec u ) out ( vec_new [u] )
    : ~ i k 0
    ~ < k ( vec_len [String] vs ) {
        : String clean ( _text_repaired ( string_bytes ( vec_at [String] vs k ) ) . a max_chars )
        : ( Slice u ) t ( string_bytes clean )
        : i _end ( _wire_put_bytes ( __elem_open out ( _wire_field_len . t len ) ) 0 10 . t data . t len )
        = k + k 1
    }
    ( __attr_built a key 42 ( slice_from_vec [u] out ) )
}

@ otel_attr_ints inout OtelAttrs a s key ( Vec i ) vs → v {
    : ( Vec u ) out ( vec_new [u] )
    ~ x vs { : i _end ( _wire_put_tag_len ( __elem_open out + 1 ( _wire_varint_len x ) ) 0 24 x ) }
    ( __attr_built a key 42 ( slice_from_vec [u] out ) )
}

@ otel_attr_floats inout OtelAttrs a s key ( Vec f ) vs → v {
    : ( Vec u ) out ( vec_new [u] )
    ~ x vs {
        : *u p ( __elem_open out 9 )
        = . p 0 # u 33
        : i _end ( _wire_put_le p 1 ( f64_to_bits x ) 8 )
    }
    ( __attr_built a key 42 ( slice_from_vec [u] out ) )
}

@ otel_attr_bools inout OtelAttrs a s key ( Vec b ) vs → v {
    : ( Vec u ) out ( vec_new [u] )
    ~ x vs { : i _end ( _wire_put_tag_len ( __elem_open out 2 ) 0 16 ? x 1 0 ) }
    ( __attr_built a key 42 ( slice_from_vec [u] out ) )
}

@ otel_attr_map inout OtelAttrs a s key OtelAttrs v → v {
    : ( Vec u ) out ( vec_with_cap [u] ( vec_len [u] . v bytes ) )
    ( _attrs_copy out v 10 )
    ? < . a max_chars 0 { ( __attr_built a key 50 ( slice_from_vec [u] out ) ) ^ } {}
    : ( Vec u ) cut ( vec_with_cap [u] ( vec_len [u] out ) )
    ( __items_cut cut ( slice_from_vec [u] out ) . a max_chars T )
    ( __attr_built a key 50 ( slice_from_vec [u] cut ) )
}

// The attributes of `a` at the end of `out`, as fields of tag byte `tag`.
@ _attrs_copy ( Vec u ) out OtelAttrs a i tag → v {
    : i n ( vec_len [u] . a bytes )
    : *u p ( _wire_room out n )
    : i _end ( _wire_put_raw p 0 ( vec_data [u] . a bytes ) n )
    ( _wire_wrote out n )
    ? != tag . a tag {
        : ( Slice u ) copy ( slice_from_raw [u] p n )
        : ~ i at 0
        ~ < at n {
            = . p at # u tag
            : ~ i body + at 1
            : i len ( _wire_varint_at copy body )
            = at + body len
        }
    } {}
}

// The collection's bytes; nothing may be added to it any more.
@ _attrs_take_bytes inout OtelAttrs a → ( Vec u ) {
    ^ ( mem_replace [( Vec u )] . a bytes @ ( Vec u ) { # s 0 } )
}

// The AnyValue in `any` with its text, at any depth, cut to `max_chars`.
@ __any_cut ( Vec u ) out ( Slice u ) any i max_chars → v {
    : ~ i at 0
    ~ < at . any len {
        : i tag ( slice_byte any at )
        ? | | | == tag 10 == tag 42 == tag 50 == tag 58 {
            : ~ i body + at 1
            : i len ( _wire_varint_at any body )
            : ( Slice u ) inner ( slice_window [u] any body len )
            ? == tag 10 {
                : String cut ( _text_repaired inner max_chars )
                ( otlp_push_bytes out 10 ( string_bytes cut ) )
            } {
                ? == tag 58 { ( otlp_push_bytes out 58 ( slice_prefix [u] inner ? < len max_chars len max_chars ) ) } {
                    : ( Vec u ) items ( vec_with_cap [u] len )
                    ( __items_cut items inner max_chars == tag 50 )
                    ( otlp_push_bytes out tag ( slice_from_vec [u] items ) )
                }
            }
            = at + body len
        } {
            // A number or a flag has no length.
            ( otlp_push out ( slice_window [u] any at - . any len at ) )
            = at . any len
        }
    }
}

// The items of a list (field 1: an AnyValue) or of a map (field 1: a
// KeyValue, whose field 2 is the value).
@ __items_cut ( Vec u ) out ( Slice u ) items i max_chars b map → v {
    : ~ i at 0
    ~ < at . items len {
        : ~ i body + at 1
        : i len ( _wire_varint_at items body )
        : ( Slice u ) item ( slice_window [u] items body len )
        : ( Vec u ) cut ( vec_with_cap [u] len )
        ? ! map { ( __any_cut cut item max_chars ) } {
            : ~ i k 1
            : i kn ( _wire_varint_at item k )
            : i key_end + k kn
            : ~ i any + key_end 1
            : i any_n ( _wire_varint_at item any )
            : ( Vec u ) value ( vec_with_cap [u] any_n )
            ( __any_cut value ( slice_window [u] item any any_n ) max_chars )
            ( otlp_push cut ( slice_window [u] item 0 key_end ) )
            ( otlp_push_bytes cut 18 ( slice_from_vec [u] value ) )
        }
        ( otlp_push_bytes out 10 ( slice_from_vec [u] cut ) )
        = at + body len
    }
}

// Every attribute of `from` at once, as one copy, where nothing stands against
// it: no key of theirs in `a`, no limit that cuts. F: nothing was done.
@ _attrs_append inout OtelAttrs a OtelAttrs from → b {
    : i n ( vec_len [u] . from bytes )
    ? || != 0 # i & . a keys . from keys || >= . a max_chars 0
    || > + . a count . from count . a max > + ( vec_len [u] . a bytes ) n OTEL_ATTRS_MAX_BYTES { ^ F } {}
    : *u p ( _wire_room . a bytes n )
    : i _end ( _wire_put_raw p 0 ( vec_data [u] . from bytes ) n )
    ? != . a tag . from tag {
        // Each begins with the tag of whom it belongs to, a byte.
        : ( Slice u ) all ( slice_from_raw [u] p n )
        : ~ i at 0
        ~ < at n {
            = . p at # u . a tag
            : ~ i body + at 1
            : i len ( _wire_varint_at all body )
            = at + body len
        }
    } {}
    ( _wire_wrote . a bytes n )
    = . a keys | . a keys . from keys
    = . a count + . a count . from count
    = . a dropped + . a dropped . from dropped
    ^ T
}

// Each attribute of `from` is given to `a`, within its limits.
@ _attrs_merge inout OtelAttrs a OtelAttrs from → v {
    ? ( _attrs_append a from ) { ^ } {}
    : ( Slice u ) all ( slice_from_vec [u] . from bytes )
    : ~ i at 0
    ~ < at . all len {
        : ~ i body + at 1
        : i len ( _wire_varint_at all body )
        : i end + body len
        : ~ i k + body 1
        : i kn ( _wire_varint_at all k )
        : ~ i any + + k kn 1
        : i any_n ( _wire_varint_at all any )
        : String key ( string_from_slice all k kn )
        : ( Vec u ) cut ( vec_new [u] )
        ? >= . a max_chars 0 { ( __any_cut cut ( slice_window [u] all any any_n ) . a max_chars ) } {}
        : ( Slice u ) value ? >= . a max_chars 0 ( slice_from_vec [u] cut ) ( slice_window [u] all any any_n )
        : *u p ( __attr_open a ( string_data key ) kn ( _attr_bit ( string_data key ) kn ) . value len )
        ? != 0 # i p { : i _end ( _wire_put_raw p 0 . value data . value len ) } {}
        = at end
    }
    = . a dropped + . a dropped . from dropped
}
