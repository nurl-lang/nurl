// fmodel.nu — a program's functional model, generated from its
// value-carrying core IR (`nurlc --emit-core=values`; AGORA-1022, part 3).
//
// For the integer subset (numbers of every width, `if`, loops with `break`
// and `continue`, early returns, calls of the program's functions that do
// not recurse) it writes one Lean file:
//
//   def fn<k>, def P              the memory-safety certificate's term (A2),
//                                 tolean's translation of the IR
//   def vfn<k>, def VP : F.VProg  the same translation in the values mode,
//                                 the program the value layer runs
//   theorem vp_erase              F.VProg.erase VP = P, by `rfl` (AGORA-1111)
//   def Model.<f> … : F.M Nat
//                                 a readable model of each function: Lean
//                                 `do` code over the operator table
//                                 (`F.op2`, `F.op1`), a loop a bounded `for`
//   theorem model_main_eq         the run of `main` by `F.run` ends as
//                                 Model.main says, checked by the kernel
//
// What it does not model it says, and writes nothing: a construct outside
// the subset, a call of a function it has no model of, recursion. The
// theorems are checked by Lean's kernel when the file is built against
// formal/; a theorem the kernel refuses is a model that is not the
// program's, never admitted.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `coreir.nu`
$ `interp.nu`
$ `tolean.nu`

// The fuel the theorems give the run, and the bound of a model's loops.
: i FM_FUEL 200000
: i FM_LOOP 50000

@ __fm_err s a s b → String {
    : String m ( string_from a )
    ( string_push_str m b )
    ^ m
}

// A type as F's `ITy`, or why it is none.
@ __fm_ity s ty → !String String {
    : i w ( _ix_width ty )
    ? == w 0 { ^ @ !String String { F ( __fm_err `a value of a type the model does not have: ` ty ) } } {}
    : String r ( string_from `⟨` )
    ( string_push_int r w )
    ( string_push_str r ? ( _ix_signed ty ) `, true⟩` `, false⟩` )
    ^ @ !String String { T r }
}

// The IR variable a word names (`vN`): its position in the function.
@ __fm_pos CoreFn fn s w → i {
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 118 {
        : i id ?? ( _ix_num w 1 ) { T x → x F _ → -1 }
        ^ ( core_var_pos fn id )
    } {}
    ^ -1
}

@ __fm_postype CoreFn fn i p → s {
    ^ ( string_data . ( vec_at [CoreVar] . fn vars ( vec_at [i] . fn vrec p ) ) ty )
}

// The model's name of IR operand `w` (`v<id>`).
@ __fm_mv s w → !String String {
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 118 { ^ @ !String String { T ( string_from w ) } } {}
    ^ @ !String String { F ( __fm_err `an operand that is no variable: ` w ) }
}

// A constant's canonical number: `v` of a type of width `w`.
@ __fm_canon i v i w → String {
    : String r ( string_new )
    ? >= v 0 { ( string_push_int r v ) ^ r } {}
    // 2^w + v, written as Lean arithmetic (2^64 is past `i`)
    ( string_push_str r `(2 ^ ` )
    ( string_push_int r w )
    ( string_push_str r ` - ` )
    ( string_push_int r - 0 v )
    ( string_push_str r `)` )
    ^ r
}

// The table's name of a values-IR operator: binary (`.add`, …), or `` for
// none.
@ __fm_bin s op → s {
    ? != 0 ( nurl_str_eq op `add` ) { ^ `.add` } {}
    ? != 0 ( nurl_str_eq op `sub` ) { ^ `.sub` } {}
    ? != 0 ( nurl_str_eq op `mul` ) { ^ `.mul` } {}
    ? != 0 ( nurl_str_eq op `div` ) { ^ `.div` } {}
    ? != 0 ( nurl_str_eq op `rem` ) { ^ `.rem` } {}
    ? != 0 ( nurl_str_eq op `shl` ) { ^ `.shl` } {}
    ? != 0 ( nurl_str_eq op `shr` ) { ^ `.shr` } {}
    ? != 0 ( nurl_str_eq op `and` ) { ^ `.band` } {}
    ? != 0 ( nurl_str_eq op `or` ) { ^ `.bor` } {}
    ? != 0 ( nurl_str_eq op `xor` ) { ^ `.bxor` } {}
    ? != 0 ( nurl_str_eq op `eq` ) { ^ `.eq` } {}
    ? != 0 ( nurl_str_eq op `ne` ) { ^ `.ne` } {}
    ? != 0 ( nurl_str_eq op `lt` ) { ^ `.lt` } {}
    ? != 0 ( nurl_str_eq op `le` ) { ^ `.le` } {}
    ? != 0 ( nurl_str_eq op `gt` ) { ^ `.gt` } {}
    ? != 0 ( nurl_str_eq op `ge` ) { ^ `.ge` } {}
    ^ ``
}

