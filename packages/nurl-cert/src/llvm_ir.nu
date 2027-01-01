// llvm_ir.nu — bracket-balancing LLVM IR text reader for formal phase D
// (AGORA-1017). Pure NURL replacement for tools/ncore/tvdrops.py's parser
// and tools/ncore/tvir.py's debug-slot reader.
//
// Types are parsed by balancing `{}`, `[]`, `<>`, `()` rather than regular
// expressions so literal aggregate types (`{ i1, %String }`,
// `{ void (i8*)*, i8* }`) are read faithfully. Any `alloca`, `load`,
// `store`, release or clone whose types do not parse returns status -1
// (fail-closed: reported unsupported, never skipped).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/bufio.nu`
$ `util.nu`

// ── HashMap helpers for String keys ──────────────────────────────────

@ ll_hstr String x → i { ^ ( hash_string ( string_data x ) ) }

@ ll_estr String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) }

@ ll_map_get ( HashMap String i ) m s k → i {
    ^ ?? ( map_get_with [String i s] m k \ s x → i { ^ ( hash_string x ) } \ String p s q → b { ^ ( eq_string ( string_data p ) q ) } ) {
        T v → v
        F → -1
    }
}

@ ll_map_has ( HashMap String i ) m s k → b {
    ^ >= ( ll_map_get m k ) 0
}

@ ll_map_set ( HashMap String i ) m s k i v → v {
    : ?i _o ( map_set [String i] m ( string_from k ) v \ String x → i { ^ ( ll_hstr x ) } \ String a String b → b { ^ ( ll_estr a b ) } )
}

@ ll_map_del ( HashMap String i ) m s k → v {
    // (a key not there: nothing to remove, and no key String made for it)
    ? ! ( ll_map_has m k ) { ^ } {}
    : ?i _o ( map_remove [String i] m ( string_from k ) \ String x → i { ^ ( ll_hstr x ) } \ String a String b → b { ^ ( ll_estr a b ) } )
}

// ── Character classification ─────────────────────────────────────────

@ ll_is_ws i c → b { ^ | | == c 32 == c 9 | == c 13 == c 10 }

@ ll_is_digit i c → b { ^ & >= c 48 <= c 57 }

@ ll_is_alpha i c → b { ^ | & >= c 65 <= c 90 & >= c 97 <= c 122 }

// `[\w.]`: letters, digits, `_`, `.`
@ ll_is_reg_ch i c → b { ^ | | ( ll_is_alpha c ) ( ll_is_digit c ) | == c 95 == c 46 }

// `[\w.$-]`: letters, digits, `_`, `.`, `$`, `-`
@ ll_is_id_ch i c → b { ^ | ( ll_is_reg_ch c ) | == c 36 == c 45 }

@ ll_is_open i c → b { ^ | | == c 123 == c 91 | == c 60 == c 40 }

@ ll_is_close i c → b { ^ | | == c 125 == c 93 | == c 62 == c 41 }

