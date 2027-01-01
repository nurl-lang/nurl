// model3d/usd_value.nu — the values of a USD layer's fields: numbers, words,
// lists of references and paths, samples over time. Whoever asks says what they
// want; a value that is something else comes back empty.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/sort.nu`
$ `deps/scene3d/src/polygon.nu`
$ `textscan.nu`
$ `usd_names.nu`
$ `usd_lz4.nu`
$ `usd_layer.nu`
$ `usd_text.nu`
$ `usd_crate.nu`

// ── a crate file's representations ──
//
// The top byte says array (128), inlined (64), packed (32); the next one the
// type; the low 48 bits are where the value is, or the value.

inline @ __rep_type i rep → i { ^ & >> rep 48 255 }

inline @ __rep_array i rep → b { ^ < rep 0 }

inline @ __rep_inlined i rep → b { ^ != 0 & >> rep 62 1 }

inline @ __rep_packed i rep → b { ^ != 0 & >> rep 61 1 }

inline @ __rep_at i rep → i { ^ & rep 0xFFFFFFFFFFFF }

// What a type is made of: 'h' 'f' 'd' floats of 2, 4, 8 bytes, 'i' 'u' 'l' 'c'
// whole numbers of 4, 4, 8, 1; and how many of them. 0 for no numbers.
: UsShape { i kind i per }

@ __shape i type → UsShape {
    : i d 100
    : i f0 102
    : i h 104
    ^ ?? type {
        1 | 2 → @ UsShape { 99 1 }
        3 → @ UsShape { 105 1 }
        4 → @ UsShape { 117 1 }
        5 | 6 → @ UsShape { 108 1 }
        7 → @ UsShape { h 1 }
        8 → @ UsShape { f0 1 }
        9 | 56 → @ UsShape { d 1 }
        13 → @ UsShape { d 4 }
        14 → @ UsShape { d 9 }
        15 → @ UsShape { d 16 }
        16 → @ UsShape { d 4 }
        17 → @ UsShape { f0 4 }
        18 → @ UsShape { h 4 }
        19 → @ UsShape { d 2 }
        20 → @ UsShape { f0 2 }
        21 → @ UsShape { h 2 }
        22 → @ UsShape { 105 2 }
        23 → @ UsShape { d 3 }
        24 → @ UsShape { f0 3 }
        25 → @ UsShape { h 3 }
        26 → @ UsShape { 105 3 }
        27 → @ UsShape { d 4 }
        28 → @ UsShape { f0 4 }
        29 → @ UsShape { h 4 }
        30 → @ UsShape { 105 4 }
        _ → @ UsShape { 0 0 }
    }
}

@ __bytes_of i kind → i { ^ ?? kind { 100 | 108 → 8 102 | 105 | 117 → 4 104 → 2 _ → 1 } }

inline @ __number ( Slice u ) b i kind i at → f {
    ^ ? == kind 102 # f ( bits_to_f32 ( slice_u32_le b at ) )
    ? == kind 100 ( bits_to_f64 ( slice_u64_le b at ) )
    ? == kind 104 ( f16_to_f ( slice_u16_le b at ) )
    ? == kind 105 # f >> << ( slice_u32_le b at ) 32 32
    ? == kind 117 # f ( slice_u32_le b at )
    ? == kind 108 # f ( slice_u64_le b at )
    # f ( slice_byte b at )
}

// An array: where its first number is, and how many elements. n < 0: damaged.
: UsRun { i at i n }

@ __run_at ( Slice u ) b i version i from → UsRun {
    : i len ( slice_len [u] b )
    : ~ i at from
    ? & == version 4 <= + at 4 len { = at + at 4 } {}
    : i w ? < version 7 4 8
    ? > + at w len { ^ @ UsRun { 0 -1 } } {}
    : i n ? == w 4 ( slice_u32_le b at ) ( slice_u64_le b at )
    ^ @ UsRun { + at w n }
}