// The unary operator of a values-IR operator, as F's `UnOp` on the
// operand's type (`not` is `!` of a `b`: xor 1, the complement of one bit).
@ __fm_un s op s rty → !String String {
    ? | != 0 ( nurl_str_eq op `not` ) != 0 ( nurl_str_eq op `bnot` ) { ^ @ !String String { T ( string_from `.bnot` ) } } {}
    ? != 0 ( nurl_str_eq op `conv` ) {
        : String t \ ( __fm_ity rty )
        : String r ( string_from `(.conv ` )
        ( string_push_str r ( string_data t ) )
        ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    ^ @ !String String { F ( __fm_err `an operator the model does not have: ` op ) }
}

// The model's right-hand side of statement `k` from word `j`: `:= <term>`
// or `← <term>`.
@ __fm_mrhs CoreFn fn i k i j → !String String {
    : s kind ( _ix_w fn k j )
    ? != 0 ( nurl_str_eq kind `use` ) {
        : String v \ ( __fm_mv ( _ix_w fn k + j 1 ) )
        : String r ( string_from `:= ` ) ( string_push_str r ( string_data v ) )
        ^ @ !String String { T r }
    } {}
    ? != 0 ( nurl_str_eq kind `scalar` ) {
        : s op ( core_vword fn k 0 )
        : i n ?? ( _ix_num ( _ix_w fn k + j 1 ) 0 ) { T x → x F _ → -1 }
        ? != 0 ( nurl_str_eq op `const` ) {
            : s cty ( core_vword fn k 1 )
            : i v ?? ( _ix_num ( core_vword fn k 2 ) 0 ) { T x → x F _ → -1 }
            : String r ( string_from `: Nat := ` )
            ( string_push_str r ( string_data ( __fm_canon v ( _ix_width cty ) ) ) )
            ^ @ !String String { T r }
        } {}
        : s w1 ( _ix_w fn k + j 2 )
        : i p1 ( __fm_pos fn w1 )
        ? < p1 0 { ^ @ !String String { F ( __fm_err `an operand that is no variable: ` w1 ) } } {}
        : String ot \ ( __fm_ity ( __fm_postype fn p1 ) )
        ? == n 2 {
            : String r ( string_from `← F.op2 ` )
            ( string_push_str r ( __fm_bin op ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data ot ) )
            ( string_push_str r ` ` ) ( string_push_str r w1 ) ( string_push_str r ` ` ) ( string_push_str r ( _ix_w fn k + j 3 ) )
            ^ @ !String String { T r }
        } {}
        : String uo \ ( __fm_un op ( core_vword fn k 1 ) )
        : String r ( string_from `← F.op1 ` )
        ( string_push_str r ( string_data uo ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data ot ) )
        ( string_push_str r ` ` ) ( string_push_str r w1 )
        ^ @ !String String { T r }
    } {}
    ^ @ !String String { F ( __fm_err `a right-hand side the model does not have: ` kind ) }
}

// The index of function `name` in the IR, -1 if none.
@ __fm_fidx CoreIR ir s name → i {
    : ~ i k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ __fm_mcall CoreFn fn i k i j → String {
    : String r ( string_from `Model.«` )
    ( string_push_str r ( _ix_w fn k + j 1 ) )
    ( string_push_str r `»` )
    : i n ?? ( _ix_num ( _ix_w fn k + j 2 ) 0 ) { T x → x F _ → 0 }
    : ~ i a 0
    ~ < a n { ( string_push_str r ` ` ) ( string_push_str r ( _ix_w fn k + + j 3 a ) ) = a + a 1 }
    ^ r
}

// The library's `Vec` operation a callee is, on `Vec`s of numbers: 1
// vec_new, 2 vec_push, 3 vec_len, 4 vec_at, 5 vec_pop, 6 vec_free; 0 none.
// They are the value layer's own statements (F.VRhs.new / at / pop,
// VStmt.push, VExpr.len: A2's rules, `F.VRhs.eval_sound`), read at the
// library's interface, not through its raw code (the B summary table's
// rows are what that reading rests on).
@ __fm_vecop s callee → i {
    : String full ( string_from callee )
    : i n ( string_len full )
    : ( Slice u ) t ( slice_of_str callee )
    : ~ i us -1
    : ~ i k 0
    ~ < + k 1 n { ? & == ( slice_byte t k ) 95 == ( slice_byte t + k 1 ) 95 { = us k } {} = k + k 1 }
    ? < us 0 { ^ 0 } {}
    // the element type after the last `__` must be a number type
    : String el ( string_substr full + us 2 - - n us 2 )
    ? == 0 ( _ix_width ( string_data el ) ) { ^ 0 } {}
    : String base ( string_substr full 0 us )
    : s bs ( string_data base )
    ? != 0 ( nurl_str_eq bs `vec_new` ) { ^ 1 } {}
    ? != 0 ( nurl_str_eq bs `vec_push` ) { ^ 2 } {}
    ? != 0 ( nurl_str_eq bs `vec_len` ) { ^ 3 } {}
    ? != 0 ( nurl_str_eq bs `vec_at` ) { ^ 4 } {}
    ? != 0 ( nurl_str_eq bs `vec_pop` ) { ^ 5 } {}
    ? != 0 ( nurl_str_eq bs `vec_free` ) { ^ 6 } {}
    ^ 0
}

// Is operand `w` a variable of a `Vec` of numbers?
@ __fm_isvecv CoreFn fn s w → b {
    : i p ( __fm_pos fn w )
    ? < p 0 { ^ F } {}
    : String ty ( string_from ( __fm_postype fn p ) )
    ? ! ( string_starts_with ty `%Vec__` ) { ^ F } {}
    : String el ( string_substr ty 6 - ( string_len ty ) 6 )
    ^ != 0 ( _ix_width ( string_data el ) )
}

// The runtime's printer a callee is: 1 nurl_print_int, 2 nurl_println_int,
// 3 nurl_print, 4 nurl_println; 0 none. A print is an event of the
// output (F.runO), and touches no memory.
@ __fm_printop s callee → i {
    ? != 0 ( nurl_str_eq callee `nurl_print_int` ) { ^ 1 } {}
    ? != 0 ( nurl_str_eq callee `nurl_println_int` ) { ^ 2 } {}
    ? != 0 ( nurl_str_eq callee `nurl_print` ) { ^ 3 } {}
    ? != 0 ( nurl_str_eq callee `nurl_println` ) { ^ 4 } {}
    ^ 0
}

// The operand `nurl_str_int` was given for the text in variable `w`
// (`let t call nurl_str_int 1 <y>`), or ``: `( nurl_print ( nurl_str_int y
// ) )` prints `y`.
@ __fm_strint CoreFn fn s w → s {
    ? | < ( nurl_str_len w ) 2 != ( nurl_str_get w 0 ) 118 { ^ `` } {}
    : String id ( string_from w )
    : String ids ( string_substr id 1 - ( string_len id ) 1 )
    : ~ i k 0
    ~ < k ( _ix_nst fn ) {
        ? & & ( _ix_is fn k 0 `let` ) ( _ix_is fn k 2 `call` ) ( _ix_is fn k 3 `nurl_str_int` ) {
            ? != 0 ( nurl_str_eq ( _ix_w fn k 1 ) ( string_data ids ) ) { ^ ( _ix_w fn k 5 ) } {}
        } {}
        = k + k 1
    }
    ^ ``
}

// A literal's bytes, `x<hex>`, as a Lean list `[104, 105]`.
@ __fm_bytes s hex → !String String {
    : ( Slice u ) t ( slice_of_str hex )
    : i n ( slice_len [u] t )
    ? | < n 1 != ( slice_byte t 0 ) 120 { ^ @ !String String { F ( string_from `a text that is not x<hex>` ) } } {}
    : String r ( string_from `[` )
    : ~ i k 1
    ~ < + k 1 n {
        : i hi ( _ix_hexd ( slice_byte t k ) )
        : i lo ( _ix_hexd ( slice_byte t + k 1 ) )
        ? | < hi 0 < lo 0 { ^ @ !String String { F ( string_from `a text that is not x<hex>` ) } } {}
        ? > k 1 { ( string_push_str r `, ` ) } {}
        ( string_push_int r + * hi 16 lo )
        = k + k 2
    }
    ( string_push_str r `]` )
    ^ @ !String String { T r }
}

// The print of statement k (`eval call <printer> 1 <x>`): its model's line.
@ __fm_print CoreFn fn i k → !String String {
    : i po ( __fm_printop ( _ix_w fn k 2 ) )
    : s x ( _ix_w fn k 4 )
    : b nl | == po 2 == po 4
    : ~ s num ``
    ? | == po 1 == po 2 { = num x } {}
    ? | == po 3 == po 4 {
        ? != 0 ( nurl_str_eq x `c` ) {
            // a literal: its bytes are the line's `@0=` value
            : ~ String hx ( string_new )
            : ~ i q 0
            ~ < q ( core_nvwords fn k ) {
                : String vw ( string_from ( core_vword fn k q ) )
                ? ( string_starts_with vw `@0=` ) { = hx ( string_substr vw 3 - ( string_len vw ) 3 ) } {}
                = q + q 1
            }
            : String bs \ ( __fm_bytes ( string_data hx ) )
            : String r ( string_from `F.printText (` )
            ( string_push_str r ( string_data bs ) )
            ? nl { ( string_push_str r ` ++ [10]` ) } {}
            ( string_push_str r `)` )
            ^ @ !String String { T r }
        } {}
        = num ( __fm_strint fn x )
        ? == 0 ( nurl_str_len num ) { ^ @ !String String { F ( string_from `a text printed that is no literal and no number's` ) } } {}
    } {}
    : i p ( __fm_pos fn num )
    ? < p 0 { ^ @ !String String { F ( __fm_err `an operand that is no variable: ` num ) } } {}
    : String t \ ( __fm_ity ( __fm_postype fn p ) )
    : String r ( string_from `F.printInt ` ) ( string_push_str r ( string_data t ) ) ( string_push_str r ` ` ) ( string_push_str r num )
    ( string_push_str r ? nl ` true` ` false` )
    ^ @ !String String { T r }
}

// Is operand `w` a named binding or a parameter (not a temporary)?
@ __fm_named CoreFn fn s w → b {
    : i p ( __fm_pos fn w )
    ? < p 0 { ^ F } {}
    : i kd . ( vec_at [CoreVar] . fn vars ( vec_at [i] . fn vrec p ) ) kind
    ^ | == kd 0 == kd 1
}

// Is the variable statement k lets a `: ~` binding?
@ __fm_letmut CoreFn fn i k → b {
    : i id ?? ( _ix_num ( _ix_w fn k 1 ) 0 ) { T x → x F _ → -1 }
    : i p ( core_var_pos fn id )
    ? < p 0 { ^ F } {}
    ^ != 0 & . ( vec_at [CoreVar] . fn vars ( vec_at [i] . fn vrec p ) ) flags 1
}

// Is operand `w` a variable of type `void`?
@ __fm_voidop CoreFn fn s w → b {
    : i p ( __fm_pos fn w )
    ? < p 0 { ^ F } {}
    ^ != 0 ( nurl_str_eq ( __fm_postype fn p ) `void` )
}

// Is the variable statement k lets of type `void`?
@ __fm_isvoid CoreFn fn i k → b {
    : i id ?? ( _ix_num ( _ix_w fn k 1 ) 0 ) { T x → x F _ → -1 }
    : i p ( core_var_pos fn id )
    ? < p 0 { ^ F } {}
    ^ != 0 ( nurl_str_eq ( __fm_postype fn p ) `void` )
}

@ __fm_ind String out i n → v {
    : ~ i k 0
    ~ < k n { ( string_push_str out ` ` ) = k + k 1 }
}

// The model's statements [a, z) of `fn`, as `do` lines at indent `n`.
@ __fm_model CoreFn fn IBlocks bl inout String out i a i z i n → !i String {
    : ~ i k a
    : ~ i lines 0
    ~ < k z {
        : s w ( _ix_w fn k 0 )
        ? | | | != 0 ( nurl_str_eq w `line` ) != 0 ( nurl_str_eq w `drop` ) != 0 ( nurl_str_eq w `nop` ) == 0 ( nurl_str_len w ) {
            = k + k 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `scope` ) {
            : i e ( vec_at [i] . bl endof k )
            : i ls \ ( __fm_model fn bl out + k 1 e n )
            = lines + lines ls
            = k + e 1
            continue
        } {}
        // (a `void` temporary, an `if` used as a statement, holds nothing)
        ? & & ( _ix_is fn k 0 `let` ) ( _ix_is fn k 2 `none` ) ( __fm_isvoid fn k ) {
            = k + k 1
            continue
        } {}
        ? & & ( _ix_is fn k 0 `let` ) ( _ix_is fn k 2 `call` ) ( _ix_is fn k 3 `nurl_str_int` ) {
            = k + k 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `let` ) {
            : i vo ? ( _ix_is fn k 2 `call` ) ( __fm_vecop ( _ix_w fn k 3 ) ) 0
            ( __fm_ind out n ) ( string_push_str out `let mut v` ) ( string_push_str out ( _ix_w fn k 1 ) )
            ? == vo 1 { ( string_push_str out ` : Array Nat := #[]` ) } {}
            ? == vo 3 { ( string_push_str out ` : Nat := ` ) ( string_push_str out ( _ix_w fn k 5 ) ) ( string_push_str out `.size` ) } {}
            ? == vo 4 { ( string_push_str out ` ← F.vget ` ) ( string_push_str out ( _ix_w fn k 5 ) ) ( string_push_str out ` ` ) ( string_push_str out ( _ix_w fn k 6 ) ) } {}
            ? == vo 5 {
                ( string_push_str out ` ← F.vlast ` ) ( string_push_str out ( _ix_w fn k 5 ) ) ( string_push_str out `\n` )
                ( __fm_ind out n ) ( string_push_str out ( _ix_w fn k 5 ) ) ( string_push_str out ` := ` ) ( string_push_str out ( _ix_w fn k 5 ) ) ( string_push_str out `.pop` )
            } {}
            ? | == vo 2 == vo 6 { ^ @ !i String { F ( string_from `a Vec operation that gives no value, bound` ) } } {}
            ? == vo 0 {
                ? ( _ix_is fn k 2 `call` ) {
                    ( string_push_str out ` ← ` ) ( string_push_str out ( string_data ( __fm_mcall fn k 2 ) ) )
                } {
                    ? ( _ix_is fn k 2 `none` ) { ( string_push_str out ` : Nat := 0` ) } {
                        : String rh \ ( __fm_mrhs fn k 2 )
                        ( string_push_str out ` ` ) ( string_push_str out ( string_data rh ) )
                    }
                }
            } {}
            ( string_push_str out `\n` )
            = lines + lines 1
            = k + k 1
            continue
        } {}
        ? & ( _ix_is fn k 0 `assign` ) ( __fm_voidop fn ( _ix_w fn k 1 ) ) {
            = k + k 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `assign` ) {
            : String rh \ ( __fm_mrhs fn k 2 )
            ( __fm_ind out n ) ( string_push_str out ( _ix_w fn k 1 ) ) ( string_push_str out ` ` ) ( string_push_str out ( string_data rh ) ) ( string_push_str out `\n` )
            = lines + lines 1
            = k + k 1
            continue
        } {}
        ? & & ( _ix_is fn k 0 `eval` ) ( _ix_is fn k 1 `call` ) != 0 ( __fm_printop ( _ix_w fn k 2 ) ) {
            : String pr \ ( __fm_print fn k )
            ( __fm_ind out n ) ( string_push_str out ( string_data pr ) ) ( string_push_str out `\n` )
            = lines + lines 1
            = k + k 1
            continue
        } {}
        ? & ( _ix_is fn k 0 `eval` ) ( _ix_is fn k 1 `call` ) {
            : i vo ( __fm_vecop ( _ix_w fn k 2 ) )
            ? == vo 2 {
                ( __fm_ind out n ) ( string_push_str out ( _ix_w fn k 4 ) ) ( string_push_str out ` := ` ) ( string_push_str out ( _ix_w fn k 4 ) )
                ( string_push_str out `.push ` ) ( string_push_str out ( _ix_w fn k 5 ) ) ( string_push_str out `\n` )
                = lines + lines 1
            } {
                // (vec_free: the model's array is a value, and goes with its binding)
                ? != vo 6 {
                    ? != vo 0 { ^ @ !i String { F ( string_from `a Vec operation whose value is not taken` ) } } {}
                    ( __fm_ind out n ) ( string_push_str out `let _ ← ` ) ( string_push_str out ( string_data ( __fm_mcall fn k 1 ) ) ) ( string_push_str out `\n` )
                    = lines + lines 1
                } {}
            }
            = k + k 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `if` ) {
            : i e ( vec_at [i] . bl endof k )
            : i m ( vec_at [i] . bl midof k )
            ( __fm_ind out n ) ( string_push_str out `if ` ) ( string_push_str out ( _ix_w fn k 1 ) ) ( string_push_str out ` ≠ 0 then\n` )
            : i l1 \ ( __fm_model fn bl out + k 1 ? < m 0 e m + n 2 )
            ? == l1 0 { ( __fm_ind out + n 2 ) ( string_push_str out `pure ()\n` ) } {}
            ( __fm_ind out n ) ( string_push_str out `else\n` )
            : ~ i l2 0
            ? >= m 0 { = l2 \ ( __fm_model fn bl out + m 1 e + n 2 ) } {}
            ? == l2 0 { ( __fm_ind out + n 2 ) ( string_push_str out `pure ()\n` ) } {}
            = lines + lines 1
            = k + e 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `loop` ) {
            : i e ( vec_at [i] . bl endof k )
            : i m ( vec_at [i] . bl midof k )
            ( __fm_ind out n ) ( string_push_str out `for _ in [0:` ) ( string_push_int out FM_LOOP ) ( string_push_str out `] do\n` )
            : i _lc \ ( __fm_model fn bl out + k 1 m + n 2 )
            ( __fm_ind out + n 2 ) ( string_push_str out `if ` ) ( string_push_str out ( _ix_w fn m 1 ) ) ( string_push_str out ` = 0 then break\n` )
            : i _lb \ ( __fm_model fn bl out + m 1 e + n 2 )
            = lines + lines 1
            = k + e 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `ret` ) {
            : s o ( _ix_w fn k 1 )
            ( __fm_ind out n ) ( string_push_str out `return ` ) ( string_push_str out ? != 0 ( nurl_str_eq o `-` ) `0` o ) ( string_push_str out `\n` )
            = lines + lines 1
            = k + k 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `break` ) { ( __fm_ind out n ) ( string_push_str out `break\n` ) = lines + lines 1 = k + k 1 continue } {}
        ? != 0 ( nurl_str_eq w `continue` ) { ( __fm_ind out n ) ( string_push_str out `continue\n` ) = lines + lines 1 = k + k 1 continue } {}
        ^ @ !i String { F ( __fm_err `a statement the model does not have: ` w ) }
    }
    ^ @ !i String { T lines }
}

// Does function k call itself, or a function after it in the IR's order
// that leads back? (v1: a call must name a function that comes first in
// the order the model is written in, the callees' order; recursion is not
// modelled.)
@ __fm_calls CoreFn fn → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i k 0
    ~ < k ( _ix_nst fn ) {
        ? ( _ix_is fn k 0 `let` ) { ? & ( _ix_is fn k 2 `call` ) == 0 ( __fm_vecop ( _ix_w fn k 3 ) ) { ( vec_push [String] out ( string_from ( _ix_w fn k 3 ) ) ) } {} } {}
        ? ( _ix_is fn k 0 `eval` ) { ? & & ( _ix_is fn k 1 `call` ) == 0 ( __fm_vecop ( _ix_w fn k 2 ) ) == 0 ( __fm_printop ( _ix_w fn k 2 ) ) { ( vec_push [String] out ( string_from ( _ix_w fn k 2 ) ) ) } {} } {}
        = k + k 1
    }
    ^ out
}

// One function's model, appended to `model`.
@ __fm_fn CoreIR ir i fi inout String model → !i String {
    : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
    : IBlocks bl ( _ix_blocks fn )
    // (a function of no value returns 0 in the model; any other result must
    // be a number)
    ? == 0 ( nurl_str_eq ( string_data . fn ret ) `void` ) { : String _rt \ ( __fm_ity ( string_data . fn ret ) ) } {}
    : ~ i pa 0
    : String sig ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? == . cv kind 0 {
            ? != 0 & . cv flags 6 { ^ @ !i String { F ( string_from `an inout or sink parameter` ) } } {}
            : String pt \ ( __fm_ity ( string_data . cv ty ) )
            ( string_push_str sig ` (v` ) ( string_push_int sig . cv id ) ( string_push_str sig ` : Nat)` )
            = pa + pa 1
        } {}
        = k + k 1
    }
    ? != pa . fn np { ^ @ !i String { F ( string_from `parameters the IR does not list` ) } } {}
    : ~ String mbody ( string_new )
    // (a parameter is a binding the body may assign: a `let mut` of it)
    = k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? == . cv kind 0 { ( string_push_str mbody `  let mut v` ) ( string_push_int mbody . cv id ) ( string_push_str mbody ` := v` ) ( string_push_int mbody . cv id ) ( string_push_str mbody `\n` ) } {}
        = k + k 1
    }
    : i _l \ ( __fm_model fn bl mbody 0 ( _ix_nst fn ) 2 )
    ( string_push_str mbody `  return 0\n` )
    ( string_push_str model `-- The model of ` ) ( string_push_str model ( string_data . fn name ) ) ( string_push_str model ` (` )
    ( string_push_str model ( string_data . fn file ) ) ( string_push_str model `:` ) ( string_push_int model . fn line ) ( string_push_str model `)\n` )
    ( string_push_str model `def Model.«` ) ( string_push_str model ( string_data . fn name ) ) ( string_push_str model `»` )
    ( string_push_str model ( string_data sig ) ) ( string_push_str model ` : F.M Nat := do\n` )
    ( string_push_str model ( string_data mbody ) ) ( string_push_str model `\n` )
    ^ @ !i String { T 0 }
}

