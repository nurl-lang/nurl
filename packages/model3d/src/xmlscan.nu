// model3d/xmlscan.nu — XML gone through once, tag by tag, with nothing copied:
// what 3MF and Collada, whose text is mostly numbers, are read with.
//
//   : ~ XmTag x ( _xm_start )
//   ~ > ( _xm_next b x ) 0 { … . x kind … }
//
// Names are given without their prefix. Attributes are looked for in the tag
// when they are asked for. ( _xm_table b ) makes a table of all elements, to go
// up and down in.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/dict.nu`
$ `textscan.nu`

: i XM_END 0
: i XM_OPEN 1
: i XM_CLOSE 2
: i XM_TEXT 3
: i XM_BAD -1

// The tag or text just passed: its name or text is [from, to), its attributes
// are in [to, last). `whole`: it closes itself. `literal`: a text that has no
// entities, only what looks like them (CDATA).
: XmTag { i kind i from i to i last b whole b literal i at }

@ _xm_start → XmTag { ^ @ XmTag { 0 0 0 0 F F 0 } }

inline @ __ends_name i c → b { ^ | <= c 32 | == c 47 == c 62 }

@ __past ( Slice u ) b i from s what → i {
    : i k ( slice_find_bytes b from ( slice_of_str what ) )
    ^ ? < k 0 -1 + k ( nurl_str_len what )
}

@ _xm_next ( Slice u ) b inout XmTag x → i {
    : i n ( slice_len [u] b )
    : ~ i at . x at
    ~ < at n {
        ? != ( slice_byte b at ) 60 {
            : i to ( _slice_index_byte b at n 60 )
            = . x from at
            = . x to to
            = . x last to
            = . x literal F
            = . x at to
            = . x kind XM_TEXT
            ^ XM_TEXT
        } {}
        : i c ( slice_byte b + at 1 )
        ? == c 33 {
            ? ( _tx_is b at `<!--` ) { = at ( __past b + at 4 `-->` ) } ? ( _tx_is b at `<![CDATA[` ) {
                : i end ( slice_find_bytes b + at 9 ( slice_of_str `]]>` ) )
                ? < end 0 { = . x kind XM_BAD ^ XM_BAD } {}
                = . x from + at 9
                = . x to end
                = . x last end
                = . x literal T
                = . x at + end 3
                = . x kind XM_TEXT
                ^ XM_TEXT
            } {
                // a document type, with what it may declare in brackets
                : ~ i depth 0
                : ~ i k at
                ~ < k n {
                    : i q ( slice_byte b k )
                    ? == q 91 { = depth + depth 1 } {}
                    ? == q 93 { = depth - depth 1 } {}
                    ? & == q 62 <= depth 0 { break } {}
                    = k + k 1
                }
                = at ? < k n + k 1 -1
            }
            ? < at 0 { = . x kind XM_BAD ^ XM_BAD } {}
            continue
        } {}
        ? == c 63 {
            = at ( __past b + at 2 `?>` )
            ? < at 0 { = . x kind XM_BAD ^ XM_BAD } {}
            continue
        } {}
        : b close == c 47
        : ~ i k + at ? close 2 1
        : ~ i name k
        ~ & < k n ! ( __ends_name ( slice_byte b k ) ) {
            ? == ( slice_byte b k ) 58 { = name + k 1 } {}
            = k + k 1
        }
        = . x from name
        = . x to k
        // to the end of the tag, past what stands in quotes
        : ~ i quote 0
        ~ < k n {
            : i q ( slice_byte b k )
            ? == quote 0 {
                ? == q 62 { break } {}
                ? | == q 34 == q 39 { = quote q } {}
            } { ? == q quote { = quote 0 } {} }
            = k + k 1
        }
        ? | >= k n == . x to name { = . x kind XM_BAD ^ XM_BAD } {}
        = . x whole & ! close == ( slice_byte b - k 1 ) 47
        = . x last ? . x whole - k 1 k
        ? < . x last . x to { = . x last . x to } {}
        = . x at + k 1
        = . x kind ? close XM_CLOSE XM_OPEN
        ^ . x kind
    }
    = . x at n
    = . x kind XM_END
    ^ XM_END
}

inline @ _xm_name ( Slice u ) b XmTag x → ( Slice u ) { ^ ( slice_window [u] b . x from - . x to . x from ) }

inline @ _xm_is ( Slice u ) b XmTag x s name → b { ^ ( _tx_eq ( _xm_name b x ) name ) }