// The numbers of a packed array of floats: they are whole ('i'), or few and
// listed ('t').
@ __packed_floats ( Slice u ) b UsRun r UsShape sh inout UsState e → ( Vec f ) {
    : ( Vec f ) none ( vec_new [f] )
    : i total * . r n . sh per
    : ~ UsCursor c @ UsCursor { b . r at }
    : i code ( slice_byte b . r at )
    = . c at + . c at 1
    ? == code 105 {
        : ( Vec i ) v ( us_unpack_ints ( __stretch_of c ) total 4 )
        ? != ( vec_len [i] v ) total { ( us_fail_at e `a packed array is damaged` . r at ) ^ none } {}
        // bounded: asked for by the caller
        : ( Vec f ) out ( vec_with_cap [f] total )
        ~ x v { ( vec_push [f] out # f x ) }
        ^ out
    } {}
    ? | != code 116 > + . c at 4 ( slice_len [u] b ) { ( us_fail_at e `an array packed in an unknown way` . r at ) ^ none } {}
    : i m ( slice_u32_le b . c at )
    : i w ( __bytes_of . sh kind )
    : i table + . c at 4
    ? > m / - ( slice_len [u] b ) table w { ( us_fail_at e `a packed array is damaged` . r at ) ^ none } {}
    = . c at + table * m w
    : ( Vec i ) v ( us_unpack_ints ( __stretch_of c ) total 4 )
    ? != ( vec_len [i] v ) total { ( us_fail_at e `a packed array is damaged` . r at ) ^ none } {}
    // bounded: asked for by the caller
    : ( Vec f ) out ( vec_with_cap [f] total )
    ~ x v { ( vec_push [f] out ? & >= x 0 < x m ( __number b . sh kind + table * x w ) 0.0 ) }
    ^ out
}

@ __stretch_of inout UsCursor c → ( Slice u ) {
    : ( Slice u ) b . c b
    : i left - - ( slice_len [u] b ) . c at 8
    ? < left 0 { ^ ( slice_window [u] b 0 0 ) } {}
    : i n ( slice_u64_le b . c at )
    ? | < n 0 > n left { ^ ( slice_window [u] b 0 0 ) } {}
    : i from + . c at 8
    = . c at + from n
    ^ ( slice_window [u] b from n )
}

// Arrays shorter than this are never packed.
: i US_PACK_LEAST 16

@ __crate_nums ( Slice u ) b UsLayer l i rep inout UsState e → ( Vec f ) {
    : ( Vec f ) out ( vec_new [f] )
    : i type ( __rep_type rep )
    : i at ( __rep_at rep )
    ? & == type 48 ! ( __rep_inlined rep ) {
        // a list of doubles
        : UsRun r ( __run_at b 7 at )
        ? | < . r n 0 > . r n / - ( slice_len [u] b ) . r at 8 { ( us_fail_at e `a list of numbers is cut off` at ) ^ out } {}
        ? ( us_may e . r n 8 ) {} { ^ out }
        : ~ i k 0
        ~ < k . r n { ( vec_push [f] out ( bits_to_f64 ( slice_u64_le b + . r at * 8 k ) ) ) = k + k 1 }
        ^ out
    } {}
    : UsShape sh ( __shape type )
    ? == . sh kind 0 { ^ out } {}
    : i w ( __bytes_of . sh kind )
    ? ( __rep_array rep ) {
        ? == at 0 { ^ out } {}
        : UsRun r ( __run_at b . l version at )
        ? | < . r n 0 > . r n 0x1000000000 { ( us_fail_at e `an array is cut off` at ) ^ out } {}
        : i total * . r n . sh per
        ? ( us_may e total 8 ) {} { ^ out }
        ? & ( __rep_packed rep ) >= . r n US_PACK_LEAST {
            ? >= w 8 { ? == . sh kind 108 { ^ ( __ints_as_floats ( __packed_ints b r total 8 e ) ) } {} } {}
            ? | == . sh kind 105 == . sh kind 117 { ^ ( __ints_as_floats ( __packed_ints b r total 4 e ) ) } {}
            ? == . sh kind 99 {} { ^ ( __packed_floats b r sh e ) }
        } {}
        ? > total / - ( slice_len [u] b ) . r at w { ( us_fail_at e `an array is cut off` at ) ^ out } {}
        // bounded: asked for just now
        ( vec_reserve [f] out total )
        : ( Slice u ) s ( slice_window [u] b . r at * total w )
        : i kind . sh kind
        : ~ i k 0
        ~ < k total { ( vec_push [f] out ( __number s kind * k w ) ) = k + k 1 }
        ^ out
    } {}
    ? ( __rep_inlined rep ) {
        : i x & rep 0xFFFFFFFF
        ? == . sh per 1 {
            ( vec_push [f] out ?? . sh kind {
                100 | 102 → # f ( bits_to_f32 x )
                104 → ( f16_to_f & x 65535 )
                117 → # f x
                99 → # f & x 255
                _ → # f >> << x 32 32
            } )
            ^ out
        } {}
        // small whole numbers, one byte each; a matrix has only its diagonal
        : i side ?? type { 13 → 2 14 → 3 15 → 4 _ → 0 }
        : ~ i k 0
        ~ < k . sh per {
            : i j ? > side 0 ? == 0 % k + side 1 / k + side 1 -1 k
            ( vec_push [f] out ? < j 0 0.0 # f >> << >> x * 8 j 56 56 )
            = k + k 1
        }
        ^ out
    } {}
    ? > * . sh per w - ( slice_len [u] b ) at { ( us_fail_at e `a value is cut off` at ) ^ out } {}
    : ~ i k 0
    ~ < k . sh per { ( vec_push [f] out ( __number b . sh kind + at * k w ) ) = k + k 1 }
    ^ out
}

@ __ints_as_floats ( Vec i ) v → ( Vec f ) {
    // bounded: asked for by the caller
    : ( Vec f ) out ( vec_with_cap [f] ( vec_len [i] v ) )
    ~ x v { ( vec_push [f] out # f x ) }
    ^ out
}

@ __packed_ints ( Slice u ) b UsRun r i total i width inout UsState e → ( Vec i ) {
    : ~ UsCursor c @ UsCursor { b . r at }
    : ( Vec i ) v ( us_unpack_ints ( __stretch_of c ) total width )
    ? != ( vec_len [i] v ) total { ( us_fail_at e `a packed array is damaged` . r at ) } {}
    ^ v
}

// ── numbers ──

// All the numbers of a value, tuples and lists laid flat.
@ us_nums ( Slice u ) b UsLayer l UsField fd inout UsState e → ( Vec f ) {
    : ( Vec f ) v ? . l crate ( __crate_nums b l . fd rep e ) ( __text_nums b . fd rep e )
    // (a number that is none, or endless, is 0)
    : ( Slice f ) x ( slice_from_vec [f] v )
    : ~ i k 0
    ~ < k ( slice_len [f] x ) { ? != 0.0 * 0.0 ( slice_at [f] x k ) { ( slice_put [f] x k 0.0 ) } {} = k + k 1 }
    ^ v
}

@ __text_nums ( Slice u ) b i from inout UsState e → ( Vec f ) {
    : ( Vec f ) out ( vec_new [f] )
    : TxTens tens ( _tx_tens )
    : ~ i at from
    : ~ i deep 0
    ~ T {
        ( _tx_space b at )
        : i c ( slice_byte b at )
        ? | == c 40 == c 91 { = deep + deep 1 = at + at 1 } {
            ? | == c 41 == c 93 { = deep - deep 1 = at + at 1 } {
                ? == c 44 { = at + at 1 } {
                    ? == c 35 { = at ( _tx_next_line b at ) } {
                        : i was at
                        : f x ( _tx_num b tens at )
                        ? > at was { ( vec_push [f] out x ) } {
                            ? ( _tx_is b at `true` ) { ( vec_push [f] out 1.0 ) = at + at 4 } {
                                ? ( _tx_is b at `false` ) { ( vec_push [f] out 0.0 ) = at + at 5 } { ^ out }
                            }
                        }
                    }
                }
            }
        }
        ? <= deep 0 { ^ out } {}
    }
    ^ out
}

@ us_f32s ( Slice u ) b UsLayer l UsField fd inout UsState e → ( Vec f32 ) {
    // (what most meshes have: plain arrays of 4-byte floats)
    ? & . l crate & ( __rep_array . fd rep ) ! ( __rep_packed . fd rep ) {
        : UsShape sh ( __shape ( __rep_type . fd rep ) )
        : i at ( __rep_at . fd rep )
        ? & == . sh kind 102 != at 0 {
            : UsRun r ( __run_at b . l version at )
            ? | < . r n 0 > . r n / - ( slice_len [u] b ) . r at * 4 . sh per { ( us_fail_at e `an array is cut off` at ) ^ ( vec_new [f32] ) } {}
            : i total * . r n . sh per
            ? ( us_may e total 4 ) {} { ^ ( vec_new [f32] ) }
            // bounded: asked for just now
            : ( Vec f32 ) out ( vec_zeroed [f32] total )
            : ( Slice f32 ) o ( slice_from_vec [f32] out )
            : ( Slice u ) s ( slice_window [u] b . r at * 4 total )
            : ~ i k 0
            ~ < k total {
                : i w ( slice_u32_le s * 4 k )
                // (all bits of the exponent: endless or none)
                ( slice_put [f32] o k ( bits_to_f32 ? == & w 0x7F800000 0x7F800000 0 w ) )
                = k + k 1
            }
            ^ out
        } {}
    } {}
    : ( Vec f ) v ( us_nums b l fd e )
    : i n ( vec_len [f] v )
    // bounded: half as many bytes as were asked for
    : ( Vec f32 ) out ( vec_zeroed [f32] n )
    : ( Slice f32 ) o ( slice_from_vec [f32] out )
    : ( Slice f ) x ( slice_from_vec [f] v )
    : ~ i k 0
    ~ < k n { ( slice_put [f32] o k # f32 ( slice_at [f] x k ) ) = k + k 1 }
    ^ out
}

@ us_i32s ( Slice u ) b UsLayer l UsField fd inout UsState e → ( Vec i32 ) {
    : ( Vec f ) v ( us_nums b l fd e )
    : i n ( vec_len [f] v )
    // bounded: half as many bytes as were asked for
    : ( Vec i32 ) out ( vec_zeroed [i32] n )
    : ( Slice i32 ) o ( slice_from_vec [i32] out )
    : ( Slice f ) x ( slice_from_vec [f] v )
    : ~ i k 0
    ~ < k n {
        : f y ( slice_at [f] x k )
        ( slice_put [i32] o k ? & >= y -2147483648.0 <= y 2147483647.0 # i32 # i y # i32 -1 )
        = k + k 1
    }
    ^ out
}

// Whole numbers, every bit of the 64-bit ones too, which a double has no room
// for.
@ us_ints ( Slice u ) b UsLayer l UsField fd inout UsState e → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ? . l crate {
        : UsShape sh ( __shape ( __rep_type . fd rep ) )
        ? & ( __rep_array . fd rep ) == . sh kind 108 {
            : i at ( __rep_at . fd rep )
            ? == at 0 { ^ out } {}
            : UsRun r ( __run_at b . l version at )
            ? | < . r n 0 > . r n 0x1000000000 { ( us_fail_at e `an array is cut off` at ) ^ out } {}
            ? ( us_may e . r n 8 ) {} { ^ out }
            ? & ( __rep_packed . fd rep ) >= . r n US_PACK_LEAST { ^ ( __packed_ints b r . r n 8 e ) } {}
            ? > . r n / - ( slice_len [u] b ) . r at 8 { ( us_fail_at e `an array is cut off` at ) ^ out } {}
            : ~ i k 0
            ~ < k . r n { ( vec_push [i] out ( slice_u64_le b + . r at * 8 k ) ) = k + k 1 }
            ^ out
        } {}
        : ( Vec f ) v ( us_nums b l fd e )
        ~ x v { ( vec_push [i] out ( whole_within x -9000000000000000 9000000000000000 ) ) }
        ^ out
    } {}
    : ~ i at . fd rep
    ( us_gap b at )
    ? != ( slice_byte b at ) 91 { ^ out } {}
    = at + at 1
    ~ T {
        ( us_gap b at )
        ? == ( slice_byte b at ) 44 { = at + at 1 ( us_gap b at ) } {}
        : b under == ( slice_byte b at ) 45
        ? under { = at + at 1 } {}
        : i from at
        : ~ i x 0
        ~ ( _tx_digit ( slice_byte b at ) ) { = x + * x 10 - ( slice_byte b at ) 48 = at + at 1 }
        ? == at from { ^ out } {}
        ( vec_push [i] out ? under - 0 x x )
    }
    ^ out
}

// Rotations as x y z w each. A text file writes w first, a crate file last.
@ us_quats ( Slice u ) b UsLayer l UsField fd inout UsState e → ( Vec f ) {
    : ( Vec f ) v ( us_nums b l fd e )
    ? . l crate { ^ v } {}
    : i n / ( vec_len [f] v ) 4
    : ~ i k 0
    ~ < k n {
        : f w ( vec_at [f] v * 4 k )
        ( vec_put [f] v * 4 k ( vec_at [f] v + * 4 k 1 ) )
        ( vec_put [f] v + * 4 k 1 ( vec_at [f] v + * 4 k 2 ) )
        ( vec_put [f] v + * 4 k 2 ( vec_at [f] v + * 4 k 3 ) )
        ( vec_put [f] v + * 4 k 3 w )
        = k + k 1
    }
    ^ v
}

// Does the field say that there is no value (None)?
@ us_is_block ( Slice u ) b UsLayer l UsField fd → b {
    ^ ? . l crate == 51 ( __rep_type . fd rep ) ( _tx_is b . fd rep `None` )
}

// ── words ──

@ __unquoted ( Slice u ) b UsQuote q inout UsNames n → i {
    : ( Slice u ) w ( slice_window [u] b . q from - . q to . q from )
    : i len ( slice_len [u] w )
    ? >= ( _slice_index_byte w 0 len 92 ) len { ^ ( us_name n w ) } {}
    : ~ String o ( string_new )
    : ~ i k 0
    ~ < k len {
        : i c ( slice_byte w k )
        ? & == c 92 < + k 1 len {
            : i x ( slice_byte w + k 1 )
            ( string_push_char o ? == x 110 10 ? == x 116 9 ? == x 114 13 x )
            = k + k 2
        } { ( string_push_char o c ) = k + k 1 }
    }
    ^ ( us_name n ( string_bytes o ) )
}

// The names a value holds: tokens, texts, assets, one or a list of them.
@ us_words ( Slice u ) b UsLayer l UsField fd inout UsNames n inout UsState e → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ? . l crate {
        : i rep . fd rep
        : i type ( __rep_type rep )
        : b vector | == type 41 == type 50
        ? & ! ( __rep_array rep ) ! vector {
            : i one ? ( __rep_inlined rep ) ( us_rep_name l rep ) 0
            ? != one 0 { ( vec_push [i] out one ) } {}
            ^ out
        } {}
        ? | ( __rep_inlined rep ) == 0 ( __rep_at rep ) { ^ out } {}
        ? & & != type 10 != type 11 & != type 12 ! vector { ^ out } {}
        : UsRun r ( __run_at b ? vector 7 . l version ( __rep_at rep ) )
        ? | < . r n 0 > . r n / - ( slice_len [u] b ) . r at 4 { ( us_fail_at e `a list of names is cut off` ( __rep_at rep ) ) ^ out } {}
        ? ( us_may e . r n 8 ) {} { ^ out }
        : ~ i k 0
        ~ < k . r n {
            : i x ( slice_u32_le b + . r at * 4 k )
            ( vec_push [i] out ? | == type 10 == type 50 ( us_string l x ) ( us_token l x ) )
            = k + k 1
        }
        ^ out
    } {}
    : ~ i at . fd rep
    : ~ i deep 0
    ~ ! ( us_bad e ) {
        ( us_gap b at )
        : i c ( slice_byte b at )
        ? == c 91 { = deep + deep 1 = at + at 1 } {
            ? == c 93 { = deep - deep 1 = at + at 1 } {
                ? == c 44 { = at + at 1 } {
                    ? | == c 34 == c 39 { ( vec_push [i] out ( __unquoted b ( us_quoted b at e ) n ) ) } {
                        ? == c 64 {
                            : UsQuote q ( us_asset b at e )
                            ( vec_push [i] out ( us_name n ( slice_window [u] b . q from - . q to . q from ) ) )
                        } { ^ out }
                    }
                }
            }
        }
        ? <= deep 0 { ^ out } {}
    }
    ^ out
}

@ us_word ( Slice u ) b UsLayer l UsField fd inout UsNames n inout UsState e → i {
    ? . l crate { ^ ( us_rep_name l . fd rep ) } {}
    : ( Vec i ) w ( us_words b l fd n e )
    ^ ? > ( vec_len [i] w ) 0 ( vec_at [i] w 0 ) 0
}

// ── lists that layers change for each other ──

// An entry: a reference (asset 0: this layer; path 0: its default prim), a path
// or a name (as `asset`), a variant set and its choice (as `asset` and `path`).
: UsRef { i asset i path f off f scale }

// op: 0 is all there is, 1 added, 2 in front, 3 behind, 4 taken out.
: UsEdit { i op ( Vec UsRef ) items }

@ __ref i asset i path → UsRef { ^ @ UsRef { asset path 0.0 1.0 } }

// The changes that the fields of that name in a chain make. `here`: the prim,
// for paths that are told from it.
@ us_edits ( Slice u ) b UsLayer l i chain i name i here inout UsNames n inout UsState e → ( Vec UsEdit ) {
    : ( Vec UsEdit ) out ( vec_new [UsEdit] )
    : ~ i k ( us_field l chain name )
    ~ >= k 0 {
        : UsField fd ( vec_at [UsField] . l fields k )
        ? . l crate { ( __crate_edits b l . fd rep n e out ) } { ( vec_push [UsEdit] out @ UsEdit { . fd op ( __text_items b . fd rep here n e ) } ) }
        = k ( us_field l . fd next name )
    }
    ^ out
}

@ __text_items ( Slice u ) b i from i here inout UsNames n inout UsState e → ( Vec UsRef ) {
    : ( Vec UsRef ) out ( vec_new [UsRef] )
    : ~ i at from
    : ~ i deep 0
    ~ ! ( us_bad e ) {
        ( us_gap b at )
        : i c ( slice_byte b at )
        ? == c 91 { = deep + deep 1 = at + at 1 } {
            ? == c 93 { = deep - deep 1 = at + at 1 } {
                ? == c 44 { = at + at 1 } {
                    ? | == c 34 == c 39 { ( vec_push [UsRef] out ( __ref ( __unquoted b ( us_quoted b at e ) n ) 0 ) ) } {
                        ? | == c 64 == c 60 {
                            : ~ UsRef r ( __ref 0 0 )
                            ? == c 64 {
                                : UsQuote q ( us_asset b at e )
                                = . r asset ( us_name n ( slice_window [u] b . q from - . q to . q from ) )
                                ( us_gap b at )
                            } {}
                            ? == ( slice_byte b at ) 60 {
                                : UsQuote q ( us_angled b at e )
                                = . r path ( us_path n ( slice_window [u] b . q from - . q to . q from ) here )
                            } {}
                            ( us_gap b at )
                            ? == ( slice_byte b at ) 40 {
                                : i stop at
                                ( us_pass b at F e )
                                = . r off ( __named_number b stop at `offset` 0.0 )
                                = . r scale ( __named_number b stop at `scale` 1.0 )
                            } {}
                            ( vec_push [UsRef] out r )
                        } { ^ out }
                    }
                }
            }
        }
        ? <= deep 0 { ^ out } {}
    }
    ^ out
}

// `name = number` within a stretch of the text.
@ __named_number ( Slice u ) b i from i to s name f or → f {
    : i k ( slice_find_bytes ( slice_window [u] b from - to from ) 0 ( slice_of_str name ) )
    ? < k 0 { ^ or } {}
    : ~ i at + + from k ( nurl_str_len name )
    ( us_gap b at )
    ? != ( slice_byte b at ) 61 { ^ or } {}
    = at + at 1
    ( us_gap b at )
    : f x ( _tx_num b ( _tx_tens ) at )
    ^ ? == 0.0 * 0.0 x x or
}

@ __crate_path UsLayer l i k → i { ^ ? & >= k 0 < k ( vec_len [i] . l paths ) ( vec_at [i] . l paths k ) 0 }

// One list of a list change: `kind` is 'r' references, 'p' payloads, 'n' paths,
// 't' tokens, 's' texts. Where it ends is left in `at`; -1 when damaged.
@ __crate_items ( Slice u ) b UsLayer l i kind i count inout i at → ( Vec UsRef ) {
    : ( Vec UsRef ) out ( vec_new [UsRef] )
    : i len ( slice_len [u] b )
    : ~ i k 0
    ~ < k count {
        ? | < at 0 > + at 8 + len 4 { = at -1 ^ out } {}
        ?? kind {
            110 | 116 | 115 → {
                ? > + at 4 len { = at -1 ^ out } {}
                : i x ( slice_u32_le b at )
                ( vec_push [UsRef] out ?? kind { 110 → ( __ref 0 ( __crate_path l x ) ) 116 → ( __ref ( us_token l x ) 0 ) _ → ( __ref ( us_string l x ) 0 ) } )
                = at + at 4
            }
            _ → {
                ? > + at 8 len { = at -1 ^ out } {}
                : ~ UsRef r ( __ref ( us_string l ( slice_u32_le b at ) ) ( __crate_path l ( slice_u32_le b + at 4 ) ) )
                ? == . r path US_ROOT { = . r path 0 } {}
                = at + at 8
                ? | == kind 114 >= . l version 8 {
                    ? > + at 16 len { = at -1 ^ out } {}
                    = . r off ( bits_to_f64 ( slice_u64_le b at ) )
                    = . r scale ( bits_to_f64 ( slice_u64_le b + at 8 ) )
                    = at + at 16
                } {}
                ? == kind 114 { = at ( __past_dictionary b at ) } {}
                ( vec_push [UsRef] out r )
            }
        }
        = k + k 1
    }
    ^ out
}

// Past a dictionary; -1 when it is damaged.
@ __past_dictionary ( Slice u ) b i from → i {
    : i len ( slice_len [u] b )
    ? | < from 0 > + from 8 len { ^ -1 } {}
    : i n ( slice_u64_le b from )
    : ~ i at + from 8
    ? | < n 0 > n / len 12 { ^ -1 } {}
    : ~ i k 0
    ~ < k n {
        // a key, then how far on the value's representation is
        ? > + at 12 len { ^ -1 } {}
        : i skip ( slice_u64_le b + at 4 )
        ? | < skip 8 > skip - - len at 12 { ^ -1 } {}
        = at + + + at 4 skip 8
        = k + k 1
    }
    ^ at
}

@ __crate_edits ( Slice u ) b UsLayer l i rep inout UsNames n inout UsState e ( Vec UsEdit ) out → v {
    : i type ( __rep_type rep )
    : i len ( slice_len [u] b )
    : ~ i at ( __rep_at rep )
    ? ( __rep_inlined rep ) { ^ } {}
    : i kind ?? type { 32 | 41 → 116 33 | 50 → 115 34 | 40 → 110 35 → 114 55 | 47 → 112 _ → 0 }
    ? == kind 0 { ^ } {}
    ? == type 47 { ( vec_push [UsEdit] out @ UsEdit { 0 ( __crate_items b l kind 1 at ) } ) } {
        // a plain list, or a head that says which lists follow
        : b plain | | == type 40 == type 41 == type 50
        : i head ? plain 2 ( slice_byte b at )
        ? plain {} { = at + at 1 }
        ? & ! plain == 1 & head 3 { ( vec_push [UsEdit] out @ UsEdit { 0 ( vec_new [UsRef] ) } ) } {}
        : ~ i k 0
        ~ < k 6 {
            // in the file: all, added, in front, behind, taken out, ordered
            : i bit ?? k { 0 → 2 1 → 4 2 → 32 3 → 64 4 → 8 _ → 16 }
            ? != 0 & head bit {
                ? | < at 0 > + at 8 len { ( us_fail e `a list is cut off` ) ^ } {}
                : i count ( slice_u64_le b at )
                = at + at 8
                ? | < count 0 > count / - len at 4 { ( us_fail e `a list is cut off` ) ^ } {}
                ? ( us_may e count 32 ) {} { ^ }
                : ( Vec UsRef ) items ( __crate_items b l kind count at )
                ? < at 0 { ( us_fail e `a list is cut off` ) ^ } {}
                ? < k 5 { ( vec_push [UsEdit] out @ UsEdit { k items } ) } {}
            } {}
            = k + k 1
        }
    }
    ? < at 0 { ( us_fail e `a list is cut off` ) } {}
}

// Which variant of each set is chosen: sets as `asset`, choices as `path`.
@ us_choices ( Slice u ) b UsLayer l UsField fd inout UsNames n inout UsState e → ( Vec UsRef ) {
    : ( Vec UsRef ) out ( vec_new [UsRef] )
    ? . l crate {
        : i at ( __rep_at . fd rep )
        ? | != 45 ( __rep_type . fd rep ) ( __rep_inlined . fd rep ) { ^ out } {}
        : UsRun r ( __run_at b 7 at )
        ? | < . r n 0 > . r n / - ( slice_len [u] b ) . r at 8 { ( us_fail_at e `a list of variants is cut off` at ) ^ out } {}
        : ~ i k 0
        ~ < k . r n {
            : i x + . r at * 8 k
            ( vec_push [UsRef] out ( __ref ( us_string l ( slice_u32_le b x ) ) ( us_string l ( slice_u32_le b + x 4 ) ) ) )
            = k + k 1
        }
        ^ out
    } {}
    // { string set = "choice" }
    : ~ i at . fd rep
    ? != ( slice_byte b at ) 123 { ^ out } {}
    = at + at 1
    ~ ! ( us_bad e ) {
        ( us_gap b at )
        : ( Slice u ) _t ( __name_here b at )
        ( us_gap b at )
        : i set ? | == ( slice_byte b at ) 34 == ( slice_byte b at ) 39 ( __unquoted b ( us_quoted b at e ) n ) ( us_name n ( __name_here b at ) )
        ( us_gap b at )
        ? | == set 0 != ( slice_byte b at ) 61 { ^ out } {}
        = at + at 1
        ( us_gap b at )
        ? & != ( slice_byte b at ) 34 != ( slice_byte b at ) 39 { ^ out } {}
        ( vec_push [UsRef] out ( __ref set ( __unquoted b ( us_quoted b at e ) n ) ) )
    }
    ^ out
}

@ __name_here ( Slice u ) b inout i at → ( Slice u ) {
    : i from at
    ~ ( us_word_byte ( slice_byte b at ) ) { = at + at 1 }
    ^ ( slice_window [u] b from - at from )
}

// ── over time ──

// Values at times, each a field of its own to be read; the times grow.
: UsSamples { ( Vec f ) t ( Vec UsField ) v }

: UsWhen { f t i at }

// In the order of their times; of two at one time the later one counts.
@ __in_order ( Vec f ) t ( Vec UsField ) v → UsSamples {
    : i n ( vec_len [f] t )
    : ~ b good T
    : ~ i k 1
    ~ < k n { ? > ( vec_at [f] t k ) ( vec_at [f] t - k 1 ) {} { = good F } = k + k 1 }
    // bounded: the samples were asked for
    ? good { ^ @ UsSamples { ( vec_clone [f] t ) ( vec_clone [UsField] v ) } } {}
    // bounded: the samples were asked for
    : ( Vec UsWhen ) all ( vec_with_cap [UsWhen] n )
    = k 0
    ~ < k n { ( vec_push [UsWhen] all @ UsWhen { ( vec_at [f] t k ) k } ) = k + k 1 }
    ( sort_by [UsWhen] all \ UsWhen a UsWhen b0 → i { ^ ? < . a t . b0 t -1 ? > . a t . b0 t 1 - . a at . b0 at } )
    // bounded: the samples were asked for
    : ( Vec f ) ot ( vec_with_cap [f] n )
    // bounded: the samples were asked for
    : ( Vec UsField ) ov ( vec_with_cap [UsField] n )
    = k 0
    ~ < k n {
        : UsWhen w ( vec_at [UsWhen] all k )
        ? & < + k 1 n == . w t . ( vec_at [UsWhen] all ? < + k 1 n + k 1 k ) t {} {
            ( vec_push [f] ot . w t )
            ( vec_push [UsField] ov ( vec_at [UsField] v . w at ) )
        }
        = k + k 1
    }
    ^ @ UsSamples { ot ov }
}

@ us_samples ( Slice u ) b UsLayer l UsField fd inout UsState e → UsSamples {
    : ( Vec f ) t ( vec_new [f] )
    : ( Vec UsField ) v ( vec_new [UsField] )
    ? . l crate {
        : i at ( __rep_at . fd rep )
        : i len ( slice_len [u] b )
        ? | != 46 ( __rep_type . fd rep ) ( __rep_inlined . fd rep ) { ^ @ UsSamples { t v } } {}
        // two steps on: to the times' representation, then to the values'
        : i r0 ( __step b at )
        : i r1 ? < r0 0 -1 ( __step b + r0 8 )
        ? | < r1 0 > + r1 8 len { ( us_fail_at e `samples are cut off` at ) ^ @ UsSamples { t v } } {}
        : ( Vec f ) times ( __crate_nums b l ( slice_u64_le b r0 ) e )
        : i n ( slice_u64_le b r1 )
        ? | | < n 0 > n / - - len r1 8 8 != n ( vec_len [f] times ) { ( us_fail_at e `samples are cut off` at ) ^ @ UsSamples { t v } } {}
        ? ( us_may e n 32 ) {} { ^ @ UsSamples { t v } }
        : ~ i k 0
        ~ < k n {
            ( __sample t v ( vec_at [f] times k ) @ UsField { US_DEFAULT 0 ( slice_u64_le b + + r1 8 * 8 k ) -1 } )
            = k + k 1
        }
        ^ ( __in_order t v )
    } {}
    : TxTens tens ( _tx_tens )
    : ~ i at . fd rep
    ? != ( slice_byte b at ) 123 { ^ @ UsSamples { t v } } {}
    = at + at 1
    ~ ! ( us_bad e ) {
        ( us_gap b at )
        ? == ( slice_byte b at ) 44 { = at + at 1 ( us_gap b at ) } {}
        : i was at
        : f x ( _tx_num b tens at )
        ? == at was { ^ ( __in_order t v ) } {}
        ( us_gap b at )
        ? != ( slice_byte b at ) 58 { ( us_fail_at e `a colon should stand here` at ) ^ @ UsSamples { t v } } {}
        = at + at 1
        ( us_gap b at )
        ( __sample t v x @ UsField { US_DEFAULT 0 at -1 } )
        ( us_pass b at F e )
    }
    ^ @ UsSamples { t v }
}

// (a time that is no number is none)
@ __sample ( Vec f ) t ( Vec UsField ) v f x UsField fd → v {
    ? != 0.0 * 0.0 x { ^ } {}
    ( vec_push [f] t x )
    ( vec_push [UsField] v fd )
}

@ __step ( Slice u ) b i at → i {
    : i len ( slice_len [u] b )
    ? | < at 0 > + at 8 len { ^ -1 } {}
    : i d ( slice_u64_le b at )
    ? | < d 0 > d - - len at 8 { ^ -1 } {}
    ^ + at d
}

// The offsets and scales of a crate file's sublayers, two numbers each.
@ us_offsets ( Slice u ) b i rep → ( Vec f ) {
    : ( Vec f ) out ( vec_new [f] )
    ? | != 49 ( __rep_type rep ) ( __rep_inlined rep ) { ^ out } {}
    : UsRun r ( __run_at b 7 ( __rep_at rep ) )
    ? | < . r n 0 > . r n / - ( slice_len [u] b ) . r at 16 { ^ out } {}
    : ~ i k 0
    ~ < k * 2 . r n { ( vec_push [f] out ( bits_to_f64 ( slice_u64_le b + . r at * 8 k ) ) ) = k + k 1 }
    ^ out
}