// The tactic an equation for every argument splits its cases with: the
// first comparison of numbers in the goal, on which a branch of the
// program and of its model both turn. (In the generated file, which may
// import Lean's elaborator; the proof's own library does not.)
@ __fm_split → String {
    // (Lean's name and syntax quotations are backticks, which a NURL text
    // literal cannot hold: they are pushed as the byte 96, where `Q` is)
    : s t `open Lean Elab Tactic Meta in\n/-- Case on the first comparison of numbers in the goal. -/\nelab "split_cmp" : tactic => do\n  let g ← instantiateMVars (← getMainTarget)\n  let isCmp (e : Lean.Expr) : Bool :=\n    (e.isAppOfArity QQBitVec.slt 3 || e.isAppOfArity QQBitVec.ult 3 || e.isAppOfArity QQBitVec.sle 3 ||\n     e.isAppOfArity QQBitVec.ule 3 || e.isAppOfArity QQBEq.beq 4 || e.isAppOfArity QQbne 4) && !e.hasLooseBVars\n  let some e := g.find? isCmp | throwError "split_cmp: no comparison left"\n  let stx ← Term.exprToSyntax e\n  evalTactic (← Q(tactic| cases _hc : $stx))\n\n`
    : ( Slice u ) b ( slice_of_str t )
    : String r ( string_new )
    : ~ i k 0
    ~ < k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        ( string_push_char r ? == c 81 96 c )
        = k + k 1
    }
    ^ r
}