// The value of attribute `name` in b[from, to) as it is written; an empty view
// where there is none. A prefix in `name` has to be there, one in the file that
// `name` does not have is passed over.
@ _xm_attr_in ( Slice u ) b i from i to s name → ( Slice u ) {
    : ( Slice u ) want ( slice_of_str name )
    : i wn ( slice_len [u] want )
    : ~ i k from
    ~ < k to {
        ~ & < k to <= ( slice_byte b k ) 32 { = k + k 1 }
        : ~ i n0 k
        ~ & & < k to > ( slice_byte b k ) 32 != ( slice_byte b k ) 61 { = k + k 1 }
        : i n1 k
        ~ & < k to != ( slice_byte b k ) 61 { = k + k 1 }
        = k + k 1
        ~ & < k to <= ( slice_byte b k ) 32 { = k + k 1 }
        : i q ( slice_byte b k )
        ? & | | == q 34 == q 39 == q XM_MARK < k to {} { break }
        : i v0 + k 1
        : i v1 ( _slice_index_byte b v0 to q )
        = k + v1 1
        ? > - n1 n0 wn {
            ? == ( slice_byte b - - n1 wn 1 ) 58 { = n0 - n1 wn } {}
        } {}
        ? == - n1 n0 wn {
            ? ( slice_bytes_eq ( slice_window [u] b n0 wn ) want ) { ^ ( slice_window [u] b v0 - v1 v0 ) } {}
        } {}
    }
    ^ ( slice_window [u] b 0 0 )
}

inline @ _xm_attr ( Slice u ) b XmTag x s name → ( Slice u ) { ^ ( _xm_attr_in b . x to . x last name ) }

// A text with its entities put in.
@ _xm_text ( Slice u ) t → String {
    : i n ( slice_len [u] t )
    : ~ String o ( string_with_cap n )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? != c 38 { ( string_push_char o c ) = k + k 1 continue } {}
        : ~ i end k
        ? == ( slice_byte t + k 1 ) 35 {
            // (a number may begin with any count of zeros)
            = end + k 2
            ~ & < end n ( __is_code ( slice_byte t end ) ) { = end + end 1 }
        } { ~ & & < end n < end + k 12 != ( slice_byte t end ) 59 { = end + end 1 } }
        : ( Slice u ) e ( slice_window [u] t + k 1 ? == ( slice_byte t end ) 59 - - end k 1 0 )
        : ~ i code -1
        ? ( _tx_eq e `amp` ) { = code 38 } {}
        ? ( _tx_eq e `lt` ) { = code 60 } {}
        ? ( _tx_eq e `gt` ) { = code 62 } {}
        ? ( _tx_eq e `quot` ) { = code 34 } {}
        ? ( _tx_eq e `apos` ) { = code 39 } {}
        ? == ( slice_byte e 0 ) 35 { = code ( __code e ) } {}
        ? < code 0 { ( string_push_char o c ) = k + k 1 } { ( __push_code o code ) = k + end 1 }
    }
    ^ o
}

@ __is_code i c → b { ^ | ( _tx_digit c ) & >= | c 32 97 <= | c 32 122 }

@ __code ( Slice u ) e → i {
    : b hex == | ( slice_byte e 1 ) 32 120
    : ~ i k ? hex 2 1
    : ~ i v 0
    ~ < k ( slice_len [u] e ) {
        : i c ( slice_byte e k )
        : i l | c 32
        : i d ? ( _tx_digit c ) - c 48 ? & hex & >= l 97 <= l 102 - l 87 -1
        ? | < d 0 > v 1114111 { ^ -1 } {}
        = v + * v ? hex 16 10 d
        = k + k 1
    }
    ^ ? | == v 0 > v 1114111 -1 v
}

@ __push_code String o i c → v {
    ? < c 128 { ( string_push_char o c ) ^ } {}
    ? < c 2048 { ( string_push_char o | 192 >> c 6 ) ( string_push_char o | 128 & c 63 ) ^ } {}
    ? < c 65536 {
        ( string_push_char o | 224 >> c 12 ) ( string_push_char o | 128 & >> c 6 63 ) ( string_push_char o | 128 & c 63 )
        ^
    } {}
    ( string_push_char o | 240 >> c 18 ) ( string_push_char o | 128 & >> c 12 63 ) ( string_push_char o | 128 & >> c 6 63 ) ( string_push_char o | 128 & c 63 )
}