@ ll_is_reg s text → b {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    ? | < n 2 != ( slice_byte t 0 ) 37 { ^ F } {}
    : ~ i k 1
    ~ < k n {
        ? ! ( ll_is_reg_ch ( slice_byte t k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Matches `[%@](?:[\w.$-]+|"[^"]*")`
@ ll_is_ptr_val s text → b {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    ? < n 2 { ^ F } {}
    : i c0 ( slice_byte t 0 )
    ? & != c0 37 != c0 64 { ^ F } {}
    ? == ( slice_byte t 1 ) 34 {
        ? | < n 3 != ( slice_byte t - n 1 ) 34 { ^ F } {}
        : ~ i k 2
        ~ < k - n 1 {
            ? == ( slice_byte t k ) 34 { ^ F } {}
            = k + k 1
        }
        ^ T
    } {}
    : ~ i k 1
    ~ < k n {
        ? ! ( ll_is_id_ch ( slice_byte t k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Matches `@[\w.]+`
// a global's name, `@[\w.$-]+` (a mangled closure or slice type has a `$`)
@ ll_is_global_key s text → b {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    ? | < n 2 != ( slice_byte t 0 ) 64 { ^ F } {}
    : ~ i k 1
    ~ < k n {
        ? ! ( ll_is_id_ch ( slice_byte t k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ ll_at ( Slice u ) t i k s p → b {
    : ( Slice u ) q ( slice_of_str p )
    : i m ( slice_len [u] q )
    ? > + k m ( slice_len [u] t ) { ^ F } {}
    : ~ i j 0
    ~ < j m {
        ? != ( slice_byte t + k j ) ( slice_byte q j ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// `w` at `p` as an LLVM token: followed by whitespace (a space or a tab)
@ ll_at_tok ( Slice u ) t i p s w → b {
    ? ! ( ll_at t p w ) { ^ F } {}
    : i e + p ( nurl_str_len w )
    ^ > ( ll_skip_ws t e ( slice_len [u] t ) ) e
}

@ ll_skip_ws ( Slice u ) t i i0 i n → i {
    : ~ i k i0
    ~ & < k n ( ll_is_ws ( slice_byte t k ) ) { = k + k 1 }
    ^ k
}

// The `n` bytes of `t` from `a` on, in a text of their own size.
@ ll_cut ( Slice u ) t i a i n → String {
    ^ ( string_from_slice t a n )
}

@ ll_trim_window ( Slice u ) t i a i z → String {
    : ~ i p a
    : ~ i q z
    ~ & < p q ( ll_is_ws ( slice_byte t p ) ) { = p + p 1 }
    ~ & > q p ( ll_is_ws ( slice_byte t - q 1 ) ) { = q - q 1 }
    ^ ( ll_cut t p - q p )
}

@ ll_first_word s text → String {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    : ~ i z a
    ~ & < z n ! ( ll_is_ws ( slice_byte t z ) ) { = z + z 1 }
    ^ ( ll_cut t a - z a )
}

@ ll_last_word s text → String {
    : ( Slice u ) t ( slice_of_str text )
    : ~ i z ( slice_len [u] t )
    ~ & > z 0 ( ll_is_ws ( slice_byte t - z 1 ) ) { = z - z 1 }
    : ~ i a z
    ~ & > a 0 ! ( ll_is_ws ( slice_byte t - a 1 ) ) { = a - a 1 }
    ^ ( ll_cut t a - z a )
}

// ── Bracket balancing & LLVM type parser ─────────────────────────────

// End index (exclusive) of the bracketed group opening at t[i], or -1.
@ ll_balanced ( Slice u ) t i start → i {
    : i n ( slice_len [u] t )
    : ~ i depth 0
    : ~ i k start
    ~ < k n {
        : i c ( slice_byte t k )
        ? ( ll_is_open c ) {
            = depth + depth 1
        } {
            ? ( ll_is_close c ) {
                = depth - depth 1
                ? == depth 0 { ^ + k 1 } {}
            } {}
        }
        = k + k 1
    }
    ^ -1
}

// Strip all whitespace from t[a..z) (norm_type in tvdrops.py).
@ ll_norm_type ( Slice u ) t i a i z → String {
    : String o ( string_with_cap - z a )
    : ~ i k a
    // (from one space to the next: most types have none)
    ~ < k z {
        : ~ i e k
        ~ & < e z ! ( ll_is_ws ( slice_byte t e ) ) { = e + e 1 }
        ? > e k { ( string_push_window o t k - e k ) } {}
        = k + e 1
    }
    ^ o
}

// Is the word of `t` from `a` up to `z` a value, no type?
@ __ll_is_not_type ( Slice u ) t i a i z → b {
    // (told by the first byte, then one comparison: a type - `i64`, `ptr`,
    // `%T`, `{ … }` - meets at most one, where it met six)
    : i c ( slice_byte t a )
    : i n - z a
    ? == c 116 { ^ & == n 4 ( ll_at t a `true` ) } {}
    ? == c 102 { ^ & == n 5 ( ll_at t a `false` ) } {}
    ? == c 110 { ^ & == n 4 ( ll_at t a `null` ) } {}
    ? == c 117 { ^ & == n 5 ( ll_at t a `undef` ) } {}
    ? == c 122 { ^ & == n 15 ( ll_at t a `zeroinitializer` ) } {}
    ? == c 112 { ^ & == n 6 ( ll_at t a `poison` ) } {}
    ^ F
}

// The first byte from `i0` on that is no space.
@ ll_skip_sp ( Slice u ) t i i0 → i {
    : ~ i i i0
    ~ & < i ( slice_len [u] t ) == ( slice_byte t i ) 32 { = i + i 1 }
    ^ i
}

// Where the type at `i0` (past spaces) ends; -1 where there is none.
@ __ll_type_end ( Slice u ) t i i0 → i {
    : i n ( slice_len [u] t )
    : ~ i i i0
    ~ & < i n == ( slice_byte t i ) 32 { = i + i 1 }
    : i st i
    ? >= i n { ^ -1 } {}
    : ~ i j i
    : i c0 ( slice_byte t i )
    ? ( ll_is_open c0 ) {
        = j ( ll_balanced t i )
        ? < j 0 { ^ -1 } {}
    } {
        ? == c0 37 {
            // `%"..."` or `%[\w.$-]+`
            ? & < + i 1 n == ( slice_byte t + i 1 ) 34 {
                = j + i 2
                ~ & < j n != ( slice_byte t j ) 34 { = j + j 1 }
                ? >= j n { ^ -1 } {}
                = j + j 1
            } {
                = j + i 1
                ~ & < j n ( ll_is_id_ch ( slice_byte t j ) ) { = j + j 1 }
                ? == j + i 1 { ^ -1 } {}
            }
        } {
            // `[a-z][\w]*`
            ? ! & >= c0 97 <= c0 122 { ^ -1 } {}
            = j + i 1
            ~ & < j n | | ( ll_is_alpha ( slice_byte t j ) ) ( ll_is_digit ( slice_byte t j ) ) == ( slice_byte t j ) 95 {
                = j + j 1
            }
            ? ( __ll_is_not_type t st j ) { ^ -1 } {}
        }
    }
    : ~ b cont T
    ~ cont {
        ? & < j n == ( slice_byte t j ) 42 {
            = j + j 1
        } {
            : ~ i k j
            ~ & < k n == ( slice_byte t k ) 32 { = k + k 1 }
            ? & & < k n == ( slice_byte t k ) 40 != ( slice_byte t st ) 40 {
                : i e ( ll_balanced t k )
                ? & > e 0 & < e n == ( slice_byte t e ) 42 {
                    = j e
                } {
                    = cont F
                }
            } {
                = cont F
            }
        }
    }
    ^ j
}

// Read one LLVM type starting at t[i0] (spaces skipped).
// Returns normalized type (or none) and sets `end_idx` to the index after the type.
@ ll_take_type ( Slice u ) t i i0 inout i end_idx → ?String {
    : i j ( __ll_type_end t i0 )
    ? < j 0 { ^ @ ?String { F } } {}
    = end_idx j
    ^ @ ?String { T ( ll_norm_type t ( ll_skip_sp t i0 ) j ) }
}

// Split t[a..z) at commas outside `({[<` brackets.
@ ll_split_top ( Slice u ) t i a i z → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i depth 0
    : ~ i st a
    : ~ i k a
    ~ < k z {
        : i c ( slice_byte t k )
        ? ( ll_is_open c ) {
            = depth + depth 1
        } {
            ? ( ll_is_close c ) {
                = depth - depth 1
            } {
                ? & == c 44 == depth 0 {
                    : String piece ( ll_cut t st - k st )
                    ( vec_push [String] out piece )
                    = st + k 1
                } {}
            }
        }
        = k + k 1
    }
    : String last ( ll_cut t st - z st )
    ( vec_push [String] out last )
    ^ out
}

// Last word of an argument if it is a register (`%[\w.]+`), else empty.
@ ll_arg_value s a → String {
    : String w ( ll_last_word a )
    ? ( ll_is_reg ( string_data w ) ) { ^ w } {}
    ^ ( string_new )
}

// ── Parsed instruction records ───────────────────────────────────────

: LlOp {
    b ok
    String ty
    String val
}

@ ll_operand s a b ptr_only → LlOp {
    : ( Slice u ) t ( slice_of_str a )
    ^ ( __ll_operand_in t 0 ( slice_len [u] t ) ptr_only )
}

// The pointer that the operand `T* %p` in [a, z) names, its type passed over; empty where it is none.
@ __ll_ptr_in ( Slice u ) t i a i z → String {
    : ( Slice u ) w ( slice_window [u] t 0 z )
    : i e ( __ll_type_end w a )
    ? < e 0 { ^ ( string_new ) } {}
    : i p ( ll_skip_ws w e z )
    : ~ i q p
    ~ & < q z ! ( ll_is_ws ( slice_byte w q ) ) { = q + q 1 }
    : String fw ( ll_cut w p - q p )
    ^ ? ( ll_is_ptr_val ( string_data fw ) ) fw ( string_new )
}

// …the operand `t` holds from `a` up to `z`.
@ __ll_operand_in ( Slice u ) t i a i z b ptr_only → LlOp {
    : ( Slice u ) w ( slice_window [u] t 0 z )
    : ~ i end_i a
    : String ty ?? ( ll_take_type w a end_i ) {
        T s0 → s0
        F → { ^ @ LlOp { F ( string_new ) ( string_new ) } }
    }
    ? ! ptr_only {
        : String v ( ll_trim_window w end_i z )
        ^ @ LlOp { != 0 ( string_len v ) ty v }
    } {}
    : i p ( ll_skip_ws w end_i z )
    : ~ i q p
    ~ & < q z ! ( ll_is_ws ( slice_byte w q ) ) { = q + q 1 }
    : String fw ( ll_cut w p - q p )
    ? ! ( ll_is_ptr_val ( string_data fw ) ) { ^ @ LlOp { F ( string_new ) ( string_new ) } } {}
    ^ @ LlOp { T ty fw }
}

// Check `^[ \t]*(%[\w.]+) = ` prefix, returning reg name and setting rhs_start.
// Where the right-hand side of `%r = …` starts, or -1: ll_lhs_reg's test,
// with no copy of the name (a matcher asks it before it reads anything).
@ ll_rhs_pos ( Slice u ) t → i {
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    ? | >= a n != ( slice_byte t a ) 37 { ^ -1 } {}
    : ~ i k + a 1
    ~ & < k n ( ll_is_reg_ch ( slice_byte t k ) ) { = k + k 1 }
    ? == k + a 1 { ^ -1 } {}
    ? ! ( ll_at t k ` = ` ) { ^ -1 } {}
    ^ ( ll_skip_ws t + k 3 n )
}

@ ll_lhs_reg ( Slice u ) t inout i rhs_start → ?String {
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    ? | >= a n != ( slice_byte t a ) 37 { ^ @ ?String { F } } {}
    : ~ i k + a 1
    ~ & < k n ( ll_is_reg_ch ( slice_byte t k ) ) { = k + k 1 }
    ? == k + a 1 { ^ @ ?String { F } } {}
    ? ! ( ll_at t k ` = ` ) { ^ @ ?String { F } } {}
    : String r ( ll_cut t a - k a )
    = rhs_start + k 3
    ^ @ ?String { T r }
}

// Check `, align \d+` at t[k..z)
@ __ll_is_align ( Slice u ) t i k i z → b {
    ? == k z { ^ T } {}
    ? ! ( ll_at t k `, align ` ) { ^ F } {}
    : ~ i p + k 8
    ? >= p z { ^ F } {}
    ~ < p z {
        ? ! ( ll_is_digit ( slice_byte t p ) ) { ^ F } {}
        = p + p 1
    }
    ^ T
}

: LlAlloca {
    // 0 = not alloca, 1 = parsed, -1 = unparsed alloca (fail-closed)
    i status
    String reg
    String ty
}

@ ll_parse_alloca s line → LlAlloca {
    // (the opcode first: a line that is not one is answered with no copy)
    : i rp0 ( ll_rhs_pos ( slice_of_str line ) )
    ? | < rp0 0 ! ( ll_at ( slice_of_str line ) rp0 `alloca ` ) { ^ @ LlAlloca { 0 ( string_new ) ( string_new ) } } {}
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : ~ i rhs 0
    : String reg ?? ( ll_lhs_reg t rhs ) {
        T r → r
        F → { ^ @ LlAlloca { 0 ( string_new ) ( string_new ) } }
    }
    ? ! ( ll_at t rhs `alloca ` ) { ^ @ LlAlloca { 0 ( string_new ) ( string_new ) } } {}
    : ~ i end_i 0
    : String ty ?? ( ll_take_type t + rhs 7 end_i ) {
        T s0 → s0
        F → { ^ @ LlAlloca { -1 ( string_new ) ( string_new ) } }
    }
    : String rest_s ( ll_trim_window t end_i n )
    : ( Slice u ) rt ( slice_of_str ( string_data rest_s ) )
    : i rn ( slice_len [u] rt )
    ? == rn 0 { ^ @ LlAlloca { 1 reg ty } } {}
    ? ( __ll_is_align rt 0 rn ) { ^ @ LlAlloca { 1 reg ty } } {}
    // `, i(?:8|16|32|64) 1(?:, align \d+)?`
    : ~ i after_one -1
    ? ( ll_at rt 0 `, i8 1` ) { = after_one 6 } {}
    ? ( ll_at rt 0 `, i16 1` ) { = after_one 7 } {}
    ? ( ll_at rt 0 `, i32 1` ) { = after_one 7 } {}
    ? ( ll_at rt 0 `, i64 1` ) { = after_one 7 } {}
    ? & >= after_one 0 ( __ll_is_align rt after_one rn ) {
        ^ @ LlAlloca { 1 reg ty }
    } {}
    ^ @ LlAlloca { -1 ( string_new ) ( string_new ) }
}

: LlLoad {
    i status
    String reg
    String ty
    String ptr
}

// The first comma of t[a..z) outside `({[<` brackets, z for none.
@ __ll_top_comma ( Slice u ) t i a i z → i {
    : ~ i k a
    : ~ i depth 0
    ~ & < k z | > depth 0 != ( slice_byte t k ) 44 {
        : i c ( slice_byte t k )
        ? ( ll_is_open c ) { = depth + depth 1 } { ? ( ll_is_close c ) { = depth - depth 1 } {} }
        = k + k 1
    }
    ^ k
}

@ ll_parse_load s line → LlLoad {
    // (the opcode first: a line that is not one is answered with no copy)
    : i rp0 ( ll_rhs_pos ( slice_of_str line ) )
    ? | < rp0 0 ! ( ll_at_tok ( slice_of_str line ) rp0 `load` ) { ^ @ LlLoad { 0 ( string_new ) ( string_new ) ( string_new ) } } {}
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : ~ i rhs 0
    : String reg ?? ( ll_lhs_reg t rhs ) {
        T r → r
        F → { ^ @ LlLoad { 0 ( string_new ) ( string_new ) ( string_new ) } }
    }
    = rhs rp0
    : ~ i p ( ll_skip_ws t + rhs 4 n )
    ? ( ll_at t p `volatile ` ) { = p + p 9 } {
        ? ( ll_at t p `atomic ` ) { = p + p 7 } {}
    }
    // (the type, a comma, then the pointer up to the next comma: read in place)
    : ~ i e0 p
    : String ty ?? ( ll_take_type t p e0 ) {
        T s0 → s0
        F → { ^ @ LlLoad { -1 ( string_new ) ( string_new ) ( string_new ) } }
    }
    : i cm ( ll_skip_ws t e0 n )
    ? | >= cm n != ( slice_byte t cm ) 44 { ^ @ LlLoad { -1 ( string_new ) ( string_new ) ( string_new ) } } {}
    : i z ( __ll_top_comma t + cm 1 n )
    : String po ( __ll_ptr_in t ( ll_skip_ws t + cm 1 z ) z )
    ? == 0 ( string_len po ) { ^ @ LlLoad { -1 ( string_new ) ( string_new ) ( string_new ) } } {}
    ^ @ LlLoad { 1 reg ty po }
}

: LlStore {
    i status
    String val
    String ptr
    String ty
}

@ ll_parse_store s line → LlStore {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    ? ! ( ll_at t a `store ` ) { ^ @ LlStore { 0 ( string_new ) ( string_new ) ( string_new ) } } {}
    : ~ i p + a 6
    ? ( ll_at t p `volatile ` ) { = p + p 9 } {
        ? ( ll_at t p `atomic ` ) { = p + p 7 } {}
    }
    // (what is stored, a comma, then where, up to the next comma)
    : i c0 ( __ll_top_comma t p n )
    ? >= c0 n { ^ @ LlStore { -1 ( string_new ) ( string_new ) ( string_new ) } } {}
    : LlOp vo ( __ll_operand_in t ( ll_skip_ws t p c0 ) c0 F )
    : i c1 ( __ll_top_comma t + c0 1 n )
    : String po ( __ll_ptr_in t ( ll_skip_ws t + c0 1 c1 ) c1 )
    ? | ! . vo ok == 0 ( string_len po ) { ^ @ LlStore { -1 ( string_new ) ( string_new ) ( string_new ) } } {}
    ^ @ LlStore { 1 . vo val po . vo ty }
}

// Does `line` start with optional `%r = ` + optional `tail|musttail|notail ` + `call` word boundary?
// Returns index right after `call`, or -1.
@ __ll_call_kw ( Slice u ) t inout String res_reg → i {
    : i n ( slice_len [u] t )
    : ~ i p ( ll_skip_ws t 0 n )
    : ~ i rhs 0
    // (the keyword first: no copy of the result's name for a line with no call)
    : i rp0 ( ll_rhs_pos t )
    : i q0 ? >= rp0 0 rp0 p
    ? ! | | | ( ll_at t q0 `call` ) ( ll_at t q0 `tail ` ) ( ll_at t q0 `musttail ` ) ( ll_at t q0 `notail ` ) { ^ -1 } {}
    ?? ( ll_lhs_reg t rhs ) {
        T r → {
            = res_reg r
            = p rhs
        }
        F → {}
    }
    ? ( ll_at t p `tail ` ) { = p + p 5 } {
        ? ( ll_at t p `musttail ` ) { = p + p 9 } {
            ? ( ll_at t p `notail ` ) { = p + p 7 } {}
        }
    }
    ? ! ( ll_at t p `call` ) { ^ -1 } {}
    : i after + p 4
    ? & < after n | | ( ll_is_alpha ( slice_byte t after ) ) ( ll_is_digit ( slice_byte t after ) ) == ( slice_byte t after ) 95 {
        ^ -1
    } {}
    ^ after
}

: LlCall {
    b is_call
    b has_callee
    b has_args
    String res
    String callee
    ( Vec String ) raw_args
    ( Vec String ) arg_regs
}

@ ll_parse_call s line → LlCall {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : ~ String res ( string_new )
    : i start ( __ll_call_kw t res )
    ? < start 0 {
        ^ @ LlCall { F F F res ( string_new ) ( vec_new [String] ) ( vec_new [String] ) }
    } {}
    : ~ i depth 0
    : ~ i i start
    ~ < i n {
        : i ch ( slice_byte t i )
        ? ( ll_is_open ch ) {
            = depth + depth 1
            = i + i 1
        } {
            ? ( ll_is_close ch ) {
                = depth - depth 1
                = i + i 1
            } {
                ? & == depth 0 | == ch 64 == ch 37 {
                    // Match `[@%](?:[\w.$-]+|"[^"]*")`
                    : ~ i e + i 1
                    ? & < e n == ( slice_byte t e ) 34 {
                        = e + e 1
                        ~ & < e n != ( slice_byte t e ) 34 { = e + e 1 }
                        ? < e n { = e + e 1 } {}
                    } {
                        ~ & < e n ( ll_is_id_ch ( slice_byte t e ) ) { = e + e 1 }
                    }
                    ? & > e + i 1 & < e n == ( slice_byte t e ) 40 {
                        : String callee ( ll_cut t i - e i )
                        : i close ( ll_balanced t e )
                        ? < close 0 {
                            ^ @ LlCall { T T F res callee ( vec_new [String] ) ( vec_new [String] ) }
                        } {}
                        : ( Vec String ) raw ( vec_new [String] )
                        : ( Vec String ) regs ( vec_new [String] )
                        // (each argument is cut out once, without the spaces around it)
                        : i z - close 1
                        ? < ( ll_skip_ws t + e 1 z ) z {
                            : ~ i d 0
                            : ~ i st + e 1
                            : ~ i k st
                            ~ <= k z {
                                : i c ? < k z ( slice_byte t k ) 44
                                ? ( ll_is_open c ) { = d + d 1 } {
                                    ? ( ll_is_close c ) { = d - d 1 } {
                                        ? | == k z & == c 44 == d 0 {
                                            : String pt ( ll_trim_window t st k )
                                            ( vec_push [String] regs ( ll_arg_value ( string_data pt ) ) )
                                            ( vec_push [String] raw pt )
                                            = st + k 1
                                        } {}
                                    }
                                }
                                = k + k 1
                            }
                        } {}
                        ^ @ LlCall { T T T res callee raw regs }
                    } {
                        ? > e + i 1 { = i e } { = i + i 1 }
                    }
                } {
                    = i + i 1
                }
            }
        }
    }
    ^ @ LlCall { T F F res ( string_new ) ( vec_new [String] ) ( vec_new [String] ) }
}

// (AGORA-1209) Does a `call` line return a raw pointer (`i8*` or `ptr`)?
// Populates `res` with the LHS register name (empty if void/no LHS).
@ ll_call_ret_raw s line inout String res → b {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : i start ( __ll_call_kw t res )
    ? < start 0 { ^ F } {}
    : ~ i depth 0
    : ~ i i start
    : ~ i ts -1
    : ~ i te -1
    ~ < i n {
        : i ch ( slice_byte t i )
        ? ( ll_is_open ch ) {
            = depth + depth 1
            = i + i 1
        } {
            ? ( ll_is_close ch ) {
                = depth - depth 1
                = i + i 1
            } {
                ? & == depth 0 | == ch 64 == ch 37 {
                    : ~ i e + i 1
                    ? & < e n == ( slice_byte t e ) 34 {
                        = e + e 1
                        ~ & < e n != ( slice_byte t e ) 34 { = e + e 1 }
                        ? < e n { = e + e 1 } {}
                    } {
                        ~ & < e n ( ll_is_id_ch ( slice_byte t e ) ) { = e + e 1 }
                    }
                    ? & > e + i 1 & < e n == ( slice_byte t e ) 40 {
                        ? | < ts 0 <= te ts { ^ F } {}
                        ? == - te ts 3 {
                            ^ | ( ll_at t ts `i8*` ) ( ll_at t ts `ptr` )
                        } {}
                        ^ F
                    } {}
                    = i ? > e + i 1 e + i 1
                } {
                    ? & == depth 0 ! ( ll_is_ws ch ) {
                        = ts i
                        ~ & < i n & ! ( ll_is_ws ( slice_byte t i ) ) & ! ( ll_is_open ( slice_byte t i ) ) ! ( ll_is_close ( slice_byte t i ) ) {
                            = i + i 1
                        }
                        = te i
                    } {
                        = i + i 1
                    }
                }
            }
        }
    }
    ^ F
}

: LlPair {
    i status
    String a
    String b
}

// Does `line` name a drop-if? Asked first where every line of a function is read
// (`ll_dropif` makes a record of empty texts to say no).
@ ll_names_drop s line → b {
    ^ || >= ( nurl_str_find line `@__dropif_` ) 0 >= ( nurl_str_find line `@__nurl_rawstr_release(` ) 0
}

@ ll_dropif s line → LlPair {
    // (no `@__dropif_` in the line: not this call; skip the parse - nor
    // `@__nurl_rawstr_release`, a raw text's release by the same protocol, named
    // outside `__dropif_` where a struct's mangle could take it: AGORA-1206)
    // (the text search is a pre-screen; the parsed callee decides which
    // release this is, so a name in an operand bundle selects nothing)
    ? ! ( ll_names_drop line ) { ^ @ LlPair { 0 ( string_new ) ( string_new ) } } {}
    : LlCall c ( ll_parse_call line )
    ? ! . c has_callee { ^ @ LlPair { 0 ( string_new ) ( string_new ) } } {}
    : b rawd ( nc_is . c callee `@__nurl_rawstr_release` )
    ? ! | ( string_starts_with . c callee `@__dropif_` ) rawd {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    ? | ! . c has_args != ( vec_len [String] . c raw_args ) 2 {
        ^ @ LlPair { -1 ( string_new ) ( string_new ) }
    } {}
    : String a0 ( string_clone ( vec_at [String] . c raw_args 0 ) )
    : String a1 ( string_clone ( vec_at [String] . c raw_args 1 ) )
    : String w1 ( ll_last_word ( string_data a1 ) )
    // (a raw text release whose flag is `false` reads no slot: the helper
    // branches on the flag first, so its pointer need not be one - AGORA-1206)
    : String f0 ( ll_last_word ( string_data a0 ) )
    ? & & rawd != 0 ( nurl_str_eq ( string_data ( ll_first_word ( string_data a0 ) ) ) `i1` ) | != 0 ( nurl_str_eq ( string_data f0 ) `false` ) != 0 ( nurl_str_eq ( string_data f0 ) `0` ) {
        ^ @ LlPair { 1 f0 w1 }
    } {}
    ? | == 0 ( nurl_str_eq ( string_data ( ll_first_word ( string_data a0 ) ) ) `i1` ) ! ( ll_is_reg ( string_data w1 ) ) {
        ^ @ LlPair { -1 ( string_new ) ( string_new ) }
    } {}
    ^ @ LlPair { 1 ( ll_last_word ( string_data a0 ) ) w1 }
}

@ ll_dropifv s line → LlPair {
    // (no `@__dropifv_` in the line: not this call; skip the parse)
    ? < ( nurl_str_find line `@__dropifv_` ) 0 { ^ @ LlPair { 0 ( string_new ) ( string_new ) } } {}
    : LlCall c ( ll_parse_call line )
    ? | ! . c has_callee ! ( string_starts_with . c callee `@__dropifv_` ) {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    ? | ! . c has_args != ( vec_len [String] . c raw_args ) 2 {
        ^ @ LlPair { -1 ( string_new ) ( string_new ) }
    } {}
    : String a0 ( string_clone ( vec_at [String] . c raw_args 0 ) )
    : String a1 ( string_clone ( vec_at [String] . c raw_args 1 ) )
    : LlOp op1 ( ll_operand ( string_data a1 ) F )
    ? | ! ( string_starts_with a0 `i1 ` ) ! . op1 ok {
        ^ @ LlPair { -1 ( string_new ) ( string_new ) }
    } {}
    ^ @ LlPair { 1 ( ll_last_word ( string_data a0 ) ) ( ll_last_word ( string_data a1 ) ) }
}

: LlClone {
    i status
    String res
    String key
    String cond
    String src
}

@ ll_cloneif s line b keyed → LlClone {
    // (no `@__nurl_cloneif` in the line: not this call; skip the parse)
    ? < ( nurl_str_find line `@__nurl_cloneif` ) 0 { ^ @ LlClone { 0 ( string_new ) ( string_new ) ( string_new ) ( string_new ) } } {}
    : LlCall c ( ll_parse_call line )
    : s pre ? keyed `@__nurl_cloneifk_` `@__nurl_cloneif_`
    ? | ! . c has_callee ! ( string_starts_with . c callee pre ) {
        ^ @ LlClone { 0 ( string_new ) ( string_new ) ( string_new ) ( string_new ) }
    } {}
    ? | ! . c has_args == 0 ( string_len . c res ) {
        ^ @ LlClone { -1 ( string_new ) ( string_new ) ( string_new ) ( string_new ) }
    } {}
    ? keyed {
        ? != ( vec_len [String] . c raw_args ) 3 {
            ^ @ LlClone { -1 ( string_new ) ( string_new ) ( string_new ) ( string_new ) }
        } {}
        : String a0 ( string_clone ( vec_at [String] . c raw_args 0 ) )
        : String a1 ( string_clone ( vec_at [String] . c raw_args 1 ) )
        : String a2 ( string_clone ( vec_at [String] . c raw_args 2 ) )
        : String kw ( ll_last_word ( string_data a0 ) )
        : LlOp op2 ( ll_operand ( string_data a2 ) F )
        ? | | ! ( string_starts_with a0 `ptr ` ) ! ( ll_is_global_key ( string_data kw ) )
        | ! ( string_starts_with a1 `i1 ` ) ! . op2 ok {
            ^ @ LlClone { -1 ( string_new ) ( string_new ) ( string_new ) ( string_new ) }
        } {}
        // ensure a0 is exactly `ptr @key`
        : String check0 ( string_from `ptr ` )
        ( string_push_str check0 ( string_data kw ) )
        ? ! ( string_eq a0 check0 ) {
            ^ @ LlClone { -1 ( string_new ) ( string_new ) ( string_new ) ( string_new ) }
        } {}
        ^ @ LlClone { 1 . c res kw ( ll_last_word ( string_data a1 ) ) ( ll_last_word ( string_data a2 ) ) }
    } {}
    ? != ( vec_len [String] . c raw_args ) 2 {
        ^ @ LlClone { -1 ( string_new ) ( string_new ) ( string_new ) ( string_new ) }
    } {}
    : String a0 ( string_clone ( vec_at [String] . c raw_args 0 ) )
    : String a1 ( string_clone ( vec_at [String] . c raw_args 1 ) )
    : LlOp op1 ( ll_operand ( string_data a1 ) F )
    ? | ! ( string_starts_with a0 `i1 ` ) ! . op1 ok {
        ^ @ LlClone { -1 ( string_new ) ( string_new ) ( string_new ) ( string_new ) }
    } {}
    ^ @ LlClone { 1 . c res ( string_new ) ( ll_last_word ( string_data a0 ) ) ( ll_last_word ( string_data a1 ) ) }
}

// ── Specialized matchers for flags, branches, journal, insertvalue ───

: LlFlagStore {
    // 0 = none, 1 = const bool, 2 = reg
    i kind
    b val_bool
    String val_reg
    String ptr
}

@ ll_store_flag s line → LlFlagStore {
    // (no `i1` in the line: no store of one; skip the parse)
    ? < ( nurl_str_find line `i1` ) 0 { ^ @ LlFlagStore { 0 F ( string_new ) ( string_new ) } } {}
    : LlStore ms ( ll_parse_store line )
    ? | != . ms status 1 ! ( nc_is . ms ty `i1` ) {
        ^ @ LlFlagStore { 0 F ( string_new ) ( string_new ) }
    } {}
    ? ! ( ll_is_reg ( string_data . ms ptr ) ) {
        ^ @ LlFlagStore { 0 F ( string_new ) ( string_new ) }
    } {}
    : s v ( string_data . ms val )
    ? | != 0 ( nurl_str_eq v `true` ) != 0 ( nurl_str_eq v `1` ) {
        ^ @ LlFlagStore { 1 T ( string_new ) . ms ptr }
    } {}
    ? | != 0 ( nurl_str_eq v `false` ) != 0 ( nurl_str_eq v `0` ) {
        ^ @ LlFlagStore { 1 F ( string_new ) . ms ptr }
    } {}
    ? ( ll_is_reg v ) {
        ^ @ LlFlagStore { 2 F . ms val . ms ptr }
    } {}
    ^ @ LlFlagStore { 0 F ( string_new ) ( string_new ) }
}

@ ll_load_flag s line → LlPair {
    // (no `i1` in the line: no load of one; skip the parse)
    ? < ( nurl_str_find line `i1` ) 0 { ^ @ LlPair { 0 ( string_new ) ( string_new ) } } {}
    : LlLoad ml ( ll_parse_load line )
    ? | != . ml status 1 ! ( nc_is . ml ty `i1` ) {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    ? ! ( ll_is_reg ( string_data . ml ptr ) ) {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    ^ @ LlPair { 1 . ml reg . ml ptr }
}

: LlBrCond {
    b ok
    String cond
    String t_lab
    String e_lab
}

// Is `line` a branch, of either kind? Asked first where every line of a function
// is read: `ll_br_cond` makes a record of empty texts to say no.
@ ll_is_br s line → b {
    : ( Slice u ) t ( slice_of_str line )
    ^ ( ll_at t ( ll_skip_ws t 0 ( slice_len [u] t ) ) `br ` )
}

@ ll_br_cond s line → LlBrCond {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    ? ! ( ll_at t a `br i1 ` ) {
        ^ @ LlBrCond { F ( string_new ) ( string_new ) ( string_new ) }
    } {}
    // (as nurlc writes it, `br i1 X, label %A, label %B`: cut once, of the line)
    : ~ i c1 + a 6
    ~ & < c1 n & != ( slice_byte t c1 ) 44 ! ( ll_is_open ( slice_byte t c1 ) ) { = c1 + c1 1 }
    : i s1 ( ll_skip_ws t + c1 1 n )
    ? && & < c1 n == ( slice_byte t c1 ) 44 ( ll_at t s1 `label %` ) {
        : ~ i c2 + s1 7
        ~ & < c2 n ( ll_is_id_ch ( slice_byte t c2 ) ) { = c2 + c2 1 }
        : i s2 ( ll_skip_ws t + c2 1 n )
        ? && & < c2 n == ( slice_byte t c2 ) 44 ( ll_at t s2 `label %` ) {
            : ~ i z + s2 7
            ~ & < z n ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
            ? == z n { ^ @ LlBrCond { T ( ll_trim_window t + a 6 c1 ) ( ll_cut t + s1 7 - c2 + s1 7 ) ( ll_cut t + s2 7 - z + s2 7 ) } } {}
        } {}
    } {}
    : ( Vec String ) parts ( ll_split_top t + a 6 n )
    ? != ( vec_len [String] parts ) 3 {
        ^ @ LlBrCond { F ( string_new ) ( string_new ) ( string_new ) }
    } {}
    : String p0 ( string_trim ( vec_at [String] parts 0 ) )
    : String p1 ( string_trim ( vec_at [String] parts 1 ) )
    : String p2 ( string_trim ( vec_at [String] parts 2 ) )
    ? | ! ( string_starts_with p1 `label %` ) ! ( string_starts_with p2 `label %` ) {
        ^ @ LlBrCond { F ( string_new ) ( string_new ) ( string_new ) }
    } {}
    : String tl ( string_substr p1 7 - ( string_len p1 ) 7 )
    : String el ( string_substr p2 7 - ( string_len p2 ) 7 )
    ^ @ LlBrCond { T p0 tl el }
}

@ ll_br s line → ?String {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    ? ! ( ll_at t a `br label %` ) { ^ @ ?String { F } } {}
    : String lab ( ll_trim_window t + a 10 n )
    ? == 0 ( string_len lab ) { ^ @ ?String { F } } {}
    ^ @ ?String { T lab }
}

: LlRet {
    b is_ret
    String val_reg
}

@ ll_parse_ret s line → LlRet {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : i a ( ll_skip_ws t 0 n )
    ? ! ( ll_at t a `ret` ) { ^ @ LlRet { F ( string_new ) } } {}
    : i after + a 3
    ? & < after n | | ( ll_is_alpha ( slice_byte t after ) ) ( ll_is_digit ( slice_byte t after ) ) == ( slice_byte t after ) 95 {
        ^ @ LlRet { F ( string_new ) }
    } {}
    : String rest ( ll_trim_window t after n )
    ? | == 0 ( string_len rest ) ( nc_is rest `void` ) { ^ @ LlRet { T ( string_new ) } } {}
    : String lw ( ll_last_word ( string_data rest ) )
    ? ( ll_is_reg ( string_data lw ) ) { ^ @ LlRet { T lw } } {}
    ^ @ LlRet { T ( string_new ) }
}

// A registration of a slot with the panic journal: the slot and its flag (or
// `null`). (-1: one whose arguments are not read. A panic then releases what the
// model never saw, so the function is refused, not walked without it.)
@ ll_jpush2 s line → LlPair {
    // (no `@nurl_journal_push_drop2` in the line: not this call; skip the parse)
    ? < ( nurl_str_find line `@nurl_journal_push_drop2` ) 0 { ^ @ LlPair { 0 ( string_new ) ( string_new ) } } {}
    : LlCall c ( ll_parse_call line )
    ? | ! . c has_callee ! ( nc_is . c callee `@nurl_journal_push_drop2` ) {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    ? | ! . c has_args != ( vec_len [String] . c raw_args ) 3 {
        ^ @ LlPair { -1 ( string_new ) ( string_new ) }
    } {}
    : String a0 ( string_clone ( vec_at [String] . c raw_args 0 ) )
    : String a1 ( string_clone ( vec_at [String] . c raw_args 1 ) )
    : String a2 ( string_clone ( vec_at [String] . c raw_args 2 ) )
    : String w0 ( ll_last_word ( string_data a0 ) )
    : String w1 ( ll_last_word ( string_data a1 ) )
    : String w2 ( ll_last_word ( string_data a2 ) )
    ? | | ! ( string_starts_with a0 `ptr ` ) ! ( ll_is_reg ( string_data w0 ) )
    | ! ( string_starts_with a1 `ptr ` ) ! | ( ll_is_reg ( string_data w1 ) ) ( nc_is w1 `null` ) {
        ^ @ LlPair { -1 ( string_new ) ( string_new ) }
    } {}
    ? | ! ( string_starts_with a2 `ptr ` ) ! ( ll_is_global_key ( string_data w2 ) ) {
        ^ @ LlPair { -1 ( string_new ) ( string_new ) }
    } {}
    ^ @ LlPair { 1 w0 w1 }
}

@ ll_jforget s line → ?String {
    // (no `@nurl_journal_forget_slot` in the line: not this call; skip the parse)
    ? < ( nurl_str_find line `@nurl_journal_forget_slot` ) 0 { ^ @ ?String { F } } {}
    : LlCall c ( ll_parse_call line )
    ? | ! . c has_callee ! ( nc_is . c callee `@nurl_journal_forget_slot` ) {
        ^ @ ?String { F }
    } {}
    ? | ! . c has_args != ( vec_len [String] . c raw_args ) 1 {
        ^ @ ?String { F }
    } {}
    : String a0 ( string_clone ( vec_at [String] . c raw_args 0 ) )
    : String w0 ( ll_last_word ( string_data a0 ) )
    ? | ! ( string_starts_with a0 `ptr ` ) ! ( ll_is_reg ( string_data w0 ) ) {
        ^ @ ?String { F }
    } {}
    ^ @ ?String { T w0 }
}

// `__nurl_zero_if.<n>(i1 c, ptr p)`: the condition and the place it empties.
@ ll_zeroif s line → LlPair {
    ? < ( nurl_str_find line `@__nurl_zero_if.` ) 0 { ^ @ LlPair { 0 ( string_new ) ( string_new ) } } {}
    : LlCall c ( ll_parse_call line )
    ? || || ! . c has_callee ! ( string_starts_with . c callee `@__nurl_zero_if.` ) || ! . c has_args != ( vec_len [String] . c raw_args ) 2 {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    : String a0 ( string_clone ( vec_at [String] . c raw_args 0 ) )
    : String a1 ( string_clone ( vec_at [String] . c raw_args 1 ) )
    : String w1 ( ll_last_word ( string_data a1 ) )
    ? || ! ( string_starts_with a0 `i1 ` ) || ! ( string_starts_with a1 `ptr ` ) ! ( ll_is_reg ( string_data w1 ) ) {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    ^ @ LlPair { 1 ( ll_last_word ( string_data a0 ) ) w1 }
}

@ ll_clearif s line → LlPair {
    // (no `@__nurl_clear_if` in the line: not this call; skip the parse)
    ? < ( nurl_str_find line `@__nurl_clear_if` ) 0 { ^ @ LlPair { 0 ( string_new ) ( string_new ) } } {}
    : LlCall c ( ll_parse_call line )
    ? | ! . c has_callee ! ( nc_is . c callee `@__nurl_clear_if` ) {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    ? | ! . c has_args != ( vec_len [String] . c raw_args ) 2 {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    : String a0 ( string_clone ( vec_at [String] . c raw_args 0 ) )
    : String a1 ( string_clone ( vec_at [String] . c raw_args 1 ) )
    : String w0 ( ll_last_word ( string_data a0 ) )
    : String w1 ( ll_last_word ( string_data a1 ) )
    ? | | ! ( string_starts_with a0 `ptr ` ) ! ( ll_is_global_key ( string_data w0 ) )
    | ! ( string_starts_with a1 `ptr ` ) ! ( ll_is_reg ( string_data w1 ) ) {
        ^ @ LlPair { 0 ( string_new ) ( string_new ) }
    } {}
    ^ @ LlPair { 1 w0 w1 }
}

: LlInsert {
    b ok
    String res
    String base_reg
    String elt_reg
    String idx_key
    // the element as written (a register, or a constant such as `1`)
    String elt_word
}

@ ll_insertvalue s line → LlInsert {
    // (the opcode first: a line that is not one is answered with no copy)
    : i rp0 ( ll_rhs_pos ( slice_of_str line ) )
    ? | < rp0 0 ! ( ll_at ( slice_of_str line ) rp0 `insertvalue ` ) { ^ @ LlInsert { F ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) } } {}
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : ~ i rhs 0
    : String res ?? ( ll_lhs_reg t rhs ) {
        T r → r
        F → { ^ @ LlInsert { F ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) } }
    }
    ? ! ( ll_at t rhs `insertvalue ` ) {
        ^ @ LlInsert { F ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) }
    } {}
    : ( Vec String ) ops ( ll_split_top t + rhs 12 n )
    : i no ( vec_len [String] ops )
    ? < no 3 { ^ @ LlInsert { F ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) } } {}
    : String base ( ll_arg_value ( string_data ( vec_at [String] ops 0 ) ) )
    : String elt ( ll_arg_value ( string_data ( vec_at [String] ops 1 ) ) )
    : String idx ( string_new )
    : ~ i k 2
    ~ < k no {
        ? > k 2 { ( string_push_char idx 44 ) } {}
        ( string_push_str idx ( string_data ( string_trim ( vec_at [String] ops k ) ) ) )
        = k + k 1
    }
    ^ @ LlInsert { T res base elt idx ( ll_last_word ( string_data ( string_trim ( vec_at [String] ops 1 ) ) ) ) }
}

// Find all registers `%[\w.]+` in `text`, pushing unique occurrences onto `out`.
@ ll_find_regs s text ( Vec String ) out → v { ( ll_find_regs_from ( slice_of_str text ) 0 out ) }

// …from byte `at` of it on.
@ ll_find_regs_from ( Slice u ) t i at ( Vec String ) out → v {
    : i n ( slice_len [u] t )
    : ( Slice u ) pct ( slice_of_str `%` )
    : ~ i k at
    ~ < k n {
        = k ( nc_next t k n pct )
        ? < k n {
            : ~ i e + k 1
            ~ & < e n ( ll_is_reg_ch ( slice_byte t e ) ) { = e + e 1 }
            ? > e + k 1 {
                // (a name with `*` or another name behind it is a type's: `%T* %r`, `%T %r`)
                ? ! && < e n | == ( slice_byte t e ) 42 && && == ( slice_byte t e ) 32 < + e 1 n == ( slice_byte t + e 1 ) 37 { ( vec_push [String] out ( ll_cut t k - e k ) ) } {}
                = k e
            } {
                = k + k 1
            }
        } {}
    }
}

// Does `text` name one of the registers `m` has? (as ll_find_regs reads them)
@ ll_names_one s text ( HashMap String i ) m → b {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : ( Slice u ) pct ( slice_of_str `%` )
    : ~ i k ( nc_next t 0 n pct )
    ~ < k n {
        : ~ i e + k 1
        ~ & < e n ( ll_is_reg_ch ( slice_byte t e ) ) { = e + e 1 }
        ? && > e + k 1 ( ll_map_has m ( string_data ( ll_cut t k - e k ) ) ) { ^ T } {}
        = k ( nc_next t e n pct )
    }
    ^ F
}

// Is each line of `f` written as nurlc writes one: two spaces, then words with one space between, and each
// register's name of letters, digits, `_` and `.` alone? A reading that looks for words in the lines holds of
// such a function; LLVM reads other spellings, too (a tab, `%a-b`, `%"a b"`).
@ ll_plain LlFn f → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            ? ! ( __ll_plain_line ( slice_of_str ( string_data ( vec_at [String] ls j ) ) ) ) { ^ F } {}
            = j + j 1
        }
        = b + b 1
    }
    : ~ i k 0
    ~ < k ( vec_len [String] . f params ) {
        ? ! ( __ll_plain_line ( slice_of_str ( string_data ( vec_at [String] . f params k ) ) ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __ll_plain_line ( Slice u ) t → b {
    : i n ( slice_len [u] t )
    // (a parameter's name has no indent; a line read out is `  ;`)
    : ~ i k ? && > n 2 && == ( slice_byte t 0 ) 32 == ( slice_byte t 1 ) 32 2 0
    : ~ i was 32
    : ~ b name F
    ~ < k n {
        : i c ( slice_byte t k )
        // (a note behind the line is none of it)
        ? == c 59 { ^ T } {}
        ? || < c 32 && == c 32 == was 32 { ^ F } {}
        ? name {
            ? || || == c 45 == c 36 == c 34 { ^ F } {}
            = name ( ll_is_id_ch c )
        } {}
        ? == c 37 { = name T } {}
        = was c
        = k + k 1
    }
    ^ T
}

// Is `word` in a name or a line of `f`? A reader that makes registers of its own with it in their names
// leaves such a function as it is.
@ ll_fn_has LlFn f s word → b {
    : ~ i k 0
    ~ < k ( vec_len [String] . f params ) { ? ( string_contains ( vec_at [String] . f params k ) word ) { ^ T } {} = k + k 1 }
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) { ? ( string_contains ( vec_at [String] ls j ) word ) { ^ T } {} = j + j 1 }
        = b + b 1
    }
    ^ F
}

// A mark at each place that a register of `m` may have by its last two letters and its length: one
// whose place has none is not in `m`, and is not looked for (ll_names_marked).
@ ll_marks ( HashMap String i ) m → ( Vec b ) {
    : ( Vec b ) out ( vec_zeroed [b] 512 )
    : ( Vec String ) ks ( map_keys [String i] m )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) {
        : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] ks k ) ) )
        ( vec_set [b] out ( __ll_mark t 0 ( slice_len [u] t ) ) T )
        = k + k 1
    }
    ^ out
}

@ __ll_mark ( Slice u ) t i a i z → i {
    ? < - z a 2 { ^ 0 } {}
    ^ % + + * 10 ( slice_byte t - z 2 ) ( slice_byte t - z 1 ) * 128 - z a 512
}

// ll_names_one, by the marks of `m`.
@ ll_names_marked s text ( HashMap String i ) m ( Vec b ) marks → b {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte t k ) 37 { = k + k 1 } {
            : ~ i e + k 1
            ~ & < e n ( ll_is_reg_ch ( slice_byte t e ) ) { = e + e 1 }
            ? && && > e + k 1 ( vec_at [b] marks ( __ll_mark t k e ) ) ( ll_map_has m ( string_data ( ll_cut t k - e k ) ) ) { ^ T } {}
            = k e
        }
    }
    ^ F
}

// Does `text` contain register `reg` as a complete token (`reg(?![\w.])`)?
@ ll_has_reg_tok s text s reg → b {
    // (most lines do not hold it at all)
    : i at ( nurl_str_find text reg )
    ? < at 0 { ^ F } {}
    : ( Slice u ) t ( slice_of_str text )
    : ( Slice u ) r ( slice_of_str reg )
    : i n ( slice_len [u] t )
    : i m ( slice_len [u] r )
    ? == m 0 { ^ F } {}
    : ~ i k at
    ~ <= + k m n {
        ? ( ll_at t k reg ) {
            : i after + k m
            ? | >= after n ! ( ll_is_reg_ch ( slice_byte t after ) ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

// ── Module parsing ───────────────────────────────────────────────────

: LlBlock {
    String label
    ( Vec String ) lines
}

: LlFn {
    String name
    ( Vec String ) params
    ( Vec String ) ptypes
    b unread
    ( Vec LlBlock ) blocks
    // (AGORA-1100) nurlc --slot-names: `%rN name line`, or `%rN name param`,
    // one a binding's slot (`; nurl.slot …`); empty without the flag
    ( Vec String ) slots
}

: LlMod {
    ( Vec LlFn ) fns
    ( HashMap String i ) consts
    ( HashMap String i ) owning_names
    ( HashMap String i ) owning_types
    b has_recover
    // named types (`%Name = type { … }`): name -> index into type_body
    ( HashMap String i ) type_idx
    ( Vec String ) type_body
    // (AGORA-1218) functions defined (`define ... @name`) and declared
    // (`declare ... @name`) in this module, without leading `@`
    // (AGORA-1943: 2 for the drop glue of a type that owns nothing,
    // __ll_idle_glue; else 1)
    ( HashMap String i ) def_fns
    ( HashMap String i ) decl_fns
}

// Parse `define ... @name(params)`: returns function name or empty, setting
// `params`, `ptypes`, and `unread`.
// A `define` line: the function's name, its parameters and their types.
@ ll_parse_define s raw ( Vec String ) params ( Vec String ) ptypes inout b unread → String {
    ^ ( __ll_parse_define raw params ptypes unread )
}

@ __ll_parse_define s raw ( Vec String ) params ( Vec String ) ptypes inout b unread → String {
    : ( Slice u ) t ( slice_of_str raw )
    : i n ( slice_len [u] t )
    ? ! ( ll_at t 0 `define ` ) { ^ ( string_new ) } {}
    // Find first `@` before `(`? Actually `^define [^@]*@([^\s(]+)\(`
    : ~ i at -1
    : ~ i k 7
    ~ & < k n < at 0 {
        ? == ( slice_byte t k ) 64 { = at k } {}
        = k + k 1
    }
    ? < at 0 { ^ ( string_new ) } {}
    : ~ i par + at 1
    // (a quoted name runs to its closing quote, spaces and `(` included)
    ? & < par n == ( slice_byte t par ) 34 {
        = par + par 1
        ~ & < par n != ( slice_byte t par ) 34 { = par + par 1 }
        ? < par n { = par + par 1 } {}
    } {
        ~ & < par n & ! ( ll_is_ws ( slice_byte t par ) ) != ( slice_byte t par ) 40 {
            = par + par 1
        }
    }
    : i nend par
    ~ & < par n ( ll_is_ws ( slice_byte t par ) ) { = par + par 1 }
    ? | >= par n != ( slice_byte t par ) 40 { ^ ( string_new ) } {}
    : String fname ( ll_cut t + at 1 - nend + at 1 )
    // A name nurlc never writes, quoted (`@"F"`, which LLVM reads as `@F`:
    // each check by name would take it for another symbol) or parted from
    // its parameters by blanks, leaves the function unread (__ll_odd_global)
    ? | == ( slice_byte t + at 1 ) 34 > par nend { = unread T } {}
    : i close ( ll_balanced t par )
    ? < close 0 {
        = unread T
        ^ fname
    } {}
    : String inner ( ll_trim_window t + par 1 - close 1 )
    ? > ( string_len inner ) 0 {
        : ( Vec String ) ps ( ll_split_top t + par 1 - close 1 )
        : i np ( vec_len [String] ps )
        : ~ i j 0
        ~ < j np {
            : String pa ( string_trim ( vec_at [String] ps j ) )
            ? ! ( nc_is pa `...` ) {
                : ( Slice u ) pt ( slice_of_str ( string_data pa ) )
                : ~ i e0 0
                : String pty ?? ( ll_take_type pt 0 e0 ) {
                    T s0 → s0
                    F → {
                        = unread T
                        ( string_new )
                    }
                }
                : String pn ( ll_last_word ( string_data pa ) )
                ? ( ll_is_reg ( string_data pn ) ) {
                    ( vec_push [String] params pn )
                    // (AGORA-1946: a destructor's large value, `ptr byval(%T) align 8
                    // %v.bv`: the type it points at with it. tv_glue.nu reads it.)
                    : i bv ? ( nc_is ( vec_at [String] params - ( vec_len [String] params ) 1 ) `%v.bv` ) ( nurl_str_find ( string_data pa ) `) align ` ) -1
                    ( vec_push [String] ptypes ? && > bv 0 ( string_starts_with pa `ptr byval(` ) ( string_substr pa 0 + bv 1 ) pty )
                } {
                    = unread T
                }
            } {}
            = j + j 1
        }
    } {}
    ^ fname
}

// Match `^([A-Za-z0-9_.$-]+):` (not indented)
@ __ll_label s line → ?String {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    ? == n 0 { ^ @ ?String { F } } {}
    ? == ( slice_byte t 0 ) 32 { ^ @ ?String { F } } {}
    : ~ i k 0
    ~ & < k n ( ll_is_id_ch ( slice_byte t k ) ) { = k + k 1 }
    ? | == k 0 | >= k n != ( slice_byte t k ) 58 { ^ @ ?String { F } } {}
    : String lab ( ll_cut t 0 k )
    ^ @ ?String { T lab }
}

// Is `s` empty or all blanks (as string_trim takes them)? Asked without a
// copy of the line.
@ __ll_blank s line → b {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ & < k n != 0 ( is_space ( slice_byte t k ) ) { = k + k 1 }
    ^ >= k n
}

// `raw` without its comment (from `;`, with the blanks before it) and its
// trailing metadata attachments (`, !dbg !12`, `, !llvm.loop !7`), so a
// terminator's operands are read without them; one copy of the line. Only
// the `, !<kind> !<N>` form is taken off; any other trailing text stays,
// and a line the matchers then cannot read is unsupported, not skipped.
@ __ll_strip_line s raw → String {
    : ( Slice u ) t ( slice_of_str raw )
    : i n ( slice_len [u] t )
    : i sc ( nurl_str_find raw `;` )
    : ~ i z ? < sc 0 n sc
    ~ & > z 0 ( ll_is_ws ( slice_byte t - z 1 ) ) { = z - z 1 }
    : ~ b more T
    ~ more {
        = more F
        // `![0-9]+` at the end
        : ~ i d z
        ~ & > d 0 ( ll_is_digit ( slice_byte t - d 1 ) ) { = d - d 1 }
        ? & & < d z > d 1 == ( slice_byte t - d 1 ) 33 {
            // ` ` before it, then `!<kind>`
            : i sp - d 2
            ? & >= sp 0 == ( slice_byte t sp ) 32 {
                : ~ i q sp
                ~ & > q 0 ( ll_is_reg_ch ( slice_byte t - q 1 ) ) { = q - q 1 }
                // q points at the kind's first char; `!` before it, `, ` before that
                ? & & & < q sp >= - q 3 0 == ( slice_byte t - q 1 ) 33 & == ( slice_byte t - q 2 ) 32 == ( slice_byte t - q 3 ) 44 {
                    = z - q 3
                    = more T
                } {}
            } {}
        } {}
    }
    // (exactly the line's room: a block keeps it)
    : String o ( string_with_cap z )
    ( string_push_window o t 0 z )
    ^ o
}

// Does `line` begin with two spaces and then a letter; or is it a label, or blank?
@ __ll_two_in String line → b {
    : ( Slice u ) t ( slice_of_str ( string_data line ) )
    : i n ( slice_len [u] t )
    ? < n 3 { ^ T } {}
    ? && && == 32 ( slice_byte t 0 ) == 32 ( slice_byte t 1 ) ! ( ll_is_ws ( slice_byte t 2 ) ) { ^ T } {}
    ^ == 58 ( slice_byte t - n 1 )
}

// Scan `text` for `@__dropifv?_([\w.]+)\(` and record each name in `owning_names`.
@ __ll_scan_dropif_names s line ( HashMap String i ) owning_names → v {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ < k n {
        ? ( ll_at t k `@__dropif_` ) {
            : i st + k 10
            : ~ i e st
            ~ & < e n ( ll_is_reg_ch ( slice_byte t e ) ) { = e + e 1 }
            ? & > e st & < e n == ( slice_byte t e ) 40 {
                : String nm ( ll_cut t st - e st )
                ( ll_map_set owning_names ( string_data nm ) 1 )
            } {}
            = k e
        } {
            ? ( ll_at t k `@__dropifv_` ) {
                : i st + k 11
                : ~ i e st
                ~ & < e n ( ll_is_reg_ch ( slice_byte t e ) ) { = e + e 1 }
                ? & > e st & < e n == ( slice_byte t e ) 40 {
                    : String nm ( ll_cut t st - e st )
                    ( ll_map_set owning_names ( string_data nm ) 1 )
                } {}
                = k e
            } {
                = k + k 1
            }
        }
    }
}

// The parser's state between lines: what ll_parse_module and
// ll_parse_file feed __ll_parse_line one line at a time, and
// __ll_parse_finish makes the module of. The lines are read one at a time,
// not split up front: what is held at once is the functions' lines, and the
// module's text only where the caller holds it anyway.
: LlParse {
    ( Vec LlFn ) fns
    ( HashMap String i ) consts
    ( HashMap String i ) owning_names
    ( Vec String ) named_vals
    ( HashMap String i ) named_idx
    b has_recover
    b in_fn
    String cur_name
    ( Vec String ) cur_params
    ( Vec String ) cur_ptypes
    b cur_unread
    ( Vec LlBlock ) cur_blocks
    ( Vec String ) cur_slots
    // a control block handed to a program function (__ll_vctl_line): the
    // call's register `%vcN`, the handle `%T V` it was made from, and how
    // many of its three lines were read (LL_VC_READ: `i8* %vcN.s` is the
    // handle)
    ( Vec String ) cur_vc_from
    ( Vec String ) cur_vc_to
    ( Vec i ) cur_vc_st
    // a parameter taken as its block: its name, and how many of the three
    // entry lines that rebuild it were read (3: it is the handle)
    ( Vec String ) cur_vc_ent
    ( Vec i ) cur_vc_es
    // each parameter as the `define` line writes it, attributes and all
    // (`ptr byval(%T) align 8 %.m.bv`): what a wrapper hands its `.ctl`
    // body (__ll_vctl_call_bad)
    ( Vec String ) cur_praw
    // (AGORA-1218) declared external function names (`declare ... @name(...)`)
    ( HashMap String i ) decl_fns
}

@ __ll_parse_new → LlParse {
    ^ @ LlParse { ( vec_new [LlFn] ) ( map_new [String i] ) ( map_new [String i] ) ( vec_new [String] ) ( map_new [String i] )
        F F ( string_new ) ( vec_new [String] ) ( vec_new [String] ) F ( vec_new [LlBlock] ) ( vec_new [String] )
        ( vec_new [String] ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [String] )
        ( map_new [String i] ) }
}

// ── A Vec or String handle passed as its control block (AGORA-1165) ──
//
// A program function `@__nurl_fn.F` with a loop that borrows a `( Vec T )`
// or `String` by value is written as two definitions: `F.ctl`, its body,
// takes each such handle as the handle's control block, never null, and
// `F`, inlined everywhere, hands them on: it maps a null block to the
// zero block `@.nurl.peek.zero` (`%vcN.e/.z/.s`), and `F.ctl` maps it back at
// entry and rebuilds the handle there. The two maps are each other's
// inverse (no handle's block is the zero block), so `F.ctl` is the
// function written with the handle itself, and that is how it is read:
// the parameter `i8* … %.x.ctl` as `%T %.x`, its three entry lines dropped;
// each argument's three lines dropped and the argument `i8* %vcN.s` read as
// `%T V`. `F.ctl` is a definition of `F` (tv_own_defs), checked and called
// with `F`'s summary. Only the exact lines nurlc writes, in the order it
// writes them, are read so: a parameter is the handle once its three
// entry lines are read, an argument once its three are. A function left
// holding any of it — a `….ctl` parameter not rebuilt, a `%vcN.` register
// or a rebuilt parameter's block named in a line read as it stands — is
// unread (`unsupported`): __ll_vctl_end, __ll_vctl_left. Where a loop
// is entered `F.ctl` states its blocks again (`llvm.assume` with a
// `dereferenceable` bundle each, __ll_vctl_assume): that line, exactly,
// is dropped too.

: s LL_VCTL_ZERO `bitcast ([3 x i64]* @.nurl.peek.zero to i8*)`
: i LL_VC_READ 3  // an argument's lines: .e .z .s

// The register a line defines (`%r = …`, trimmed), or ``.
@ _ll_def_reg String tl → String {
    : ~ String o ( string_new )
    : i at ( nurl_str_find ( string_data tl ) ` = ` )
    ? & > at 1 ( string_starts_with tl `%` ) { = o ( string_substr tl 0 at ) } {}
    ^ o
}

// Is `w` the name of one of the function's parameters? Its index, or -1.
@ __ll_param_ix ( Vec String ) ps s w → i {
    : i n ( vec_len [String] ps )
    : ~ i j 0
    ~ < j n {
        ? ( nc_is ( vec_at [String] ps j ) w ) { ^ j } {}
        = j + j 1
    }
    ^ -1
}

// Where `w` is in `names`, or -1.
@ _ll_ix_of ( Vec String ) names s w → i {
    : i n ( vec_len [String] names )
    : ~ i j 0
    ~ < j n {
        ? ( nc_is ( vec_at [String] names j ) w ) { ^ j } {}
        = j + j 1
    }
    ^ -1
}

// `line` read back to the handle form, in place: F when it is dropped.
@ __ll_vctl_line inout LlParse st inout String line → b {
    : String tl ( string_trim line )
    : String r ( _ll_def_reg tl )
    : i rn ( string_len r )
    ? > rn 1 {
        : s rs ( string_data r )
        // the entry of the callee: only in its first block, each
        // parameter's three lines in the order nurlc writes them
        ? == ( vec_len [LlBlock] . st cur_blocks ) 1 {
            ? ( string_ends_with r `.vz` ) {
                : String b ( string_substr r 0 - rn 3 )
                : s bs ( string_data b )
                ? & & >= ( __ll_param_ix . st cur_params ( nurl_str_cat bs `.ctl` ) ) 0
                < ( _ll_ix_of . st cur_vc_ent bs ) 0
                ( nc_is tl ( nurl_str_cat4 rs ` = icmp eq i8* ` bs ( nurl_str_cat3 `.ctl, ` LL_VCTL_ZERO `` ) ) ) {
                    ( vec_push [String] . st cur_vc_ent b )
                    ( vec_push [i] . st cur_vc_es 1 )
                    ^ F
                } {}
            } {}
            ? ( string_ends_with r `.vh` ) {
                : String b ( string_substr r 0 - rn 3 )
                : s bs ( string_data b )
                : i ei ( _ll_ix_of . st cur_vc_ent bs )
                ? & >= ei 0 ( nc_is tl ( nurl_str_cat4 rs ` = select i1 ` bs ( nurl_str_cat3 `.vz, i8* null, i8* ` bs `.ctl` ) ) ) {
                    ? == ( vec_at [i] . st cur_vc_es ei ) 1 {
                        ( vec_set [i] . st cur_vc_es ei 2 )
                        ^ F
                    } {}
                } {}
            } {}
            : i pi ( __ll_param_ix . st cur_params ( nurl_str_cat rs `.ctl` ) )
            : i ei ( _ll_ix_of . st cur_vc_ent rs )
            ? & >= pi 0 >= ei 0 {
                : s pre ( nurl_str_cat rs ` = insertvalue ` )
                : s suf ( nurl_str_cat3 ` undef, i8* ` rs `.vh, 0` )
                : i tn ( string_len tl )
                : i pn ( nurl_str_len pre )
                : i sn ( nurl_str_len suf )
                ? & & & == ( vec_at [i] . st cur_vc_es ei ) 2 > tn + pn sn ( string_starts_with tl pre ) ( string_ends_with tl suf ) {
                    : String ty ( string_substr tl pn - - tn pn sn )
                    ? ( __vctl_handle_ty st ( string_data ty ) ) {
                        ( vec_set [String] . st cur_params pi ( string_clone r ) )
                        ( vec_set [String] . st cur_ptypes pi ty )
                        ( vec_set [i] . st cur_vc_es ei 3 )
                        ^ F
                    } {}
                } {}
            } {}
        } {}
        // a call's argument: `.e`, `.z`, `.s`, in that order, of a name
        // nurlc writes (`%vcN`, __ll_vc_name; any other is read as it stands)
        ? & > rn 5 ( string_starts_with r `%vc` ) {
            : String b ( string_substr r 0 - rn 2 )
            : s bs ( string_data b )
            : i ci ? ( __ll_vc_name b ) ( _ll_ix_of . st cur_vc_from bs ) -2
            ? & == ci -1 ( string_ends_with r `.e` ) {
                : s pre ( nurl_str_cat rs ` = extractvalue ` )
                : i tn ( string_len tl )
                : i pn ( nurl_str_len pre )
                ? & & > tn + pn 3 ( string_starts_with tl pre ) ( string_ends_with tl `, 0` ) {
                    : String hv ( string_substr tl pn - - tn pn 3 )
                    : i sp ( nurl_str_find ( string_data hv ) ` ` )
                    : String hty ( string_substr hv 0 ? > sp 0 sp 0 )
                    ? & > sp 0 ( __vctl_handle_ty st ( string_data hty ) ) {
                        ( vec_push [String] . st cur_vc_from b )
                        ( vec_push [String] . st cur_vc_to hv )
                        ( vec_push [i] . st cur_vc_st 1 )
                        ^ F
                    } {}
                } {}
            } {}
            ? >= ci 0 {
                : i cs ( vec_at [i] . st cur_vc_st ci )
                ? & & == cs 1 ( string_ends_with r `.z` ) ( nc_is tl ( nurl_str_cat4 rs ` = icmp eq i8* ` bs `.e, null` ) ) {
                    ( vec_set [i] . st cur_vc_st ci 2 )
                    ^ F
                } {}
                ? & & == cs 2 ( string_ends_with r `.s` ) ( nc_is tl ( nurl_str_cat4 rs ` = select i1 ` bs ( nurl_str_cat4 `.z, i8* ` LL_VCTL_ZERO `, i8* ` ( nurl_str_cat bs `.e` ) ) ) ) {
                    ( vec_set [i] . st cur_vc_st ci LL_VC_READ )
                    ^ F
                } {}
            } {}
        } {}
    } {}
    ? ( __ll_vctl_assume st tl ) { ^ F } {}
    ( __ll_vctl_subst st line )
    ? ( __ll_vctl_left st line ) { = . st cur_unread T } {}
    ? ( __ll_vctl_call_bad st line ) { = . st cur_unread T } {}
    ^ T
}

// Does `line` name a global as nurlc never writes one: quoted (`@"F"`,
// with its `\\` and `\XX` escapes, which LLVM reads as `@F`: each check
// by name, a summary, a destructor, a drop or clone helper, a `.ctl` body,
// would take it for another symbol) or a callee parted from its argument
// list by blanks (`@F (`, which the call reader does not take for a call
// of F)? A function with such a line is unread.
@ __ll_odd_global s line → b {
    // (from `@` to `@`: most lines name no global)
    : ~ i k ( nurl_str_find line `@` )
    ? < k 0 { ^ F } {}
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    ~ >= k 0 {
        : ~ i e + k 1
        ? & < e n == ( slice_byte t e ) 34 { ^ T } {}
        ~ & < e n ( ll_is_id_ch ( slice_byte t e ) ) { = e + e 1 }
        : ~ i w e
        ~ & < w n ( ll_is_ws ( slice_byte t w ) ) { = w + w 1 }
        ? & & > w e < w n == ( slice_byte t w ) 40 { ^ T } {}
        = k ( nurl_str_find_from line e `@` )
    }
    ^ F
}

// Is `line` a call of a `.ctl` body other than as nurlc writes one? nurlc
// calls `F.ctl` from `F` alone (its wrapper), under its bare name, and
// hands it each of F's parameters exactly as F's header writes it: a
// handle a crossing was read back to (after __ll_vctl_subst) or a
// parameter passed on as is, attributes and all (a large struct's
// `ptr byval(%T) align A %.m.bv`). An argument that is anything else (a
// block the reader did not trace to a handle, a value made in the
// wrapper) or a call from another function leaves the caller unread: the
// walk would take the block for an untracked pointer.
@ __ll_vctl_call_bad LlParse st String line → b {
    // (a quoted name, `@"F.ctl"` or `@"F\2Ectl"`, leaves the function
    // unread already: __ll_odd_global)
    ? ! ( string_contains line `.ctl` ) { ^ F } {}
    : LlCall c ( ll_parse_call ( string_data line ) )
    ? ! . c is_call { ^ F } {}
    // a call naming a block whose callee the reader cannot take is not
    // checked: it is bad
    ? ! . c has_callee { ^ T } {}
    // (a body's name is a whole function's and `.ctl`: a source function
    // named `ctl`, `@__nurl_fn.ctl`, is no body, as tv_def_of reads it)
    ? | ! ( string_ends_with . c callee `.ctl` ) ( nc_is . c callee `@__nurl_fn.ctl` ) { ^ F } {}
    : String own ( string_from `@` )
    ( string_push_str own ( string_data . st cur_name ) )
    ( string_push_str own `.ctl` )
    ? ! ( string_eq . c callee own ) { ^ T } {}
    : i na ( vec_len [String] . c raw_args )
    : i np ( vec_len [String] . st cur_praw )
    ? | != na np != np ( vec_len [String] . st cur_params ) { ^ T } {}
    : ~ i j 0
    ~ < j na {
        // the parameter exactly as the wrapper's header has it: its type,
        // its attributes (a large struct's `byval(%T) align A`) and its name
        ? ! ( string_eq ( vec_at [String] . c raw_args j ) ( vec_at [String] . st cur_praw j ) ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

// A `define` line's parameters, each trimmed, as written (`...` too); none
// when its list is not closed (the line is then unread: __ll_parse_define).
@ __ll_define_raw_params s raw → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Slice u ) t ( slice_of_str raw )
    : i n ( slice_len [u] t )
    : ~ i at -1
    : ~ i k 7
    ~ & < k n < at 0 {
        ? == ( slice_byte t k ) 64 { = at k } {}
        = k + k 1
    }
    ? < at 0 { ^ out } {}
    : ~ i par + at 1
    // (past a quoted name first, as __ll_parse_define reads it)
    ? & < par n == ( slice_byte t par ) 34 {
        = par + par 1
        ~ & < par n != ( slice_byte t par ) 34 { = par + par 1 }
        ? < par n { = par + par 1 } {}
    } {}
    ~ & < par n != ( slice_byte t par ) 40 { = par + par 1 }
    ? >= par n { ^ out } {}
    : i close ( ll_balanced t par )
    ? < close 0 { ^ out } {}
    : String inner ( ll_trim_window t + par 1 - close 1 )
    ? == ( string_len inner ) 0 { ^ out } {}
    : ( Vec String ) ps ( ll_split_top t + par 1 - close 1 )
    : i np ( vec_len [String] ps )
    : ~ i j 0
    ~ < j np {
        ( vec_push [String] out ( string_trim ( vec_at [String] ps j ) ) )
        = j + j 1
    }
    ^ out
}

// Is `b` a crossing's name as nurlc writes it: `%vc` and decimal digits?
// (Its `.e`/`.z`/`.s` lines are dropped; a register of another name is
// the program's own, and read as it stands.)
@ __ll_vc_name String b → b {
    : ( Slice u ) t ( slice_of_str ( string_data b ) )
    : i n ( slice_len [u] t )
    ? < n 4 { ^ F } {}
    : ~ i k 3
    ~ < k n {
        ? ! ( ll_is_digit ( slice_byte t k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Is `tl` the line `F.ctl` writes where a loop is entered: every rebuilt
// parameter's block, in order, stated 24 dereferenceable bytes —
// `call void @llvm.assume(i1 true) [ "dereferenceable"(i8* %.x.ctl, i64 24), … ]`?
// That is what each parameter's `dereferenceable(24)` states, said again
// where LLVM 21 on can use it (it reads the parameter's at entry alone);
// the handle form has no block to state it of, so it is dropped. Any other
// shape is read as it stands, and naming a block, leaves the function
// unread (__ll_vctl_left).
@ __ll_vctl_assume LlParse st String tl → b {
    : i ne ( vec_len [String] . st cur_vc_ent )
    ? | == ne 0 ! ( string_starts_with tl `call void @llvm.assume(i1 true) [ ` ) { ^ F } {}
    : ~ s want `call void @llvm.assume(i1 true) [ `
    : ~ i j 0
    ~ < j ne {
        ? != ( vec_at [i] . st cur_vc_es j ) 3 { ^ F } {}
        = want ( nurl_str_cat4 want ? == j 0 `` `, ` `"dereferenceable"(i8* ` ( nurl_str_cat ( string_data ( vec_at [String] . st cur_vc_ent j ) ) `.ctl, i64 24)` ) )
        = j + j 1
    }
    ^ ( nc_is tl ( nurl_str_cat want ` ]` ) )
}

// Is `t` a Vec or String handle type: `%String` or a `%Vec__…` that the
// module defines as the one control block `{ i8* }` (read without blanks,
// ll_norm_type)? A program may have a `String` of its own, of another shape.
@ __vctl_handle_ty LlParse st s t → b {
    : String w ( string_from t )
    ? ! | ( nc_is w `%String` ) & ( string_starts_with w `%Vec__` ) ! ( string_contains w `*` ) { ^ F } {}
    : i ni ( ll_map_get . st named_idx t )
    ? < ni 0 { ^ F } {}
    ^ ( nc_is ( vec_at [String] . st named_vals ni ) `{i8*}` )
}

// `line` with each `i8* %vcN.s` whose three lines were read as its handle.
// The register names it everywhere in the function (SSA): a call written
// twice hands the handle over twice.
@ __ll_vctl_subst inout LlParse st inout String line → v {
    : i n ( vec_len [String] . st cur_vc_from )
    ? | == n 0 ! ( string_contains line `%vc` ) { ^ v } {}
    : ~ i j 0
    ~ < j n {
        ? == ( vec_at [i] . st cur_vc_st j ) LL_VC_READ {
            : String f ( string_from ( nurl_str_cat3 `i8* ` ( string_data ( vec_at [String] . st cur_vc_from j ) ) `.s` ) )
            ? ( string_contains line ( string_data f ) ) {
                = line ( __ll_replace_tok line ( string_data f ) ( string_data ( vec_at [String] . st cur_vc_to j ) ) )
            } {}
        } {}
        = j + j 1
    }
}

// Is a parameter still a block, `%.x.ctl`? nurlc writes the parameter `x` as
// `%.x`, so `%.ctl` is one the program named `ctl`.
@ __ll_is_block_param String pn → b { ^ & ( string_ends_with pn `.ctl` ) ! ( nc_is pn `%.ctl` ) }

// Does `line`, read as it stands, still name what only the handle form
// explains: a `%vcN.` register, a parameter still its block (`….ctl`, its
// entry lines not read yet), or a rebuilt parameter's `….ctl` / `.vz` /
// `.vh` (a dot is in no NURL name, and a parameter's stands in front of it,
// so nothing else nurlc writes is named so)? Then the function is not read as
// nurlc wrote it.
@ __ll_vctl_left LlParse st String line → b {
    // a block parameter named before its entry lines rebuilt it (they
    // return before this is asked): read as it stands, it would be kept,
    // and then renamed the handle by the rebuild
    : i np ( vec_len [String] . st cur_params )
    : ~ i p 0
    ~ < p np {
        : String pn ( vec_at [String] . st cur_params p )
        ? & ( __ll_is_block_param pn ) ( string_contains line ( string_data pn ) ) { ^ T } {}
        = p + p 1
    }
    ? ( string_contains line `%vc` ) {} { ^ ( __ll_vctl_left_ent st line ) }
    : ( Slice u ) v ( slice_of_str ( string_data line ) )
    : i n ( slice_len [u] v )
    : ~ i k 0
    ~ < + k 4 n {
        ? & == ( slice_byte v k ) 37 ( ll_at v + k 1 `vc` ) {
            : ~ i d + k 3
            ~ & < d n ( ll_is_digit ( slice_byte v d ) ) { = d + d 1 }
            // (a crossing's own registers, `%vcN.e`, `.z` and `.s`: not a
            // parameter of that name's, such as a large struct's `%vc0.bv`)
            ? & & > d + k 3 < + d 1 n == ( slice_byte v d ) 46 {
                : i x ( slice_byte v + d 1 )
                ? & | | == x 101 == x 122 == x 115 | >= + d 2 n ! ( ll_is_id_ch ( slice_byte v + d 2 ) ) { ^ T } {}
            } {}
        } {}
        = k + k 1
    }
    ^ ( __ll_vctl_left_ent st line )
}

// …a rebuilt parameter's block, `.vz` or `.vh`.
@ __ll_vctl_left_ent LlParse st String line → b {
    : i ne ( vec_len [String] . st cur_vc_ent )
    : ~ i j 0
    ~ < j ne {
        : s bs ( string_data ( vec_at [String] . st cur_vc_ent j ) )
        ? | | ( string_contains line ( nurl_str_cat bs `.ctl` ) ) ( string_contains line ( nurl_str_cat bs `.vz` ) ) ( string_contains line ( nurl_str_cat bs `.vh` ) ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

// At a function's end: is a parameter still its block (its entry not read
// whole), or a call's argument not read whole? Then it is unread.
@ __ll_vctl_end LlParse st → b {
    : i np ( vec_len [String] . st cur_params )
    : ~ i j 0
    ~ < j np {
        ? ( __ll_is_block_param ( vec_at [String] . st cur_params j ) ) { ^ T } {}
        = j + j 1
    }
    : i nc ( vec_len [i] . st cur_vc_st )
    = j 0
    ~ < j nc {
        ? != ( vec_at [i] . st cur_vc_st j ) LL_VC_READ { ^ T } {}
        = j + j 1
    }
    ^ F
}

// `s` with each `f` followed by `,`, `)` or the end replaced by `t`.
@ __ll_replace_tok String s s f s t → String {
    : ( Slice u ) v ( slice_of_str ( string_data s ) )
    : i n ( slice_len [u] v )
    : i fn ( nurl_str_len f )
    : String o ( string_new )
    : ~ i k 0
    : ~ i last 0
    ~ <= + k fn n {
        ? ( ll_at v k f ) {
            : i e + k fn
            ? | >= e n | == ( slice_byte v e ) 44 == ( slice_byte v e ) 41 {
                ( string_push_window o v last - k last )
                ( string_push_str o t )
                = last e
                = k e
            } { = k + k 1 }
        } { = k + k 1 }
    }
    ( string_push_window o v last - n last )
    ^ o
}

@ __ll_parse_line inout LlParse st String raw → v {
    : s rs ( string_data raw )
    ? ( string_contains raw `@__dropif` ) {
        ( __ll_scan_dropif_names rs . st owning_names )
    } {}
    ? & ! . st has_recover ( string_contains raw `call i64 @nurl_recover` ) {
        = . st has_recover T
    } {}
    // `@key = private [unnamed_addr ]constant i1 true|false`
    ? & ! . st in_fn ( string_starts_with raw `@` ) {
        : ( Slice u ) rt ( slice_of_str rs )
        : i rn ( slice_len [u] rt )
        : ~ i sp 1
        ~ & < sp rn ( ll_is_reg_ch ( slice_byte rt sp ) ) { = sp + sp 1 }
        : b ua ( ll_at rt sp ` = private unnamed_addr constant i1 ` )
        ? | ua ( ll_at rt sp ` = private constant i1 ` ) {
            : i vp + sp ? ua 36 23
            : b on ( ll_at rt vp `true` )
            ? | on ( ll_at rt vp `false` ) {
                : String ck ( ll_cut rt 0 sp )
                ( ll_map_set . st consts ( string_data ck ) ? on 1 0 )
            } {}
        } {}
    } {}
    // (The runtime's empty text, declared here and not made here: a name of
    // decl_fns, as its functions are.)
    ? & ! . st in_fn != 0 ( nurl_str_eq rs `@nurl_empty_blk = external global [128 x i8], align 64` ) {
        ( ll_map_set . st decl_fns `nurl_empty_blk` 1 )
    } {}
    // `%Name = type T`
    ? & ! . st in_fn ( string_starts_with raw `%` ) {
        : ( Slice u ) rt ( slice_of_str rs )
        : i rn ( slice_len [u] rt )
        : ~ i sp 1
        ~ & < sp rn ( ll_is_id_ch ( slice_byte rt sp ) ) { = sp + sp 1 }
        ? ( ll_at rt sp ` = type ` ) {
            : ~ i e0 0
            ?? ( ll_take_type rt + sp 8 e0 ) {
                T body_ty → {
                    : String tn ( ll_cut rt 0 sp )
                    ( ll_map_set . st named_idx ( string_data tn ) ( vec_len [String] . st named_vals ) )
                    ( vec_push [String] . st named_vals body_ty )
                }
                F → {}
            }
        } {}
    } {}
    ? & ! . st in_fn ( string_starts_with raw `declare ` ) {
        : ( Slice u ) dt ( slice_of_str rs )
        : i dn ( slice_len [u] dt )
        : ~ i di 8
        ~ < di dn {
            ? == ( slice_byte dt di ) 64 {
                : ~ i de + di 1
                ? & < de dn == ( slice_byte dt de ) 34 {
                    = de + de 1
                    ~ & < de dn != ( slice_byte dt de ) 34 { = de + de 1 }
                    ? < de dn { = de + de 1 } {}
                } {
                    ~ & < de dn ( ll_is_id_ch ( slice_byte dt de ) ) { = de + de 1 }
                }
                ? & > de + di 1 & < de dn == ( slice_byte dt de ) 40 {
                    : String dnm ( ll_cut dt + di 1 - de + di 1 )
                    ( ll_map_set . st decl_fns ( string_data dnm ) 1 )
                    = di dn
                } {
                    = di ? > de + di 1 de + di 1
                }
            } {
                = di + di 1
            }
        }
    } {}
    ? ( string_starts_with raw `define ` ) {
        : ( Vec String ) ps ( vec_new [String] )
        : ( Vec String ) pts ( vec_new [String] )
        : ~ b ur F
        : String fnm ( __ll_parse_define rs ps pts ur )
        ? > ( string_len fnm ) 0 {
            = . st in_fn T
            = . st cur_name fnm
            = . st cur_params ps
            = . st cur_ptypes pts
            = . st cur_unread ur
            = . st cur_blocks ( vec_new [LlBlock] )
            = . st cur_slots ( vec_new [String] )
            = . st cur_vc_from ( vec_new [String] )
            = . st cur_vc_to ( vec_new [String] )
            = . st cur_vc_st ( vec_new [i] )
            = . st cur_vc_ent ( vec_new [String] )
            // (kept only for a wrapper, which nurlc writes `alwaysinline`: no
            // other function may call a `.ctl` body, __ll_vctl_call_bad)
            = . st cur_praw ? ( string_contains raw ` alwaysinline` ) ( __ll_define_raw_params rs ) ( vec_new [String] )
            = . st cur_vc_es ( vec_new [i] )
            ( vec_push [LlBlock] . st cur_blocks @ LlBlock { ( string_from `entry` ) ( vec_new [String] ) } )
        } {}
    } {
        ? . st in_fn {
            ? ( string_starts_with raw `}` ) {
                ? ( __ll_vctl_end st ) { = . st cur_unread T } {}
                ( vec_push [LlFn] . st fns @ LlFn { . st cur_name . st cur_params . st cur_ptypes . st cur_unread . st cur_blocks . st cur_slots } )
                = . st in_fn F
                = . st cur_name ( string_new )
                = . st cur_params ( vec_new [String] )
                = . st cur_ptypes ( vec_new [String] )
                = . st cur_unread F
                = . st cur_blocks ( vec_new [LlBlock] )
                = . st cur_slots ( vec_new [String] )
                = . st cur_vc_from ( vec_new [String] )
                = . st cur_vc_to ( vec_new [String] )
                = . st cur_vc_st ( vec_new [i] )
                = . st cur_vc_ent ( vec_new [String] )
                = . st cur_vc_es ( vec_new [i] )
            } {
                ? ( string_starts_with raw `  ; nurl.slot ` ) {
                    ( vec_push [String] . st cur_slots ( string_substr raw 14 - ( string_len raw ) 14 ) )
                } {}
                : ~ String line ( __ll_strip_line rs )
                // (review) a tab stands where nurlc writes a space: read as one, so that
                // no reader of a line passes an instruction for something else over it
                ? >= ( nurl_str_find ( string_data line ) `\t` ) 0 { = line ( string_replace line `\t` ` ` ) } {}
                // (and every instruction stands two spaces in, as nurlc writes it: a reader that
                // goes by a line's first letters passes none over that stands elsewhere)
                ? ! ( __ll_two_in line ) {
                    : String at_two ( string_from `  ` )
                    ( string_push_str at_two ( string_data ( string_trim line ) ) )
                    = line at_two
                } {}
                ? ! ( __ll_blank ( string_data line ) ) {
                    ?? ( __ll_label ( string_data line ) ) {
                        T lab → {
                            : i ncb ( vec_len [LlBlock] . st cur_blocks )
                            ? & == ncb 1 == 0 ( vec_len [String] . ( vec_at [LlBlock] . st cur_blocks 0 ) lines ) {
                                ( vec_set [LlBlock] . st cur_blocks 0 @ LlBlock { lab ( vec_new [String] ) } )
                            } {
                                ( vec_push [LlBlock] . st cur_blocks @ LlBlock { lab ( vec_new [String] ) } )
                            }
                        }
                        F → {
                            ? ( __ll_odd_global ( string_data line ) ) { = . st cur_unread T } {}
                            ? ( __ll_vctl_line st line ) {
                                : i bi - ( vec_len [LlBlock] . st cur_blocks ) 1
                                ? >= bi 0 {
                                    : LlBlock blk ( vec_at [LlBlock] . st cur_blocks bi )
                                    ( vec_push [String] . blk lines line )
                                } {}
                            } {}
                        }
                    }
                } {}
            }
        } {}
    }
}

// (AGORA-1943) Is `f` the drop glue of a type that owns nothing: a body that only
// returns, of a type with neither a named nor an unnamed struct among its fields? An
// owner is one of those (a `String`, a `Vec`, a closure), so glue emptied of its
// releases is not taken for one with none to make.
@ __ll_idle_glue LlFn f ( HashMap String i ) named_idx ( Vec String ) named_vals → b {
    ? | | | ! ( string_starts_with . f name `__nurl_fn.drop_glue__` ) . f unread != ( vec_len [String] . f ptypes ) 1 != ( vec_len [LlBlock] . f blocks ) 1 { ^ F } {}
    : LlBlock bk ( vec_at [LlBlock] . f blocks 0 )
    ? | != ( vec_len [String] . bk lines ) 1 ! ( nc_is ( ll_first_word ( string_data ( vec_at [String] . bk lines 0 ) ) ) `ret` ) { ^ F } {}
    : i ni ( ll_map_get named_idx ( string_data ( vec_at [String] . f ptypes 0 ) ) )
    ? < ni 0 { ^ F } {}
    : String ty ( vec_at [String] named_vals ni )
    ? ! ( string_starts_with ty `{` ) { ^ F } {}
    : String fs ( string_substr ty 1 - ( string_len ty ) 1 )
    ^ & ! ( string_contains fs `%` ) ! ( string_contains fs `{` )
}

@ __ll_parse_finish sink LlParse st → LlMod {
    : ( Vec LlFn ) fns . st fns
    : ( HashMap String i ) consts . st consts
    : ( HashMap String i ) owning_names . st owning_names
    : ( HashMap String i ) owning_types ( map_new [String i] )
    : ( Vec String ) named_vals . st named_vals
    : ( HashMap String i ) named_idx . st named_idx
    : ( HashMap String i ) def_fns ( map_new [String i] )
    : ( HashMap String i ) decl_fns . st decl_fns
    : b has_recover . st has_recover
    // Resolve OWNING_T from `__dropif_` and `__dropifv_` definitions
    : i nf ( vec_len [LlFn] fns )
    : ~ i fi 0
    ~ < fi nf {
        : LlFn f ( vec_at [LlFn] fns fi )
        ? ! ( ll_map_has def_fns ( string_data . f name ) ) { ( ll_map_set def_fns ( string_data . f name ) ? ( __ll_idle_glue f named_idx named_vals ) 2 1 ) } {}
        : ~ String ot ( string_new )
        ? & ( string_starts_with . f name `__dropifv_` ) == ( vec_len [String] . f ptypes ) 2 {
            = ot ( string_clone ( vec_at [String] . f ptypes 1 ) )
            // (AGORA-2036) raw text's, where nothing calls it: nurlc asks for it before it
            // knows that a call needs one, and what nothing calls is in no run
            ? & ( nc_is ot `i8*` ) ! ( __ll_named fns ( string_data . f name ) ) { = ot ( string_new ) } {}
        } {
            ? ( string_starts_with . f name `__dropif_` ) {
                : i nb ( vec_len [LlBlock] . f blocks )
                : ~ i bi 0
                ~ & < bi nb == 0 ( string_len ot ) {
                    : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
                    : i nbl ( vec_len [String] . blk lines )
                    : ~ i li 0
                    ~ & < li nbl == 0 ( string_len ot ) {
                        : LlLoad ml ( ll_parse_load ( string_data ( vec_at [String] . blk lines li ) ) )
                        ? == . ml status 1 { = ot . ml ty } {}
                        = li + li 1
                    }
                    = bi + bi 1
                }
            } {}
        }
        // (A raw text's own release, `__nurl_rawstr_release`, is not a
        // `__dropif_` wrapper and makes no type an owner: its slot is one -
        // AGORA-1206. A generic wrapper keeps the type it frees an owner,
        // `i8*` included, so a borrowed value stored for it stays lent.)
        ? > ( string_len ot ) 0 {
            ( ll_map_set owning_types ( string_data ot ) 1 )
            : i ni ( ll_map_get named_idx ( string_data ot ) )
            ? >= ni 0 {
                ( ll_map_set owning_types ( string_data ( vec_at [String] named_vals ni ) ) 1 )
            } {}
        } {}
        = fi + fi 1
    }
    ^ @ LlMod { fns consts owning_names owning_types has_recover named_idx named_vals def_fns decl_fns }
}

@ ll_parse_module s text → LlMod {
    : ~ LlParse st ( __ll_parse_new )
    : ( Slice u ) tx ( slice_of_str text )
    : i tn ( slice_len [u] tx )
    : ~ i ta 0
    ~ < ta tn {
        : ~ i tz ta
        ~ & < tz tn != ( slice_byte tx tz ) 10 { = tz + tz 1 }
        : String raw ( ll_cut tx ta - tz ta )
        = ta + tz 1
        ( __ll_parse_line st raw )
    }
    ^ ( __ll_parse_finish st )
}

// ll_parse_module over the file at `path`, read a line at a time: the
// text is never held whole (a `\r` before a line's `\n` is dropped).
// None when the file cannot be opened or a read fails.
@ ll_parse_file s path → ?LlMod {
    : BufReader br ?? ( bufreader_open path ) {
        T x → x
        F _ → { ^ @ ?LlMod { F } }
    }
    : ~ LlParse st ( __ll_parse_new )
    // one line buffer, refilled: what the module keeps is copied out of it
    : String raw ( string_new )
    : ~ b more T
    ~ more {
        ? ( bufreader_read_line_into br raw ) { ( __ll_parse_line st raw ) } { = more F }
    }
    // a read that failed ended the input early: no module of a prefix
    ? ( bufreader_error br ) { ^ @ ?LlMod { F } } {}
    ^ @ ?LlMod { T ( __ll_parse_finish st ) }
}

// Does a line of one of the functions name function `fnm`, to call it or to hand its
// address on? (One whose name only starts so is taken for it.)
@ __ll_named ( Vec LlFn ) fns s fnm → b {
    : String w ( string_from `@` )
    ( string_push_str w fnm )
    : ~ i fi 0
    ~ < fi ( vec_len [LlFn] fns ) {
        : LlFn f ( vec_at [LlFn] fns fi )
        : ~ i bi 0
        ~ < bi ( vec_len [LlBlock] . f blocks ) {
            : LlBlock b ( vec_at [LlBlock] . f blocks bi )
            : ~ i li 0
            ~ < li ( vec_len [String] . b lines ) {
                ? ( string_contains ( vec_at [String] . b lines li ) ( string_data w ) ) { ^ T } {}
                = li + li 1
            }
            = bi + bi 1
        }
        = fi + fi 1
    }
    ^ F
}

// Does LLVM type `ty` own (named type in owning_names, or type in owning_types)?
@ ll_owns_type LlMod m s ty → b {
    : i n ( nurl_str_len ty )
    ? == n 0 { ^ F } {}
    ? ( ll_map_has . m owning_types ty ) { ^ T } {}
    : ( Slice u ) t ( slice_of_str ty )
    ? == ( slice_byte t 0 ) 37 {
        : String sub ( ll_cut t 1 - n 1 )
        ? ( ll_map_has . m owning_names ( string_data sub ) ) { ^ T } {}
    } {}
    ^ F
}

// ── Debug slots from `--g` LLVM IR (tvir.py's dbg_slots) ─────────────

: LlDbgSlot {
    String fn_name
    String var_name
    i line
    String slot
}

@ __ll_parse_int ( Slice u ) t i a i z → i {
    : ~ i v 0
    : ~ i k a
    ~ < k z {
        : i c ( slice_byte t k )
        ? ! ( ll_is_digit c ) { ^ -1 } {}
        = v + * v 10 - c 48
        = k + k 1
    }
    ^ v
}

@ ll_dbg_slots s g_ll → ( Vec LlDbgSlot ) {
    : ( Vec String ) meta_names ( vec_new [String] )
    : ( Vec i ) meta_lines ( vec_new [i] )
    : ( HashMap String i ) meta_idx ( map_new [String i] )
    : ( Vec String ) ls ( nc_lines g_ll )
    : i nl ( vec_len [String] ls )
    // Pass 1: `!N = !DILocalVariable(name: "...", ..., line: L)`
    : ~ i k 0
    ~ < k nl {
        : String l ( string_clone ( vec_at [String] ls k ) )
        ? & ( string_starts_with l `!` ) ( string_contains l ` = !DILocalVariable(name: "` ) {
            : ( Slice u ) t ( slice_of_str ( string_data l ) )
            : i n ( slice_len [u] t )
            : ~ i p 1
            ~ & < p n ( ll_is_digit ( slice_byte t p ) ) { = p + p 1 }
            ? ( ll_at t p ` = !DILocalVariable(name: "` ) {
                : String mid ( ll_cut t 0 p )
                : i ns + p 27
                : ~ i ne ns
                ~ & < ne n != ( slice_byte t ne ) 34 { = ne + ne 1 }
                ? < ne n {
                    : String vname ( ll_cut t ns - ne ns )
                    // Find `line: `
                    : ~ i lp ne
                    : ~ i lnum -1
                    ~ & < lp n < lnum 0 {
                        ? ( ll_at t lp `line: ` ) {
                            : i ds + lp 6
                            : ~ i de ds
                            ~ & < de n ( ll_is_digit ( slice_byte t de ) ) { = de + de 1 }
                            ? > de ds { = lnum ( __ll_parse_int t ds de ) } {}
                        } {}
                        = lp + lp 1
                    }
                    ? >= lnum 0 {
                        ( ll_map_set meta_idx ( string_data mid ) ( vec_len [String] meta_names ) )
                        ( vec_push [String] meta_names vname )
                        ( vec_push [i] meta_lines lnum )
                    } {}
                } {}
            } {}
        } {}
        = k + k 1
    }
    // Pass 2: `define ... @fn(` and `llvm.dbg.declare(metadata ... %slot, metadata !N`
    : ( Vec LlDbgSlot ) out ( vec_new [LlDbgSlot] )
    : ~ String cur_fn ( string_new )
    = k 0
    ~ < k nl {
        : String l ( string_clone ( vec_at [String] ls k ) )
        ? ( string_starts_with l `define ` ) {
            : ( Vec String ) _p1 ( vec_new [String] )
            : ( Vec String ) _p2 ( vec_new [String] )
            : ~ b _ur F
            = cur_fn ( __ll_parse_define ( string_data l ) _p1 _p2 _ur )
        } {
            ? & > ( string_len cur_fn ) 0 ( string_contains l `llvm.dbg.declare(` ) {
                : ( Slice u ) t ( slice_of_str ( string_data l ) )
                : i n ( slice_len [u] t )
                : ~ i p 0
                ~ & < p n ! ( ll_at t p `llvm.dbg.declare(` ) { = p + p 1 }
                ? < p n {
                    : i op + p 16
                    : i cl ( ll_balanced t op )
                    ? > cl op {
                        : ( Vec String ) args ( ll_split_top t + op 1 - cl 1 )
                        ? >= ( vec_len [String] args ) 2 {
                            : String sl ( ll_last_word ( string_data ( vec_at [String] args 0 ) ) )
                            : String md ( ll_last_word ( string_data ( vec_at [String] args 1 ) ) )
                            ? ( ll_is_reg ( string_data sl ) ) {
                                : i mi ( ll_map_get meta_idx ( string_data md ) )
                                ? >= mi 0 {
                                    ( vec_push [LlDbgSlot] out @ LlDbgSlot {
                                        ( string_clone cur_fn )
                                        ( string_clone ( vec_at [String] meta_names mi ) )
                                        ( vec_at [i] meta_lines mi )
                                        sl
                                    } )
                                } {}
                            } {}
                        } {}
                    } {}
                } {}
            } {}
        }
        = k + k 1
    }
    ^ out
}