// Does function `fn` run a loop?
@ __fm_hasloop CoreFn fn → b {
    : ~ i k 0
    ~ < k ( _ix_nst fn ) { ? ( _ix_is fn k 0 `loop` ) { ^ T } {} = k + k 1 }
    ^ F
}

// The fixed simp set of an equation: the evaluator, the model's helpers,
// and the program's own definitions.
@ __fm_simpset CoreIR ir ( Vec b ) reach → String {
    : String r ( string_from `Nat.mod_lt, F.runO, F.run, VP, F.M.go, F.op2, F.op1, F.retO, F.emit, F.printInt, F.printText, F.vget, F.vlast, callStmtV, wrapParamsV, VStmt.rename, VRhs.rename, VExpr.rename, bindParams, lendSlot, callRen, Mem.set, upd, emptyMem, VRhs.eval, VExpr.eval, readInt, BinOp.run, UnOp.run, closeScope, closeRbind, closeFrozen, closeBlock, dropAt, dropAlloc, Mem.remove, inoutArgs, VStmt.erase, VExpr.checks, BinOp.checked, F.ofBool, VExpr.ty, BinOp.resTy, UnOp.resTy, BinOp.isCmp, VRhs.checks, F.guard, F.Val.flat` )
    : ~ i k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        ? ( vec_at [b] reach k ) {
            ( string_push_str r `, vfn` ) ( string_push_int r ( __fm_vpix ir k ) )
            ( string_push_str r `, Model.«` ) ( string_push_str r ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) ) ( string_push_str r `»` )
        } {}
        = k + k 1
    }
    ^ r
}