// The text for between tags or quotes.
@ _xm_put String o String t → v {
    : String whole ( _tx_clean ( string_bytes t ) )
    : ( Slice u ) b ( string_bytes whole )
    : ~ i k 0
    ~ < k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        ? == c 38 { ( string_push_str o `&amp;` ) } ? == c 60 { ( string_push_str o `&lt;` ) } ? == c 62 { ( string_push_str o `&gt;` ) } ? == c 34 { ( string_push_str o `&quot;` ) } {
            ( string_push_char o ? < c 32 32 c )
        }
        = k + k 1
    }
}

// ── the table ──

// An element: its name [n0, n1), its attributes [a0, a1), the first text in it
// that is not blank [t0, t1), up to the next tag. Those inside it follow it in
// the table, up to `end`.
//
// Texts and attributes are as they are meant, their entities put in: those that
// are written otherwise stand in `made`, and are named by where they are there
// and the length of the document.
: XmNode { i n0 i n1 i a0 i a1 i t0 i t1 i up i end }

: XmDoc { ( Slice u ) b ( Vec XmNode ) nodes ( Dict i ) ids ( Vec u ) made }

// What stands around the values of attributes that _xm_table makes: a byte that
// UTF-8 has nowhere, so that no value has it in it.
: i XM_MARK 255

inline @ __has_entity ( Slice u ) b i from i to → b { ^ < ( _slice_index_byte b from to 38 ) to }

@ __add ( Vec u ) made ( Slice u ) t b literal → v {
    ? literal { ( bytes_extend_slice made t ) ^ } {}
    ( bytes_extend_slice made ( string_bytes ( _xm_text t ) ) )
}

