// stdlib/ext/json_doc.nu — a JSON text parsed for reading, in one table.
//
// json_parse (ext/json.nu) makes a tree: every string, array and object is a
// value of its own, to change, keep and hand on. To read a text once that is
// more work than the reading. A JsonDoc has all the values of a text in one
// table, in their order, and its strings where they are in the text: nothing is
// allocated for each, and a text of megabytes is parsed and gone through in about
// half of the time. The text has to stay as long as the document.
//
//   ?? ( json_doc text ) {
//       T d → {
//           ?? ( json_doc_get d ( json_doc_root d ) `users` ) {
//               T users → {
//                   : ~ JsonAt u ( json_doc_first d users )
//                   : ~ i k 0
//                   ~ < k ( json_at_len users ) {
//                       ( greet ( json_doc_str d u ) )
//                       = u ( json_doc_next d u )
//                       = k + k 1
//                   }
//               }
//               F → {}
//           }
//       }
//       F e → { … }
//   }
//
// A value is a JsonAt, which says what it is; what it holds is the document's
// to tell:
//
//   ( json_doc       text )       → ! JsonDoc JsonError   text a ( Slice u )
//   ( json_doc_root  d )          → JsonAt        the text's own value
//   ( json_at_kind   v )          → JsonKind      JkNull, JkBool, JkNum, JkStr,
//                                                 JkArr or JkObj
//   ( json_at_bool   v )          → b             F for anything but `true`
//   ( json_at_len    v )          → i             how many elements or members
//   ( json_doc_num   d v )        → ? f           a number's value (none for one past the
//                                                 ends of an f, 1e999)
//   ( json_doc_int   d v )        → ? i           …where it is a whole one
//   ( json_doc_raw   d v )        → ( Slice u )   …as it is written
//   ( json_doc_str   d v )        → ( Slice u )   a string's text, escapes decoded
//   ( json_doc_first d v )        → JsonAt        an array's or object's first one
//   ( json_doc_next  d v )        → JsonAt        the one after `v`
//   ( json_doc_key   d v )        → ( Slice u )   the name of a member
//   ( json_doc_get   d v key )    → ? JsonAt      the first member of that name
//   ( json_doc_nth   d v k )      → ? JsonAt      element or member `k`, by going there
//   ( json_doc_json  d v )        → Json          the value as a tree
//
// (Count with json_at_len: past the last one `first` and `next` answer with
// whatever value comes there, or a null.)
//
// An accessor asked about a value of another kind answers as for none: an empty
// slice, 0 or no value. The grammar, the depth allowed and the errors are
// json_parse's.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/ext/json.nu`

: | JsonKind { JkNull JkBool JkNum JkStr JkArr JkObj }

// What the table has of a value, or of a member's name: in its low four bits
// what it is and above them where it begins, or, for an array or an object, how
// many it has; and its length in bytes, for an array or an object the place
// behind the last one in it, and for a number its value (its bits; a NaN's where
// it is still to be made).
: JdEntry { i head i size }

: JsonDoc {
    ( Slice u ) text
    ( Vec JdEntry ) table  // in the text's order
    ( Vec u ) spare  // the strings that have escapes, decoded
}

// A value of a document: where it is in the table, and what is there.
: JsonAt { i at i head i size }

: i JD_NULL 0
: i JD_BOOL 1  // (its length says which: 4 or 5)
: i JD_ARR 2  // (an array and an object: the byte that closes it, 93 or 125,
: i JD_OBJ 3  // without its low five bits)
: i JD_NUM 4
: i JD_STR 5  // in the text
: i JD_OWN 6  // in `spare`
: i JD_NAME 8  // with JD_STR or JD_OWN: it is a member's name

@ json_doc ( Slice u ) text → !JsonDoc JsonError {
    : ( Vec JdEntry ) table ( vec_new [JdEntry] )
    : ( Vec u ) spare ( vec_new [u] )
    : i n ( __jd_parse table spare text )
    ? >= n 0 {
        ( vec_truncate [JdEntry] table n )
        ^ @ !JsonDoc JsonError { T @ JsonDoc { text table spare } }
    } {}
    // What is wrong, and where, is the tree's parser's to say.
    ?? ( json_parse_slice text ) {
        T _ → { ^ @ !JsonDoc JsonError { F @ JsonError { @ ParseErr { BadFormat } 0 1 1 } } }
        F e → { ^ @ !JsonDoc JsonError { F e } }
    }
}

// ── Tokens ───────────────────────────────────────────────────────────
//
// The text is gone over 64 bytes at a time, and the places where a token begins
// are written down: a brace, a bracket, a colon or a comma, the first byte of a
// number or a word, and both quotes of a string. What is between them needs no
// second look, white space above all. That is done for JD_CHUNK bytes at once;
// then the grammar goes through those places, and so on.

