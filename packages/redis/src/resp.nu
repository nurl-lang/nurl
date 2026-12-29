// packages/redis/src/resp.nu — RESP (REdis Serialization Protocol, RESP2)
// codec, pure and I/O-free so it can be unit-tested without a server.
//
// A request is an array of bulk strings:
//   *<n>\r\n  ( $<len>\r\n<arg>\r\n ) x n
//
// A reply is one of: simple string (+), error (-), integer (:), bulk
// string ($, with $-1 = nil) or array (*, with *-1 = nil). Arrays nest
// to any depth (pub/sub, XRANGE, COMMAND, …), so a reply is decoded into a
// flat node arena — a `Vec RNode` — and one list of node indices, of which an
// array node has a run: its elements. A reply is a plain value: dropping it
// drops both.
//
//   ( resp_encode args )            → ( Vec u )      request bytes
//   ( resp_parse buf start )        → RespParse      one reply (or Incomplete)
//   ( resp_scan_new start )         → RespScan       how far a reply has come in
//   ( resp_scan at buf )            → i              0 whole · 1 more to come · 2 malformed
//   ( resp_reply_free reply )       → v              early release (optional)
//
// Node walking (power users):
//   resp_reply_root / resp_node_kind / resp_node_int / resp_node_str /
//   resp_node_is_nil / resp_node_arr_len / resp_node_arr_at

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`

// RNode.kind: 0 nil · 1 integer · 2 string (simple or bulk) · 3 error · 4 array
: RNode {
    i kind
    i ival  // integer value; for arrays, the element count
    String sval  // string / error text (empty otherwise)
    i first  // for arrays, where its elements begin in the reply's `kids`
}

// A decoded reply: the node arena, the elements of its arrays, one array's
// behind the other's, and the index of the root node.
: RedisReply {
    ( Vec RNode ) nodes
    ( Vec i ) kids
    i root
}

// Result of one parse attempt over a byte buffer.
//   status: 0 ok · 1 incomplete (need more bytes) · 2 malformed
//   consumed: bytes consumed from `start` when status == 0
: RespParse {
    i status
    RedisReply reply
    i consumed
}

// Mutable parse state: the reply's two lists, the status and the cursor.
: RespBuilder {
    ( Vec RNode ) nodes
    ( Vec i ) kids
    i status
    i cur
}

// An array that is being read: how many elements it has, and where they begin
// among the values read that belong to no whole array yet.
: RespOpen { i want i base }

// ── encoding ───────────────────────────────────────────────────────

@ __resp_push_crlf ( Vec u ) v → v {
    ( vec_push [u] v # u 13 ) ( vec_push [u] v # u 10 )
}

// Append the decimal ASCII of `n` (handles negatives, for completeness).
@ __resp_push_int_ascii ( Vec u ) v i n → v {
    ? == n 0 { ( vec_push [u] v # u 48 ) } {
        : ~ i x n
        ? < x 0 { ( vec_push [u] v # u 45 ) = x - 0 x } {}
        : ( Vec u ) tmp ( vec_new [u] )
        ~ > x 0 { ( vec_push [u] tmp # u + 48 % x 10 ) = x / x 10 }
        : ~ i k ( vec_len [u] tmp )
        ~ > k 0 {
            = k - k 1
            ( vec_push [u] v ?? ( vec_get [u] tmp k ) { T b → b F _ → # u 48 } )
        }
    }
}

// Encode a command — an array of bulk strings — into RESP request bytes.
@ resp_encode ( Vec String ) args → ( Vec u ) {
    : i n ( vec_len [String] args )
    : ( Vec u ) out ( vec_new [u] )
    ( vec_push [u] out # u 42 )  // '*'
    ( __resp_push_int_ascii out n )
    ( __resp_push_crlf out )
    : ~ i k 0
    ~ < k n {
        : String a ?? ( vec_get [String] args k ) { T x → x F _ → ( string_new ) }
        : i alen ( string_len a )
        ( vec_push [u] out # u 36 )  // '$'
        ( __resp_push_int_ascii out alen )
        ( __resp_push_crlf out )
        ( bytes_extend_slice out ( string_bytes a ) )
        ( __resp_push_crlf out )
        = k + k 1
    }
    ^ out
}

// ── decoding ───────────────────────────────────────────────────────

// Index of a '\r' at k with '\n' at k+1, scanning [from,end). -1 if the
// line is not yet complete in the buffer.
@ __resp_find_crlf ( Slice u ) buf i from → i {
    : ~ i k from
    ~ < k - . buf len 1 {
        ? & == ( slice_byte buf k ) 13 == ( slice_byte buf + k 1 ) 10 { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ __resp_slice ( Slice u ) buf i from i to → String {
    ^ ( string_from_slice buf from - to from )
}

// The signed decimal integer that buf[from,to) is, all of it; F where it is
// none, or none that fits.
@ __resp_parse_int ( Slice u ) buf i from i to → ?i {
    : i c0 ? < from to ( slice_byte buf from ) 0
    : b neg == c0 45
    : ~ i k ? | neg == c0 43 + from 1 from
    ? >= k to { ^ @ ?i { F } } {}
    // (built downwards, so that the least integer needs no case of its own)
    : ~ i v 0
    ~ < k to {
        : i d - ( slice_byte buf k ) 48
        ? | | < d 0 > d 9 < v / + -9223372036854775807 d 10 {
            ? & & & >= d 0 <= d 9 >= v -922337203685477580 & neg == d 8 {} { ^ @ ?i { F } }
        } {}
        = v - * v 10 d
        = k + k 1
    }
    ^ @ ?i { T ? neg v - 0 v }
}

// What the first line of a `$` or a `*` says of what follows: a count, -1
// for nil, -2 for no such thing.
@ __resp_count ( Slice u ) buf i from i to → i {
    ^ ?? ( __resp_parse_int buf from to ) { T n → ? >= n -1 n -2 F → -2 }
}

// Append a node to the arena; returns its index.
@ __rb_push inout RespBuilder b i kind i ival sink String sval → i {
    : i idx ( vec_len [RNode] . b nodes )
    ( vec_push [RNode] . b nodes @ RNode { kind ival sval ( vec_len [i] . b kids ) } )
    ^ idx
}

// Read what begins at the builder's cursor: a value, whose node index it is,
// or the head of an array of n elements, 0 < n: -1 - n. -1 with b.status set
// to 1 (incomplete) or 2 (malformed).
@ __resp_item inout RespBuilder b ( Slice u ) buf → i {
    : i pos . b cur
    ? >= pos . buf len { = . b status 1 ^ -1 } {}
    : i tb ( slice_byte buf pos )
    : i ls + pos 1
    : i le ( __resp_find_crlf buf ls )
    ? < le 0 { = . b status 1 ^ -1 } {}
    = . b cur + le 2

    ? == tb 43 { ^ ( __rb_push b 2 0 ( __resp_slice buf ls le ) ) } {}  // '+' simple string
    ? == tb 45 { ^ ( __rb_push b 3 0 ( __resp_slice buf ls le ) ) } {}  // '-' error
    ? == tb 58 {  // ':' integer
        ?? ( __resp_parse_int buf ls le ) {
            T v → { ^ ( __rb_push b 1 v ( string_new ) ) }
            F → { = . b status 2 ^ -1 }
        }
    } {}
    : i n ? | == tb 36 == tb 42 ( __resp_count buf ls le ) -2
    ? == n -2 { = . b status 2 ^ -1 } {}  // unknown type byte, or no count
    ? == n -1 { ^ ( __rb_push b 0 0 ( string_new ) ) } {}  // $-1, *-1 → nil
    ? == tb 42 { ^ ? == n 0 ( __rb_push b 4 0 ( string_new ) ) - -1 n } {}  // '*' array
    // '$' bulk string
    : i dstart + le 2
    ? > n - - . buf len dstart 2 { = . b status 1 ^ -1 } {}  // need data + CRLF
    = . b cur + + dstart n 2
    ^ ( __rb_push b 2 0 ( __resp_slice buf dstart + dstart n ) )
}

// Parse one whole value at the builder's cursor. Returns its node index, or
// -1 with b.status set to 1 (incomplete) or 2 (malformed). How deep a server
// nests its reply costs memory here, not our own stack.
@ __resp_val inout RespBuilder b ( Slice u ) buf → i {
    // The values read that belong to no whole array yet, and the arrays being
    // read round the innermost, `top`. (The value itself is the one element of
    // an array that is none.)
    : ( Vec i ) done ( vec_new [i] )
    : ( Vec RespOpen ) open ( vec_new [RespOpen] )
    : ~ RespOpen top @ RespOpen { 1 0 }
    ~ T {
        : i got ( __resp_item b buf )
        ? != . b status 0 { ^ -1 } {}
        ? < got 0 {
            ( vec_push [RespOpen] open top )
            = top @ RespOpen { - -1 got ( vec_len [i] done ) }
        } {
            ( vec_push [i] done got )
            // The last element of an array makes it a value, an element itself.
            ~ == - ( vec_len [i] done ) . top base . top want {
                ?? ( vec_pop [RespOpen] open ) {
                    F → { ^ ( vec_at [i] done 0 ) }
                    T outer → {
                        : i arr ( __rb_push b 4 . top want ( string_new ) )
                        ( vec_extend_range [i] . b kids done . top base . top want )
                        ( vec_truncate [i] done . top base )
                        ( vec_push [i] done arr )
                        = top outer
                    }
                }
            }
        }
    }
}

// Parse one reply from buf starting at `start`. On Incomplete (status 1)
// the returned reply holds a (partial) arena; it is dropped with the
// RespParse.
@ resp_parse ( Vec u ) buf i start → RespParse {
    : ~ RespBuilder b @ RespBuilder { ( vec_new [RNode] ) ( vec_new [i] ) 0 start }
    : i root ( __resp_val b ( slice_from_vec [u] buf ) )
    // the lists move out of the builder into the reply
    ^ @ RespParse { . b status @ RedisReply { . b nodes . b kids root } - . b cur start }
}

// How much of a reply has come in: where its next value begins, how many are
// still to come (an array's own elements among them), and from where the end of
// that value's first line is to be looked for.
: RespScan { i at i left i line }

@ resp_scan_new i start → RespScan { ^ @ RespScan { start 1 + start 1 } }

// Go on over what has come in since the last call: 0 when the reply is whole
// (resp_parse has all it needs, once), 1 when more bytes are needed, 2 when they
// are no reply. A reply read in many pieces is gone over once.
@ resp_scan inout RespScan s ( Vec u ) bytes → i {
    : ( Slice u ) buf ( slice_from_vec [u] bytes )
    : i end . buf len
    ~ > . s left 0 {
        ? >= . s at end { ^ 1 } {}
        : i tb ( slice_byte buf . s at )
        : i le ( __resp_find_crlf buf . s line )
        ? < le 0 {
            // (the last byte may be the '\r' of the line's end)
            ? > - end 1 . s line { = . s line - end 1 } {}
            ^ 1
        } {}
        : ~ i next + le 2
        : ~ i more -1
        ? | == tb 36 == tb 42 {
            : i n ( __resp_count buf + . s at 1 le )
            ? == n -2 { ^ 2 } {}
            ? & == tb 36 >= n 0 {
                ? > n - - end next 2 { ^ 1 } {}
                = next + + next n 2
            } {}
            // (more elements than can be counted never come)
            ? & == tb 42 >= n 0 { = more - n 1 ? > more - 9223372036854775807 . s left { ^ 2 } {} } {}
        } {
            ? == tb 58 { ?? ( __resp_parse_int buf + . s at 1 le ) { T _ → {} F → { ^ 2 } } } {
                ? & != tb 43 != tb 45 { ^ 2 } {}
            }
        }
        = . s at next
        = . s line + next 1
        = . s left + . s left more
    }
    ^ 0
}

// Let go of `r` now rather than at the end of its owner's scope.
@ resp_reply_free sink RedisReply r → v {}

// ── node accessors ─────────────────────────────────────────────────

@ resp_reply_root RedisReply r → i { ^ . r root }

@ resp_node_kind RedisReply r i node → i {
    ?? ( vec_get [RNode] . r nodes node ) { T n → ^ . n kind F _ → ^ -1 }
}

@ resp_node_int RedisReply r i node → i {
    ?? ( vec_get [RNode] . r nodes node ) { T n → ^ . n ival F _ → ^ 0 }
}

// Borrowed view of a string/error node's text (lifetime tied to `r`).
@ resp_node_str RedisReply r i node → s {
    ?? ( vec_get [RNode] . r nodes node ) { T n → ^ ( string_data . n sval ) F _ → ^ `` }
}

@ resp_node_is_nil RedisReply r i node → b {
    ^ == ( resp_node_kind r node ) 0
}

@ resp_node_arr_len RedisReply r i node → i {
    ?? ( vec_get [RNode] . r nodes node ) {
        T n → { ^ ? == . n kind 4 . n ival 0 }
        F _ → ^ 0
    }
}

@ resp_node_arr_at RedisReply r i node i k → i {
    ?? ( vec_get [RNode] . r nodes node ) {
        T n → {
            ? | | != . n kind 4 < k 0 >= k . n ival { ^ -1 } {}
            ^ ( vec_at [i] . r kids + . n first k )
        }
        F _ → ^ -1
    }
}