// Function k's equation for every argument of its types, in a block the
// harness checks on its own (`-- fmodel: equation <name>`).
@ __fm_equation CoreIR ir i fi s ss → !String String {
    : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
    : String name ( string_clone . fn name )
    : ~ String rt ( string_from `⟨64, true⟩` )
    ? == 0 ( nurl_str_eq ( string_data . fn ret ) `void` ) { = rt \ ( __fm_ity ( string_data . fn ret ) ) } {}
    : i np . fn np
    : String binders ( string_new )
    : String hyps ( string_new )
    : String hnames ( string_new )
    : String args ( string_new )
    : ~ String store ( string_new )
    ( string_push_str store `(emptyMem ` ) ( string_push_int store + np 2 ) ( string_push_str store `)` )
    : ~ i pa 0
    : ~ i k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? == . cv kind 0 {
            : i w ( _ix_width ( string_data . cv ty ) )
            ( string_push_str binders ` (a` ) ( string_push_int binders pa ) ( string_push_str binders ` : Nat)` )
            ( string_push_str hyps ` (h` ) ( string_push_int hyps pa ) ( string_push_str hyps ` : a` ) ( string_push_int hyps pa )
            ( string_push_str hyps ` < 2 ^ ` ) ( string_push_int hyps w ) ( string_push_str hyps `)` )
            ( string_push_str hnames `h` ) ( string_push_int hnames pa ) ( string_push_str hnames `, ` )
            ( string_push_str args ` a` ) ( string_push_int args pa )
            : String st2 ( string_from `(` )
            ( string_push_str st2 ( string_data store ) ) ( string_push_str st2 `.set ` ) ( string_push_int st2 pa )
            ( string_push_str st2 ` ⟨false, some (.int a` ) ( string_push_int st2 pa ) ( string_push_str st2 `)⟩)` )
            = store st2
            = pa + pa 1
        } {}
        = k + k 1
    }
    : String r ( string_from `-- fmodel: equation ` ) ( string_push_str r ( string_data name ) )
    ( string_push_str r `\n/-- ` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `, for every argument of its types: its run is its model. -/\ntheorem «model_` )
    ( string_push_str r ( string_data name ) ) ( string_push_str r `_eq»` ) ( string_push_str r ( string_data binders ) ) ( string_push_str r ( string_data hyps ) )
    ( string_push_str r ` :\n    F.retO (F.runO VP 1000 (` ) ( string_push_str r ( string_data store ) ) ( string_push_str r `.set ` ) ( string_push_int r np )
    ( string_push_str r ` ⟨false, some (.int 0)⟩) [] (.letcall ` ) ( string_push_int r + np 1 ) ( string_push_str r ` ` ) ( string_push_int r ( __fm_vpix ir fi ) ) ( string_push_str r ` [` )
    = k 0
    ~ < k np { ? > k 0 { ( string_push_str r `, ` ) } {} ( string_push_int r k ) = k + k 1 }
    ( string_push_str r `] (.assign ` ) ( string_push_int r np ) ( string_push_str r ` (.expr (.tvar ` ) ( string_push_str r ( string_data rt ) ) ( string_push_str r ` ` ) ( string_push_int r + np 1 )
    ( string_push_str r `))))) ` ) ( string_push_str r ( string_data rt ) ) ( string_push_str r ` ` ) ( string_push_int r np )
    ( string_push_str r `\n      = some (Model.«` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `»` ) ( string_push_str r ( string_data args ) ) ( string_push_str r `).go := by\n  simp [` )
    ( string_push_str r ( string_data hnames ) ) ( string_push_str r ss ) ( string_push_str r `]\n  repeat' (first | rfl | (split_cmp <;> simp [*, ` )
    ( string_push_str r ( string_data hnames ) ) ( string_push_str r ss ) ( string_push_str r `]))\n\n` )
    ^ @ !String String { T r }
}