: i JD_CHUNK 8192
: i JD_AHEAD 16  // so many are there for the grammar, or the text has no more
: i JD_ESCAPED 4611686018427387904  // at a closing quote: the string has a backslash

: JdTokens {
    ( Vec i ) places  // every other number (stores in a row would be made one of vectors, which costs more than it saves)
    i n  // how many
    i next  // where the next chunk begins
    u64 inside  // all ones, where that is in a string
    b slash  // …right after a backslash that takes the next byte
    b scalar  // …in a number or a word
    b escaped  // …in a string that has a backslash
    b bad  // a control byte in a string, or a string without an end
}

@ __jd_tokens_new → JdTokens {
    ^ @ JdTokens { ( vec_zeroed [i] * 2 + JD_CHUNK 128 ) 0 0 # u64 0 F F F F }
}

// What a byte can be, a bit each: a comma, a colon, a brace or bracket (1, 2,
// 4), a space, another white byte (8, 16), a quote (32), a backslash (64) and a
// control byte (128). Two tables of sixteen tell it, one asked by a byte's low
// half and one by its high half; what both say is so.
: JdClasses { v128 low v128 high }

inline @ __jd_classes → JdClasses {
    ^ @ JdClasses {
        ( nurl_v128_set64 # u64 0x8080808080A08088 # u64 0x808094C184929080 )
        ( nurl_v128_set64 # u64 0x0400440002298090 # u64 0x0000000000000000 )
    }
}

// Which of 64 bytes are what: quotes, backslashes, control bytes, marks (of the
// grammar), and `others`, no quote, mark or white byte.
: JdMasks { u64 quotes u64 slashes u64 low u64 marks u64 others }

inline @ __jd_four u64 a u64 b2 u64 c u64 d → u64 { ^ | | a << b2 16 | << c 32 << d 48 }

inline @ __jd_class JdClasses g v128 x → v128 {
    : v128 four ( nurl_v128_bcast8 15 )
    ^ ( nurl_v128_and ( nurl_v128_shuffle8 . g low ( nurl_v128_and x four ) ) ( nurl_v128_shuffle8 . g high ( nurl_v128_and ( nurl_v128_shr64 x 4 ) four ) ) )
}

// The bytes with bit 7 set, after `up` places to the left; those with none of
// the bits `of`.
inline @ __jd_top v256 x i up → u64 { ^ ( nurl_v256_sltmask8 ( nurl_v256_shl64 x up ) ( nurl_v256_zero ) ) }

inline @ __jd_none v256 x i of → u64 { ^ ( nurl_v256_eqmask8 ( nurl_v256_and x ( nurl_v256_bcast8 of ) ) ( nurl_v256_zero ) ) }

inline @ __jd_two u64 a u64 b2 → u64 { ^ | a << b2 32 }

inline @ __jd_told JdClasses g ( Slice u ) x → JdMasks {
    : v256 a ( nurl_v256_join128 ( __jd_class g ( slice_v128 x 0 ) ) ( __jd_class g ( slice_v128 x 16 ) ) )
    : v256 b2 ( nurl_v256_join128 ( __jd_class g ( slice_v128 x 32 ) ) ( __jd_class g ( slice_v128 x 48 ) ) )
    ^ @ JdMasks {
        ( __jd_two ( __jd_top a 2 ) ( __jd_top b2 2 ) )
        ( __jd_two ( __jd_top a 1 ) ( __jd_top b2 1 ) )
        ( __jd_two ( __jd_top a 0 ) ( __jd_top b2 0 ) )
        ^^ ( __jd_two ( __jd_none a 7 ) ( __jd_none b2 7 ) ) # u64 -1
        ( __jd_two ( __jd_none a 63 ) ( __jd_none b2 63 ) )
    }
}

// The same for a CPU that has no shuffle of bytes: by comparing.
inline @ __jd_is v128 x i c → u64 { ^ ( nurl_v128_eqmask8 x ( nurl_v128_bcast8 c ) ) }

inline @ __jd_marks16 v128 x → u64 {
    : v128 y ( nurl_v128_or x ( nurl_v128_bcast8 32 ) )
    ^ | | ( __jd_is y 123 ) ( __jd_is y 125 ) | ( __jd_is x 58 ) ( __jd_is x 44 )
}

inline @ __jd_other16 v128 x → u64 {
    ^ ^^ | | | ( __jd_is x 32 ) ( __jd_is x 10 ) | ( __jd_is x 13 ) ( __jd_is x 9 ) | ( __jd_is x 34 ) ( __jd_marks16 x ) # u64 65535
}

inline @ __jd_low16 v128 x → u64 { ^ ( nurl_v128_ltmask8 x ( nurl_v128_bcast8 32 ) ) }

inline @ __jd_compared v128 a v128 b2 v128 c v128 d → JdMasks {
    ^ @ JdMasks {
        ( __jd_four ( __jd_is a 34 ) ( __jd_is b2 34 ) ( __jd_is c 34 ) ( __jd_is d 34 ) )
        ( __jd_four ( __jd_is a 92 ) ( __jd_is b2 92 ) ( __jd_is c 92 ) ( __jd_is d 92 ) )
        ( __jd_four ( __jd_low16 a ) ( __jd_low16 b2 ) ( __jd_low16 c ) ( __jd_low16 d ) )
        ( __jd_four ( __jd_marks16 a ) ( __jd_marks16 b2 ) ( __jd_marks16 c ) ( __jd_marks16 d ) )
        ( __jd_four ( __jd_other16 a ) ( __jd_other16 b2 ) ( __jd_other16 c ) ( __jd_other16 d ) )
    }
}

// The places from the `i`th on, and those of the next chunk behind them, until
// JD_AHEAD are there; past the text's last token its length stands for one.
@ __jd_more inout JdTokens t ( Slice u ) text i i → v {
    : ( Slice i ) out ( slice_from_vec [i] . t places )
    : i rest - . t n i
    : ~ i j 0
    ~ < j rest { ( slice_put [i] out * 2 j ( slice_at [i] out * 2 + i j ) ) = j + j 1 }
    = . t n rest
    : i len ( slice_len [u] text )
    ~ & < . t n JD_AHEAD < . t next len { ( __jd_chunk t text ) }
    ? < . t n JD_AHEAD {
        : ~ i k . t n
        ~ < k * 2 JD_AHEAD { ( slice_put [i] out * 2 k len ) = k + k 1 }
    } {}
}

// The places of the next chunk, behind those that are there.
simd @ __jd_chunk inout JdTokens t ( Slice u ) text → v {
    : ( Slice i ) out ( slice_window [i] ( slice_from_vec [i] . t places ) 0 * 2 + JD_CHUNK 128 )
    : i len ( slice_len [u] text )
    : i base . t next
    : i stop ? < - len base JD_CHUNK len + base JD_CHUNK
    : JdClasses g ( __jd_classes )
    : b shuffles != 0 # i ( nurl_cpu_x86_v3 )
    : ~ JdAt a @ JdAt { base . t n . t inside ? . t scalar # u64 1 # u64 0 # u64 0 }
    ? shuffles {
        ~ <= . a at - stop 64 { ( __jd_block t a text out g T T ) }
    } {
        ~ <= . a at - stop 64 { ( __jd_block t a text out g F T ) }
    }
    ? < . a at stop { ( __jd_block t a text out g F F ) } {}
    = . t n . a n
    = . t next stop
    = . t inside . a inside
    = . t scalar != . a scalar # u64 0
    ? | != . a bad # u64 0 & >= stop len != . a inside # u64 0 { = . t bad T } {}
}

// Where a chunk's reading is.
: JdAt {
    i at
    i n
    u64 inside
    u64 scalar
    u64 bad
}

// 64 bytes, or, not `whole`, those that are left.
inline @ __jd_block inout JdTokens t inout JdAt p ( Slice u ) text ( Slice i ) out JdClasses g b shuffles b whole → v {
    : i at . p at
    = . p at + at 64
    : ~ JdMasks m @ JdMasks { # u64 0 # u64 0 # u64 0 # u64 0 # u64 0 }
    ? whole {
        : ( Slice u ) x ( slice_window [u] text at 64 )
        ( slice_prefetch text + at 1536 )
        ? shuffles { = m ( __jd_told g x ) }
        { = m ( __jd_compared ( slice_v128 x 0 ) ( slice_v128 x 16 ) ( slice_v128 x 32 ) ( slice_v128 x 48 ) ) }
    } {
        = m ( __jd_compared ( slice_v128_padded text at ) ( slice_v128_padded text + at 16 ) ( slice_v128_padded text + at 32 ) ( slice_v128_padded text + at 48 ) )
    }
    // Most of a long string's blocks are nothing but its text.
    ? && && == | | . m quotes . m slashes . m low # u64 0 == . p inside # u64 -1 ! . t slash { ^ } {}
    : u64 there ? whole # u64 -1 - << # u64 1 & - ( slice_len [u] text ) at 63 # u64 1
    : u64 slashes . m slashes
    : ~ u64 quotes & there . m quotes
    ? | != slashes # u64 0 . t slash { = quotes & quotes ( __jd_untaken t slashes ) } {}
    // From an opening quote on up to the closing one: every 1 turns all the
    // bits above it.
    : ~ u64 q quotes
    = q ^^ q << q 1
    = q ^^ q << q 2
    = q ^^ q << q 4
    = q ^^ q << q 8
    = q ^^ q << q 16
    = q ^^ q << q 32
    : u64 within ^^ q . p inside
    = . p inside - # u64 0 >> within 63
    = . p bad | . p bad & & . m low within there
    : u64 outside & ^^ within # u64 -1 there
    : u64 others & outside . m others
    : u64 firsts & others ^^ | << others 1 . p scalar # u64 -1
    = . p scalar >> others 63
    : ~ u64 all | | & . m marks outside firsts quotes
    : ~ i n . p n
    : i to + n # i ( nurl_popcnt all )
    = . p n to
    ? | != & slashes within # u64 0 . t escaped { ( __jd_escapes t out n all quotes within slashes at ) ^ } {}
    ~ < n to {
        // Eight at a time: those past the last one are written over.
        : ( Slice i ) w ( slice_window [i] out * 2 n 16 )
        : ~ i k 0
        ~ < k 16 {
            ( slice_put [i] w k + at # i ( nurl_ctz all ) )
            = all & all - all # u64 1
            = k + k 2
        }
        = n + n 8
    }
}

// All bytes but those that a backslash before them takes: `slashes` has the
// backslashes of 64 bytes, `. t slash` says of the first byte.
@ __jd_untaken inout JdTokens t u64 slashes → u64 {
    : ~ u64 taken ? . t slash # u64 1 # u64 0
    : ~ u64 left slashes
    = . t slash F
    ~ != left # u64 0 {
        : u64 one & left - # u64 0 left
        ? == & one taken # u64 0 {
            ? == << one 1 # u64 0 { = . t slash T } {}
            = taken | taken << one 1
        } {}
        = left ^^ left one
    }
    ^ ^^ taken # u64 -1
}

// The places `all` of 64 bytes where a string has backslashes, or began before
// them with some: a closing quote says that its string does.
@ __jd_escapes inout JdTokens t ( Slice i ) out i n0 u64 all u64 quotes u64 within u64 slashes i from → v {
    : ~ i n n0
    : ~ u64 left | all & slashes within
    ~ != left # u64 0 {
        : i p # i ( nurl_ctz left )
        : u64 one & left - # u64 0 left
        = left ^^ left one
        ? == & one all # u64 0 { = . t escaped T } {
            : b closes & != & one quotes # u64 0 == & one within # u64 0
            ( slice_put [i] out * 2 n | + from p ? & closes . t escaped JD_ESCAPED 0 )
            ? closes { = . t escaped F } {}
            = n + n 1
        }
    }
}

// ── The grammar ──────────────────────────────────────────────────────

// Where the number that begins at `k` ends, or -1 where there is none.
inline @ __jd_number ( Slice u ) text i k0 → i {
    ? > k0 - ( slice_len [u] text ) 32 { ^ ( __jd_number_long text k0 ) } {}
    : ( Slice u ) w ( slice_window [u] text k0 32 )
    : v128 up ( nurl_v128_bcast8 208 )
    : v128 ten ( nurl_v128_bcast8 10 )
    // Which of them are no digits.
    : u64 others ^^ | ( nurl_v128_ltmask8 ( nurl_v128_add8 ( slice_v128 w 0 ) up ) ten ) << ( nurl_v128_ltmask8 ( nurl_v128_add8 ( slice_v128 w 16 ) up ) ten ) 16 # u64 -1
    : i sign ? == ( slice_byte w 0 ) 45 1 0
    // The whole part, a point, and the digits behind it.
    : i point # i ( nurl_ctz & others << # u64 -1 sign )
    ? | == point sign & > - point sign 1 == ( slice_byte w & sign 1 ) 48 { ^ -1 } {}
    ? > point 30 { ^ ( __jd_number_long text k0 ) } {}
    : i c ( slice_byte w & point 31 )
    ? != c 46 {
        ? == | c 32 101 { ^ ( __jd_number_long text k0 ) } {}
        ^ + k0 point
    } {}
    : i end # i ( nurl_ctz & others << # u64 -1 + point 1 )
    ? == end + point 1 { ^ -1 } {}
    ? > end 31 { ^ ( __jd_number_long text k0 ) } {}
    ? == | ( slice_byte w & end 31 ) 32 101 { ^ ( __jd_number_long text k0 ) } {}
    ^ + k0 end
}

// Eight digits, the first in the lowest byte of `d` (each as its value): three
// multiplies. And whether the bytes of `text`, less those of `0`, are digits.
inline @ __jd_eight u64 d → u64 {
    : u64 b2 >> * d # u64 2561 8
    : u64 b4 >> * & b2 # u64 0x00FF00FF00FF00FF # u64 6553601 16
    ^ >> * & b4 # u64 0x0000FFFF0000FFFF # u64 42949672960001 32
}

inline @ __jd_digits u64 d → b { ^ == & | d + d # u64 0x0606060606060606 # u64 0xF0F0F0F0F0F0F0F0 # u64 0 }

// The value of the number from `k` to `then`, or a NaN where that is not told
// so easily, or it is none.
inline @ __jd_value ( Slice u ) text i k i then → f {
    : i n - then k
    ? & <= n 16 <= then - ( slice_len [u] text ) 8 {
        // A whole number of a few digits: the last eight, those before them
        // against the upper end of a word.
        : u64 zeros # u64 0x3030303030303030
        : i more ? > n 8 - n 8 0
        : i shift & 63 - 64 * 8 ? > n 8 more n
        : u64 high - << # u64 ( slice_u64_le text k ) shift << zeros shift
        ? & ( __jd_digits high ) | != ( slice_byte text k ) 48 == n 1 {
            : u64 x ( __jd_eight high )
            ? <= n 8 { ^ # f # i x } {}
            : u64 low - # u64 ( slice_u64_le text + k more ) zeros
            ? ( __jd_digits low ) { ^ # f # i + * x # u64 100000000 ( __jd_eight low ) } {}
        } {}
    } {}
    ^ ( float_json_slice ( slice_window [u] text k n ) )
}

// The same for any number, a byte at a time.
@ __jd_number_long ( Slice u ) text i k0 → i {
    : ~ i k ? == ( slice_byte text k0 ) 45 + k0 1 k0
    : i first k
    ~ != 0 ( is_digit ( slice_byte text k ) ) { = k + k 1 }
    ? | == k first & > - k first 1 == ( slice_byte text first ) 48 { ^ -1 } {}
    ? == ( slice_byte text k ) 46 {
        : i part + k 1
        = k part
        ~ != 0 ( is_digit ( slice_byte text k ) ) { = k + k 1 }
        ? == k part { ^ -1 } {}
    } {}
    ? == | ( slice_byte text k ) 32 101 {
        = k + k 1
        ? | == ( slice_byte text k ) 43 == ( slice_byte text k ) 45 { = k + k 1 } {}
        : i power k
        ~ != 0 ( is_digit ( slice_byte text k ) ) { = k + k 1 }
        ? == k power { ^ -1 } {}
    } {}
    ^ k
}

// The string body from `body` to `end`, which has escapes, decoded into
// `spare`, and into the table at `n`: F where one is none.
@ __jd_escaped ( Vec u ) spare ( Slice u ) text ( Slice JdEntry ) table i n i body i end i name → b {
    : i from ( vec_len [u] spare )
    // (All that is still to come would fit: it is made room for once.)
    ? == from 0 { ( vec_reserve [u] spare + - ( slice_len [u] text ) body 16 ) } {}
    : b _grown ( vec_resize_zeroed [u] spare + from + - end body 16 )
    : i to ( _json_decode text body end ( slice_from_vec [u] spare ) from )
    ? < to 0 { ^ F } {}
    ( vec_truncate [u] spare to )
    ( slice_put [JdEntry] table n @ JdEntry { | name | << from 4 JD_OWN - to from } )
    ^ T
}

// Whether `null`, `true` or `false` is at `k`: its length and kind, or 0.
inline @ __jd_word ( Slice u ) text i k i c → i {
    ? > k - ( slice_len [u] text ) 4 { ^ 0 } {}
    : i w ( slice_u32_le text k )
    ? == w 1819047278 { ^ | 32 JD_NULL } {}
    ? == w 1702195828 { ^ | 32 JD_BOOL } {}
    ? & == w 1936482662 == ( slice_byte text + k 4 ) 101 { ^ | 40 JD_BOOL } {}
    ^ 0
}

// Whether a number begins with `c`.
inline @ __jd_digit i c → b { ^ | == c 45 & >= c 48 <= c 57 }

// Whether a number or a word that ends at `k` is all of its token: the next one
// is at `next`, and before that is only white space.
inline @ __jd_ends ( Slice u ) text i k i next → b {
    ? == k next { ^ T } {}
    : i c ( slice_byte text k )
    ^ | | == c 32 == c 10 | == c 13 == c 9
}

// The value of a number that __jd_value does not know, or that white space
// follows: a NaN where it is still to be made, an infinity where it is none.
@ __jd_hard ( Slice u ) text i k i next → f {
    : i end ( __jd_number text k )
    ? | < end 0 ! ( __jd_ends text end next ) { ^ ( float_inf ) } {}
    ^ ? < end next ( __jd_value text k end ) ( float_nan )
}

// More tokens from the `i`th on, and room in the table behind `n` for what they
// make, one entry each at the most: from which of them on it is time for this
// again, or -1.
@ __jd_refill inout JdTokens t ( Slice u ) text i i ( Vec JdEntry ) values i n → i {
    ( __jd_more t text i )
    ? . t bad { ^ -1 } {}
    ( __jd_grow values + + n 64 . t n )
    ^ ? < . t n JD_AHEAD JD_CHUNK - . t n 8
}

// The text's values into the table: how many entries, or -1 where there is a
// fault.
simd @ __jd_parse ( Vec JdEntry ) values ( Vec u ) spare ( Slice u ) text → i {
    // The innermost array or object that is open: its place in the table, the
    // byte that closes it (0 outside of all), and how many it has. Its entry
    // holds, until then, the same three of the one around it.
    : ~ i top 0
    : ~ i closer 0
    : ~ i count 0
    : ~ i depth 0
    : ~ i n 0
    // (Few texts have more values than this; what is not used is not touched.)
    ( vec_reserve [JdEntry] values + 64 >> ( slice_len [u] text ) 3 )
    : ~ ( Slice JdEntry ) table ( slice_from_vec [JdEntry] values )
    : ~ JdTokens t ( __jd_tokens_new )
    : ( Slice i ) places ( slice_from_vec [i] . t places )
    : ~ i i 0  // the next token
    : ~ i more 0  // from here on it is time for more of them
    ~ T {
        // A value, or a member, is of seven tokens at the most, with what
        // comes after it.
        ? >= i more {
            = more ( __jd_refill t text i values n )
            ? < more 0 { ^ -1 } {}
            = i 0
            = table ( slice_from_vec [JdEntry] values )
        } {}
        : ( Slice i ) p ( slice_window [i] places * 2 i 16 )
        : ~ i k ( slice_at [i] p 0 )
        : ~ i c ( slice_byte text k )
        // The token behind the value, which is the `i`th.
        : ~ i after ( slice_at [i] p 2 )
        : ~ b told F
        ? & == closer 93 == c 91 {
            // (A point, `[1.25,2.5]`, as maps have by the million, is told at once.)
            : i comma ( slice_at [i] p 4 )
            : i end ( slice_at [i] p 8 )
            ? & == ( slice_byte text comma ) 44 == ( slice_byte text end ) 93 {
                : i k2 ( slice_at [i] p 6 )
                : v128 two ( float_json_two ( slice_window [u] text after - end after ) - comma after - k2 after )
                : u64 bits ( nurl_v128_get64 two 0 )
                ? && != bits # u64 0 < depth JSON_MAX_DEPTH {
                    : ( Slice JdEntry ) three ( slice_window [JdEntry] table n 3 )
                    ( slice_put [JdEntry] three 0 @ JdEntry { | << 2 4 JD_ARR + n 3 } )
                    ( slice_put [JdEntry] three 1 @ JdEntry { | << after 4 JD_NUM # i bits } )
                    ( slice_put [JdEntry] three 2 @ JdEntry { | << k2 4 JD_NUM # i ( nurl_v128_get64 two 1 ) } )
                    = after ( slice_at [i] p 10 )
                    = n + n 2
                    = i + i 5
                    = told T
                } {}
            } {}
        } {}
        ? told {} { ? & == closer 93 ( __jd_digit c ) {
                // (Of long texts of numbers this is all there is.) Two in a row are
                // mostly told at once.
                : i k2 ( slice_at [i] p 4 )
                : i after2 ( slice_at [i] p 6 )
                : ~ v128 two ( nurl_v128_zero )
                ? && && > - after k 15 ( __jd_digit ( slice_byte text k2 ) ) == ( slice_byte text after ) 44 {
                    = two ( float_json_two ( slice_window [u] text k - after2 k ) - after k - k2 k )
                } {}
                : u64 bits ( nurl_v128_get64 two 0 )
                ? != bits # u64 0 {
                    : ( Slice JdEntry ) both ( slice_window [JdEntry] table n 2 )
                    ( slice_put [JdEntry] both 0 @ JdEntry { | << k 4 JD_NUM # i bits } )
                    ( slice_put [JdEntry] both 1 @ JdEntry { | << k2 4 JD_NUM # i ( nurl_v128_get64 two 1 ) } )
                    = after after2
                    = n + n 1
                    = count + count 1
                    = i + i 3
                } {
                    : ~ f x ( __jd_value text k after )
                    ? != x x {
                        = x ( __jd_hard text k after )
                        ? == x ( float_inf ) { ^ -1 } {}
                    } {}
                    ( slice_put [JdEntry] table n @ JdEntry { | << k 4 JD_NUM ( f64_to_bits x ) } )
                    = i + i 1
                }
            } {
                : ~ i j 0
                ? == closer 125 {
                    ? | != c 34 != ( slice_byte text ( slice_at [i] p 4 ) ) 58 { ^ -1 } {}
                    ? < after JD_ESCAPED { ( slice_put [JdEntry] table n @ JdEntry { | << + k 1 4 | JD_STR JD_NAME - - after k 1 } ) } {
                        ? ! ( __jd_escaped spare text table n + k 1 - after JD_ESCAPED JD_NAME ) { ^ -1 } {}
                    }
                    = n + n 1
                    = j 3
                    = k ( slice_at [i] p 6 )
                    = c ( slice_byte text k )
                    = after ( slice_at [i] p 8 )
                } {}
                = i + + i j 1
                ? == c 34 {
                    ? < after JD_ESCAPED { ( slice_put [JdEntry] table n @ JdEntry { | << + k 1 4 JD_STR - - after k 1 } ) } {
                        ? ! ( __jd_escaped spare text table n + k 1 - after JD_ESCAPED 0 ) { ^ -1 } {}
                    }
                    = i + i 1
                    = after ( slice_at [i] p + * 2 j 4 )
                } {
                    ? | == c 123 == c 91 {
                        ? >= depth JSON_MAX_DEPTH { ^ -1 } {}
                        ? != ( slice_byte text after ) + c 2 {
                            ( slice_put [JdEntry] table n @ JdEntry { | << top 8 closer + count 1 } )
                            = depth + depth 1
                            = top n
                            = closer + c 2
                            = count 0
                            = n + n 1
                            continue
                        } {}
                        // (Nothing in it.)
                        = i + i 1
                        = after ( slice_at [i] p + * 2 j 4 )
                        ( slice_put [JdEntry] table n @ JdEntry { >> + c 2 5 + n 1 } )
                    } {
                        ? ( __jd_digit c ) {
                            : ~ f x ( __jd_value text k after )
                            ? != x x {
                                = x ( __jd_hard text k after )
                                ? == x ( float_inf ) { ^ -1 } {}
                            } {}
                            ( slice_put [JdEntry] table n @ JdEntry { | << k 4 JD_NUM ( f64_to_bits x ) } )
                        } {
                            : i w ( __jd_word text k c )
                            ? | == w 0 ! ( __jd_ends text + k >> w 3 after ) { ^ -1 } {}
                            ( slice_put [JdEntry] table n @ JdEntry { | << k 4 & w 7 >> w 3 } )
                        }
                    }
                }
            }
        }
        = count + count 1
        = n + n 1
        // Another one follows, or the end of what it is in, and of what that is
        // in.
        = c ( slice_byte text after )
        ~ | != c 44 == closer 0 {
            ? == closer 0 {
                // (Outside of all, there is nothing more.)
                ? < i . t n { ^ -1 } {}
                = . t n i
                ( __jd_more t text i )
                ^ ? | . t bad > . t n 0 -1 n
            } {}
            ? != c closer { ^ -1 } {}
            : JdEntry around ( slice_at [JdEntry] table top )
            ( slice_put [JdEntry] table top @ JdEntry { | << count 4 >> closer 5 n } )
            = top >> . around head 8
            = closer & . around head 255
            = count . around size
            = depth - depth 1
            = i + i 1
            ? >= i more {
                = more ( __jd_refill t text i values n )
                ? < more 0 { ^ -1 } {}
                = i 0
                = table ( slice_from_vec [JdEntry] values )
            } {}
            = c ( slice_byte text ( slice_at [i] places * 2 i ) )
        }
        = i + i 1
    }
}

// (Room is made for a chunk's values at a time, right before they are written.)
inline @ __jd_grow ( Vec JdEntry ) table i n → v {
    ? < ( vec_len [JdEntry] table ) n { : b _grown ( vec_resize_zeroed [JdEntry] table n ) } {}
}

// ── What a value is ──────────────────────────────────────────────────

inline @ __jd_at JsonDoc d i at → JsonAt {
    : JdEntry e ( slice_at [JdEntry] ( slice_from_vec [JdEntry] . d table ) at )
    ^ @ JsonAt { at . e head . e size }
}

inline @ __jd_what JsonAt v → i { ^ & . v head 7 }

inline @ __jd_from JsonAt v → i { ^ >> . v head 4 }

inline @ __jd_name JsonAt v → b { ^ != 0 & . v head JD_NAME }

inline @ json_doc_root JsonDoc d → JsonAt { ^ ( __jd_at d 0 ) }

inline @ json_at_kind JsonAt v → JsonKind {
    : i w ( __jd_what v )
    ? == w JD_NUM { ^ @ JsonKind { JkNum } } {}
    ? | == w JD_STR == w JD_OWN { ^ @ JsonKind { JkStr } } {}
    ? == w JD_ARR { ^ @ JsonKind { JkArr } } {}
    ? == w JD_OBJ { ^ @ JsonKind { JkObj } } {}
    ? == w JD_BOOL { ^ @ JsonKind { JkBool } } {}
    ^ @ JsonKind { JkNull }
}

inline @ json_at_bool JsonAt v → b { ^ & == ( __jd_what v ) JD_BOOL == . v size 4 }

inline @ json_at_len JsonAt v → i {
    : i w ( __jd_what v )
    ^ ? | == w JD_ARR == w JD_OBJ ( __jd_from v ) 0
}

@ json_doc_raw JsonDoc d JsonAt v → ( Slice u ) {
    ? != ( __jd_what v ) JD_NUM { ^ ( slice_window [u] . d text 0 0 ) } {}
    : i from ( __jd_from v )
    ^ ( slice_window [u] . d text from - ( __jd_number . d text from ) from )
}

inline @ json_doc_num JsonDoc d JsonAt v → ?f {
    ? != ( __jd_what v ) JD_NUM { ^ @ ?f { F 0.0 } } {}
    : f x ( bits_to_f64 . v size )
    ? == x x { ^ @ ?f { T x } } {}
    ^ ( __jd_later d v )
}

// A number whose value was not made along with the table.
@ __jd_later JsonDoc d JsonAt v → ?f {
    ?? ( float_parse_slice ( json_doc_raw d v ) ) {
        T x → { ^ @ ?f { T x } }
        F _ → { ^ @ ?f { F 0.0 } }
    }
}

@ json_doc_int JsonDoc d JsonAt v → ?i {
    ?? ( slice_to_int ( json_doc_raw d v ) ) {
        T n → { ^ @ ?i { T n } }
        F _ → { ^ @ ?i { F 0 } }
    }
}

// The bytes of a string.
inline @ json_doc_str JsonDoc d JsonAt v → ( Slice u ) {
    : i w ( __jd_what v )
    ? == w JD_STR { ^ ( slice_window [u] . d text ( __jd_from v ) . v size ) } {}
    ? == w JD_OWN { ^ ( slice_window [u] ( slice_from_vec [u] . d spare ) ( __jd_from v ) . v size ) } {}
    ^ ( slice_window [u] . d text 0 0 )
}

// (A member is its value: the name is right before that.)
inline @ __jd_past_name JsonDoc d i at → JsonAt {
    : ( Slice JdEntry ) t ( slice_from_vec [JdEntry] . d table )
    // Behind the last value there is none.
    ? >= # u64 at # u64 ( slice_len [JdEntry] t ) { ^ @ JsonAt { at JD_NULL 0 } } {}
    : JdEntry e ( slice_at [JdEntry] t at )
    ? == & . e head JD_NAME 0 { ^ @ JsonAt { at . e head . e size } } {}
    ^ ( __jd_at d + at 1 )
}

inline @ json_doc_first JsonDoc d JsonAt v → JsonAt { ^ ( __jd_past_name d + . v at 1 ) }

inline @ json_doc_next JsonDoc d JsonAt v → JsonAt {
    : i w ( __jd_what v )
    ^ ( __jd_past_name d ? | == w JD_ARR == w JD_OBJ . v size + . v at 1 )
}

@ json_doc_key JsonDoc d JsonAt v → ( Slice u ) {
    ? < . v at 1 { ^ ( slice_window [u] . d text 0 0 ) } {}
    : JsonAt k ( __jd_at d - . v at 1 )
    ? ! ( __jd_name k ) { ^ ( slice_window [u] . d text 0 0 ) } {}
    ^ ( json_doc_str d k )
}

@ json_doc_get JsonDoc d JsonAt v s key → ?JsonAt {
    ? == ( __jd_what v ) JD_OBJ {
        : ( Slice u ) name ( slice_of_str key )
        : i n ( json_at_len v )
        : ~ JsonAt m ( json_doc_first d v )
        : ~ i k 0
        ~ < k n {
            ? ( slice_bytes_eq ( json_doc_key d m ) name ) { ^ @ ?JsonAt { T m } } {}
            = m ( json_doc_next d m )
            = k + k 1
        }
    } {}
    ^ @ ?JsonAt { F }
}

@ json_doc_nth JsonDoc d JsonAt v i k → ?JsonAt {
    ? | < k 0 >= k ( json_at_len v ) { ^ @ ?JsonAt { F } } {}
    : ~ JsonAt m ( json_doc_first d v )
    : ~ i j 0
    ~ < j k { = m ( json_doc_next d m ) = j + j 1 }
    ^ @ ?JsonAt { T m }
}

@ json_doc_json JsonDoc d JsonAt v → Json {
    ^ ?? ( json_at_kind v ) {
        JkNull → ( json_null )
        JkBool → ( json_bool ( json_at_bool v ) )
        JkNum → @ Json { JNum ( __jd_text ( json_doc_raw d v ) ) }
        JkStr → @ Json { JStr ( __jd_text ( json_doc_str d v ) ) }
        JkArr → {
            : ( Vec Json ) all ( vec_new [Json] )
            : ~ JsonAt m ( json_doc_first d v )
            : ~ i k 0
            ~ < k ( json_at_len v ) {
                ( vec_push [Json] all ( json_doc_json d m ) )
                = m ( json_doc_next d m )
                = k + k 1
            }
            ( json_arr all )
        }
        JkObj → {
            : ( Vec ( DictEntry Json ) ) all ( vec_new [( DictEntry Json )] )
            : ~ JsonAt m ( json_doc_first d v )
            : ~ i k 0
            ~ < k ( json_at_len v ) {
                ( vec_push [( DictEntry Json )] all ( dict_entry [Json] ( __jd_text ( json_doc_key d m ) ) ( json_doc_json d m ) ) )
                = m ( json_doc_next d m )
                = k + k 1
            }
            ( json_obj ( dict_from_entries [Json] all ) )
        }
    }
}

@ __jd_text ( Slice u ) x → String { ^ ( string_from_slice x 0 ( slice_len [u] x ) ) }
