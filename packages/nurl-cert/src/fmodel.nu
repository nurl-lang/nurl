// fmodel.nu — a program's functional model, generated from its
// value-carrying core IR (`nurlc --emit-core=values`; AGORA-1022, part 3).
//
// For the integer subset (numbers of every width, `if`, loops with `break`
// and `continue`, early returns, calls of the program's functions that do
// not recurse) it writes one Lean file:
//
//   def fn_<k> : F.VFn            the deep term of function k (formal/F)
//   def VP : F.VProg              the program, run by `F.run`
//   def Model.<f> … : Except F.Panic Nat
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

// The fuel the theorems give the run, and the bound of a model's loops.
: i FM_FUEL 200000
: i FM_LOOP 50000

// A generator's view of one function: the F variable of each IR variable
// (by its position in `vids`), the next fresh one, the parameter count.
: FFn {
    ( Vec i ) fmap
    i next
    i np
}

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

// The F variable of IR operand `w`.
@ __fm_fv CoreFn fn FFn g s w → !i String {
    : i p ( __fm_pos fn w )
    ? < p 0 { ^ @ !i String { F ( __fm_err `an operand that is no variable: ` w ) } } {}
    ^ @ !i String { T ( vec_at [i] . g fmap p ) }
}

// The model's name of IR operand `w` (`v<id>`).
@ __fm_mv s w → !String String {
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 118 { ^ @ !String String { T ( string_from w ) } } {}
    ^ @ !String String { F ( __fm_err `an operand that is no variable: ` w ) }
}