// The model file of a values IR, or why there is none.
// The translation of a values IR twice (AGORA-1111): the plain term P, the
// values mode's term read as the value layer's VP (`def vfnK : F.VFn`,
// `def VP : F.VProg := [vfn0, …]`), and `theorem vp_erase : F.VProg.erase VP
// = P := rfl`. `mode` 0 (`vterm`): with the plain term's entry and its
// `#eval` check after them; 1 (`fmodel`): without them, `import Lean` added
// and F opened, for the model and its equations; 2 (a bundle's Model.lean):
// F opened, the entry kept and the check stated as a theorem, `pv_cert :
// C.certOK2B P entry 1 = true` (Cert.verdict's form: the verified checker
// accepts P, so C.Cert's M.safe and M.leak hold of it).
@ fm_vterm_text s text i mode → !String String {
    : String plain \ ( tolean_translate text )
    : String vals \ ( tolean_translate_values text )
    : ~ String v ( string_replace vals `def fn` `def vfn` )
    = v ( string_replace v `: Fn :=` `: F.VFn :=` )
    = v ( string_replace v `def P : Prog := [fn` `def VP : F.VProg := [vfn` )
    = v ( string_replace v `, fn` `, vfn` )
    : i a ( nurl_str_find ( string_data v ) `def vfn` )
    : i z ( nurl_str_find ( string_data v ) `def entry` )
    ? | < a 0 < z a { ^ @ !String String { F ( string_from `internal: the values term has no functions` ) } } {}
    : String vdefs ( string_substr v a - z a )
    : ~ String out ( string_replace plain `import C.A2Prog` ? == mode 1 `import C.A2Prog\nimport F\nimport Lean` ? == mode 2 `import C.A2Prog\nimport C.Cert\nimport F` `import C.A2Prog\nimport F` )
    ? > mode 0 { = out ( string_replace out `open A2 C\n` `open A2 C F\n` ) } {}
    : i e ( nurl_str_find ( string_data out ) `def entry` )
    : String r ( string_substr out 0 e )
    ( string_push_str r ( string_data vdefs ) )
    ( string_push_str r `/-- The value layer's program is the certificate's: its erasure is the translation's term. -/\ntheorem vp_erase : F.VProg.erase VP = P := rfl\n\n` )
    : String tail ( string_substr out e - ( string_len out ) e )
    ? == mode 0 { ( string_push_str r ( string_data tail ) ) } {}
    ? == mode 2 {
        // (the plain certificate's check only: a threaded or conditional
        // program's is another, and F runs neither)
        : i ev ( nurl_str_find ( string_data tail ) `\n\n#eval progOK2B P && (checkA2 P entry.vars (fun _ => none) [] entry).isSome && stmtCodesB P entry\n` )
        ? < ev 0 { ^ @ !String String { F ( string_from `a certificate other than the plain one (threads or assumed functions)` ) } } {}
        ( string_push_str r ( string_data ( string_substr tail 0 ev ) ) )
        ( string_push_str r `\n\n/-- The verified checker accepts P (Cert.verdict's form, C.certOK2B): C.Cert's M.safe and\n    M.leak hold of the program the model runs. -/\ntheorem pv_cert : C.certOK2B P entry 1 = true := by decide +kernel\n\n` )
    } {}
    ^ @ !String String { T r }
}

