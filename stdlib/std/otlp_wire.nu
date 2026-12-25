// stdlib/std/otlp_wire.nu — protobuf, written front to back into a Vec that is
// used again.
//
// Attributes, spans, metrics and log records are kept as the bytes OTLP
// sends (stdlib/std/otel_attrs.nu says why). These are the few writers they share.
// A caller works out a message's length first, asks for that much room once,
// and writes; nothing is checked byte by byte and nothing is moved
// afterwards. That contract is the caller's, so the names begin with `_`:
// the general, checked codec is stdlib/ext/protobuf.nu.
//
// Every field number used here is below 16, so a tag is one byte.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

// ── lengths ────────────────────────────────────────────────────────

// Seven bits a byte: `bits` / 7, rounded up, for the 64 that there can be.
inline @ _wire_varint_len i x → i {
    : i bits - 64 ( nurl_clz | x 1 )
    ^ >> + * bits 9 64 6
}

// A length-delimited field of `n` bytes, tag and length included.
inline @ _wire_field_len i n → i { ^ + + 1 ( _wire_varint_len n ) n }

// …or nothing for an empty one, which proto3 leaves out.
inline @ _wire_opt_field_len i n → i { ^ ? == n 0 0 ( _wire_field_len n ) }

// ── writing ────────────────────────────────────────────────────────

// Room for `n` bytes past the end of `out`, and where it begins. They are
// part of `out` once _wire_wrote has said so.
inline @ _wire_room ( Vec u ) out i n → *u {
    ( _vec_reserve_more [u] out n )
    ^ # *u + # i ( vec_data [u] out ) ( vec_len [u] out )
}

inline @ _wire_wrote ( Vec u ) out i n → v {
    : b _ok ( vec_set_len [u] out + ( vec_len [u] out ) n )
}

// Each writes from `at` and returns where the next byte goes.

inline @ _wire_put_varint * u p i at i x → i {
    : ~ i k at
    : ~ u64 r # u64 x
    ~ >= r # u64 128 {
        = . p k # u | # i & r # u64 127 128
        = r >> r 7
        = k + k 1
    }
    = . p k # u # i r
    ^ + k 1
}

inline @ _wire_put_tag_len * u p i at i tag i n → i {
    = . p at # u tag
    ^ ( _wire_put_varint p + at 1 n )
}

inline @ _wire_put_raw * u p i at * u from i n → i {
    ( nurl_memcpy # s + # i p at # s from n )
    ^ + at n
}

inline @ _wire_put_bytes * u p i at i tag * u from i n → i {
    ^ ( _wire_put_raw p ( _wire_put_tag_len p at tag n ) from n )
}

// The low `width` bytes of `x`, 4 or 8 of them.
inline @ _wire_put_le * u p i at i x i width → i {
    ? == width 8 { ( slice_put_u64_le ( slice_from_raw [u] p + at 8 ) at x ) } {
        = . p at # u & x 255
        = . p + at 1 # u & >> x 8 255
        = . p + at 2 # u & >> x 16 255
        = . p + at 3 # u & >> x 24 255
    }
    ^ + at width
}

inline @ _wire_put_be64 * u p i at u64 x → i {
    ( slice_put_u64_le ( slice_from_raw [u] p + at 8 ) at ( nurl_bswap64 # i x ) )
    ^ + at 8
}

// ── appending ──────────────────────────────────────────────────────
//
// For whoever puts a message together out of parts that exist: each appends
// to `out`, which grows as it must.

@ otlp_push_tag_len ( Vec u ) out i tag i n → v {
    ( _wire_wrote out ( _wire_put_tag_len ( _wire_room out 11 ) 0 tag n ) )
}

@ otlp_push ( Vec u ) out ( Slice u ) bytes → v {
    ( _wire_wrote out ( _wire_put_raw ( _wire_room out . bytes len ) 0 . bytes data . bytes len ) )
}

@ otlp_push_bytes ( Vec u ) out i tag ( Slice u ) bytes → v {
    ( otlp_push_tag_len out tag . bytes len )
    ( otlp_push out bytes )
}

@ otlp_push_varint ( Vec u ) out i x → v { ( _wire_wrote out ( _wire_put_varint ( _wire_room out 10 ) 0 x ) ) }

// Eight bytes, the lowest first; and a field of them.
@ otlp_push_word ( Vec u ) out i x → v { ( _wire_wrote out ( _wire_put_le ( _wire_room out 8 ) 0 x 8 ) ) }

@ otlp_push_fixed ( Vec u ) out i tag i x → v {
    ( vec_push [u] out # u tag )
    ( otlp_push_word out x )
}

// ── reading back what was written here ─────────────────────────────

// The varint at `at`, which moves past it.
inline @ _wire_varint_at ( Slice u ) b inout i at → i {
    : ~ i x 0
    : ~ i shift 0
    : ~ i c 128
    ~ & >= c 128 < shift 64 {
        = c ( slice_byte b at )
        = x | x << & c 127 shift
        = shift + shift 7
        = at + at 1
    }
    ^ x
}