// `(.var T x)` for operand `w`.
@ __fm_vexpr CoreFn fn FFn g s w → !String String {
    : i p ( __fm_pos fn w )
    ? < p 0 { ^ @ !String String { F ( __fm_err `an operand that is no variable: ` w ) } } {}
    : String t \ ( __fm_ity ( __fm_postype fn p ) )
    : String r ( string_from `(.var ` )
    ( string_push_str r ( string_data t ) )
    ( string_push_str r ` ` )
    ( string_push_int r ( vec_at [i] . g fmap p ) )
    ( string_push_str r `)` )
    ^ @ !String String { T r }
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

// The deep right-hand side of statement `k` from word `j` (`use`, a
// constant, a computation): an F.VRhs.
@ __fm_drhs CoreFn fn FFn g i k i j → !String String {
    : s kind ( _ix_w fn k j )
    ? != 0 ( nurl_str_eq kind `use` ) {
        : String e \ ( __fm_vexpr fn g ( _ix_w fn k + j 1 ) )
        : String r ( string_from `(.expr ` )
        ( string_push_str r ( string_data e ) ) ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    ? != 0 ( nurl_str_eq kind `scalar` ) {
        ? == 0 ( core_nvwords fn k ) { ^ @ !String String { F ( string_from `a computation the IR does not name` ) } } {}
        : s op ( core_vword fn k 0 )
        : i n ?? ( _ix_num ( _ix_w fn k + j 1 ) 0 ) { T x → x F _ → -1 }
        ? != 0 ( nurl_str_eq op `const` ) {
            : s cty ( core_vword fn k 1 )
            : String t \ ( __fm_ity cty )
            : i v ?? ( _ix_num ( core_vword fn k 2 ) 0 ) { T x → x F _ → { ^ @ !String String { F ( string_from `a constant that is no integer` ) } } }
            : String r ( string_from `(.expr (.lit ` )
            ( string_push_str r ( string_data t ) ) ( string_push_str r ` ` )
            ( string_push_str r ( string_data ( __fm_canon v ( _ix_width cty ) ) ) ) ( string_push_str r `))` )
            ^ @ !String String { T r }
        } {}
        : s w1 ( _ix_w fn k + j 2 )
        : i p1 ( __fm_pos fn w1 )
        ? < p1 0 { ^ @ !String String { F ( __fm_err `an operand that is no variable: ` w1 ) } } {}
        : String ot \ ( __fm_ity ( __fm_postype fn p1 ) )
        : String a \ ( __fm_vexpr fn g w1 )
        ? == n 2 {
            : s bo ( __fm_bin op )
            ? == 0 ( nurl_str_len bo ) { ^ @ !String String { F ( __fm_err `an operator the model does not have: ` op ) } } {}
            : String b \ ( __fm_vexpr fn g ( _ix_w fn k + j 3 ) )
            : String r ( string_from `(.expr (.bin ` )
            ( string_push_str r bo ) ( string_push_str r ` ` ) ( string_push_str r ( string_data ot ) ) ( string_push_str r ` ` )
            ( string_push_str r ( string_data a ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data b ) ) ( string_push_str r `))` )
            ^ @ !String String { T r }
        } {}
        ? == n 1 {
            : String uo \ ( __fm_un op ( core_vword fn k 1 ) )
            : String r ( string_from `(.expr (.un ` )
            ( string_push_str r ( string_data uo ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data ot ) ) ( string_push_str r ` ` )
            ( string_push_str r ( string_data a ) ) ( string_push_str r `))` )
            ^ @ !String String { T r }
        } {}
        ^ @ !String String { F ( string_from `a computation of this many operands` ) }
    } {}
    ^ @ !String String { F ( __fm_err `a right-hand side the model does not have: ` kind ) }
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

// The call `call f n args` from word `j` of statement `k`: the callee's
// index and the F variables of its arguments, `[a, b]`.
@ __fm_call CoreIR ir CoreFn fn FFn g i k i j → !String String {
    : s callee ( _ix_w fn k + j 1 )
    : i fi ( __fm_fidx ir callee )
    ? < fi 0 { ^ @ !String String { F ( __fm_err `a call of a function the model has no model of: ` callee ) } } {}
    : i n ?? ( _ix_num ( _ix_w fn k + j 2 ) 0 ) { T x → x F _ → -1 }
    : String r ( string_new )
    ( string_push_int r fi )
    ( string_push_str r ` [` )
    : ~ i a 0
    ~ < a n {
        : i x \ ( __fm_fv fn g ( _ix_w fn k + + j 3 a ) )
        ? > a 0 { ( string_push_str r `, ` ) } {}
        ( string_push_int r x )
        = a + a 1
    }
    ( string_push_str r `]` )
    ^ @ !String String { T r }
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
// They are the deep term's own statements (F.VRhs.new / elem / pop,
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

// The print of statement k (`eval call <printer> 1 <x>`): its deep
// statement (`.out …` / `.text …`), or its model's line (`deep` F).
@ __fm_print CoreFn fn FFn g i k b deep → !String String {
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
            : String r ( string_from ? deep `(.text (` `F.printText (` )
            ( string_push_str r ( string_data bs ) )
            ? nl { ( string_push_str r ` ++ [10]` ) } {}
            ( string_push_str r ? deep `))` `)` )
            ^ @ !String String { T r }
        } {}
        = num ( __fm_strint fn x )
        ? == 0 ( nurl_str_len num ) { ^ @ !String String { F ( string_from `a text printed that is no literal and no number's` ) } } {}
    } {}
    ? deep {
        : String e \ ( __fm_vexpr fn g num )
        : String r ( string_from `(.out ` ) ( string_push_str r ( string_data e ) ) ( string_push_str r ? nl ` true)` ` false)` )
        ^ @ !String String { T r }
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

// The F variable of the let of statement k (`let <id> …`).
@ __fm_letv CoreFn fn FFn g i k → !i String {
    : i id ?? ( _ix_num ( _ix_w fn k 1 ) 0 ) { T x → x F _ → -1 }
    : i p ( core_var_pos fn id )
    ? < p 0 { ^ @ !i String { F ( string_from `a let of no variable` ) } } {}
    ^ @ !i String { T ( vec_at [i] . g fmap p ) }
}

// The deep statements [a, z) of `fn`, followed by `tail`; `dd` blocks
// between them and the function's own block.
@ __fm_deep CoreIR ir CoreFn fn IBlocks bl inout FFn g i a i z i dd String tail → !String String {
    ? >= a z { ^ @ !String String { T tail } } {}
    : s w ( _ix_w fn a 0 )
    ? | | | != 0 ( nurl_str_eq w `line` ) != 0 ( nurl_str_eq w `drop` ) != 0 ( nurl_str_eq w `nop` ) == 0 ( nurl_str_len w ) {
        ^ ( __fm_deep ir fn bl g + a 1 z dd tail )
    } {}
    ? != 0 ( nurl_str_eq w `scope` ) {
        : i e ( vec_at [i] . bl endof a )
        : String rest \ ( __fm_deep ir fn bl g + e 1 z dd tail )
        : String inner \ ( __fm_deep ir fn bl g + a 1 e dd ( string_from `.skip` ) )
        : String r ( string_from `(.seq ` ) ( string_push_str r ( string_data inner ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    // (a `void` temporary, an `if` used as a statement, holds nothing)
    ? & ( _ix_is fn a 0 `let` ) & ( _ix_is fn a 2 `none` ) ( __fm_isvoid fn a ) { ^ ( __fm_deep ir fn bl g + a 1 z dd tail ) } {}
    // (`nurl_str_int`'s text is the number printed, where it is printed)
    ? & & ( _ix_is fn a 0 `let` ) ( _ix_is fn a 2 `call` ) ( _ix_is fn a 3 `nurl_str_int` ) {
        ^ ( __fm_deep ir fn bl g + a 1 z dd tail )
    } {}
    ? != 0 ( nurl_str_eq w `let` ) {
        : i x \ ( __fm_letv fn g a )
        : String rest \ ( __fm_deep ir fn bl g + a 1 z dd tail )
        : i vo ? ( _ix_is fn a 2 `call` ) ( __fm_vecop ( _ix_w fn a 3 ) ) 0
        ? | | == vo 1 == vo 3 | == vo 4 == vo 5 {
            : ~ String rh ( string_new )
            ? == vo 1 { = rh ( string_from `(.new .int)` ) } {}
            ? == vo 3 {
                : i y \ ( __fm_fv fn g ( _ix_w fn a 5 ) )
                = rh ( string_from `(.expr (.len ` )
                ( string_push_int rh y )
                ( string_push_str rh `))` )
            } {}
            ? == vo 4 {
                : i y \ ( __fm_fv fn g ( _ix_w fn a 5 ) )
                : String ie \ ( __fm_vexpr fn g ( _ix_w fn a 6 ) )
                = rh ( string_from `(.elem ` )
                ( string_push_int rh y ) ( string_push_str rh ` ` ) ( string_push_str rh ( string_data ie ) ) ( string_push_str rh `)` )
            } {}
            ? == vo 5 {
                : i y \ ( __fm_fv fn g ( _ix_w fn a 5 ) )
                = rh ( string_from `(.pop ` )
                ( string_push_int rh y ) ( string_push_str rh `)` )
            } {}
            : String r ( string_from `(.letv ` ) ( string_push_int r x ) ( string_push_str r ` ` ) ( string_push_str r ( string_data rh ) )
            ( string_push_str r ` ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
            ^ @ !String String { T r }
        } {}
        ? != 0 vo { ^ @ !String String { F ( __fm_err `a Vec operation that gives no value, bound: ` ( _ix_w fn a 3 ) ) } } {}
        // (a Vec handed on whole moves: A2's `.var`; handed from a named
        // binding to a `: ~` one it is a cursor, a second name of the same
        // Vec, which a model of values does not have)
        ? & ( _ix_is fn a 2 `use` ) ( __fm_isvecv fn ( _ix_w fn a 3 ) ) {
            ? & ( __fm_named fn ( _ix_w fn a 3 ) ) ( __fm_letmut fn a ) { ^ @ !String String { F ( string_from `a cursor (a second name of a Vec)` ) } } {}
            : i y \ ( __fm_fv fn g ( _ix_w fn a 3 ) )
            : String r ( string_from `(.letv ` ) ( string_push_int r x ) ( string_push_str r ` (.var ` ) ( string_push_int r y )
            ( string_push_str r `) ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
            ^ @ !String String { T r }
        } {}
        ? ( _ix_is fn a 2 `call` ) {
            : String c \ ( __fm_call ir fn g a 2 )
            : String r ( string_from `(.letcall ` ) ( string_push_int r x ) ( string_push_str r ` ` ) ( string_push_str r ( string_data c ) )
            ( string_push_str r ` ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
            ^ @ !String String { T r }
        } {}
        : ~ String rh ( string_new )
        ? ( _ix_is fn a 2 `none` ) {
            : i id ?? ( _ix_num ( _ix_w fn a 1 ) 0 ) { T q → q F _ → -1 }
            : String t \ ( __fm_ity ( __fm_postype fn ( core_var_pos fn id ) ) )
            = rh ( string_from `(.expr (.lit ` ) ( string_push_str rh ( string_data t ) ) ( string_push_str rh ` 0))` )
        } { = rh \ ( __fm_drhs fn g a 2 ) }
        : String r ( string_from `(.letv ` ) ( string_push_int r x ) ( string_push_str r ` ` ) ( string_push_str r ( string_data rh ) )
        ( string_push_str r ` ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    // (an assignment of a `void` join, an `else if` chain's, holds nothing)
    ? & ( _ix_is fn a 0 `assign` ) ( __fm_voidop fn ( _ix_w fn a 1 ) ) { ^ ( __fm_deep ir fn bl g + a 1 z dd tail ) } {}
    ? != 0 ( nurl_str_eq w `assign` ) {
        : i x \ ( __fm_fv fn g ( _ix_w fn a 1 ) )
        : String rh \ ( __fm_drhs fn g a 2 )
        : String rest \ ( __fm_deep ir fn bl g + a 1 z dd tail )
        : String r ( string_from `(.seq (.assign ` ) ( string_push_int r x ) ( string_push_str r ` ` ) ( string_push_str r ( string_data rh ) )
        ( string_push_str r `) ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    ? & & ( _ix_is fn a 0 `eval` ) ( _ix_is fn a 1 `call` ) == 2 ( __fm_vecop ( _ix_w fn a 2 ) ) {
        : i x \ ( __fm_fv fn g ( _ix_w fn a 4 ) )
        : i y \ ( __fm_fv fn g ( _ix_w fn a 5 ) )
        : String rest \ ( __fm_deep ir fn bl g + a 1 z dd tail )
        : String r ( string_from `(.seq (.push ` ) ( string_push_int r x ) ( string_push_str r ` ` ) ( string_push_int r y )
        ( string_push_str r `) ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    ? & & ( _ix_is fn a 0 `eval` ) ( _ix_is fn a 1 `call` ) != 0 ( __fm_printop ( _ix_w fn a 2 ) ) {
        : String pr \ ( __fm_print fn g a T )
        : String rest \ ( __fm_deep ir fn bl g + a 1 z dd tail )
        : String r ( string_from `(.seq ` ) ( string_push_str r ( string_data pr ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    // (vec_free: the binding's scope ends the Vec in the deep term, as A2's
    // scope end does, `F.dropAlloc`; the model's array is a value)
    ? & & ( _ix_is fn a 0 `eval` ) ( _ix_is fn a 1 `call` ) == 6 ( __fm_vecop ( _ix_w fn a 2 ) ) {
        ^ ( __fm_deep ir fn bl g + a 1 z dd tail )
    } {}
    ? & ( _ix_is fn a 0 `eval` ) ( _ix_is fn a 1 `call` ) {
        : i x . g next
        = . g next + . g next 1
        : String c \ ( __fm_call ir fn g a 1 )
        : String rest \ ( __fm_deep ir fn bl g + a 1 z dd tail )
        : String r ( string_from `(.letcall ` ) ( string_push_int r x ) ( string_push_str r ` ` ) ( string_push_str r ( string_data c ) )
        ( string_push_str r ` ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    ? != 0 ( nurl_str_eq w `if` ) {
        : i e ( vec_at [i] . bl endof a )
        : i m ( vec_at [i] . bl midof a )
        : String c \ ( __fm_vexpr fn g ( _ix_w fn a 1 ) )
        : String th \ ( __fm_deep ir fn bl g + a 1 ? < m 0 e m dd ( string_from `.skip` ) )
        : ~ String el ( string_from `.skip` )
        ? >= m 0 { = el \ ( __fm_deep ir fn bl g + m 1 e dd ( string_from `.skip` ) ) } {}
        : String rest \ ( __fm_deep ir fn bl g + e 1 z dd tail )
        : String r ( string_from `(.seq (.ite ` ) ( string_push_str r ( string_data c ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data th ) )
        ( string_push_str r ` ` ) ( string_push_str r ( string_data el ) ) ( string_push_str r `) ` ) ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    ? != 0 ( nurl_str_eq w `loop` ) {
        : i e ( vec_at [i] . bl endof a )
        : i m ( vec_at [i] . bl midof a )
        : String c \ ( __fm_vexpr fn g ( _ix_w fn m 1 ) )
        : String body \ ( __fm_deep ir fn bl g + m 1 e + dd 2 ( string_from `.skip` ) )
        : String test ( string_from `(.ite ` ) ( string_push_str test ( string_data c ) ) ( string_push_str test ` (.block ` )
        ( string_push_str test ( string_data body ) ) ( string_push_str test `) (.exit 0))` )
        : String cond \ ( __fm_deep ir fn bl g + a 1 m + dd 1 test )
        : String rest \ ( __fm_deep ir fn bl g + e 1 z dd tail )
        : String r ( string_from `(.seq (.block (.loop ` ) ( string_push_str r ( string_data cond ) ) ( string_push_str r `)) ` )
        ( string_push_str r ( string_data rest ) ) ( string_push_str r `)` )
        ^ @ !String String { T r }
    } {}
    ? != 0 ( nurl_str_eq w `ret` ) {
        : s o ( _ix_w fn a 1 )
        : String r ( string_from `(.seq ` )
        ? != 0 ( nurl_str_eq o `-` ) { ( string_push_str r `.skip` ) } {
            : String e \ ( __fm_vexpr fn g o )
            ( string_push_str r `(.assign ` ) ( string_push_int r . g np ) ( string_push_str r ` (.expr ` ) ( string_push_str r ( string_data e ) ) ( string_push_str r `))` )
        }
        ( string_push_str r ` (.exit ` ) ( string_push_int r - dd 1 ) ( string_push_str r `))` )
        ^ @ !String String { T r }
    } {}
    ? != 0 ( nurl_str_eq w `break` ) { ^ @ !String String { T ( string_from `(.exit 1)` ) } } {}
    ? != 0 ( nurl_str_eq w `continue` ) { ^ @ !String String { T ( string_from `(.exit 0)` ) } } {}
    ^ @ !String String { F ( __fm_err `a statement the model does not have: ` w ) }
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
            : String pr \ ( __fm_print fn @ FFn { ( vec_new [i] ) 0 0 } k F )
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

// One function's deep term and model, appended to `deep` and `model`.
@ __fm_fn CoreIR ir i fi inout String deep inout String model → !i String {
    : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
    : IBlocks bl ( _ix_blocks fn )
    // (a function of no value returns 0 in the model; any other result must
    // be a number)
    ? == 0 ( nurl_str_eq ( string_data . fn ret ) `void` ) { : String _rt \ ( __fm_ity ( string_data . fn ret ) ) } {}
    // F variables: the parameters first, in the order of their `v` lines,
    // then the result's slot, then every other variable
    : ~ FFn g @ FFn { ( vec_new [i] ) 0 . fn np }
    : i nv ( vec_len [i] . fn vids )
    : ~ i k 0
    ~ < k nv { ( vec_push [i] . g fmap -1 ) = k + k 1 }
    : ~ i pa 0
    : String sig ( string_new )
    : String pdecl ( string_new )
    = k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? == . cv kind 0 {
            ? != 0 & . cv flags 6 { ^ @ !i String { F ( string_from `an inout or sink parameter` ) } } {}
            : String pt \ ( __fm_ity ( string_data . cv ty ) )
            ( vec_put [i] . g fmap ( core_var_pos fn . cv id ) pa )
            ? > pa 0 { ( string_push_str pdecl `, ` ) } {}
            ( string_push_str pdecl `(.inp, .int)` )
            ( string_push_str sig ` (v` ) ( string_push_int sig . cv id ) ( string_push_str sig ` : Nat)` )
            = pa + pa 1
        } {}
        = k + k 1
    }
    ? != pa . fn np { ^ @ !i String { F ( string_from `parameters the IR does not list` ) } } {}
    = . g next + pa 1
    = k 0
    ~ < k nv {
        ? < ( vec_at [i] . g fmap k ) 0 { ( vec_put [i] . g fmap k . g next ) = . g next + . g next 1 } {}
        = k + k 1
    }
    : String body0 \ ( __fm_deep ir fn bl g 0 ( _ix_nst fn ) 1 ( string_from `.skip` ) )
    // (a function of no value: its result slot holds a 0, which the call
    // hands its caller as A2's call does, `assign x (.var r)`)
    : ~ String body ( string_new )
    ? != 0 ( nurl_str_eq ( string_data . fn ret ) `void` ) {
        = body ( string_from `(.seq (.assign ` )
        ( string_push_int body . g np ) ( string_push_str body ` (.expr (.lit ⟨64, true⟩ 0))) ` ) ( string_push_str body ( string_data body0 ) ) ( string_push_str body `)` )
    } { = body body0 }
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
    ( string_push_str deep `def fn_` ) ( string_push_int deep fi ) ( string_push_str deep ` : F.VFn :=\n  ⟨[` )
    ( string_push_str deep ( string_data pdecl ) ) ( string_push_str deep `], .int, false, [], [], [],\n   (.block ` )
    ( string_push_str deep ( string_data body ) ) ( string_push_str deep `), ` ) ( string_push_int deep . g next ) ( string_push_str deep `⟩\n\n` )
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
    : String r ( string_from `Nat.mod_lt, F.runO, F.run, VP, F.M.go, F.op2, F.op1, F.retO, F.printInt, F.printText, F.vget, F.vlast, callStmtV, wrapParamsV, VStmt.rename, VRhs.rename, VExpr.rename, bindParams, lendSlot, callRen, Mem.set, upd, emptyMem, VRhs.eval, VExpr.eval, readInt, BinOp.run, UnOp.run, closeScope, closeRbind, closeFrozen, closeBlock, dropAt, dropAlloc, Mem.remove, inoutArgs, VStmt.erase, VExpr.checks, BinOp.checked, F.ofBool, VExpr.ty, BinOp.resTy, UnOp.resTy, BinOp.isCmp, VRhs.checks, F.guard, F.Val.flat` )
    : ~ i k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        ? ( vec_at [b] reach k ) {
            ( string_push_str r `, fn_` ) ( string_push_int r k )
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
    ( string_push_str r ` ⟨false, some (.int 0)⟩) [] (.letcall ` ) ( string_push_int r + np 1 ) ( string_push_str r ` ` ) ( string_push_int r fi ) ( string_push_str r ` [` )
    = k 0
    ~ < k np { ? > k 0 { ( string_push_str r `, ` ) } {} ( string_push_int r k ) = k + k 1 }
    ( string_push_str r `] (.assign ` ) ( string_push_int r np ) ( string_push_str r ` (.expr (.var ` ) ( string_push_str r ( string_data rt ) ) ( string_push_str r ` ` ) ( string_push_int r + np 1 )
    ( string_push_str r `))))) ` ) ( string_push_str r ( string_data rt ) ) ( string_push_str r ` ` ) ( string_push_int r np )
    ( string_push_str r `\n      = some (Model.«` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `»` ) ( string_push_str r ( string_data args ) ) ( string_push_str r `).go := by\n  simp [` )
    ( string_push_str r ( string_data hnames ) ) ( string_push_str r ss ) ( string_push_str r `]\n  repeat' (first | rfl | (split_cmp <;> simp [*, ` )
    ( string_push_str r ( string_data hnames ) ) ( string_push_str r ss ) ( string_push_str r `]))\n\n` )
    ^ @ !String String { T r }
}

// The model file of a values IR, or why there is none.
@ fmodel_gen CoreIR ir → !String String {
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
    : ~ String deep ( string_new )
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
                    : i _r \ ( __fm_fn ir k deep model )
                    ( vec_put [b] done k T )
                    = left - left 1
                    = moved T
                } {}
            } {}
            = k + k 1
        }
    }
    ? > left 0 { ^ @ !String String { F ( string_from `recursion (a function that calls itself, or calls back)` ) } } {}
    : String out ( string_from `import F\nimport Lean\nopen A2 F\n\nset_option maxRecDepth 100000\n\n/-! Generated by nurl-cert fmodel (AGORA-1022): the deep term of each function, its model,\n    and the kernel's check that they agree. -/\n\n` )
    ( string_push_str out ( string_data ( __fm_split ) ) )
    ( string_push_str out `namespace Prog\n\n` )
    ( string_push_str out ( string_data deep ) )
    // (the deep term names a function by its index in the IR; one main
    // does not reach is the empty function there, never run)
    ( string_push_str out `def VP : F.VProg := [` )
    = k 0
    ~ < k nf {
        ? > k 0 { ( string_push_str out `, ` ) } {}
        ? ( vec_at [b] reach k ) { ( string_push_str out `fn_` ) ( string_push_int out k ) } { ( string_push_str out `⟨[], .int, false, [], [], [], .panic, 0⟩` ) }
        = k + k 1
    }
    ( string_push_str out `]\n\n` )
    ( string_push_str out ( string_data model ) )
    : String rt \ ( __fm_ity ( string_data . ( vec_at [CoreFn] . ir fns mi ) ret ) )
    ( string_push_str out `/-- **The model is the program's**: the run of main by F.run (whose runs are A2's,\n    F.run_agree; F.runO_fst) ends as Model.main says, with what it printed. -/\ntheorem model_main_eq :\n    F.retO (F.runO VP ` )
    ( string_push_int out FM_FUEL ) ( string_push_str out ` F.entryStore [] (F.callEntry ` ) ( string_push_int out mi ) ( string_push_str out ` ` )
    ( string_push_str out ( string_data rt ) ) ( string_push_str out `)) ` ) ( string_push_str out ( string_data rt ) )
    ( string_push_str out ` 0 = some Model.«main».go := by\n  decide +kernel\n\n` )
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