// A2's right-hand sides and statements the value layer does not run (A2's
// `Rhs` and `Stmt` less F's `VRhs` and `VStmt`, formal/A2/Syntax.lean,
// formal/F): a program whose term holds one has no model of F's.
@ __fm_unrun s w → b {
    : ( Slice u ) t ( slice_of_str `borrow view sat remove getl getr pack arcNew arcClone arcGet lockNew lockClone atomic chanSend chanRecv chanClose rwRead rwTryRead rwTryWrite cellNew cellClone glob lockTake lockRestore take slit free letrec catchR unpair callc letd scopeD edit withLock scopeL insert withElem callcE takeB give` )
    : ( Slice u ) x ( slice_of_str w )
    : i n ( slice_len [u] t )
    : i nx ( slice_len [u] x )
    : ~ i a 0
    ~ < a n {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 32 { = z + z 1 }
        ? == - z a nx {
            : ~ i j 0
            ~ & < j nx == ( slice_byte t + a j ) ( slice_byte x j ) { = j + j 1 }
            ? == j nx { ^ T } {}
        } {}
        = a + z 1
    }
    ^ F
}

// The first construct of VP's bodies (in `head`, from `body :=` to
// `nvars`) the value layer does not run, or "".
@ __fm_vp_unrun s head → String {
    : ( Slice u ) t ( slice_of_str head )
    : i n ( slice_len [u] t )
    : ~ b on F
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? & ! on & == c 98 & < + k 6 n == ( slice_byte t + k 4 ) 32 {
            // `body :=`
            ? & & == ( slice_byte t + k 1 ) 111 == ( slice_byte t + k 2 ) 100 == ( slice_byte t + k 3 ) 121 { = on T } {}
        } {}
        ? & on & == c 110 & < + k 5 n & == ( slice_byte t + k 1 ) 118 & == ( slice_byte t + k 2 ) 97 == ( slice_byte t + k 3 ) 114 { = on F } {}
        ? & & on == c 46 & > k 0 | == ( slice_byte t - k 1 ) 40 == ( slice_byte t - k 1 ) 32 {
            : ~ i z + k 1
            ~ & < z n | | & >= ( slice_byte t z ) 97 <= ( slice_byte t z ) 122 & >= ( slice_byte t z ) 65 <= ( slice_byte t z ) 90 & >= ( slice_byte t z ) 48 <= ( slice_byte t z ) 57 { = z + z 1 }
            : String w ( string_new )
            ( string_push_window w t + k 1 - - z k 1 )
            ? ( __fm_unrun ( string_data w ) ) { ^ w } {}
            = k z
        } { = k + k 1 }
    }
    ^ ( string_new )
}

// The index in VP (tolean's program: the IR's functions outside the
// standard library, in the IR's order) of IR function `k`.
@ __fm_vpix CoreIR ir i k → i {
    : ~ i r 0
    : ~ i q 0
    ~ < q k {
        ? ! ( string_starts_with . ( vec_at [CoreFn] . ir fns q ) file `stdlib/` ) { = r + r 1 } {}
        = q + q 1
    }
    ^ r
}