// The attributes b[from, to) once more, each value between two marks and with its
// entities put in.
@ __add_attributes ( Slice u ) b i from i to ( Vec u ) made → v {
    : ~ i k from
    ~ < k to {
        : ~ i eq k
        ~ & < eq to != ( slice_byte b eq ) 61 { = eq + eq 1 }
        : ~ i q0 + eq 1
        ~ & < q0 to <= ( slice_byte b q0 ) 32 { = q0 + q0 1 }
        : i q ( slice_byte b q0 )
        ? & | == q 34 == q 39 < q0 to {} { ^ }
        : i q1 ( _slice_index_byte b + q0 1 to q )
        ( bytes_extend_slice made ( slice_window [u] b k - + eq 1 k ) )
        ( vec_push [u] made # u XM_MARK )
        ( bytes_extend_slice made ( string_bytes ( _tx_clean ( string_bytes ( _xm_text ( slice_window [u] b + q0 1 - - q1 q0 1 ) ) ) ) ) )
        ( vec_push [u] made # u XM_MARK )
        = k + q1 1
    }
}

@ _xm_table ( Slice u ) b → ?XmDoc {
    : ( Vec XmNode ) nodes ( vec_new [XmNode] )
    : ~ ( Dict i ) ids ( dict_new [i] )
    : ( Vec u ) made ( vec_new [u] )
    : i size ( slice_len [u] b )
    : ~ XmTag x ( _xm_start )
    : ~ i up -1
    // (is the text of `up` still going on? a comment does not end it)
    : ~ b going F
    ~ > ( _xm_next b x ) 0 {
        ? == . x kind XM_OPEN {
            : i k ( vec_len [XmNode] nodes )
            : ~ i a0 . x to
            : ~ i a1 . x last
            ? ( __has_entity b a0 a1 ) {
                = a0 + size ( vec_len [u] made )
                ( __add_attributes b . x to . x last made )
                = a1 + size ( vec_len [u] made )
            } {}
            ( vec_push [XmNode] nodes @ XmNode { . x from . x to a0 a1 0 0 up + k 1 } )
            {
                : ( Slice u ) id ? < a0 size ( _xm_attr b x `id` ) ( _xm_attr_in ( slice_from_vec [u] made ) - a0 size - a1 size `id` )
                ? > ( slice_len [u] id ) 0 { ? < ( _dict_find [i] ids id ) 0 { : b _s ( dict_set_bytes [i] ids id k ) } {} } {}
            }
            ? . x whole {} { = up k }
            = going F
        } ? == . x kind XM_CLOSE {
            = going F
            ? < up 0 { ^ @ ?XmDoc { F } } {}
            : ~ XmNode e ( vec_at [XmNode] nodes up )
            ? ( slice_bytes_eq ( _xm_name b x ) ( slice_window [u] b . e n0 - . e n1 . e n0 ) ) {} { ^ @ ?XmDoc { F } }
            = . e end ( vec_len [XmNode] nodes )
            ( vec_put [XmNode] nodes up e )
            = up . e up
        } {
            ? >= up 0 {
                : ~ XmNode e ( vec_at [XmNode] nodes up )
                ? | going == . e t0 . e t1 {
                    : ~ i k . x from
                    ? going {} { ( _tx_space b k ) }
                    ? < k . x to {
                        ? & ! going | . x literal ! ( __has_entity b k . x to ) {
                            = . e t0 k
                            = . e t1 . x to
                        } {
                            ? | ! going < . e t0 size {
                                : i at + size ( vec_len [u] made )
                                ? going { ( __add made ( slice_window [u] b . e t0 - . e t1 . e t0 ) T ) } {}
                                = . e t0 at
                            } {}
                            ( __add made ( slice_window [u] b k - . x to k ) . x literal )
                            = . e t1 + size ( vec_len [u] made )
                        }
                        ( vec_put [XmNode] nodes up e )
                        = going T
                    } {}
                } {}
            } {}
        }
    }
    ? | == . x kind XM_BAD | >= up 0 == 0 ( vec_len [XmNode] nodes ) { ^ @ ?XmDoc { F } } {}
    ^ @ ?XmDoc { T @ XmDoc { b nodes ids made } }
}

inline @ _xd_end XmDoc d i k → i { ^ . ( vec_at [XmNode] . d nodes k ) end }

@ _xd_is XmDoc d i k s name → b {
    : XmNode e ( vec_at [XmNode] . d nodes k )
    ^ ( _tx_eq ( slice_window [u] . d b . e n0 - . e n1 . e n0 ) name )
}

// What [from, to) of a node names: a piece of the document or of what is made.
@ __piece XmDoc d i from i to → ( Slice u ) {
    : i size ( slice_len [u] . d b )
    ? < from size { ^ ( slice_window [u] . d b from - to from ) } {}
    ^ ( slice_window [u] ( slice_from_vec [u] . d made ) - from size - to from )
}

@ _xd_attr XmDoc d i k s name → ( Slice u ) {
    ? < k 0 { ^ ( slice_window [u] . d b 0 0 ) } {}
    : XmNode e ( vec_at [XmNode] . d nodes k )
    : ( Slice u ) all ( __piece d . e a0 . e a1 )
    ^ ( _xm_attr_in all 0 ( slice_len [u] all ) name )
}

@ _xd_text XmDoc d i k → ( Slice u ) {
    ? < k 0 { ^ ( slice_window [u] . d b 0 0 ) } {}
    : XmNode e ( vec_at [XmNode] . d nodes k )
    ^ ( __piece d . e t0 . e t1 )
}

// The first child of k by that name, or -1; any child for ``.
@ _xd_child XmDoc d i k s name → i {
    ? < k 0 { ^ -1 } {}
    : i end ( _xd_end d k )
    : ~ i c + k 1
    ~ < c end {
        ? | == 0 ( nurl_str_len name ) ( _xd_is d c name ) { ^ c } {}
        = c ( _xd_end d c )
    }
    ^ -1
}

// All of them.
@ _xd_children XmDoc d i k s name → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ? < k 0 { ^ out } {}
    : i end ( _xd_end d k )
    : ~ i c + k 1
    ~ < c end {
        ? | == 0 ( nurl_str_len name ) ( _xd_is d c name ) { ( vec_push [i] out c ) } {}
        = c ( _xd_end d c )
    }
    ^ out
}

// The first element of that name anywhere in k.
@ _xd_inside XmDoc d i k s name → i {
    ? < k 0 { ^ -1 } {}
    : i end ( _xd_end d k )
    : ~ i c + k 1
    ~ < c end { ? ( _xd_is d c name ) { ^ c } {} = c + c 1 }
    ^ -1
}

// The element an address in the document names: `#id` or `id`; -1 for none.
@ _xd_named XmDoc d ( Slice u ) address → i {
    : i n ( slice_len [u] address )
    : i skip ? == ( slice_byte address 0 ) 35 1 0
    ? <= n skip { ^ -1 } {}
    ^ ?? ( dict_get_bytes [i] . d ids ( slice_window [u] address skip - n skip ) ) { T k → k F → -1 }
}