// The model file of a values IR, after `head` (fm_vterm_text: P, VP and
// vp_erase), or why there is none; with each loop-free function's equation
// for every argument (`eqs`), or without them (a bundle's Model.lean).
@ fmodel_gen CoreIR ir s head b eqs → !String String {
    : i nf ( vec_len [CoreFn] . ir fns )
    : i mi ( __fm_fidx ir `main` )
    ? < mi 0 { ^ @ !String String { F ( string_from `no main` ) } } {}
    ? != 0 . ( vec_at [CoreFn] . ir fns mi ) np { ^ @ !String String { F ( string_from `a main with parameters` ) } } {}
    // the functions main reaches (the rest of the IR - the library's
    // functions a program does not call - is not part of its model)
    : ~ ( Vec b ) reach ( vec_new [b] )
    : ~ i k 0
    ~ < k nf { ( vec_push [b] reach F ) = k + k 1 }
    ( vec_put [b] reach mi T )
    : ~ b grew T
    ~ grew {
        = grew F
        = k 0
        ~ < k nf {
            ? ( vec_at [b] reach k ) {
                : ( Vec String ) cs ( __fm_calls ( vec_at [CoreFn] . ir fns k ) )
                : ~ i q 0
                ~ < q ( vec_len [String] cs ) {
                    : i ci ( __fm_fidx ir ( string_data ( vec_at [String] cs q ) ) )
                    ? & >= ci 0 ! ( vec_at [b] reach ci ) { ( vec_put [b] reach ci T ) = grew T } {}
                    = q + q 1
                }
            } {}
            = k + k 1
        }
    }
    // the models in callee-first order; a call of a function not yet
    // written (recursion) is not modelled
    : ( Vec b ) done ( vec_new [b] )
    = k 0
    ~ < k nf { ( vec_push [b] done ! ( vec_at [b] reach k ) ) = k + k 1 }
    : ~ String model ( string_new )
    : ~ i left 0
    = k 0
    ~ < k nf { ? ( vec_at [b] reach k ) { = left + left 1 } {} = k + k 1 }
    : ~ b moved T
    ~ & > left 0 moved {
        = moved F
        = k 0
        ~ < k nf {
            ? ! ( vec_at [b] done k ) {
                : ( Vec String ) cs ( __fm_calls ( vec_at [CoreFn] . ir fns k ) )
                : ~ b ready T
                : ~ i q 0
                ~ < q ( vec_len [String] cs ) {
                    : i ci ( __fm_fidx ir ( string_data ( vec_at [String] cs q ) ) )
                    ? & >= ci 0 ! ( vec_at [b] done ci ) { = ready F } {}
                    = q + q 1
                }
                ? ready {
                    : i _r \ ( __fm_fn ir k model )
                    ( vec_put [b] done k T )
                    = left - left 1
                    = moved T
                } {}
            } {}
            = k + k 1
        }
    }
    ? > left 0 { ^ @ !String String { F ( string_from `recursion (a function that calls itself, or calls back)` ) } } {}
    // (VP holds the program's own functions: a library function's body is
    // none of them, the library's calls are its constructs)
    = k 0
    ~ < k nf {
        ? & ( vec_at [b] reach k ) ( string_starts_with . ( vec_at [CoreFn] . ir fns k ) file `stdlib/` ) {
            ^ @ !String String { F ( __fm_err `a call of the library's ` ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) ) }
        } {}
        = k + k 1
    }
    : String un ( __fm_vp_unrun head )
    ? > ( string_len un ) 0 { ^ @ !String String { F ( __fm_err `a construct the value layer does not run: .` ( string_data un ) ) } } {}
    : String out ( string_from head )
    ( string_push_str out `set_option maxRecDepth 100000\n\n/-! Generated by nurl-cert fmodel (AGORA-1022): the model of each function, and the kernel's\n    check that the run of VP - the program whose erasure is the certificate's P - is it. -/\n\n` )
    ? eqs { ( string_push_str out ( string_data ( __fm_split ) ) ) } {}
    ( string_push_str out `namespace Prog\n\n` )
    ( string_push_str out ( string_data model ) )
    : String rt \ ( __fm_ity ( string_data . ( vec_at [CoreFn] . ir fns mi ) ret ) )
    ( string_push_str out `/-- **The model is the program's**: the run of main by F.run (whose runs are A2's,\n    F.run_agree; F.runO_fst) ends as Model.main says, with what it printed. -/\ntheorem model_main_eq :\n    F.retO (F.runO VP ` )
    ( string_push_int out FM_FUEL ) ( string_push_str out ` F.entryStore [] (F.callEntry ` ) ( string_push_int out ( __fm_vpix ir mi ) ) ( string_push_str out ` ` )
    ( string_push_str out ( string_data rt ) ) ( string_push_str out `)) ` ) ( string_push_str out ( string_data rt ) )
    ( string_push_str out ` 0 = some Model.«main».go := by\n  decide +kernel\n\n` )
    // (a bundle's Model.lean states the program's model only: its
    // equations need Lean's elaborator, which the bundle does not import)
    ? ! eqs {
        ( string_push_str out `end Prog\n` )
        ^ @ !String String { T out }
    } {}
    // each function main reaches that runs no loop, and calls only such
    // functions, has its equation for every argument of its types
    : ~ ( Vec b ) elig ( vec_new [b] )
    = k 0
    ~ < k nf {
        : CoreFn f0 ( vec_at [CoreFn] . ir fns k )
        ( vec_push [b] elig & & ( vec_at [b] reach k ) != k mi ! ( __fm_hasloop f0 ) )
        = k + k 1
    }
    : ~ i round 0
    ~ < round nf {
        = k 0
        ~ < k nf {
            ? ( vec_at [b] elig k ) {
                : ( Vec String ) cs ( __fm_calls ( vec_at [CoreFn] . ir fns k ) )
                : ~ i q 0
                ~ < q ( vec_len [String] cs ) {
                    : i ci ( __fm_fidx ir ( string_data ( vec_at [String] cs q ) ) )
                    ? & >= ci 0 ! ( vec_at [b] elig ci ) { ( vec_put [b] elig k F ) } {}
                    = q + q 1
                }
            } {}
            = k + k 1
        }
        = round + round 1
    }
    : String ss ( __fm_simpset ir reach )
    = k 0
    ~ < k nf {
        ? ( vec_at [b] elig k ) {
            : String eq \ ( __fm_equation ir k ( string_data ss ) )
            ( string_push_str out ( string_data eq ) )
        } {}
        = k + k 1
    }
    ( string_push_str out `end Prog\n` )
    ^ @ !String String { T out }
}

// A bundle's Model.lean (AGORA-1022): of the values IR `text`, P and the
// checker's verdict on it, VP and vp_erase, the model and model_main_eq.
@ fmodel_bundle s text → !String String {
    : CoreIR ir \ ( core_read text )
    : String head \ ( fm_vterm_text text 2 )
    ^ ( fmodel_gen ir ( string_data head ) F )
}
