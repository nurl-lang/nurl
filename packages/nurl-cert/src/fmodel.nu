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

// The fuel model_main_eq gives the run.
: i FM_FUEL 200000
// A model's loop goes round at most this often: more than any run's fuel
// (the equations are of runs within 2^63 steps), and a numeral costs the
// kernel nothing.
: s FM_BOUND `18446744073709551616`
// (an equation's step through the function's own call)
: i FM_SELF -1000000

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

// A constant's canonical number: literal `v` (decimal, `-` for a negative
// one) of a type of width `w`, from its digits (the least i64's magnitude
// is past `i`), or why it is no number.
@ __fm_canon s v i w → !String String {
    : ( Slice u ) t ( slice_of_str v )
    : i n ( slice_len [u] t )
    : b neg & > n 0 == ( slice_byte t 0 ) 45
    : i a ? neg 1 0
    ? >= a n { ^ @ !String String { F ( __fm_err `a constant that is no number: ` v ) } } {}
    : ~ i k a
    ~ < k n {
        : i c ( slice_byte t k )
        ? | < c 48 > c 57 { ^ @ !String String { F ( __fm_err `a constant that is no number: ` v ) } } {}
        = k + k 1
    }
    : String r ( string_new )
    ? ! neg { ( string_push_str r v ) ^ @ !String String { T r } } {}
    // 2^w + v, written as Lean arithmetic (2^64 is past `i`)
    ( string_push_str r `(2 ^ ` )
    ( string_push_int r w )
    ( string_push_str r ` - ` )
    ( string_push_str r ( string_data ( string_substr ( string_from v ) 1 - n 1 ) ) )
    ( string_push_str r `)` )
    ^ @ !String String { T r }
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

// The model's type of IR type `ty`, or `` for one the model does not have:
// a number is `Nat`; a `Vec` of numbers `Array Nat`; an option `{ i1, T }`
// is `Option` of T's; a struct `%Name` is the structure `Ty.«Name»`
// (fmodel_gen writes it, and refuses one whose fields the model does not
// have).
@ __fm_mtyname s ty → String {
    ? != 0 ( _ix_width ty ) { ^ ( string_from `Nat` ) } {}
    : String t ( string_from ty )
    : i n ( string_len t )
    ? & ( string_starts_with t `{ i1, ` ) ( string_ends_with t ` }` ) {
        : String inner ( string_substr t 6 - n 8 )
        : String it ( __fm_mtyname ( string_data inner ) )
        ? == 0 ( string_len it ) { ^ ( string_new ) } {}
        : String r ( string_from `(Option ` ) ( string_push_str r ( string_data it ) ) ( string_push_str r `)` )
        ^ r
    } {}
    // (AGORA-1117: a string, raw or owned, is its bytes)
    ? | != 0 ( nurl_str_eq ( string_data t ) `i8*` ) != 0 ( nurl_str_eq ( string_data t ) `%String` ) { ^ ( string_from `(List Nat)` ) } {}
    ? ( string_starts_with t `%Vec__` ) {
        : String el ( string_substr t 6 - n 6 )
        ? != 0 ( _ix_width ( string_data el ) ) { ^ ( string_from `(Array Nat)` ) } {}
        ^ ( string_new )
    } {}
    ? & ( string_starts_with t `%` ) == 0 ( string_contains t ` ` ) {
        : String nm ( string_substr t 1 - n 1 )
        : String r ( string_from `Ty.«` ) ( string_push_str r ( string_data nm ) ) ( string_push_str r `»` )
        ^ r
    } {}
    ^ ( string_new )
}

// The field-type table of the IR's structs (FMCx.ftys).
@ __fm_ftys CoreIR ir → String {
    : String r ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [CoreTy] . ir tys ) {
        : CoreTy ct ( vec_at [CoreTy] . ir tys k )
        : ~ i f 0
        ~ < f ( vec_len [String] . ct fnames ) {
            ( string_push_str r ( string_data . ct name ) ) ( string_push_str r `/` ) ( string_push_str r ( string_data ( vec_at [String] . ct fnames f ) ) )
            ( string_push_str r `\t` ) ( string_push_str r ( string_data ( vec_at [String] . ct ftys f ) ) ) ( string_push_str r `\n` )
            = f + f 1
        }
        = k + k 1
    }
    ^ r
}

// The IR type of place `w` (`vN`, or `vN/f/…` through its structs), or ``.
@ __fm_placety CoreFn fn s w FMCx cx → String {
    : String t ( string_from w )
    : i sl ( nurl_str_find ( string_data t ) `/` )
    : String base ? < sl 0 ( string_clone t ) ( string_substr t 0 sl )
    : i p ( __fm_pos fn ( string_data base ) )
    ? < p 0 { ^ ( string_new ) } {}
    : ~ String ty ( string_from ( __fm_postype fn p ) )
    ? < sl 0 { ^ ty } {}
    : String path ( string_substr t + sl 1 - - ( string_len t ) sl 1 )
    : ( Vec String ) fs ( string_split path `/` )
    : ~ i q 0
    ~ < q ( vec_len [String] fs ) {
        : String key ( string_clone ty ) ( string_push_str key `/` ) ( string_push_str key ( string_data ( vec_at [String] fs q ) ) ) ( string_push_str key `\t` )
        : i at ( nurl_str_find ( string_data . cx ftys ) ( string_data key ) )
        ? | < at 0 & > at 0 != ( string_get . cx ftys - at 1 ) 10 { ^ ( string_new ) } {}
        : i st + at ( string_len key )
        : String rest ( string_substr . cx ftys st - ( string_len . cx ftys ) st )
        : i nl ( nurl_str_find ( string_data rest ) `\n` )
        = ty ( string_substr rest 0 ? < nl 0 ( string_len rest ) nl )
        = q + q 1
    }
    ^ ty
}

// The model's term of place `w`: `vN`, or `vN.«f».«g»` for `vN/f/g`.
@ __fm_place s w → String {
    : String t ( string_from w )
    : i sl ( nurl_str_find ( string_data t ) `/` )
    ? < sl 0 { ^ t } {}
    : String r ( string_substr t 0 sl )
    : String path ( string_substr t + sl 1 - - ( string_len t ) sl 1 )
    : ( Vec String ) fs ( string_split path `/` )
    : ~ i q 0
    ~ < q ( vec_len [String] fs ) { ( string_push_str r `.«` ) ( string_push_str r ( string_data ( vec_at [String] fs q ) ) ) ( string_push_str r `»` ) = q + q 1 }
    ^ r
}

// The model's right-hand side of statement `k` from word `j`: `:= <term>`
// or `← <term>`.
@ __fm_mrhs CoreFn fn i k i j FMCx cx → !String String {
    : s kind ( _ix_w fn k j )
    ? != 0 ( nurl_str_eq kind `use` ) {
        : String v \ ( __fm_mv ( _ix_w fn k + j 1 ) )
        : String r ( string_from `:= ` ) ( string_push_str r ( string_data ( __fm_place ( string_data v ) ) ) )
        ^ @ !String String { T r }
    } {}
    ? != 0 ( nurl_str_eq kind `scalar` ) {
        : s op ( core_vword fn k 0 )
        : i n ?? ( _ix_num ( _ix_w fn k + j 1 ) 0 ) { T x → x F _ → -1 }
        ? != 0 ( nurl_str_eq op `const` ) {
            : s cty ( core_vword fn k 1 )
            : String cv \ ( __fm_canon ( core_vword fn k 2 ) ( _ix_width cty ) )
            : String r ( string_from `: Nat := ` )
            ( string_push_str r ( string_data cv ) )
            ^ @ !String String { T r }
        } {}
        : s w1 ( _ix_w fn k + j 2 )
        // (an operand is a variable, or a field read through its struct)
        : String t1 ( __fm_placety fn w1 cx )
        ? == 0 ( string_len t1 ) { ^ @ !String String { F ( __fm_err `an operand that is no variable: ` w1 ) } } {}
        : String ot \ ( __fm_ity ( string_data t1 ) )
        ? == n 2 {
            : String r ( string_from `← F.op2 ` )
            ( string_push_str r ( __fm_bin op ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data ot ) )
            ( string_push_str r ` ` ) ( string_push_str r ( string_data ( __fm_place w1 ) ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data ( __fm_place ( _ix_w fn k + j 3 ) ) ) )
            ^ @ !String String { T r }
        } {}
        : String uo \ ( __fm_un op ( core_vword fn k 1 ) )
        : String r ( string_from `← F.op1 ` )
        ( string_push_str r ( string_data uo ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data ot ) )
        ( string_push_str r ` ` ) ( string_push_str r ( string_data ( __fm_place w1 ) ) )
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

@ __fm_mcall CoreFn fn i k i j FMCx cx → String {
    : String r ( string_from `Model.«` )
    ( string_push_str r ( _ix_w fn k + j 1 ) )
    ( string_push_str r `»` )
    // (a function that calls itself: its own call one level down, any
    // other's from a depth no run reaches)
    : String key ( string_from ` ` ) ( string_push_str key ( _ix_w fn k + j 1 ) ) ( string_push_str key ` ` )
    ? ( string_contains . cx recs ( string_data key ) ) {
        ( string_push_str r ? != 0 ( nurl_str_eq ( _ix_w fn k + j 1 ) ( string_data . cx fname ) ) ` d` ` 18446744073709551616` )
    } {}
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

// The library's text operation a callee is (AGORA-1117): 1 a join
// (nurl_str_cat, cat3, cat4), 2 nurl_str_len, 3 a copy (string_from,
// nurl_strdup); 0 none. They are the value layer's `VRhs.text` and
// `VExpr.len` (`F.VRhs.eval_sound`), read at the runtime's interface.
@ __fm_strop s callee → i {
    ? | | != 0 ( nurl_str_eq callee `nurl_str_cat` ) != 0 ( nurl_str_eq callee `nurl_str_cat3` ) != 0 ( nurl_str_eq callee `nurl_str_cat4` ) { ^ 1 } {}
    ? != 0 ( nurl_str_eq callee `nurl_str_len` ) { ^ 2 } {}
    ? | != 0 ( nurl_str_eq callee `string_from` ) != 0 ( nurl_str_eq callee `nurl_strdup` ) { ^ 3 } {}
    ^ 0
}

// The bytes of statement k's literal operand j (its values word
// `@j=x<hex>`), as a Lean list, or a refusal.
@ __fm_litop CoreFn fn i k i j → !String String {
    : String pre ( string_from `@` ) ( string_push_int pre j ) ( string_push_str pre `=` )
    : ~ i q 0
    ~ < q ( core_nvwords fn k ) {
        : String vw ( string_from ( core_vword fn k q ) )
        ? ( string_starts_with vw ( string_data pre ) ) {
            : String hx ( string_substr vw ( string_len pre ) - ( string_len vw ) ( string_len pre ) )
            ^ ( __fm_bytes ( string_data hx ) )
        } {}
        = q + q 1
    }
    ^ @ !String String { F ( string_from `a literal whose bytes the values IR does not carry` ) }
}

// The model's term of text operand j of call statement k (word 5 + j): a
// literal's bytes or the string a variable holds.
@ __fm_textop CoreFn fn i k i j → !String String {
    : s op ( _ix_w fn k + 5 j )
    ? != 0 ( nurl_str_eq op `c` ) { ^ ( __fm_litop fn k j ) } {}
    ? ( string_contains ( string_from op ) `/` ) { ^ @ !String String { F ( string_from `a field's text as a piece` ) } } {}
    ^ @ !String String { T ( string_from op ) }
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
// Does `v` hold `x`?
@ __fm_has_i ( Vec i ) v i x → b {
    : ~ i k 0
    ~ < k ( vec_len [i] v ) {
        ? == ( vec_at [i] v k ) x { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Which functions' equations take their store's blocks as premises: those
// whose body binds a literal, and those that call one that does, however
// deep (AGORA-1296). A fixpoint over the call graph: each round marks a
// function any of whose callees is marked, until a round marks none.
@ __fm_blkset CoreIR ir s head → ( Vec b ) {
    : i nf ( vec_len [CoreFn] . ir fns )
    : ( Vec b ) mk ( vec_new [b] )
    : ~ i k 0
    ~ < k nf {
        ( vec_push [b] mk ( __fm_binds_lit head ( __fm_vpix ir k ) ) )
        = k + k 1
    }
    : ~ b more T
    ~ more {
        = more F
        = k 0
        ~ < k nf {
            ? ! ( vec_at [b] mk k ) {
                : ( Vec String ) cs ( __fm_calls ( vec_at [CoreFn] . ir fns k ) )
                : ~ i q 0
                : ~ b hit F
                ~ & < q ( vec_len [String] cs ) ! hit {
                    : i cj ( __fm_fidx ir ( string_data ( vec_at [String] cs q ) ) )
                    ? & >= cj 0 ( vec_at [b] mk cj ) { = hit T } {}
                    = q + q 1
                }
                ? hit { ( vec_put [b] mk k T ) = more T } {}
            } {}
            = k + k 1
        }
    }
    ^ mk
}

// Does function `vi`'s values term bind a literal (`.slit`)?
@ __fm_binds_lit s head i vi → b {
    : String vt ( __fm_vfntext head vi )
    ^ >= ( nurl_str_find ( string_data vt ) `(.slit ` ) 0
}

// Is `callee` a text's length, `nurl_str_len`, which the values term reads in place
// (`.slen x`, F.VRhs) rather than calling: no equation of its own is needed.
// (the standard library's own: a program's function is never named
// `nurl_str_len` beside it, while one named `strlen` would be a call of
// the program's, which keeps its call step)
@ __fm_lenop s callee → b {
    ^ != 0 ( nurl_str_eq callee `nurl_str_len` )
}

@ __fm_printop s callee → i {
    ? != 0 ( nurl_str_eq callee `nurl_print_int` ) { ^ 1 } {}
    ? != 0 ( nurl_str_eq callee `nurl_println_int` ) { ^ 2 } {}
    ? != 0 ( nurl_str_eq callee `nurl_print` ) { ^ 3 } {}
    ? != 0 ( nurl_str_eq callee `nurl_println` ) { ^ 4 } {}
    ^ 0
}

// A literal's bytes, `x<hex>`, as a Lean list `[104, 105]`.
@ __fm_bytes s hex → !String String {
    : ( Slice u ) t ( slice_of_str hex )
    : i n ( slice_len [u] t )
    ? | < n 1 != ( slice_byte t 0 ) 120 { ^ @ !String String { F ( string_from `a text that is not x<hex>` ) } } {}
    // (two digits a byte: an odd count is no literal's)
    ? != 1 % n 2 { ^ @ !String String { F ( string_from `a text that is not x<hex>` ) } } {}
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
        // (AGORA-1117: a string a binding holds: its bytes; a number's
        // digits `nurl_str_int` made are bound as bytes when it runs)
        : i px ( __fm_pos fn x )
        : String xt ( string_from ? < px 0 `` ( __fm_postype fn px ) )
        ? | != 0 ( nurl_str_eq ( string_data xt ) `i8*` ) != 0 ( nurl_str_eq ( string_data xt ) `%String` ) {
            : String r ( string_from `F.printText (` ) ( string_push_str r x )
            ? nl { ( string_push_str r ` ++ [10]` ) } {}
            ( string_push_str r `)` )
            ^ @ !String String { T r }
        } {}
        ^ @ !String String { F ( string_from `a text printed that is no literal and no number's` ) }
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
// What the model of a function is written in: the definitions of its
// loops' bodies (before the function's own), the function's name, the
// loops so far, and the state of the innermost loop being written ("" at
// the function's level: a `break` or `continue` leaves that loop's body
// with it, a `return` leaves with `.ret`).
: FMCx {
    String defs
    String fname
    i nloop
    String lst
    // the functions that call themselves, ` f g `: a model of one takes the
    // depth of its recursion first
    String recs
    // each struct field's type, a line `%P/x\ti64` each
    String ftys
    // the model's type of the function's result (a `return` from a loop's round)
    String rty
}

// Is `w` a variable operand, `v<digits>`?
@ __fm_isv s w → b {
    : i n ( nurl_str_len w )
    ? | < n 2 != ( nurl_str_get w 0 ) 118 { ^ F } {}
    : ~ i j 1
    ~ < j n { : i c ( nurl_str_get w j ) ? | < c 48 > c 57 { ^ F } {} = j + j 1 }
    ^ T
}

// A loop's state: the variables lines [a, z) refer to and do not declare
// (those the loop reads or changes from around it), in the order of their
// ids, each once.
// Does the loop at statements a..z assign variable `id`?
@ __fm_assigns CoreFn fn i a i z i id → b {
    : String w ( string_from `v` ) ( string_push_int w id )
    : ~ i k a
    ~ < k z { ? & ( _ix_is fn k 0 `assign` ) != 0 ( nurl_str_eq ( _ix_w fn k 1 ) ( string_data w ) ) { ^ T } {} = k + k 1 }
    ^ F
}

@ __fm_loopstate CoreFn fn i a i z → ( Vec i ) {
    : ( Vec i ) decl ( vec_new [i] )
    : ~ i k a
    ~ < k z {
        ? ( _ix_is fn k 0 `let` ) { ?? ( core_parse_int ( _ix_w fn k 1 ) ) { T x → ( vec_push [i] decl x ) F → {} } } {}
        = k + k 1
    }
    : ( Vec i ) out ( vec_new [i] )
    = k a
    ~ < k z {
        : ~ i j 0
        ~ < j ( core_nwords fn k ) {
            // (a field read `vN/x` reads `vN`)
            : s w0 ( _ix_w fn k j )
            : i sl ( nurl_str_find w0 `/` )
            : String wb ? < sl 0 ( string_from w0 ) ( string_substr ( string_from w0 ) 0 sl )
            : s w ( string_data wb )
            ? ( __fm_isv w ) {
                : String ds ( string_substr ( string_from w ) 1 - ( nurl_str_len w ) 1 )
                ?? ( core_parse_int ( string_data ds ) ) {
                    T x → {
                        : ~ b seen F
                        : ~ i q 0
                        ~ < q ( vec_len [i] decl ) { ? == ( vec_at [i] decl q ) x { = seen T } {} = q + q 1 }
                        = q 0
                        ~ < q ( vec_len [i] out ) { ? == ( vec_at [i] out q ) x { = seen T } {} = q + q 1 }
                        ? ! seen { ( vec_push [i] out x ) } {}
                    }
                    F → {}
                }
            } {}
            = j + j 1
        }
        = k + k 1
    }
    // (in the order of their ids)
    : ~ i x 0
    ~ < x ( vec_len [i] out ) {
        : ~ i y + x 1
        ~ < y ( vec_len [i] out ) {
            ? > ( vec_at [i] out x ) ( vec_at [i] out y ) {
                : i t ( vec_at [i] out x )
                ( vec_put [i] out x ( vec_at [i] out y ) )
                ( vec_put [i] out y t )
            } {}
            = y + y 1
        }
        = x + x 1
    }
    ^ out
}

// The state's tuple, with the prefix `p` on each name (`(v2, v3)`, `v2`, `()`).
@ __fm_tuple ( Vec i ) sv s p → String {
    : i n ( vec_len [i] sv )
    ? == n 0 { ^ ( string_from `()` ) } {}
    : String r ( string_new )
    ? > n 1 { ( string_push_str r `(` ) } {}
    : ~ i j 0
    ~ < j n {
        ? > j 0 { ( string_push_str r `, ` ) } {}
        ( string_push_str r p ) ( string_push_int r ( vec_at [i] sv j ) )
        = j + j 1
    }
    ? > n 1 { ( string_push_str r `)` ) } {}
    ^ r
}

// The state's type: each variable a `Nat` or, a `Vec` of numbers, an
// `Array Nat`.
@ __fm_tuplety CoreFn fn ( Vec i ) sv → String {
    : i n ( vec_len [i] sv )
    ? == n 0 { ^ ( string_from `Unit` ) } {}
    : String r ( string_new )
    : ~ i j 0
    ~ < j n {
        ? > j 0 { ( string_push_str r ` × ` ) } {}
        : String w ( string_from `v` )
        ( string_push_int w ( vec_at [i] sv j ) )
        : i p ( __fm_pos fn ( string_data w ) )
        : String mt ? < p 0 ( string_new ) ( __fm_mtyname ( __fm_postype fn p ) )
        ( string_push_str r ? == 0 ( string_len mt ) `Nat` ( string_data mt ) )
        = j + j 1
    }
    ^ r
}

// A struct or an option built (`let N agg …`), or an option's payload
// read in its `T` arm (`let N payload vX T 0`): the binding's type and value.
@ __fm_agg CoreFn fn i k FMCx cx → !String String {
    : String dw ( string_from `v` ) ( string_push_str dw ( _ix_w fn k 1 ) )
    : String dty ( __fm_placety fn ( string_data dw ) cx )
    : String mt ( __fm_mtyname ( string_data dty ) )
    ? == 0 ( string_len mt ) { ^ @ !String String { F ( __fm_err `a value of a type the model does not have: ` ( string_data dty ) ) } } {}
    : String r ( string_from ` : ` ) ( string_push_str r ( string_data mt ) ) ( string_push_str r ` := ` )
    ? ( _ix_is fn k 2 `payload` ) {
        ? ! ( _ix_is fn k 4 `T` ) { ^ @ !String String { F ( string_from `a payload of an arm the model does not have` ) } } {}
        ( string_push_str r ( string_data ( __fm_place ( _ix_w fn k 3 ) ) ) ) ( string_push_str r `.getD default` )
        ^ @ !String String { T r }
    } {}
    : s tag ( _ix_w fn k 3 )
    : i na ?? ( _ix_num ( _ix_w fn k 4 ) 0 ) { T x → x F _ → -1 }
    ? ( string_starts_with dty `{ i1, ` ) {
        ? & ( _ix_is fn k 3 `F` ) == na 0 { ( string_push_str r `none` ) ^ @ !String String { T r } } {}
        ? & ( _ix_is fn k 3 `T` ) == na 1 {
            : s a ( _ix_w fn k 5 )
            ? ! ( __fm_isv a ) { ^ @ !String String { F ( __fm_err `an option of no variable: ` a ) } } {}
            ( string_push_str r `some ` ) ( string_push_str r ( string_data ( __fm_place a ) ) )
            ^ @ !String String { T r }
        } {}
        ^ @ !String String { F ( string_from `an option built the model does not read` ) }
    } {}
    ? & ( _ix_is fn k 3 `-` ) >= na 2 {
        ( string_push_str r `⟨` )
        : ~ i q 0
        ~ < q na {
            : s a ( _ix_w fn k + 5 q )
            ? ! ( __fm_isv a ) { ^ @ !String String { F ( __fm_err `a struct field of no variable: ` a ) } } {}
            ? > q 0 { ( string_push_str r `, ` ) } {}
            ( string_push_str r ( string_data ( __fm_place a ) ) )
            = q + q 1
        }
        ( string_push_str r `⟩` )
        ^ @ !String String { T r }
    } {}
    // (a String made around a byte Vec's control block, `agg - 1 vX/ctl`:
    // its bytes, AGORA-1296 - the model's String is its bytes, a Vec of
    // bytes their array)
    : b isstr != 0 ( nurl_str_eq ( string_data dty ) `%String` )
    ? & & ( _ix_is fn k 3 `-` ) == na 1 | isstr ( string_starts_with dty `%Vec__` ) {
        : s a ( _ix_w fn k 5 )
        : ~ String av ( string_from a )
        ? ( string_ends_with av `/ctl` ) { = av ( string_substr av 0 - ( string_len av ) 4 ) } {}
        ? ! ( __fm_isv ( string_data av ) ) { ^ @ !String String { F ( __fm_err `a String of no variable: ` a ) } } {}
        ( string_push_str r ( string_data ( __fm_place ( string_data av ) ) ) ) ? isstr { ( string_push_str r `.toList` ) } {}
        ^ @ !String String { T r }
    } {}
    ^ @ !String String { F ( __fm_err `a value the model does not build: ` tag ) }
}

@ __fm_model CoreFn fn IBlocks bl inout String out i a i z i n inout FMCx cx → !i String {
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
            : i ls \ ( __fm_model fn bl out + k 1 e n cx )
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
            // a number's digits, as the bytes they are when the conversion
            // runs (a later print or text of them reads these, never the
            // operand again, which may have changed since)
            : s y ( _ix_w fn k 5 )
            : String yt ( __fm_placety fn y cx )
            ? == 0 ( string_len yt ) { ^ @ !i String { F ( __fm_err `the digits of no variable: ` y ) } } {}
            : String it \ ( __fm_ity ( string_data yt ) )
            ( __fm_ind out n ) ( string_push_str out `let mut v` ) ( string_push_str out ( _ix_w fn k 1 ) )
            ( string_push_str out ` : List Nat := F.showDec ` ) ( string_push_str out ( string_data it ) )
            ( string_push_str out ` ` ) ( string_push_str out ( string_data ( __fm_place y ) ) ) ( string_push_str out `\n` )
            = lines + lines 1
            = k + k 1
            continue
        } {}
        ? & ( _ix_is fn k 0 `let` ) & ( _ix_is fn k 2 `call` ) != 0 ( __fm_strop ( _ix_w fn k 3 ) ) {
            // (AGORA-1117: a text the runtime makes, or a text's length)
            : i so ( __fm_strop ( _ix_w fn k 3 ) )
            : i na ?? ( _ix_num ( _ix_w fn k 4 ) 0 ) { T x → x F _ → 0 }
            ( __fm_ind out n ) ( string_push_str out `let mut v` ) ( string_push_str out ( _ix_w fn k 1 ) )
            ? == so 2 {
                : String a0 \ ( __fm_textop fn k 0 )
                ( string_push_str out ` : Nat := (` ) ( string_push_str out ( string_data a0 ) ) ( string_push_str out `).length` )
            } {
                ( string_push_str out ` : List Nat := ` )
                : ~ i q 0
                ~ < q na {
                    : String aq \ ( __fm_textop fn k q )
                    ? > q 0 { ( string_push_str out ` ++ ` ) } {}
                    ( string_push_str out ( string_data aq ) )
                    = q + q 1
                }
                ? == na 0 { ( string_push_str out `[]` ) } {}
            }
            ( string_push_str out `\n` )
            = lines + lines 1
            = k + k 1
            continue
        } {}
        ? & & ( _ix_is fn k 0 `let` ) ( _ix_is fn k 2 `use` ) ( _ix_is fn k 3 `c` ) {
            // (AGORA-1117: a literal bound as a text: its bytes)
            : String dv ( string_from `v` ) ( string_push_str dv ( _ix_w fn k 1 ) )
            : String pt ( __fm_placety fn ( string_data dv ) cx )
            ? ! | != 0 ( nurl_str_eq ( string_data pt ) `i8*` ) != 0 ( nurl_str_eq ( string_data pt ) `%String` ) { ^ @ !i String { F ( string_from `a constant bound by use that is no text` ) } } {}
            : String bs \ ( __fm_litop fn k 0 )
            ( __fm_ind out n ) ( string_push_str out `let mut v` ) ( string_push_str out ( _ix_w fn k 1 ) )
            ( string_push_str out ` : List Nat := ` ) ( string_push_str out ( string_data bs ) ) ( string_push_str out `\n` )
            = lines + lines 1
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
                    ( string_push_str out ` ← ` ) ( string_push_str out ( string_data ( __fm_mcall fn k 2 cx ) ) )
                } { ? | ( _ix_is fn k 2 `agg` ) ( _ix_is fn k 2 `payload` ) {
                        : String ag \ ( __fm_agg fn k cx )
                        ( string_push_str out ( string_data ag ) )
                    } {
                        ? ( _ix_is fn k 2 `none` ) { ( string_push_str out ` : Nat := 0` ) } {
                            : String rh \ ( __fm_mrhs fn k 2 cx )
                            ( string_push_str out ` ` ) ( string_push_str out ( string_data rh ) )
                        }
                    } }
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
            : String rh \ ( __fm_mrhs fn k 2 cx )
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
                    ( __fm_ind out n ) ( string_push_str out `let _ ← ` ) ( string_push_str out ( string_data ( __fm_mcall fn k 1 cx ) ) ) ( string_push_str out `\n` )
                    = lines + lines 1
                } {}
            }
            = k + k 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `match` ) {
            // (a match of an option: its arms `T` and `F`, each a block of
            // its own; the model asks `isSome`)
            : i e ( vec_at [i] . bl endof k )
            : String ot ( __fm_placety fn ( _ix_w fn k 1 ) cx )
            ? ! ( string_starts_with ot `{ i1, ` ) { ^ @ !i String { F ( string_from `a match of a value that is no option` ) } } {}
            : ~ i at -1
            : ~ i af -1
            : ~ i q + k 1
            ~ < q e {
                ? ( _ix_is fn q 0 `arm` ) {
                    // (an arm taken only where its guard or a literal
                    // payload holds: `arm T ?`, `arm T =`, AGORA-1108)
                    ? > ( core_nwords fn q ) 2 { ^ @ !i String { F ( string_from `a match arm taken on a guard or a literal payload` ) } } {}
                    ? ( _ix_is fn q 1 `T` ) { = at q } { ? ( _ix_is fn q 1 `F` ) { = af q } { ^ @ !i String { F ( string_from `a match arm the model does not have` ) } } }
                } {}
                : i qe ( vec_at [i] . bl endof q )
                = q ? >= qe 0 + qe 1 + q 1
            }
            ? | < at 0 < af 0 { ^ @ !i String { F ( string_from `a match without both of an option's arms` ) } } {}
            : i et ? > af at af e
            : i ef ? > at af at e
            ( __fm_ind out n ) ( string_push_str out `if ` ) ( string_push_str out ( string_data ( __fm_place ( _ix_w fn k 1 ) ) ) ) ( string_push_str out `.isSome then\n` )
            : i l1 \ ( __fm_model fn bl out + at 1 et + n 2 cx )
            ? == l1 0 { ( __fm_ind out + n 2 ) ( string_push_str out `pure ()\n` ) } {}
            ( __fm_ind out n ) ( string_push_str out `else\n` )
            : i l2 \ ( __fm_model fn bl out + af 1 ef + n 2 cx )
            ? == l2 0 { ( __fm_ind out + n 2 ) ( string_push_str out `pure ()\n` ) } {}
            = lines + lines 1
            = k + e 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `if` ) {
            : i e ( vec_at [i] . bl endof k )
            : i m ( vec_at [i] . bl midof k )
            ( __fm_ind out n ) ( string_push_str out `if ` ) ( string_push_str out ( _ix_w fn k 1 ) ) ( string_push_str out ` ≠ 0 then\n` )
            : i l1 \ ( __fm_model fn bl out + k 1 ? < m 0 e m + n 2 cx )
            ? == l1 0 { ( __fm_ind out + n 2 ) ( string_push_str out `pure ()\n` ) } {}
            ( __fm_ind out n ) ( string_push_str out `else\n` )
            : ~ i l2 0
            ? >= m 0 { = l2 \ ( __fm_model fn bl out + m 1 e + n 2 cx ) } {}
            ? == l2 0 { ( __fm_ind out + n 2 ) ( string_push_str out `pure ()\n` ) } {}
            = lines + lines 1
            = k + e 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `loop` ) {
            // (a loop: its body a definition of its own, run by F.loopM over
            // the loop's state, which the function takes back after it)
            : i e ( vec_at [i] . bl endof k )
            : i m ( vec_at [i] . bl midof k )
            : ( Vec i ) sv ( __fm_loopstate fn k e )
            : String st ( __fm_tuple sv `v` )
            : String wt ( __fm_tuple sv `w` )
            : String ty ( __fm_tuplety fn sv )
            : i j . cx nloop
            = . cx nloop + j 1
            : String dname ( string_from `Model.«` )
            ( string_push_str dname ( string_data . cx fname ) ) ( string_push_str dname `».loop` ) ( string_push_int dname j )
            : ~ String bd ( string_from `/-- A round of loop ` )
            ( string_push_int bd j ) ( string_push_str bd ` of ` ) ( string_push_str bd ( string_data . cx fname ) )
            ( string_push_str bd `: over its state; yield goes on, done leaves the loop, ret returns. -/\ndef ` )
            ( string_push_str bd ( string_data dname ) ) ( string_push_str bd ` (st : ` ) ( string_push_str bd ( string_data ty ) )
            ( string_push_str bd `) : F.M (F.Step (` ) ( string_push_str bd ( string_data ty ) ) ( string_push_str bd `) ` ) ( string_push_str bd ( string_data . cx rty ) ) ( string_push_str bd `) := do\n` )
            ? > ( vec_len [i] sv ) 0 {
                ( string_push_str bd `  let ` ) ( string_push_str bd ( string_data st ) ) ( string_push_str bd ` := st\n` )
                : ~ i q 0
                ~ < q ( vec_len [i] sv ) {
                    ( string_push_str bd `  let mut v` ) ( string_push_int bd ( vec_at [i] sv q ) ) ( string_push_str bd ` := v` ) ( string_push_int bd ( vec_at [i] sv q ) ) ( string_push_str bd `\n` )
                    = q + q 1
                }
            } {}
            : String olst ( string_clone . cx lst )
            = . cx lst ( string_clone st )
            : i _lc \ ( __fm_model fn bl bd + k 1 m 2 cx )
            // (`loopcond T`, `~ T { … }`: no condition, as the translator's)
            : s lc ( _ix_w fn m 1 )
            ? ! | != 0 ( nurl_str_eq lc `T` ) != 0 ( nurl_str_eq lc `1` ) {
                ( string_push_str bd `  if ` ) ( string_push_str bd lc ) ( string_push_str bd ` = 0 then return .done ` ) ( string_push_str bd ( string_data st ) ) ( string_push_str bd `\n` )
            } {}
            : i _lb \ ( __fm_model fn bl bd + m 1 e 2 cx )
            ( string_push_str bd `  return .yield ` ) ( string_push_str bd ( string_data st ) ) ( string_push_str bd `\n\n` )
            = . cx lst olst
            ( string_push_str . cx defs ( string_data bd ) )
            : String sn ( string_from `s` )
            ( string_push_int sn j )
            ( __fm_ind out n ) ( string_push_str out `let ` ) ( string_push_str out ( string_data sn ) ) ( string_push_str out ` ← F.loopM ` )
            ( string_push_str out ( string_data dname ) ) ( string_push_str out ` ` ) ( string_push_str out FM_BOUND ) ( string_push_str out ` ` ) ( string_push_str out ( string_data st ) ) ( string_push_str out `\n` )
            ( __fm_ind out n ) ( string_push_str out `if let .ret r := ` ) ( string_push_str out ( string_data sn ) )
            ( string_push_str out ? == 0 ( string_len . cx lst ) ` then return r\n` ` then return .ret r\n` )
            ? > ( vec_len [i] sv ) 0 {
                ( __fm_ind out n ) ( string_push_str out `let ` ) ( string_push_str out ( string_data wt ) ) ( string_push_str out ` := ` )
                ( string_push_str out ( string_data sn ) ) ( string_push_str out `.st ` ) ( string_push_str out ( string_data st ) ) ( string_push_str out `\n` )
                : ~ i q 0
                ~ < q ( vec_len [i] sv ) {
                    ( __fm_ind out n ) ( string_push_str out `v` ) ( string_push_int out ( vec_at [i] sv q ) ) ( string_push_str out ` := w` ) ( string_push_int out ( vec_at [i] sv q ) ) ( string_push_str out `\n` )
                    = q + q 1
                }
            } {}
            = lines + lines 1
            = k + e 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `ret` ) {
            : s o ( _ix_w fn k 1 )
            ( __fm_ind out n ) ( string_push_str out ? == 0 ( string_len . cx lst ) `return ` `return .ret ` ) ( string_push_str out ? != 0 ( nurl_str_eq o `-` ) `0` o ) ( string_push_str out `\n` )
            = lines + lines 1
            = k + k 1
            continue
        } {}
        ? != 0 ( nurl_str_eq w `break` ) { ( __fm_ind out n ) ( string_push_str out `return .done ` ) ( string_push_str out ( string_data . cx lst ) ) ( string_push_str out `\n` ) = lines + lines 1 = k + k 1 continue } {}
        ? != 0 ( nurl_str_eq w `continue` ) { ( __fm_ind out n ) ( string_push_str out `return .yield ` ) ( string_push_str out ( string_data . cx lst ) ) ( string_push_str out `\n` ) = lines + lines 1 = k + k 1 continue } {}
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
        ? ( _ix_is fn k 0 `let` ) { ? & & ( _ix_is fn k 2 `call` ) == 0 ( __fm_vecop ( _ix_w fn k 3 ) ) == 0 ( __fm_strop ( _ix_w fn k 3 ) ) { ( vec_push [String] out ( string_from ( _ix_w fn k 3 ) ) ) } {} } {}
        ? ( _ix_is fn k 0 `eval` ) { ? & & ( _ix_is fn k 1 `call` ) == 0 ( __fm_vecop ( _ix_w fn k 2 ) ) == 0 ( __fm_printop ( _ix_w fn k 2 ) ) { ( vec_push [String] out ( string_from ( _ix_w fn k 2 ) ) ) } {} } {}
        = k + k 1
    }
    ^ out
}

// Does function `fi` call itself?
@ __fm_isrec CoreIR ir i fi → b {
    : ( Vec String ) cs ( __fm_calls ( vec_at [CoreFn] . ir fns fi ) )
    : ~ i q 0
    ~ < q ( vec_len [String] cs ) { ? == ( __fm_fidx ir ( string_data ( vec_at [String] cs q ) ) ) fi { ^ T } {} = q + q 1 }
    ^ F
}

// One function's model, appended to `model`.
@ __fm_fn CoreIR ir i fi s recs inout String model → !i String {
    : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
    : IBlocks bl ( _ix_blocks fn )
    // (a function of no value returns 0 in the model; any other result is
    // of a type the model has)
    : ~ String rty ( string_from `Nat` )
    ? == 0 ( nurl_str_eq ( string_data . fn ret ) `void` ) {
        = rty ( __fm_mtyname ( string_data . fn ret ) )
        ? == 0 ( string_len rty ) { ^ @ !i String { F ( __fm_err `a value of a type the model does not have: ` ( string_data . fn ret ) ) } } {}
    } {}
    : ~ i pa 0
    : String sig ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? == . cv kind 0 {
            ? != 0 & . cv flags 6 { ^ @ !i String { F ( string_from `an inout or sink parameter` ) } } {}
            : String pt ( __fm_mtyname ( string_data . cv ty ) )
            ? == 0 ( string_len pt ) { ^ @ !i String { F ( __fm_err `a value of a type the model does not have: ` ( string_data . cv ty ) ) } } {}
            ( string_push_str sig ` (v` ) ( string_push_int sig . cv id ) ( string_push_str sig ` : ` ) ( string_push_str sig ( string_data pt ) ) ( string_push_str sig `)` )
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
    : ~ FMCx cx @ FMCx { ( string_new ) ( string_clone . fn name ) 0 ( string_new ) ( string_from recs ) ( __fm_ftys ir ) ( string_clone rty ) }
    : i _l \ ( __fm_model fn bl mbody 0 ( _ix_nst fn ) 2 cx )
    // (no path ends here: what Lean asks of a `do` block's last line)
    ( string_push_str mbody ? != 0 ( nurl_str_eq ( string_data rty ) `Nat` ) `  return 0\n` `  return default\n` )
    : String key ( string_from ` ` ) ( string_push_str key ( string_data . fn name ) ) ( string_push_str key ` ` )
    : b rec ( string_contains ( string_from recs ) ( string_data key ) )
    // (a loop's round is a definition of its own, with no depth to recur
    // from: a function that calls itself from a loop has no model yet)
    ? & rec ( string_contains . cx defs ( string_data ( __fm_selfcall ( string_data . fn name ) ) ) ) {
        ^ @ !i String { F ( string_from `a function that calls itself from a loop` ) }
    } {}
    ( string_push_str model ( string_data . cx defs ) )
    ( string_push_str model `-- The model of ` ) ( string_push_str model ( string_data . fn name ) ) ( string_push_str model ` (` )
    ( string_push_str model ( string_data . fn file ) ) ( string_push_str model `:` ) ( string_push_int model . fn line ) ( string_push_str model `)\n` )
    ( string_push_str model `def Model.«` ) ( string_push_str model ( string_data . fn name ) ) ( string_push_str model `»` )
    ? rec {
        // (its depth first: one level down at each call of itself; no run
        // that ends within its fuel reaches depth 0)
        ( string_push_str model ` (d : Nat)` ) ( string_push_str model ( string_data sig ) ) ( string_push_str model ` : F.M ` ) ( string_push_str model ( string_data rty ) )
        ( string_push_str model ` :=\n  match d with\n  | 0 => pure default\n  | d + 1 => do\n` )
        ( string_push_str model `    ` ) ( string_push_str model ( string_data ( string_replace mbody `\n` `\n    ` ) ) )
        ( string_push_str model `\n` )
    } {
        ( string_push_str model ( string_data sig ) ) ( string_push_str model ` : F.M ` ) ( string_push_str model ( string_data rty ) ) ( string_push_str model ` := do\n` )
        ( string_push_str model ( string_data mbody ) ) ( string_push_str model `\n` )
    }
    ^ @ !i String { T 0 }
}

// A call of function `name` in a model's text.
@ __fm_selfcall s name → String {
    : String r ( string_from `Model.«` ) ( string_push_str r name ) ( string_push_str r `» d` )
    ^ r
}

// The tactic an equation for every argument splits its cases with: the
// first comparison of numbers in the goal, on which a branch of the
// program and of its model both turn. (In the generated file, which may
// import Lean's elaborator; the proof's own library does not.)
@ __fm_split → String {
    // (Lean's name and syntax quotations are backticks, which a NURL text
    // literal cannot hold: they are pushed as the byte 96, where `Q` is)
    : s t `set_option hygiene false in\n/-- A loop round's store keeps no block at or above its next fresh address\n    (F.BlkNone, AGORA-1296): past its sweeps and its literal's block, below\n    the next round's address, the round's start store's (hsb). -/\nmacro "rnd_hsb" : tactic => Q(tactic| (\n  (try dsimp only)\n  repeat (first | (exact F.BlkNone.mono hsb (by omega)) | (apply F.BlkNone.upd; rotate_left; omega) | (apply F.BlkNone.sweep; (try dsimp only)))))\n\nset_option hygiene false in\n/-- ... and no block owning one (F.BlkBelow): the literal's block owns the\n    two addresses below it; any other is the round's start store's (hids). -/\nmacro "rnd_hids" : tactic => Q(tactic| (\n  (try dsimp only)\n  repeat (first | (intro i hi; simp [Blk.tree, idsL] at hi; omega) | (exact F.BlkBelow.mono hids (by omega)) | (apply F.BlkBelow.upd) | (apply F.BlkBelow.sweep; (try dsimp only)))))\n\nset_option hygiene false in\n/-- The bound of a store's blocks, from the run's start (hbn) or from a call's\n    or a round's (a hypothesis): past literals' blocks below it and sweeps\n    (AGORA-1296). -/\nmacro "bnd_n" : tactic => Q(tactic| (\n  (try dsimp only)\n  (try simp only [F.sweepL_nid])\n  repeat (first | (apply F.BlkNone.mono hbn; omega) | (apply F.BlkNone.mono hsb; omega) | (apply F.BlkNone.mono; assumption; omega) | (apply F.BlkNone.upd; rotate_left; omega) | (apply F.BlkNone.sweep; (try dsimp only); (try simp only [F.sweepL_nid])))))\n\nset_option hygiene false in\n/-- ... and its other half (hbb). -/\nmacro "bnd_b" : tactic => Q(tactic| (\n  (try dsimp only)\n  (try simp only [F.sweepL_nid])\n  repeat (first | (intro i hi; simp [Blk.tree, idsL] at hi; omega) | (apply F.BlkBelow.mono hbb; omega) | (apply F.BlkBelow.mono hids; omega) | (apply F.BlkBelow.mono; assumption; omega) | (apply F.BlkBelow.upd) | (apply F.BlkBelow.sweep; (try dsimp only); (try simp only [F.sweepL_nid])))))\n\nopen Lean Elab Tactic Meta in\nset_option hygiene false in\n/-- The bounds a call, a loop's rounds or the induction's hypothesis hand\n    back (F.Frame's last clause, AGORA-1296): each such hypothesis applied\n    to the bounds of the store it began with. -/\nelab "call_bnd" : tactic => do withMainContext do\n  for d in (← getLCtx) do\n    if !d.isImplementationDetail then\n      let t ← instantiateMVars d.type\n      if t.isForall && t.bindingDomain!.isAppOf QQF.BlkNone then\n        -- (by its fvar: a shadowed hypothesis, a second call's, has the same name)\n        let h ← Term.exprToSyntax (mkFVar d.fvarId)\n        let s0 ← saveState\n        try withoutRecover (Term.withoutErrToSorry (Term.withSynthesize (evalTactic (← Q(tactic| obtain ⟨_hcn, _hcb⟩ := $h (by bnd_n; done) (by bnd_b; done)))))) catch _ =>\n          s0.restore\n          -- (simp at a call's frame splits the clause: one conclusion each)\n          let s1 ← saveState\n          try withoutRecover (Term.withoutErrToSorry (Term.withSynthesize (evalTactic (← Q(tactic| have _hc1 := $h (by bnd_n; done) (by bnd_b; done)))))) catch _ => s1.restore\n\nset_option hygiene false in\n/-- A body's frame of block bounds (F.Frame, AGORA-1296): given its store's\n    blocks below its next fresh address, the store it leaves has its own\n    below its own. -/\nmacro "bnd_frame" : tactic => Q(tactic| (\n  intro hbn hbb\n  (try call_bnd)\n  (try call_bnd)\n  (try call_bnd)\n  constructor\n  · bnd_n\n  · bnd_b))\n\nset_option hygiene false in\n/-- A body's frame of blocks (F.BlkFrom, AGORA-1296): each block it leaves is\n    the given store's or owns only addresses the run made - through its\n    literals' blocks (F.BlkFrom.upd), its sweeps (.sweep) and its calls'\n    frames (.trans, the callee's from the hypotheses). -/\nmacro "blk_frame" : tactic => Q(tactic| (\n  (try dsimp only)\n  repeat (first | assumption | (exact F.BlkFrom.refl _ _) | (refine F.BlkFrom.upd ?_ ?_) | (refine F.BlkFrom.sweep ?_; (try dsimp only)) | (apply F.BlkFrom.trans; assumption))\n  all_goals (first | omega | (intro i hi; simp [Blk.tree, idsL] at hi; omega))))\n\nset_option hygiene false in\n/-- A body's own allocation freed after a literal's sweep (AGORA-1296): the\n    sweep of the literal's view left it allocated (F.sweepL_view_alloc), as\n    the store's blocks split just above it (F.BlkSplit.side_succ): the given\n    store's below, the literals' above. -/\nmacro "view_alloc_step" : tactic => Q(tactic| (\n  rw [F.sweepL_view_alloc]\n  rotate_left\n  focus\n    refine F.BlkSplit.side_succ ?_ ?_\n    rotate_left\n    · omega\n    repeat (first | (refine F.BlkSplit.upd ?_ ?_) | (refine F.BlkSplit.sweep ?_; (try dsimp only)) | (refine F.BlkSplit.base_le hids ?_; omega) | (apply F.BlkSplit.of_from; assumption))\n    all_goals (first | omega | (intro i hi; simp [Blk.tree, idsL] at hi; omega))))\n\nset_option hygiene false in\n/-- The frame of a body that binds literals (AGORA-1296): no address below\n    the store's next fresh one is freed by the sweep of a literal's view or of\n    its copies (F.sweepL_view_alloc), as the store's blocks split there\n    (F.BlkSplit). -/\nmacro "sweep_frame" : tactic => Q(tactic| (\n  intro a ha\n  (try dsimp only)\n  (try simp (disch := omega) only [A2.upd_ne])\n  (try simp (disch := omega) only [*])\n  repeat (rw [F.sweepL_view_alloc]; (try dsimp only))\n  · simp (disch := omega) [A2.upd, F.eq_false_of_lt, *]\n  all_goals\n    refine F.BlkSplit.side (n := A2.Mem.nid m) ?_ (by omega) (by omega)\n    (try dsimp only)\n    repeat (first | (exact F.BlkSplit.base hids) | (refine F.BlkSplit.upd ?_ ?_) | (refine F.BlkSplit.sweep ?_; (try dsimp only)) | (apply F.BlkSplit.of_from; assumption))\n    all_goals (first | omega | (intro i hi; simp [Blk.tree, idsL] at hi; omega))))\n\nopen Lean Elab Tactic Meta in\n/-- Case on the first comparison of numbers in the goal: a Boolean one, or\n    an equality of bit vectors. -/\nelab "split_cmp" : tactic => do withMainContext do\n  let g ← instantiateMVars (← getMainTarget)\n  let isCmp (e : Lean.Expr) : Bool :=\n    (e.isAppOfArity QQBitVec.slt 3 || e.isAppOfArity QQBitVec.ult 3 || e.isAppOfArity QQBitVec.sle 3 ||\n     e.isAppOfArity QQBitVec.ule 3 || e.isAppOfArity QQBEq.beq 4 || e.isAppOfArity QQbne 4) && !e.hasLooseBVars\n  let isEq (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQEq 3 && (e.getArg! 0).isAppOfArity QQBitVec 1 && !e.hasLooseBVars\n  match g.find? isCmp with\n  | some e =>\n    let stx ← Term.exprToSyntax e\n    evalTactic (← Q(tactic| cases _hc : $stx))\n  | none =>\n    let some e := g.find? isEq | throwError "split_cmp: no comparison left"\n    let stx ← Term.exprToSyntax e\n    evalTactic (← Q(tactic| by_cases _hc : $stx))\n\nopen Lean Elab Tactic Meta in\nset_option hygiene false in\n/-- A loop in an equation's proof: the first run of a loop in the goal\n    (QF.runO VP k m o (.loop s)Q) and the first run of a model's loop\n    (Q(F.loopM body n x).run.run o'Q), related by QF.loop_agreeQ (QRQ at\n    base QbQ from the loop's store, its rounds QhiterQ, for fuel Qk + DQ),\n    and named QLQ and QMLQ (the relation: QhrelQ). -/\nelab "loop_step" Rn:ident b:term:max Retn:ident hiter:term:max D:term:max : tactic => do withMainContext do\n  -- (a loop met inside a step, AGORA-1296: QF.stepO VP (F.runO VP k) m o (.loop s)Q is\n  -- QF.runO VP (k + 1) m o (.loop s)Q by definition; the lemmas read the latter)\n  let g0 ← instantiateMVars (← getMainTarget)\n  let isStepLoop (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQF.stepO 5 && (e.getArg! 4).isAppOfArity QQF.VStmt.loop 1 &&\n      (e.getArg! 1).isAppOfArity QQF.runO 2 && !e.hasLooseBVars\n  if let some sl := g0.find? isStepLoop then\n    let sls ← Term.exprToSyntax sl\n    let vp ← Term.exprToSyntax (sl.getArg! 0)\n    let k ← Term.exprToSyntax ((sl.getArg! 1).getArg! 1)\n    let m ← Term.exprToSyntax (sl.getArg! 2)\n    let o ← Term.exprToSyntax (sl.getArg! 3)\n    let s ← Term.exprToSyntax ((sl.getArg! 4).getArg! 0)\n    evalTactic (← Q(tactic| rw [show $sls = F.runO $vp ($k + 1) $m $o (.loop $s) from rfl]))\n  let g ← instantiateMVars (← getMainTarget)\n  let isLoopRun (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQF.runO 5 && (e.getArg! 4).isAppOfArity QQF.VStmt.loop 1 && !e.hasLooseBVars\n  let isModelRun (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQStateT.run 5 && !e.hasLooseBVars &&\n      ((e.getArg! 3).isAppOfArity QQExceptT.run 4) &&\n      (((e.getArg! 3).getArg! 3).isAppOfArity QQF.loopM 5)\n  let some lr := g.find? isLoopRun | throwError "loop_step: no loop run"\n  let some mr := g.find? isModelRun | throwError "loop_step: no model loop"\n  let vp ← Term.exprToSyntax (lr.getArg! 0)\n  let k ← Term.exprToSyntax (lr.getArg! 1)\n  let m ← Term.exprToSyntax (lr.getArg! 2)\n  let o ← Term.exprToSyntax (lr.getArg! 3)\n  let s ← Term.exprToSyntax ((lr.getArg! 4).getArg! 0)\n  let lm := (mr.getArg! 3).getArg! 3\n  let body ← Term.exprToSyntax (lm.getArg! 2)\n  let n ← Term.exprToSyntax (lm.getArg! 3)\n  let x ← Term.exprToSyntax (lm.getArg! 4)\n  let R ← Q(($Rn $b $m))\n  let lrs ← Term.exprToSyntax lr\n  let mrs ← Term.exprToSyntax mr\n  evalTactic (← Q(tactic|\n    have hrel := F.loop_agree $vp $s $body $R ($Retn $b $m) (F.iter_of_large $vp $s $body $R ($Retn $b $m) $D ($hiter $m))\n      $k $n $m $o $x (by omega) (by simp [$Rn:ident, Mem.set, upd, *] <;> first | omega | (exact fun h1 h2 => ⟨h1, h2⟩) | (and_intros <;> first | omega | (exact fun h1 h2 => ⟨h1, h2⟩) | exact hsb | exact hids) | exact ⟨hsb, hids⟩ | exact hsb | exact hids | (constructor <;> first | (intro j hj; rw [if_neg (by omega)]; exact hsb j (by omega)) | (intro j bl hj; split at hj <;> first | (cases hj; intro i hi; simp [Blk.tree, idsL] at hi; omega) | (intro i hi; have := hids j bl hj i hi; omega))))))\n  evalTactic (← Q(tactic| generalize hL : $lrs = L at *))\n  evalTactic (← Q(tactic| generalize hML : $mrs = ML at *))\n\nopen Lean Elab Tactic Meta in\nset_option hygiene false in\n/-- A call in an equation's proof: the first run of QVQ's body in the goal\n    (renamed to a base QbQ) and the first run of the model QMnQ, related by\n    the callee's body lemma QLQ, and named QLQ and QMLQ (QhrelQ). Mode 0: a\n    callee without recursion; 1: a recursive one (its lemma takes the fuel,\n    then the model's depth); 2: the function's own call, by the induction's\n    hypothesis QLQ at the less fuel of the call. -/\nelab "call_step" Ln:term:max Mn:ident Vn:ident md:num : tactic => do withMainContext do\n  -- (a callee's body met inside a step, AGORA-1296: QF.stepO VP (F.runO VP k) m o b'Q is\n  -- QF.runO VP (k + 1) m o b'Q by definition; the lemmas read the latter)\n  let g0 ← instantiateMVars (← getMainTarget)\n  let isStepBody (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQF.stepO 5 && (e.getArg! 1).isAppOfArity QQF.runO 2 && !e.hasLooseBVars &&\n      (e.getArg! 4).isAppOfArity QQF.VStmt.rename 2 && ((e.getArg! 4).getArg! 1).isAppOfArity QQF.VFn.body 1\n  if let some sl := g0.find? isStepBody then\n    let sls ← Term.exprToSyntax sl\n    let vp ← Term.exprToSyntax (sl.getArg! 0)\n    let k ← Term.exprToSyntax ((sl.getArg! 1).getArg! 1)\n    let m ← Term.exprToSyntax (sl.getArg! 2)\n    let o ← Term.exprToSyntax (sl.getArg! 3)\n    let st ← Term.exprToSyntax (sl.getArg! 4)\n    evalTactic (← Q(tactic| rw [show $sls = F.runO $vp ($k + 1) $m $o $st from rfl]))\n  let g ← instantiateMVars (← getMainTarget)\n  let mname ← resolveGlobalConstNoOverload Mn\n  let vname ← resolveGlobalConstNoOverload Vn\n  let isBodyRun (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQF.runO 5 && !e.hasLooseBVars &&\n      (e.getArg! 4).isAppOfArity QQF.VStmt.rename 2 &&\n      ((e.getArg! 4).getArg! 1).isAppOfArity QQF.VFn.body 1 &&\n      (((e.getArg! 4).getArg! 1).getArg! 0).isConstOf vname\n  let isModelRun (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQStateT.run 5 && !e.hasLooseBVars &&\n      ((e.getArg! 3).isAppOfArity QQExceptT.run 4) &&\n      (((e.getArg! 3).getArg! 3).getAppFn.isConstOf mname)\n  let some lr := g.find? isBodyRun | throwError "call_step: no run of the callee's body"\n  let some mr := g.find? isModelRun | throwError "call_step: no run of the callee's model"\n  let rho := (lr.getArg! 4).getArg! 0\n  let bE := rho.bindingBody!.getArg! 4\n  let b ← Term.exprToSyntax bE\n  let k ← Term.exprToSyntax (lr.getArg! 1)\n  let m ← Term.exprToSyntax (lr.getArg! 2)\n  let o ← Term.exprToSyntax (lr.getArg! 3)\n  let mode := md.getNat\n  let margs0 := ((mr.getArg! 3).getArg! 3).getAppArgs\n  let margs := if mode == 0 then margs0 else margs0.extract 1 margs0.size\n  let mut t ← Q($Ln $b)\n  if mode != 0 then\n    let d ← Term.exprToSyntax margs0[0]!\n    t ← if mode == 1 then Q($Ln $k $d (by omega) $b) else Q($Ln $k (by omega) $d (by omega) $b)\n  for a in margs do\n    let as ← Term.exprToSyntax a\n    t ← Q($t $as)\n  for _ in margs do\n    t ← Q($t (by first | omega | simp [*, F.toNat_lt_64, F.toNat_lt_32, F.toNat_lt_16, F.toNat_lt_8, F.toNat_lt_1]))\n  t ← if mode == 0 then Q($t $k (by omega) $m $o) else Q($t (by omega) $m $o)\n  for _ in margs do\n    t ← Q($t (by simp (disch := omega) [Mem.set, upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]))\n  t ← Q($t (by simp (disch := omega) [Mem.set, upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]))\n  t ← Q($t (by intro y hy; simp (disch := omega) [Mem.set, upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]))\n  t ← Q($t (by simp [*]))\n  evalTactic (← Q(tactic| have hrel := $t))\n  evalTactic (← Q(tactic| try simp only [VP] at hrel))\n  let lrs ← Term.exprToSyntax lr\n  let mrs ← Term.exprToSyntax mr\n  evalTactic (← Q(tactic| generalize hL : $lrs = L at *))\n  evalTactic (← Q(tactic| generalize hML : $mrs = ML at *))\n\nopen Lean Elab Tactic Meta in\nset_option hygiene false in\n/-- call_step for a callee whose body binds a literal (AGORA-1283): its\n    lemma also takes the store's blocks (none at or above the next fresh\n    address, none owning one), which hold of the store a function's own\n    equation runs it from.\n    A call in an equation's proof: the first run of QVQ's body in the goal\n    (renamed to a base QbQ) and the first run of the model QMnQ, related by\n    the callee's body lemma QLQ, and named QLQ and QMLQ (QhrelQ). Mode 0: a\n    callee without recursion; 1: a recursive one (its lemma takes the fuel,\n    then the model's depth); 2: the function's own call, by the induction's\n    hypothesis QLQ at the less fuel of the call. -/\nelab "call_step_s" Ln:term:max Mn:ident Vn:ident md:num : tactic => do withMainContext do\n  -- (a callee's body met inside a step, AGORA-1296: QF.stepO VP (F.runO VP k) m o b'Q is\n  -- QF.runO VP (k + 1) m o b'Q by definition; the lemmas read the latter)\n  let g0 ← instantiateMVars (← getMainTarget)\n  let isStepBody (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQF.stepO 5 && (e.getArg! 1).isAppOfArity QQF.runO 2 && !e.hasLooseBVars &&\n      (e.getArg! 4).isAppOfArity QQF.VStmt.rename 2 && ((e.getArg! 4).getArg! 1).isAppOfArity QQF.VFn.body 1\n  if let some sl := g0.find? isStepBody then\n    let sls ← Term.exprToSyntax sl\n    let vp ← Term.exprToSyntax (sl.getArg! 0)\n    let k ← Term.exprToSyntax ((sl.getArg! 1).getArg! 1)\n    let m ← Term.exprToSyntax (sl.getArg! 2)\n    let o ← Term.exprToSyntax (sl.getArg! 3)\n    let st ← Term.exprToSyntax (sl.getArg! 4)\n    evalTactic (← Q(tactic| rw [show $sls = F.runO $vp ($k + 1) $m $o $st from rfl]))\n  let g ← instantiateMVars (← getMainTarget)\n  let mname ← resolveGlobalConstNoOverload Mn\n  let vname ← resolveGlobalConstNoOverload Vn\n  let isBodyRun (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQF.runO 5 && !e.hasLooseBVars &&\n      (e.getArg! 4).isAppOfArity QQF.VStmt.rename 2 &&\n      ((e.getArg! 4).getArg! 1).isAppOfArity QQF.VFn.body 1 &&\n      (((e.getArg! 4).getArg! 1).getArg! 0).isConstOf vname\n  let isModelRun (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQStateT.run 5 && !e.hasLooseBVars &&\n      ((e.getArg! 3).isAppOfArity QQExceptT.run 4) &&\n      (((e.getArg! 3).getArg! 3).getAppFn.isConstOf mname)\n  let some lr := g.find? isBodyRun | throwError "call_step: no run of the callee's body"\n  let some mr := g.find? isModelRun | throwError "call_step: no run of the callee's model"\n  let rho := (lr.getArg! 4).getArg! 0\n  let bE := rho.bindingBody!.getArg! 4\n  let b ← Term.exprToSyntax bE\n  let k ← Term.exprToSyntax (lr.getArg! 1)\n  let m ← Term.exprToSyntax (lr.getArg! 2)\n  let o ← Term.exprToSyntax (lr.getArg! 3)\n  let mode := md.getNat\n  let margs0 := ((mr.getArg! 3).getArg! 3).getAppArgs\n  let margs := if mode == 0 then margs0 else margs0.extract 1 margs0.size\n  let mut t ← Q($Ln $b)\n  if mode != 0 then\n    let d ← Term.exprToSyntax margs0[0]!\n    t ← if mode == 1 then Q($Ln $k $d (by omega) $b) else Q($Ln $k (by omega) $d (by omega) $b)\n  for a in margs do\n    let as ← Term.exprToSyntax a\n    t ← Q($t $as)\n  for _ in margs do\n    t ← Q($t (by first | omega | simp [*, F.toNat_lt_64, F.toNat_lt_32, F.toNat_lt_16, F.toNat_lt_8, F.toNat_lt_1]))\n  t ← if mode == 0 then Q($t $k (by omega) $m $o) else Q($t (by omega) $m $o)\n  for _ in margs do\n    t ← Q($t (by simp (disch := omega) [Mem.set, upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]))\n  t ← Q($t (by simp (disch := omega) [Mem.set, upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]))\n  t ← Q($t (by intro y hy; simp (disch := omega) [Mem.set, upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]))\n  t ← Q($t (by simp [*]))\n  t ← Q($t (by first | (rnd_hsb; done) | (call_bnd; call_bnd; bnd_n; done) | (intro j hj; simp [Mem.set, emptyMem] at hj ⊢ <;> first | exact hsb j (by omega) | (rw [A2.upd_ne _ _ (by omega)]; exact hsb j (by omega)))))\n  t ← Q($t (by first | (rnd_hids; done) | (call_bnd; call_bnd; bnd_b; done) | (intro j bl hj; simp [Mem.set, emptyMem] at hj ⊢ <;> first | (intro i hi; have := hids j bl hj i hi; omega) | (rw [F.upd_eq_some] at hj; rcases hj with ⟨rfl, hb⟩ | ⟨_, hj⟩ <;> first | (cases hb; intro i hi; simp [Blk.tree, idsL] at hi; omega) | (intro i hi; have := hids j bl hj i hi; omega)))))\n  evalTactic (← Q(tactic| have hrel := $t))\n  evalTactic (← Q(tactic| try simp only [VP] at hrel))\n  let lrs ← Term.exprToSyntax lr\n  let mrs ← Term.exprToSyntax mr\n  evalTactic (← Q(tactic| generalize hL : $lrs = L at *))\n  evalTactic (← Q(tactic| generalize hML : $mrs = ML at *))\n\nopen Lean Elab Tactic Meta in\nset_option hygiene false in\n/-- A recursive function's body: a run at a variable's fuel that calls\n    nothing (no QletcallQ in its statement, and no callee's body) needs\n    no exact fuel: out of fuel it claims nothing, else it is its run with\n    QDQ more (QF.runO_monoQ). -/\nelab "bump_fuel" D:term:max : tactic => withMainContext do\n  let g ← instantiateMVars (← getMainTarget)\n  let callFree (s : Lean.Expr) : Bool :=\n    !(s.find? (fun e => e.isConstOf QQF.VStmt.letcall || e.isConstOf QQF.VFn.body)).isSome\n  let isRun (e : Lean.Expr) : Bool :=\n    e.isAppOfArity QQF.runO 5 && (e.getArg! 1).isFVar && !e.hasLooseBVars && callFree (e.getArg! 4)\n  let some r := g.find? isRun | throwError "bump_fuel: no call-free run at a variable's fuel"\n  let vp ← Term.exprToSyntax (r.getArg! 0)\n  let k ← Term.exprToSyntax (r.getArg! 1)\n  let m ← Term.exprToSyntax (r.getArg! 2)\n  let o ← Term.exprToSyntax (r.getArg! 3)\n  let st ← Term.exprToSyntax (r.getArg! 4)\n  let rs ← Term.exprToSyntax r\n  evalTactic (← Q(tactic| by_cases hbf : ($rs).1 = .fuel))\n  match ← getGoals with\n  | gp :: gn :: rest =>\n    setGoals [gp]\n    evalTactic (← Q(tactic| (generalize hbr : $rs = BR at *; rcases BR with ⟨boc, bo⟩; simp only at hbf; subst hbf)))\n    let gp' ← getGoals\n    setGoals [gn]\n    evalTactic (← Q(tactic| rw [← F.runO_mono $vp $k ($k + $D) $m $o $st (by omega) hbf]))\n    let gn' ← getGoals\n    setGoals (gp' ++ gn' ++ rest)\n  | _ => throwError "bump_fuel: no case"\n\nopen Lean Elab Tactic Meta in\n/-- A recursive function's body, at a variable's fuel: case on the fuel of\n    the first run whose fuel is a variable (none left, or one more step),\n    not a call's body (its own call's is the induction's step). -/\nelab "peel_fuel" : tactic => do withMainContext do\n  let g ← instantiateMVars (← getMainTarget)\n  let isRun (e : Lean.Expr) : Bool := e.isAppOfArity QQF.runO 5 && (e.getArg! 1).isFVar &&\n    !((e.getArg! 4).isAppOfArity QQF.VStmt.rename 2 && ((e.getArg! 4).getArg! 1).isAppOfArity QQF.VFn.body 1)\n  let holds (e : Lean.Expr) : Bool := ((e.getArg! 4).find? (fun x => x.isConstOf QQF.VFn.body)).isSome\n  let some r := (g.find? (fun e => isRun e && holds e)).orElse (fun _ => g.find? isRun) | throwError "peel_fuel: no run at a variable's fuel"\n  let subs ← (← getMainGoal).cases (r.getArg! 1).fvarId! #[{ varNames := [] }, { varNames := [Qk] }]\n  replaceMainGoal (subs.map (·.mvarId)).toList\n\nopen Lean Elab Tactic Meta in\n/-- Fail on a goal for every slot (a frame's): a rewrite of its store under\n    the binder, with no bound on the slot to discharge, is a search that\n    ends nowhere; its own steps (Qintro y hyQ) come later. -/\nelab "not_forall" : tactic => do withMainContext do\n  if (← whnfR (← getMainTarget)).isForall then throwError "a goal for every slot"\n\nopen Lean Elab Tactic Meta in\n/-- A goal for slot QyQ: case on QyQ against each bound of a frame the\n    hypotheses state (Q∀ y, y < X → …Q, Q∀ y, X < y → …Q): below, at or\n    above it. -/\nelab "frame_cases" y:ident : tactic => withMainContext do\n  let yv ← getFVarFromUserName y.getId\n  let mut bs : Array Lean.Expr := #[]\n  for d in (← getLCtx) do\n    if !d.isImplementationDetail then\n      let t ← instantiateMVars d.type\n      if t.isForall then\n        let b := t.bindingBody!\n        if b.isForall then\n          let c := b.bindingDomain!\n          if c.isAppOfArity QQLT.lt 4 && !(c.getArg! 2).hasLooseBVars && (c.getArg! 3).hasLooseBVars then\n            bs := bs.push (c.getArg! 2)\n          if c.isAppOfArity QQLT.lt 4 && (c.getArg! 2).hasLooseBVars && !(c.getArg! 3).hasLooseBVars then\n            bs := bs.push (c.getArg! 3)\n  -- (only a bound through a store's QnvQ, a later call's base: those at Qb + iQ\n  -- are the slot list's)\n  let mut us : Array Lean.Expr := #[]\n  for x in bs do\n    if (x.find? (fun e => e.isConstOf QQA2.Mem.nv)).isSome && !(us.contains x) then us := us.push x\n  for x in us do\n    let xs ← Term.exprToSyntax x\n    let ys ← Term.exprToSyntax yv\n    evalTactic (← Q(tactic| all_goals (try (rcases Nat.lt_trichotomy $ys $xs with _hlt | _heq | _hgt))))\n\nopen Lean Elab Tactic Meta in\n/-- Take every existential hypothesis apart (its witness and its fact). -/\nelab "elim_exists" : tactic => do withMainContext do\n  for _ in [0:64] do\n    let g ← getMainGoal\n    let lctx := (← g.getDecl).lctx\n    let mut found : Option FVarId := none\n    for d in lctx do\n      if !d.isImplementationDetail && found.isNone then\n        if (← instantiateMVars d.type).isAppOf QQExists then found := some d.fvarId\n    match found with\n    | none => return\n    | some h =>\n      let subs ← g.cases h\n      replaceMainGoal (subs.map (·.mvarId)).toList\n\n`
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
@ __fm_simpset CoreIR ir ( Vec b ) reach b fns → String {
    : String r ( string_from `Nat.mod_lt, F.runO.eq_1, F.runO.eq_2, F.stepO.eq_1, F.stepO.eq_2, F.stepO.eq_3, F.stepO.eq_4, F.stepO.eq_5, F.stepO.eq_6, F.stepO.eq_7, F.stepO.eq_8, F.stepO.eq_10, F.stepO.eq_11, F.stepO.eq_12, F.stepO.eq_13, F.stepO.eq_14, F.stepO.eq_15, F.stepO.eq_16, F.stepO.eq_17, F.stepO.eq_18, F.stepO.eq_19, F.stepO.eq_20, F.run, F.step, VP, F.M.go, F.op2, F.op1, F.retO, F.emit, F.printInt, F.printText, F.vget, F.vlast, callStmtV, wrapParamsV, VStmt.rename, VRhs.rename, VExpr.rename, bindParams, lendSlot, callRen, Mem.set, upd, emptyMem, VRhs.eval, VExpr.eval, readInt, readNat, F.vecLen, F.sliceLen, BinOp.run, UnOp.run, closeScope, closeRbind, closeFrozen, closeBlock, dropAt, dropAlloc, Mem.remove, inoutArgs, VStmt.erase, VExpr.checks, BinOp.checked, F.ofBool, VExpr.ty, BinOp.resTy, UnOp.resTy, BinOp.isCmp, VRhs.checks, F.guard, F.Val.flat, textBytes, TPart.bytes, TPart.rename, intsOf, F.Val.all_flat_map_int, F.decBytes_length_lt, F.ownVec, F.takeVal, List.all_cons, List.all_nil, -List.all_eq_true` )
    : ~ i k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        ? & fns ( vec_at [b] reach k ) {
            ( string_push_str r `, vfn` ) ( string_push_int r ( __fm_vpix ir k ) )
            ( string_push_str r `, Model.«` ) ( string_push_str r ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) ) ( string_push_str r `»` )
        } {}
        = k + k 1
    }
    ^ r
}

// ── Equations of functions with loops (AGORA-1022) ─────────────────────
//
// A loop's equation is F.loop_agree's: the generator writes, for each loop
// of the function, its body as the translator wrote it (`S`), the relation
// `R` between a store and the loop's state (the state's slots hold its
// numbers, the body's own slots are free, and nothing else changed since
// the loop began), its rounds' lemma (`iter`, by the fixed tactic), and
// the function's equation, whose proof runs the function up to each loop,
// takes the loop from F.loop_agree (`loop_step`), and runs on.

// The text of `def vfn<idx>` in `head`, up to the next definition.
@ __fm_vfntext s head i idx → String {
    : String key ( string_from `def vfn` )
    ( string_push_int key idx ) ( string_push_str key ` : F.VFn :=` )
    : i a ( nurl_str_find head ( string_data key ) )
    ? < a 0 { ^ ( string_new ) } {}
    : String all ( string_from head )
    : String rest ( string_substr all a - ( string_len all ) a )
    : i z ( nurl_str_find ( string_data rest ) `\ndef ` )
    ? < z 0 { ^ rest } {}
    ^ ( string_substr rest 0 z )
}

// The index past the parenthesis that closes the one at `a` in `t`, or -1.
@ __fm_close s t i a → i {
    : i n ( nurl_str_len t )
    : ~ i d 0
    : ~ i k a
    ~ < k n {
        : i c ( nurl_str_get t k )
        ? == c 40 { = d + d 1 } {}
        ? == c 41 {
            = d - d 1
            ? == d 0 { ^ + k 1 } {}
        } {}
        = k + k 1
    }
    ^ -1
}

// The bodies of the loops of `vt` (`(.loop <body>)`), in the text's order.
@ __fm_loopbodies s vt → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : String t ( string_from vt )
    : ~ i from 0
    : ~ b go T
    ~ go {
        : String rest ( string_substr t from - ( string_len t ) from )
        : i p ( nurl_str_find ( string_data rest ) `(.loop ` )
        ? < p 0 { = go F } {
            : i a + + from p 7
            : i z ( __fm_close ( string_data t ) a )
            ? < z 0 { = go F } {
                ( vec_push [String] out ( string_substr t a - z a ) )
                = from a
            }
        }
    }
    ^ out
}

// The numbers after each `key` in `t` (the variables `(.letv <x>` binds).
@ __fm_nums_after s t s key → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : String all ( string_from t )
    : i kl ( nurl_str_len key )
    : ~ i from 0
    : ~ b go T
    ~ go {
        : String rest ( string_substr all from - ( string_len all ) from )
        : i p ( nurl_str_find ( string_data rest ) key )
        ? < p 0 { = go F } {
            : ~ i q + + from p kl
            : ~ i v 0
            : ~ i nd 0
            ~ & < q ( string_len all ) & >= ( nurl_str_get t q ) 48 <= ( nurl_str_get t q ) 57 {
                = v + * v 10 - ( nurl_str_get t q ) 48
                = nd + nd 1
                = q + q 1
            }
            ? > nd 0 { ( vec_push [i] out v ) } {}
            = from q
        }
    }
    ^ out
}

@ __fm_count s t i c → i {
    : ~ i r 0
    : ~ i k 0
    ~ < k ( nurl_str_len t ) { ? == ( nurl_str_get t k ) c { = r + r 1 } {} = k + k 1 }
    ^ r
}

// Component `i` of a state of `n` numbers, nested pairs (`st.2.1`).
@ __fm_proj s st i n i k → String {
    : String r ( string_from st )
    ? == n 1 { ^ r } {}
    : ~ i j 0
    ~ < j k { ( string_push_str r `.2` ) = j + j 1 }
    ? < k - n 1 { ( string_push_str r `.1` ) } {}
    ^ r
}

// The translator's slot of IR variable `id` (a parameter keeps its index,
// the others are past the result's slot), tolean's numbering.
@ __fm_tslot CoreFn fn i id → i { ^ ? < id . fn np id + id 1 }

// The text between `from` and `to` in `t` after the first `from`, or "".
@ __fm_between s t s from s to → String {
    : String all ( string_from t )
    : i a ( nurl_str_find t from )
    ? < a 0 { ^ ( string_new ) } {}
    : i a2 + a ( nurl_str_len from )
    : String rest ( string_substr all a2 - ( string_len all ) a2 )
    : i z ( nurl_str_find ( string_data rest ) to )
    ? < z 0 { ^ ( string_new ) } {}
    ^ ( string_substr rest 0 z )
}

// A function's equation for every argument (AGORA-1022), or why there is
// none: the lemmas a caller's proof uses of it (its term's fields, its
// loops' rounds, and `«f.body»`: from any store that holds its arguments at
// a base, its body's run is its model's, F.FnRel), and `«model_f_eq»`, its
// run from a store of its arguments ends, if it ends, as its model says.
// `slack`: each function's fuel margin, -1 for one with no equation.
@ __fm_fneq CoreIR ir i fi s head s ss inout ( Vec i ) slack ( Vec b ) blks → !String String {
    : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
    : String name ( string_clone . fn name )
    : i np . fn np
    : IBlocks bl ( _ix_blocks fn )
    : i vi ( __fm_vpix ir fi )
    : String vt ( __fm_vfntext head vi )
    ? == 0 ( string_len vt ) { ^ @ !String String { F ( string_from `no term of the function` ) } } {}
    // AGORA-1252: a body that binds a view (a literal's static text, or a
    // view of a buffer it owns) sweeps, at that binding's end, the blocks
    // the view referred to; an equation for every store of its arguments
    // would claim that no block of the store it was given is freed
    // (F.Frame), which holds only of a swept store, and the equation does
    // not assume one. No equation is claimed for it.
    ? >= ( nurl_str_find ( string_data vt ) `(.view ` ) 0 {
        ^ @ !String String { F ( string_from `a view bound in the body` ) } } {}
    // AGORA-1283: a body that binds a literal makes its text's block at the
    // store's next fresh address and sweeps it when the binding ends. Its
    // equation takes the store's blocks as premises: none at or above the
    // next fresh address, and none owning an address at or above it
    // (`hsb`, `hids`). The sweep then frees nothing the store had before
    // (F.sweepL_slit_alloc), as F.Frame says.
    : b slitp ( __fm_binds_lit head vi )
    : b blkp ( vec_at [b] blks fi )
    : ~ b nblkc F
    : ~ b ncall F
    : String vn ( string_from `vfn` ) ( string_push_int vn vi )
    : ( Vec String ) bodies ( __fm_loopbodies ( string_data vt ) )
    // the IR's loops and calls, in the order they run: a loop (no loop, call
    // or return inside, a state of numbers), or a call of a function with an
    // equation
    : ( Vec i ) lk ( vec_new [i] )
    : ( Vec i ) le ( vec_new [i] )
    : ( Vec i ) ev ( vec_new [i] )
    : ~ i dmax 0
    : ~ i k 0
    ~ < k ( _ix_nst fn ) {
        ? ( _ix_is fn k 0 `loop` ) {
            : i e ( vec_at [i] . bl endof k )
            : ~ i q + k 1
            ~ < q e {
                : ~ s callee ``
                ? ( _ix_is fn q 2 `call` ) { = callee ( _ix_w fn q 3 ) } {}
                ? ( _ix_is fn q 1 `call` ) { = callee ( _ix_w fn q 2 ) } {}
                : b fcall & & >= ( __fm_fidx ir callee ) 0 & == 0 ( __fm_printop callee ) == 0 ( __fm_vecop callee ) ! ( __fm_lenop callee )
                ? | | ( _ix_is fn q 0 `loop` ) ( _ix_is fn q 0 `ret` ) fcall {
                    ^ @ !String String { F ( string_from `a loop with a loop, a call or a return inside` ) }
                } {}
                = q + q 1
            }
            ( vec_push [i] ev - -1 ( vec_len [i] lk ) )
            ( vec_push [i] lk k ) ( vec_push [i] le e )
            = k e
        } {
            : ~ s callee ``
            ? ( _ix_is fn k 2 `call` ) { = callee ( _ix_w fn k 3 ) } {}
            ? ( _ix_is fn k 1 `call` ) { = callee ( _ix_w fn k 2 ) } {}
            : i ci ( __fm_fidx ir callee )
            ? & & == ci fi == 0 ( __fm_printop callee ) == 0 ( __fm_vecop callee ) {
                // (the function's own call: the induction's hypothesis; when
                // its equation takes its store's blocks, the same order as any
                // such call - one, and none before it: a call's frame does not
                // give the block premises back, AGORA-1296)
                ? ( vec_at [b] blks fi ) {
                    = nblkc T
                } {}
                = ncall T
                ( vec_push [i] ev FM_SELF )
            } { ? & & & >= ci 0 == 0 ( __fm_printop callee ) == 0 ( __fm_vecop callee ) ! ( __fm_lenop callee ) {
                    ? < ( vec_at [i] slack ci ) 0 { ^ @ !String String { F ( string_from `a call of a function with no equation` ) } } {}
                    // (a callee whose equation takes its store's blocks: the
                    // caller's take them too and hand them on, AGORA-1296 -
                    // for one such call: the store after it is the callee's
                    // frame, which says nothing of its blocks)
                    // (and none after another call: the store that call leaves
                    // is its frame, which says nothing of its blocks either)
                    ? ( vec_at [b] blks ci ) {
                        = nblkc T
                    } {}
                    = ncall T
                    ( vec_push [i] ev ci )
                    ? > ( vec_at [i] slack ci ) dmax { = dmax ( vec_at [i] slack ci ) } {}
                } {} }
        }
        = k + k 1
    }
    : i nl ( vec_len [i] lk )
    // (a recursive body that binds a literal inside a branch: the branch's
    // panic case leaves a goal open (481 s), with the bounds proved through
    // the call; refused - a literal bound before the first branch stays in
    // scope over every call, AGORA-1296)
    // (a body that binds a literal: its equation is proved for one literal,
    // over the store it was given, in straight-line code; a loop's rounds,
    // its own call's induction and a second literal's sweep over the first's
    // block do not carry the store's block premises yet, AGORA-1283)
    // (a call beside a literal: the store after it is the callee's frame,
    // which says nothing of its blocks; the literal's sweep needs them)
    // (a call beside a literal is proved: the callee's frame states its
    // blocks, F.BlkFrom, AGORA-1296 step 5)
    // (and a call of a literal-binding function beside the caller's own
    // literal: call_step_s proves the callee's block premises of the store
    // after it, split at the literal's block, AGORA-1296 step 6)
    // (a fresh text beside a literal: a value the model does not build yet;
    // a push beside one is proved, AGORA-1296)
    // (a call of a function whose equation takes its store's blocks, beside
    // the caller's own literal: its premises are of the store after the
    // literal, which the caller's (hsb, hids) do not state; refused until
    // they are proved over it, AGORA-1296)
    ? & slitp >= ( nurl_str_find ( string_data vt ) `(.text ` ) 0 {
        ^ @ !String String { F ( string_from `a fresh text beside a literal` ) }
    } {}
    ? != nl ( vec_len [String] bodies ) { ^ @ !String String { F ( string_from `the term's loops are not the IR's` ) } } {}
    // (a loop in a body that calls a literal-binding function: each slot
    // closed after the loop is known only through the loop's frame over
    // the call's, and simp's rewrites through both exceed its steps (475 s,
    // 7.5 GB) - not a missing bound (F.Frame states the bounds); AGORA-1296)
    ? & & blkp > nl 0 nblkc { ^ @ !String String { F ( string_from `a loop in a body that calls a literal-binding function` ) } } {}
    // (a literal bound inside a loop, in a body that calls: the loop's
    // relation states the store's block premises, which a call's frame
    // (F.Frame) does not give back; refused until it does, AGORA-1296)
    : ~ i lb 0
    ~ < lb ( vec_len [String] bodies ) {
        ? & >= ( nurl_str_find ( string_data ( vec_at [String] bodies lb ) ) `(.slit ` ) 0 >= ( nurl_str_find ( string_data vt ) `(.letcall ` ) 0 {
            ^ @ !String String { F ( string_from `a literal bound inside a loop, in a body that calls` ) }
        } {}
        = lb + lb 1
    }
    : String ssl ( string_from ss )
    ( string_push_str ssl `, F.Val.simple, F.pure_id, F.map_id, Except.map, F.toNat_lt_1, F.toNat_lt_8, F.toNat_lt_16, F.toNat_lt_32, F.toNat_lt_64, Prod.exists, F.IterRel, F.M.run_bind, F.M.run_pure, F.M.run_modify, F.M.run_throw` )
    // (the evaluator's clauses, the loop's left to F.loop_agree: __fm_simpset)
    : String ssf0 ( string_from ss )
    : String ssf ( string_from ( string_data ssf0 ) )
    ( string_push_str ssf `, F.Val.simple, F.pure_id, F.map_id, Except.map, F.toNat_lt_1, F.toNat_lt_8, F.toNat_lt_16, F.toNat_lt_32, F.toNat_lt_64, F.M.run_bind, F.M.run_pure, F.M.run_modify, F.M.run_throw, F.Step.st, List.getElem?_cons_zero, List.getElem?_cons_succ` )
    ? slitp { ( string_push_str ssf `, slitStore, F.Val.isView` ) } {}
    // the callees' fields
    : ~ i q 0
    ~ < q ( vec_len [i] ev ) {
        : i ci ( vec_at [i] ev q )
        ? | >= ci 0 == ci FM_SELF {
            : ~ i cv vi
            ? >= ci 0 { = cv ( __fm_vpix ir ci ) } {}
            ( string_push_str ssf `, «vfn` ) ( string_push_int ssf cv ) ( string_push_str ssf `.params», «vfn` ) ( string_push_int ssf cv )
            ( string_push_str ssf `.resTy», «vfn` ) ( string_push_int ssf cv ) ( string_push_str ssf `.resOwn», «vfn` ) ( string_push_int ssf cv ) ( string_push_str ssf `.nvars», «vfn` )
            ( string_push_int ssf cv ) ( string_push_str ssf `.ren»` )
        } {}
        = q + q 1
    }
    : String r ( string_from `-- fmodel: equation ` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `\n` )
    // the term's fields, for its callers
    : String ptx ( __fm_between ( string_data vt ) `params := ` `, resTy := ` )
    : String rtx ( __fm_between ( string_data vt ) `resTy := ` `, resOwn := ` )
    : String otx ( __fm_between ( string_data vt ) `resOwn := ` `, lends := ` )
    : String ntx ( __fm_between ( string_data vt ) `nvars := ` ` }` )
    ( string_push_str r `theorem «` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `.params» : ` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `.params = ` ) ( string_push_str r ( string_data ptx ) ) ( string_push_str r ` := rfl\n` )
    ( string_push_str r `theorem «` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `.resTy» : ` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `.resTy = ` ) ( string_push_str r ( string_data rtx ) ) ( string_push_str r ` := rfl\n` )
    ( string_push_str r `theorem «` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `.resOwn» : ` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `.resOwn = ` ) ( string_push_str r ( string_data otx ) ) ( string_push_str r ` := rfl\n` )
    ( string_push_str r `theorem «` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `.nvars» : ` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `.nvars = ` ) ( string_push_str r ( string_data ntx ) ) ( string_push_str r ` := rfl\n` )
    ( string_push_str r `theorem «` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `.ren» (args : List Var) (b : Nat) : callRen ` ) ( string_push_str r ( string_data ptx ) )
    ( string_push_str r ` args b = fun v => b + v :=\n  F.callRen_inp _ args b (by decide)\n\n` )
    : ( Vec String ) lsteps ( vec_new [String] )
    : ( Vec i ) fp ( __fm_nums_after ( string_data vt ) `(.letv ` )
    : ( Vec i ) fpa ( __fm_nums_after ( string_data vt ) `(.assign ` )
    : ( Vec i ) fpc ( __fm_nums_after ( string_data vt ) `(.letcall ` )
    : String bvar ( string_from `b` )
    : ~ i j 0
    ~ < j nl {
        : String body ( string_clone ( vec_at [String] bodies j ) )
        // (this loop binds a literal: its rounds need the store's block
        // premises, AGORA-1296; a loop that binds none states nothing of them,
        // as a call before it leaves no bound on the blocks, F.Frame)
        : b lslit & blkp >= ( nurl_str_find ( string_data body ) `(.slit ` ) 0
        ? | ( string_contains body `(.letcall` ) ( string_contains body `(.loop ` ) { ^ @ !String String { F ( string_from `a loop with a call or a loop inside` ) } } {}
        : ( Vec i ) sv ( __fm_loopstate fn ( vec_at [i] lk j ) ( vec_at [i] le j ) )
        : i ns ( vec_len [i] sv )
        : ( Vec i ) locs ( __fm_nums_after ( string_data body ) `(.letv ` )
        : String jn ( string_new ) ( string_push_int jn j )
        : String pre ( string_from `«` ) ( string_push_str pre ( string_data name ) ) ( string_push_str pre `.` )
        : String sname ( string_clone pre ) ( string_push_str sname `S` ) ( string_push_str sname ( string_data jn ) ) ( string_push_str sname `»` )
        : String rname ( string_clone pre ) ( string_push_str rname `R` ) ( string_push_str rname ( string_data jn ) ) ( string_push_str rname `»` )
        : String tname ( string_clone pre ) ( string_push_str tname `Ret` ) ( string_push_str tname ( string_data jn ) ) ( string_push_str tname `»` )
        : String iname ( string_clone pre ) ( string_push_str iname `iter` ) ( string_push_str iname ( string_data jn ) ) ( string_push_str iname `»` )
        : String lname ( string_from `Model.«` ) ( string_push_str lname ( string_data name ) ) ( string_push_str lname `».loop` ) ( string_push_str lname ( string_data jn ) )
        : String ty ( __fm_tuplety fn sv )
        ? ( string_contains ty `Array` ) { ^ @ !String String { F ( string_from `a loop whose state holds a Vec` ) } } {}
        // S, R, Ret
        ( string_push_str r `def ` ) ( string_push_str r ( string_data sname ) ) ( string_push_str r ` : F.VStmt := ` ) ( string_push_str r ( string_data body ) ) ( string_push_str r `\n\n` )
        ( string_push_str r `def ` ) ( string_push_str r ( string_data rname ) ) ( string_push_str r ` (b : Nat) (m0 m : Mem) (st : ` ) ( string_push_str r ( string_data ty ) ) ( string_push_str r `) : Prop :=\n  ` )
        : String frame ( string_from `∀ y, ` )
        : ~ i q 0
        ~ < q ns {
            : i id ( vec_at [i] sv q )
            : String w ( string_from `v` ) ( string_push_int w id )
            : i ww ( _ix_width ( __fm_postype fn ( __fm_pos fn ( string_data w ) ) ) )
            ? == ww 0 { ^ @ !String String { F ( string_from `a loop whose state is not a number` ) } } {}
            : String pj ( __fm_proj `st` ns q )
            : i ts ( __fm_tslot fn id )
            // (one the loop only reads keeps the value it had when the loop
            // began: the slot is the entry store's, and that holds the value)
            : ~ String sm ( string_from `m` )
            ? ! ( __fm_assigns fn ( vec_at [i] lk j ) ( vec_at [i] le j ) id ) {
                ( string_push_str r `m.st (b + ` ) ( string_push_int r ts ) ( string_push_str r `) = m0.st (b + ` ) ( string_push_int r ts ) ( string_push_str r `) ∧\n  ` )
                = sm ( string_from `m0` )
            } {}
            ( string_push_str r ( string_data sm ) ) ( string_push_str r `.st (b + ` ) ( string_push_int r ts ) ( string_push_str r `) = some ⟨false, some (.int ` ) ( string_push_str r ( string_data pj ) )
            ( string_push_str r `)⟩ ∧ ` ) ( string_push_str r ( string_data pj ) ) ( string_push_str r ` < 2 ^ ` ) ( string_push_int r ww ) ( string_push_str r ` ∧\n  ` )
            ( string_push_str frame `y ≠ b + ` ) ( string_push_int frame ts ) ( string_push_str frame ` → ` )
            = q + q 1
        }
        = q 0
        ~ < q ( vec_len [i] locs ) {
            ( string_push_str r `m.st (b + ` ) ( string_push_int r ( vec_at [i] locs q ) ) ( string_push_str r `) = none ∧ ` )
            ( string_push_str frame `y ≠ b + ` ) ( string_push_int frame ( vec_at [i] locs q ) ) ( string_push_str frame ` → ` )
            = q + q 1
        }
        ( string_push_str frame `m.st y = m0.st y` )
        ( string_push_str r `\n  (` ) ( string_push_str r ( string_data frame ) ) ( string_push_str r `)` )
        // (and the heap: a round allocates past what was there when the loop
        // began, and frees it again)
        // (and its blocks: the loop's start's, or ones owning only addresses
        // made since - a function's frame states them, F.Frame, AGORA-1296)
        // (and the function's own frame of variables: every round's store
        // holds them all, so a bound check on one of them, b + i < nv, is
        // decided in the rounds' proof as in the body's, AGORA-1296)
        ( string_push_str r ` ∧\n  m0.nid ≤ m.nid ∧ (∀ a, a < m0.nid → m.alloc a = m0.alloc a) ∧ m0.nv ≤ m.nv ∧\n  F.BlkFrom m0.nid m0.blk m.blk ∧ b + ` ) ( string_push_str r ( string_data ntx ) ) ( string_push_str r ` ≤ m.nv` )
        // (and, in a body whose equation takes its store's blocks, those
        // premises of every round's store: a literal a round binds is made
        // at fresh addresses below the next round's, AGORA-1296)
        ( string_push_str r ` ∧\n  (F.BlkNone m0.nid m0.blk → F.BlkBelow m0.nid m0.blk → F.BlkNone m.nid m.blk ∧ F.BlkBelow m.nid m.blk)` )
        ? lslit { ( string_push_str r ` ∧\n  (∀ j, m.nid ≤ j → m.blk j = none) ∧ (∀ j bl, m.blk j = some bl → ∀ i ∈ bl.tree.ids, i < m.nid)` ) } {}
        ( string_push_str r `\n\n` )
        ( string_push_str r `/-- The loop has no return: no round leaves it further than its block. -/\ndef ` ) ( string_push_str r ( string_data tname ) )
        ( string_push_str r ` (_ : Nat) (_ : Mem) (_ : Nat) (_ : Mem) (_ : Nat) : Prop := False\n\n` )
        // iter
        : i dj + * 2 ( __fm_count ( string_data body ) 40 ) 10
        : String xs ( __fm_tuple sv `x` )
        : String xpat ( string_new )
        ? == ns 0 { ( string_push_str xpat `_` ) } {
            ? == ns 1 { ( string_push_str xpat ( string_data xs ) ) } {
                : String inner ( string_substr xs 1 - ( string_len xs ) 2 )
                ( string_push_str xpat `⟨` ) ( string_push_str xpat ( string_data inner ) ) ( string_push_str xpat `⟩` )
            }
        }
        : String hpat ( string_from `⟨` )
        : String hnames ( string_new )
        = q 0
        ~ < q ns {
            ? ! ( __fm_assigns fn ( vec_at [i] lk j ) ( vec_at [i] le j ) ( vec_at [i] sv q ) ) {
                ( string_push_str hpat `h` ) ( string_push_int hpat q ) ( string_push_str hpat `'', ` )
            } {}
            ( string_push_str hpat `h` ) ( string_push_int hpat q ) ( string_push_str hpat `, h` ) ( string_push_int hpat q ) ( string_push_str hpat `', ` )
            ? > q 0 { ( string_push_str hnames ` ` ) } {}
            ( string_push_str hnames `h` ) ( string_push_int hnames q ) ( string_push_str hnames ` h` ) ( string_push_int hnames q ) ( string_push_str hnames `'` )
            // (the hypotheses of a slot the loop only reads, at their
            // normal form: simp reads the goal's slot `b` for `b + 0`)
            ? ! ( __fm_assigns fn ( vec_at [i] lk j ) ( vec_at [i] le j ) ( vec_at [i] sv q ) ) {
                ( string_push_str hnames ` h` ) ( string_push_int hnames q ) ( string_push_str hnames `''` )
            } {}
            = q + q 1
        }
        = q 0
        ~ < q ( vec_len [i] locs ) { ( string_push_str hpat `l` ) ( string_push_int hpat q ) ( string_push_str hpat `, ` ) = q + q 1 }
        ( string_push_str hpat ? lslit `hfr, hnid, hal, hnv, hbf, hnvb, hbd, hsb, hids⟩` `hfr, hnid, hal, hnv, hbf, hnvb, hbd⟩` )
        // (a round's slots are read through A2.upd_same and A2.upd_ne, not by
        // unfolding upd: a loop that keeps a constant in a slot nests one
        // more update a round, and the unfolded ifs grow past any budget)
        : String ssj ( string_replace ( string_clone ssl ) `, upd, ` `, ` )
        ? slitp { ( string_push_str ssj `, slitStore, F.Val.isView` ) } {}
        ( string_push_str ssj `, ` ) ( string_push_str ssj ( string_data rname ) ) ( string_push_str ssj `, ` ) ( string_push_str ssj ( string_data tname ) )
        ( string_push_str ssj `, ` ) ( string_push_str ssj ( string_data lname ) )
        ( string_push_str r `set_option maxHeartbeats 10000000 in\ntheorem ` ) ( string_push_str r ( string_data iname ) ) ( string_push_str r ` (b : Nat) (m0 : Mem) : ∀ k m o x, ` ) ( string_push_str r ( string_data rname ) )
        ( string_push_str r ` b m0 m x →\n    F.IterRel (` ) ( string_push_str r ( string_data rname ) ) ( string_push_str r ` b m0) (` ) ( string_push_str r ( string_data tname ) )
        ( string_push_str r ` b m0) (F.runO VP (k + ` ) ( string_push_int r dj ) ( string_push_str r `) m o (` ) ( string_push_str r ( string_data sname ) )
        ( string_push_str r `.rename (fun v => b + v))) ((` ) ( string_push_str r ( string_data lname ) ) ( string_push_str r ` x).run.run o) := by\n` )
        ( string_push_str r `  intro k m o ` ) ( string_push_str r ( string_data xpat ) ) ( string_push_str r ` ` ) ( string_push_str r ( string_data hpat ) ) ( string_push_str r `\n` )
        ? > ns 0 { ( string_push_str r `  try simp at ` ) ( string_push_str r ( string_data hnames ) ) ( string_push_str r `\n` ) } {}
        ( string_push_str r `  simp only [` ) ( string_push_str r ( string_data sname ) ) ( string_push_str r `, F.VStmt.rename, F.VRhs.rename, F.VExpr.rename]\n` )
        ( string_push_str r `  simp (config := { maxSteps := 4000000 }) (disch := omega) [` ) ( string_push_str r ( string_data ssj ) ) ( string_push_str r `, F.ite_lt_pos, *]\n` )
        ( string_push_str r `  repeat' (first | rfl | (split_cmp <;> simp (config := { maxSteps := 4000000 }) (disch := omega) [` ) ( string_push_str r ( string_data ssj ) ) ( string_push_str r `, F.ite_lt_pos, *]))\n` )
        ( string_push_str r `  all_goals (try and_intros)\n` )
        // (the heap's frame: what a round allocates is past every address
        // the loop began with)
        ( string_push_str r `  all_goals (try (intro a ha; simp (disch := omega) [F.eq_false_of_lt, hal a ha]; done))\n` )
        ( string_push_str r `  all_goals (try (intros; simp [upd, *]))\n` )
        ( string_push_str r `  all_goals (try (blk_frame; done))\n  all_goals (try (bnd_frame; done))\n` )
        ? lslit { ( string_push_str r `  all_goals (try (sweep_frame; done))\n  all_goals (try (rnd_hsb; done))\n  all_goals (try (rnd_hids; done))\n` ) } {}
        ( string_push_str r `  all_goals (try omega)\n\n` )
        // the body's step through this loop, at its base b
        : String mpat ( string_new )
        ? == ns 0 { ( string_push_str mpat `⟨_⟩` ) } {
            ( string_push_str mpat `⟨` ) ( string_push_str mpat ( string_data xpat ) ) ( string_push_str mpat `⟩` )
        }
        : String st ( string_from `  all_goals (try (loop_step ` )
        ( string_push_str st ( string_data rname ) ) ( string_push_str st ` b ` ) ( string_push_str st ( string_data tname ) ) ( string_push_str st ` (` )
        ( string_push_str st ( string_data iname ) ) ( string_push_str st ` b) ` ) ( string_push_int st dj ) ( string_push_str st `))\n  all_goals (try (clear hL hML))\n` )
        ( string_push_str st `  all_goals (try (rcases L with ⟨_ | ⟨m', p⟩ | ⟨m', _ | e⟩ | _ | _, o1⟩ <;> rcases ML with ⟨_ | (` ) ( string_push_str st ( string_data mpat ) )
        ( string_push_str st ` | ` ) ( string_push_str st ( string_data mpat ) ) ( string_push_str st ` | v), o2⟩ <;> simp [F.LoopRel, ` )
        ( string_push_str st ( string_data rname ) ) ( string_push_str st `, ` ) ( string_push_str st ( string_data tname ) ) ( string_push_str st `, Prod.exists] at hrel))\n` )
        ( vec_push [String] lsteps st )
        = j + j 1
    }
    // the body's lemma
    : ~ i w 64
    : ~ String rt ( string_from `⟨64, true⟩` )
    ? == 0 ( nurl_str_eq ( string_data . fn ret ) `void` ) {
        = rt \ ( __fm_ity ( string_data . fn ret ) )
        = w ( _ix_width ( string_data . fn ret ) )
    } {}
    : String binders ( string_new )
    : String hyps ( string_new )
    : String pres ( string_new )
    : String args ( string_new )
    : String hnm ( string_new )
    : String pnm ( string_new )
    : ~ String store ( string_new )
    ( string_push_str store `(emptyMem ` ) ( string_push_int store + np 2 ) ( string_push_str store `)` )
    : ~ i pa 0
    = k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? == . cv kind 0 {
            : i pw ( _ix_width ( string_data . cv ty ) )
            ? == pw 0 { ^ @ !String String { F ( string_from `a parameter that is not a number` ) } } {}
            ( string_push_str binders ` (a` ) ( string_push_int binders pa ) ( string_push_str binders ` : Nat)` )
            ( string_push_str hyps ` (h` ) ( string_push_int hyps pa ) ( string_push_str hyps ` : a` ) ( string_push_int hyps pa )
            ( string_push_str hyps ` < 2 ^ ` ) ( string_push_int hyps pw ) ( string_push_str hyps `)` )
            ( string_push_str pres `\n    (hp` ) ( string_push_int pres pa ) ( string_push_str pres ` : m.st ` )
            ? == pa 0 { ( string_push_str pres `b` ) } { ( string_push_str pres `(b + ` ) ( string_push_int pres pa ) ( string_push_str pres `)` ) }
            ( string_push_str pres ` = some ⟨false, some (.int a` ) ( string_push_int pres pa ) ( string_push_str pres `)⟩)` )
            ( string_push_str args ` a` ) ( string_push_int args pa )
            ( string_push_str hnm ` h` ) ( string_push_int hnm pa ) ( string_push_str pnm ` hp` ) ( string_push_int pnm pa )
            : String st2 ( string_from `(` )
            ( string_push_str st2 ( string_data store ) ) ( string_push_str st2 `.set ` ) ( string_push_int st2 pa )
            ( string_push_str st2 ` ⟨false, some (.int a` ) ( string_push_int st2 pa ) ( string_push_str st2 `)⟩)` )
            = store st2
            = pa + pa 1
        } {}
        = k + k 1
    }
    : i d0 + * 2 ( __fm_count ( string_data vt ) 40 ) 20
    : i sl + d0 dmax
    : b rec ( __fm_isrec ir fi )
    : String model ( string_from `(Model.«` ) ( string_push_str model ( string_data name ) ) ( string_push_str model `»` )
    ? rec { ( string_push_str model ` d` ) } {}
    ( string_push_str model ( string_data args ) ) ( string_push_str model `)` )
    // (the equation's model: a recursive one at the bound's depth)
    : String meq ( string_from `(Model.«` ) ( string_push_str meq ( string_data name ) ) ( string_push_str meq `»` )
    ? rec { ( string_push_str meq ` ` ) ( string_push_str meq FM_BOUND ) } {}
    ( string_push_str meq ( string_data args ) ) ( string_push_str meq `)` )
    : String brun ( string_from `F.runO VP k m o (` ) ( string_push_str brun ( string_data vn ) ) ( string_push_str brun `.body.rename (fun v => b + v))` )
    : String ssb ( string_clone ssf )
    // (a recursive model is unfolded once, at its depth's successor: its own
    // call stays a call, for the induction's step)
    ? ! rec { ( string_push_str ssb `, Model.«` ) ( string_push_str ssb ( string_data name ) ) ( string_push_str ssb `»` ) } {}
    : String sim ( string_from `simp (config := { maxSteps := 4000000 }) (disch := omega) [` ) ( string_push_str sim ( string_data ssb ) ) ( string_push_str sim `, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]` )
    // (a recursive function's statement is a definition: the induction's
    // hypothesis, of it at less fuel, is then no rewrite that simp would
    // try against its own body's run)
    ? rec {
        ( string_push_str r `/-- The body of ` ) ( string_push_str r ( string_data name ) )
        ( string_push_str r ` at fuel k, from any store that holds its arguments at a base: its run is its model's (F.FnRel) at any depth from k. -/\ndef «` )
    } {
        ( string_push_str r `set_option maxHeartbeats 10000000 in\n/-- The body of ` ) ( string_push_str r ( string_data name ) )
        ( string_push_str r `, from any store that holds its arguments at a base: its run is its model's (F.FnRel). -/\ntheorem «` )
    }
    ( string_push_str r ( string_data name ) )
    // (a recursive function's lemma takes the fuel first, then the
    // model's depth, at least the fuel: by induction on the fuel, a call of
    // its own runs on less)
    ? rec {
        ( string_push_str r `.P» (k : Nat) : Prop :=\n    ∀ (d : Nat) (_ : k ≤ d) (b : Nat)` ) ( string_push_str r ( string_data binders ) ) ( string_push_str r ( string_data hyps ) )
        ( string_push_str r ` (hk : k + ` ) ( string_push_int r sl ) ( string_push_str r ` ≤ 18446744073709551616) (m : Mem) (o : List Nat)` )
    } {
        ( string_push_str r `.body» (b : Nat)` ) ( string_push_str r ( string_data binders ) ) ( string_push_str r ( string_data hyps ) )
        ( string_push_str r ` (k : Nat) (hk : k + ` ) ( string_push_int r sl ) ( string_push_str r ` ≤ 18446744073709551616) (m : Mem) (o : List Nat)` )
    }
    ( string_push_str r ( string_data pres ) )
    ( string_push_str r `\n    (hr : m.st (b + ` ) ( string_push_int r np ) ( string_push_str r `) = some ⟨false, none⟩) (hfresh : ∀ y, b + ` ) ( string_push_int r np ) ( string_push_str r ` < y → m.st y = none)\n    (hnv : m.nv = b + ` ) ( string_push_str r ( string_data ntx ) ) ( string_push_str r `)` )
    ? blkp { ( string_push_str r ` (hsb : ∀ j, m.nid ≤ j → m.blk j = none) (hids : ∀ j bl, m.blk j = some bl → ∀ i ∈ bl.tree.ids, i < m.nid)` ) } {}
    ? rec { ( string_push_str r `,` ) } { ( string_push_str r ` :` ) }
    ( string_push_str r `\n    F.FnRel b ` )
    ( string_push_int r np ) ( string_push_str r ` ` ) ( string_push_int r w ) ( string_push_str r ` m (` ) ( string_push_str r ( string_data brun ) ) ( string_push_str r `) (` ) ( string_push_str r ( string_data model ) ) ( string_push_str r `.run.run o)` )
    ? rec {
        ( string_push_str r `\n\nset_option maxHeartbeats 10000000 in\n/-- The body of ` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `, by induction on the fuel: a call of its own runs on less. -/\ntheorem «` )
        ( string_push_str r ( string_data name ) ) ( string_push_str r `.body» (k : Nat) : «` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `.P» k` )
    } {}
    ( string_push_str r ` := by\n` )
    // (the step after each loop or call: a recursive body's fuel is peeled
    // a step at a time, as its runs need it)
    : String nxt ( string_new )
    ? rec {
        ( string_push_str r `  induction k using Nat.strongRecOn with\n  | _ k ih =>\n  unfold «` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `.P»\n  intro d hd b` ) ( string_push_str r ( string_data args ) ) ( string_push_str r ( string_data hnm ) )
        ( string_push_str r ` hk m o` ) ( string_push_str r ( string_data pnm ) ) ( string_push_str r ? blkp ` hr hfresh hnv hsb hids\n  rcases d with _ | d` ` hr hfresh hnv\n  rcases d with _ | d` )
        ( string_push_str r `\n  · obtain rfl : k = 0 := by omega\n    simp [F.runO, F.FnRel]\n  simp only [` )
        ( string_push_str r ( string_data vn ) ) ( string_push_str r `, Model.«` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `»]\n` )
        // (a call's step as soon as its body's run is in the goal: a run
        // left at a variable's fuel is copied by each step around it)
        : String calts ( string_new )
        : ~ i cq 0
        ~ < cq ( vec_len [i] ev ) {
            : i ci ( vec_at [i] ev cq )
            : String cs ( string_new )
            ? == ci FM_SELF { ( string_push_str cs `ih Model.«` ) ( string_push_str cs ( string_data name ) ) ( string_push_str cs `» ` ) ( string_push_str cs ( string_data vn ) ) ( string_push_str cs ` 2` ) } {
                ? >= ci 0 {
                    : CoreFn cf ( vec_at [CoreFn] . ir fns ci )
                    ( string_push_str cs `«` ) ( string_push_str cs ( string_data . cf name ) ) ( string_push_str cs `.body» Model.«` ) ( string_push_str cs ( string_data . cf name ) )
                    ( string_push_str cs `» vfn` ) ( string_push_int cs ( __fm_vpix ir ci ) ) ( string_push_str cs ? ( __fm_isrec ir ci ) ` 1` ` 0` )
                } {}
            }
            // (a callee whose equation takes its store's blocks - the
            // function itself, when it binds a literal - by call_step_s)
            : b csb | & == ci FM_SELF blkp & >= ci 0 ( vec_at [b] blks ci )
            ? & > ( string_len cs ) 0 ! ( string_contains calts ( string_data cs ) ) {
                ( string_push_str calts ? csb ` | (call_step_s ` ` | (call_step ` ) ( string_push_str calts ( string_data cs ) )
                ( string_push_str calts `; (try (clear hL hML)); (try (rcases L with ⟨_ | ⟨m', p⟩ | ⟨m', e⟩ | _ | _, o1⟩ <;> rcases ML with ⟨_ | v, o2⟩ <;> simp [F.FnRel, F.Frame] at hrel)); all_goals (try (obtain ⟨rfl, hrel⟩ := hrel)); all_goals (repeat' (obtain ⟨_, hrel⟩ := hrel)); all_goals (try elim_exists))` )
            } {}
            = cq + cq 1
        }
        ( string_push_str nxt `  repeat' (first | (split_cmp <;> ` ) ( string_push_str nxt ( string_data sim ) ) ( string_push_str nxt `)` ) ( string_push_str nxt ( string_data calts ) ) ( string_push_str nxt ` | (bump_fuel ` ) ( string_push_int nxt d0 ) ( string_push_str nxt ` <;> ` ) ( string_push_str nxt ( string_data sim ) ) ( string_push_str nxt `) | (peel_fuel <;> ` ) ( string_push_str nxt ( string_data sim ) )
        ( string_push_str nxt `) | ` ) ( string_push_str nxt ( string_data sim ) ) ( string_push_str nxt `)\n  all_goals (try (simp [F.FnRel]; done))\n` )
        ( string_push_str r ( string_data nxt ) )
    } {
        ( string_push_str r `  by_cases hf : (` ) ( string_push_str r ( string_data brun ) ) ( string_push_str r `).1 = .fuel\n` )
        ( string_push_str r `  · revert hf; rcases ` ) ( string_push_str r ( string_data brun ) ) ( string_push_str r ` with ⟨oc, o1⟩; intro hf; simp at hf; subst hf; simp [F.FnRel]\n` )
        ( string_push_str r `  rw [← F.runO_mono VP k (k + ` ) ( string_push_int r d0 ) ( string_push_str r `) _ _ _ (by omega) hf]\n  clear hf\n  simp only [` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r `]\n  ` ) ( string_push_str r ( string_data sim ) ) ( string_push_str r `\n` )
        // (a body's own allocation beside a literal: its free first asks that
        // the literal's sweep left it allocated, F.BlkSplit just above it;
        // then the run goes on)
        ? & slitp >= ( nurl_str_find ( string_data vt ) `(.new ` ) 0 { ( string_push_str r `  all_goals (try (repeat view_alloc_step))\n  all_goals (try (` ) ( string_push_str r ( string_data sim ) ) ( string_push_str r `))\n` ) } {}
        ( string_push_str nxt `  all_goals (try (` ) ( string_push_str nxt ( string_data sim ) ) ( string_push_str nxt `))\n` )
    }
    : ~ i lj 0
    = q 0
    ~ < q ( vec_len [i] ev ) {
        : i ci ( vec_at [i] ev q )
        : String cstep ( string_new )
        ? == ci FM_SELF {
            ( string_push_str cstep `ih Model.«` ) ( string_push_str cstep ( string_data name ) ) ( string_push_str cstep `» ` ) ( string_push_str cstep ( string_data vn ) ) ( string_push_str cstep ` 2` )
        } { ? >= ci 0 {
                : CoreFn cf ( vec_at [CoreFn] . ir fns ci )
                ( string_push_str cstep `«` ) ( string_push_str cstep ( string_data . cf name ) ) ( string_push_str cstep `.body» Model.«` ) ( string_push_str cstep ( string_data . cf name ) )
                ( string_push_str cstep `» vfn` ) ( string_push_int cstep ( __fm_vpix ir ci ) )
                ? ( __fm_isrec ir ci ) { ( string_push_str cstep ` 1` ) } { ( string_push_str cstep ` 0` ) }
            } {} }
        ? == 0 ( string_len cstep ) {
            ( string_push_str r ( string_data ( vec_at [String] lsteps lj ) ) )
            = lj + lj 1
        } {
            : b cblk | & == ci FM_SELF blkp & >= ci 0 ( vec_at [b] blks ci )
            ( string_push_str r ? cblk `  all_goals (try (call_step_s ` `  all_goals (try (call_step ` ) ( string_push_str r ( string_data cstep ) ) ( string_push_str r `))\n  all_goals (try (clear hL hML))\n` )
            ( string_push_str r `  all_goals (try (rcases L with ⟨_ | ⟨m', p⟩ | ⟨m', e⟩ | _ | _, o1⟩ <;> rcases ML with ⟨_ | v, o2⟩ <;> simp [F.FnRel, F.Frame] at hrel))\n` )
        }
        ( string_push_str r `  all_goals (try (obtain ⟨rfl, hrel⟩ := hrel))\n  all_goals (repeat' (obtain ⟨_, hrel⟩ := hrel))\n  all_goals (try elim_exists)\n` )
        ( string_push_str r ( string_data nxt ) )
        ( string_push_str r `  repeat' (first | rfl | (split_cmp <;> ` ) ( string_push_str r ( string_data sim ) ) ( string_push_str r `))\n` )
        = q + q 1
    }
    // the frame: what the body leaves, slot by slot (each slot it binds, or
    // none of them), and the heap
    : String disj ( string_new )
    : String pat ( string_new )
    : String conj ( string_new )
    : ( Vec i ) all ( vec_new [i] )
    ( vec_push [i] all np )
    = q 0
    ~ < q ( vec_len [i] fp ) { ( vec_push [i] all ( vec_at [i] fp q ) ) = q + q 1 }
    = q 0
    ~ < q ( vec_len [i] fpa ) { ( vec_push [i] all ( vec_at [i] fpa q ) ) = q + q 1 }
    = q 0
    ~ < q ( vec_len [i] fpc ) { ( vec_push [i] all ( vec_at [i] fpc q ) ) = q + q 1 }
    // (and a callee's frame, from the body's own last slot on: its
    // parameters and its result, which it leaves empty)
    : ~ i cmax -1
    = q 0
    ~ < q ( vec_len [i] ev ) {
        : i ci ( vec_at [i] ev q )
        ? == ci FM_SELF { ? > np cmax { = cmax np } {} } {}
        ? >= ci 0 { : i cnp . ( vec_at [CoreFn] . ir fns ci ) np ? > cnp cmax { = cmax cnp } {} } {}
        = q + q 1
    }
    // (every slot from the first parameter's to the last the body or a
    // callee binds: past them, each frame's bound is below the slot)
    ?? ( core_parse_int ( string_data ntx ) ) {
        T nvs → { = q 0 ~ <= q + nvs cmax { ( vec_push [i] all q ) = q + q 1 } }
        F → {}
    }
    : ( Vec i ) uq ( vec_new [i] )
    = q 0
    ~ < q ( vec_len [i] all ) {
        : i x ( vec_at [i] all q )
        : ~ b seen F
        : ~ i z 0
        ~ < z ( vec_len [i] uq ) { ? == ( vec_at [i] uq z ) x { = seen T } {} = z + z 1 }
        ? ! seen {
            ( vec_push [i] uq x )
            ? > ( string_len disj ) 0 { ( string_push_str disj ` ∨ ` ) ( string_push_str pat ` | ` ) ( string_push_str conj ` ∧ ` ) } {}
            ( string_push_str disj `y = b + ` ) ( string_push_int disj x ) ( string_push_str pat `rfl` )
            ( string_push_str conj `y ≠ b + ` ) ( string_push_int conj x )
        } {}
        = q + q 1
    }
    // (the induction's hypothesis is no rewrite for the frame's goals)
    ? rec { ( string_push_str r `  all_goals (try clear ih)\n` ) } {}
    ( string_push_str r `  all_goals (try and_intros)\n  all_goals (try (not_forall; simp (disch := omega) [upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]))\n  all_goals (try unfold F.Frame)\n` )
    ( string_push_str r `  all_goals (try and_intros)\n  all_goals (try rfl)\n  all_goals (try omega)\n  all_goals (try (not_forall; dsimp only; omega))\n  all_goals (try (simp [F.FnRel]; done))\n` )
    // (a goal for every slot: slot by slot, each the body binds, and the rest)
    ( string_push_str r `  all_goals (try (not_forall; simp (disch := omega) [upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]; done))\n` )
    ( string_push_str r `  all_goals (try (intro y hy; have hc : ` ) ( string_push_str r ( string_data disj ) ) ( string_push_str r ` ∨ (` ) ( string_push_str r ( string_data conj ) )
    ( string_push_str r `) := by omega\n                  rcases hc with ` ) ( string_push_str r ( string_data pat ) ) ( string_push_str r ` | hc <;> first | (exfalso; omega) | simp (disch := omega) [upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]; done))\n` )
    // (a call's frame at a base the calls before it left: y against its bounds first)
    ( string_push_str r `  all_goals (try (intro y hy; frame_cases y; all_goals (have hc : ` ) ( string_push_str r ( string_data disj ) ) ( string_push_str r ` ∨ (` ) ( string_push_str r ( string_data conj ) )
    ( string_push_str r `) := (by omega); rcases hc with ` ) ( string_push_str r ( string_data pat ) ) ( string_push_str r ` | hc <;> first | (exfalso; omega) | simp (disch := omega) [upd, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]; done)))\n` )
    ( string_push_str r `  all_goals (try (intro a ha; simp (disch := omega) [F.eq_false_of_lt, *]; done))\n` )
    // (each literal's sweep, and its copies': a view of a block made at a
    // fresh address, which no block owning an address below m.nid holds,
    // F.sweepL_view_alloc; the side condition by cases on the block)
    ( string_push_str r `  all_goals (try (blk_frame; done))\n  all_goals (try (bnd_frame; done))\n` )
    ? slitp { ( string_push_str r `  all_goals (try sweep_frame)\n` ) } {}
    ( string_push_str r `\n` )
    // the function's equation, from a store of its arguments
    : String crun ( string_from `F.runO VP k (` )
    ( string_push_str crun ( string_data store ) ) ( string_push_str crun `.set ` ) ( string_push_int crun np )
    ( string_push_str crun ` ⟨false, some (.int 0)⟩) [] (.letcall ` ) ( string_push_int crun + np 1 ) ( string_push_str crun ` ` ) ( string_push_int crun vi ) ( string_push_str crun ` [` )
    = k 0
    ~ < k np { ? > k 0 { ( string_push_str crun `, ` ) } {} ( string_push_int crun k ) = k + k 1 }
    ( string_push_str crun `] (.assign ` ) ( string_push_int crun np ) ( string_push_str crun ` (.expr (.tvar ` ) ( string_push_str crun ( string_data rt ) ) ( string_push_str crun ` ` ) ( string_push_int crun + np 1 )
    ( string_push_str crun `))))` )
    : String run ( string_from `F.retO (` )
    ( string_push_str run ( string_data crun ) ) ( string_push_str run `) ` ) ( string_push_str run ( string_data rt ) ) ( string_push_str run ` ` ) ( string_push_int run np )
    : String ssc ( string_clone ssf )
    ( string_push_str ssc `, «` ) ( string_push_str ssc ( string_data vn ) ) ( string_push_str ssc `.params», «` ) ( string_push_str ssc ( string_data vn ) )
    ( string_push_str ssc `.resTy», «` ) ( string_push_str ssc ( string_data vn ) ) ( string_push_str ssc `.resOwn», «` ) ( string_push_str ssc ( string_data vn ) ) ( string_push_str ssc `.nvars», «` )
    ( string_push_str ssc ( string_data vn ) ) ( string_push_str ssc `.ren»` )
    : String simc ( string_from `simp (config := { maxSteps := 4000000 }) (disch := omega) [` ) ( string_push_str simc ( string_data ssc ) ) ( string_push_str simc `, F.eq_false_of_lt, F.eq_false_of_gt, F.ite_lt_pos, *]` )
    : i dc + d0 20
    // (the function's term is opaque here: call_step relates its body's run
    // by the body lemma; unfolded, whnf would run the body itself, all of
    // a loop whose bound and start are constants, AGORA-1296)
    ( string_push_str r `attribute [local irreducible] ` ) ( string_push_str r ( string_data vn ) ) ( string_push_str r ` in\n` )
    ( string_push_str r `set_option maxHeartbeats 10000000 in\n/-- ` ) ( string_push_str r ( string_data name ) )
    ( string_push_str r `, for every argument of its types: a run of it that ends within 2 ^ 63 steps ends as its model says. -/\ntheorem «model_` )
    ( string_push_str r ( string_data name ) ) ( string_push_str r `_eq»` ) ( string_push_str r ( string_data binders ) ) ( string_push_str r ( string_data hyps ) )
    ( string_push_str r ` (k : Nat) (hk : k < 2 ^ 63) :\n    F.EndsAs (` ) ( string_push_str r ( string_data run ) ) ( string_push_str r `) ` ) ( string_push_str r ( string_data meq ) ) ( string_push_str r `.go := by\n` )
    ( string_push_str r `  unfold F.EndsAs\n  by_cases hf : (` ) ( string_push_str r ( string_data crun ) ) ( string_push_str r `).1 = .fuel\n  · left; simp [F.retO, hf]\n` )
    ( string_push_str r `  rw [← F.runO_mono VP k (k + ` ) ( string_push_int r dc ) ( string_push_str r `) _ _ _ (by omega) hf]\n  clear hf\n  simp [` ) ( string_push_str r ( string_data ssc ) ) ( string_push_str r `, *]\n` )
    ( string_push_str r ? blkp `  all_goals (try (call_step_s «` `  all_goals (try (call_step «` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `.body» Model.«` ) ( string_push_str r ( string_data name ) ) ( string_push_str r `» ` ) ( string_push_str r ( string_data vn ) )
    ? rec { ( string_push_str r ` 1))\n` ) } { ( string_push_str r ` 0))\n` ) }
    ( string_push_str r `  all_goals (try (clear hL hML))\n  all_goals (try (rcases L with ⟨_ | ⟨m', p⟩ | ⟨m', e⟩ | _ | _, o1⟩ <;> rcases ML with ⟨_ | v, o2⟩ <;> simp [F.FnRel, F.Frame] at hrel))\n` )
    ( string_push_str r `  all_goals (try (obtain ⟨rfl, hrel⟩ := hrel))\n  all_goals (repeat' (obtain ⟨_, hrel⟩ := hrel))\n  all_goals (try elim_exists)\n  all_goals (try (` ) ( string_push_str r ( string_data simc ) ) ( string_push_str r `))\n\n` )
    ( vec_put [i] slack fi sl )
    ^ @ !String String { T r }
}

// The model file of a values IR, or why there is none.
// The translation of a values IR twice (AGORA-1111): the plain term P, the
// values mode's term read as the value layer's VP (`def vfnK : F.VFn`,
// `def VP : F.VProg := [vfn0, …]`), and `theorem vp_erase : F.VProg.erase VP
// = P := rfl`. `mode` 0 (`vterm`): with the plain term's entry and its
// `#eval` check after them; 1 (`fmodel`): without them, and F opened, for
// the model and its equations; 2 (a bundle's Model.lean):
// F opened, the entry kept and the check stated as a theorem, `pv_cert :
// C.certOK2B P entry 1 = true` (Cert.verdict's form: the verified checker
// accepts P, so C.Cert's M.safe and M.leak hold of it).
@ fm_vterm_text s text i mode → !String String {
    : String plain \ ( tolean_translate_erased text )
    : String vals \ ( tolean_translate_values text )
    // (forms of A2's that `F.VRhs` lacks: a term with one is none of its)
    ? | | >= ( nurl_str_find ( string_data vals ) `(.borrow ` ) 0 >= ( nurl_str_find ( string_data vals ) `(.undef ` ) 0 >= ( nurl_str_find ( string_data vals ) `(.sat ` ) 0 {
        ^ @ !String String { F ( string_from `a borrow, an element read through a view, or a place given its value later, which the value layer has no form for (values)` ) }
    } {}
    // (every other such form, by the list a model is held against: fmodel_gen
    // asks it of the modes that make one)
    ? == mode 0 {
        : String un ( __fm_vp_unrun ( string_data vals ) )
        ? > ( string_len un ) 0 { ^ @ !String String { F ( __fm_err `a construct the value layer does not run: .` ( string_data un ) ) } } {}
    } {}
    : ~ String v ( string_replace vals `def fn` `def vfn` )
    = v ( string_replace v `: Fn :=` `: F.VFn :=` )
    = v ( string_replace v `def P : Prog := [fn` `def VP : F.VProg := [vfn` )
    = v ( string_replace v `, fn` `, vfn` )
    : i a ( nurl_str_find ( string_data v ) `def vfn` )
    : i z ( nurl_str_find ( string_data v ) `def entry` )
    ? | < a 0 < z a { ^ @ !String String { F ( string_from `internal: the values term has no functions` ) } } {}
    : String vdefs ( string_substr v a - z a )
    : ~ String out ( string_replace plain `import C.A2Prog` ? == mode 2 `import C.A2Prog\nimport C.Cert\nimport F` `import C.A2Prog\nimport F` )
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
// (tests/nurl-cert_test.sh holds the list against those definitions.)
@ __fm_unrun s w → b {
    : ( Slice u ) t ( slice_of_str `borrow sat remove pack arcNew arcClone arcGet lockNew lockClone atomic chanSend chanRecv chanClose rwRead rwTryRead rwTryWrite cellNew cellClone glob lockTake lockRestore take free letrec catchR unpair callc letd scopeD edit withLock scopeL insert withElem callcE takeB give dup fold lent splitOff undef` )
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
    // the functions that call themselves (a call of another function back
    // is mutual recursion, which has no model yet)
    : ~ String recs ( string_from ` ` )
    = k 0
    ~ < k nf {
        ? ( vec_at [b] reach k ) {
            : ( Vec String ) cs ( __fm_calls ( vec_at [CoreFn] . ir fns k ) )
            : ~ i q 0
            : ~ b self F
            ~ < q ( vec_len [String] cs ) { ? == ( __fm_fidx ir ( string_data ( vec_at [String] cs q ) ) ) k { = self T } {} = q + q 1 }
            ? self { ( string_push_str recs ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) ) ( string_push_str recs ` ` ) } {}
        } {}
        = k + k 1
    }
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
                    ? & & >= ci 0 != ci k ! ( vec_at [b] done ci ) { = ready F } {}
                    = q + q 1
                }
                ? ready {
                    : i _r \ ( __fm_fn ir k ( string_data recs ) model )
                    ( vec_put [b] done k T )
                    = left - left 1
                    = moved T
                } {}
            } {}
            = k + k 1
        }
    }
    ? > left 0 { ^ @ !String String { F ( string_from `mutual recursion (functions that call each other back)` ) } } {}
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
    : ~ String out ( string_from head )
    ( string_push_str out `set_option maxRecDepth 100000\n\n/-! Generated by nurl-cert fmodel (AGORA-1022): the model of each function, and the kernel's\n    check that the run of VP - the program whose erasure is the certificate's P - is it. -/\n\n` )
    ( string_push_str out `namespace Prog\n\n` )
    // (the structs the reached functions hold, each before its users)
    : String sdefs \ ( __fm_structs ir reach )
    ( string_push_str out ( string_data sdefs ) )
    ( string_push_str out ( string_data model ) )
    : String rt \ ( __fm_ity ( string_data . ( vec_at [CoreFn] . ir fns mi ) ret ) )
    ( string_push_str out `/-- **The model is the program's**: the run of main by F.run (whose runs are A2's,\n    F.run_agree; F.runO_fst) ends as Model.main says, with what it printed. -/\ntheorem model_main_eq :\n    F.retO (F.runO VP ` )
    ( string_push_int out FM_FUEL ) ( string_push_str out ` F.entryStore [] (F.callEntry ` ) ( string_push_int out ( __fm_vpix ir mi ) ) ( string_push_str out ` ` )
    ( string_push_str out ( string_data rt ) ) ( string_push_str out `)) ` ) ( string_push_str out ( string_data rt ) )
    // (a main that calls itself: its model from the depth no run reaches,
    // as any other caller's call of it)
    : b mrec ( string_contains recs ` main ` )
    ( string_push_str out ? mrec ` 0 = some (Model.«main» ` ` 0 = some Model.«main».go := by\n  decide +kernel\n\n` )
    ? mrec { ( string_push_str out FM_BOUND ) ( string_push_str out `).go := by\n  decide +kernel\n\n` ) } {}
    // (a bundle's Model.lean states the program's model only: its
    // equations need Lean's elaborator, which the bundle does not import)
    ? ! eqs {
        ( string_push_str out `end Prog\n` )
        ^ @ !String String { T out }
    } {}
    // each function main reaches has its equation for every argument, when
    // the generator covers it (__fm_fneq), its callees' first
    : String ss ( __fm_simpset ir reach F )
    : ( Vec b ) blks ( __fm_blkset ir head )
    : ~ ( Vec i ) slack ( vec_new [i] )
    : ~ ( Vec b ) tried ( vec_new [b] )
    : ~ String proofs ( string_new )
    = k 0
    ~ < k nf { ( vec_push [i] slack -1 ) ( vec_push [b] tried | ! ( vec_at [b] reach k ) == k mi ) = k + k 1 }
    : ~ b more T
    ~ more {
        = more F
        = k 0
        ~ < k nf {
            ? ! ( vec_at [b] tried k ) {
                : ( Vec String ) cs ( __fm_calls ( vec_at [CoreFn] . ir fns k ) )
                : ~ b ready T
                : ~ i q 0
                ~ < q ( vec_len [String] cs ) {
                    : i ci ( __fm_fidx ir ( string_data ( vec_at [String] cs q ) ) )
                    ? & & >= ci 0 != ci k ! ( vec_at [b] tried ci ) { = ready F } {}
                    = q + q 1
                }
                ? ready {
                    ( vec_put [b] tried k T )
                    = more T
                    ?? ( __fm_fneq ir k head ( string_data ss ) slack blks ) {
                        T eq → { ( string_push_str proofs ( string_data eq ) ) }
                        F _ → {}
                    }
                } {}
            } {}
            = k + k 1
        }
    }
    // (the equations' tactics, and the elaborator they are written in, only
    // before an equation: Lean takes three seconds to compile them, and a
    // tenth of one to check a model)
    ? > ( string_len proofs ) 0 {
        = out ( string_replace out `import F\n` `import F\nimport Lean\n` )
        ( string_push_str out `-- fmodel: the tactics of the equations\n` )
        ( string_push_str out ( string_data ( __fm_split ) ) )
        ( string_push_str out ( string_data proofs ) )
    } {}
    ( string_push_str out `end Prog\n` )
    ^ @ !String String { T out }
}

// The structure of each struct type the reached functions' bindings hold
// (through options and other structs too), each after those of its fields:
// `structure Ty.«P» where «x» : Nat …`, its fields the source's, in order.
@ __fm_structs CoreIR ir ( Vec b ) reach → !String String {
    : ( Vec String ) todo ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        ? ( vec_at [b] reach k ) {
            : CoreFn fn ( vec_at [CoreFn] . ir fns k )
            : ~ i q 0
            ~ < q ( vec_len [CoreVar] . fn vars ) { ( vec_push [String] todo ( string_clone . ( vec_at [CoreVar] . fn vars q ) ty ) ) = q + q 1 }
            ( vec_push [String] todo ( string_clone . fn ret ) )
        } {}
        = k + k 1
    }
    : String out ( string_new )
    : ~ String seen ( string_from ` ` )
    = k 0
    ~ < k ( vec_len [String] todo ) {
        : String r \ ( __fm_struct1 ir ( string_data ( vec_at [String] todo k ) ) seen 0 )
        ( string_push_str out ( string_data r ) )
        = k + k 1
    }
    ^ @ !String String { T out }
}

// The structures type `ty` needs that `seen` lacks (` %P %Q `), written.
@ __fm_struct1 CoreIR ir s ty inout String seen i depth → !String String {
    : String t ( string_from ty )
    : i n ( string_len t )
    ? > depth 16 { ^ @ !String String { F ( __fm_err `a struct nested too deep: ` ty ) } } {}
    ? & ( string_starts_with t `{ i1, ` ) ( string_ends_with t ` }` ) {
        : String inner ( string_substr t 6 - n 8 )
        ^ ( __fm_struct1 ir ( string_data inner ) seen + depth 1 )
    } {}
    ? | ! ( string_starts_with t `%` ) | ( string_starts_with t `%Vec__` ) ( string_contains t ` ` ) { ^ @ !String String { T ( string_new ) } } {}
    : String key ( string_from ` ` ) ( string_push_str key ty ) ( string_push_str key ` ` )
    ? ( string_contains seen ( string_data key ) ) { ^ @ !String String { T ( string_new ) } } {}
    : i ti ( core_ty_index ir ty )
    ? < ti 0 { ^ @ !String String { T ( string_new ) } } {}
    : CoreTy ct ( vec_at [CoreTy] . ir tys ti )
    // (a type the model has no struct of is refused where it is used)
    ? | > ( vec_len [String] . ct vnames ) 0 == 0 ( vec_len [String] . ct fnames ) { ^ @ !String String { T ( string_new ) } } {}
    ( string_push_str seen ( string_data key ) ) ( string_push_str seen ` ` )
    : String out ( string_new )
    : String body ( string_new )
    : ~ i f 0
    ~ < f ( vec_len [String] . ct fnames ) {
        : s fty ( string_data ( vec_at [String] . ct ftys f ) )
        : String sub \ ( __fm_struct1 ir fty seen + depth 1 )
        ( string_push_str out ( string_data sub ) )
        : String mt ( __fm_mtyname fty )
        // (a field is a number, an option or a struct of them: a struct that
        // holds an owner, a `Vec`, is not a value the value layer copies)
        ? | == 0 ( string_len mt ) ( string_contains mt `Array` ) { ^ @ !String String { F ( __fm_err `a struct field of a type the model does not have: ` fty ) } } {}
        ( string_push_str body `  «` ) ( string_push_str body ( string_data ( vec_at [String] . ct fnames f ) ) ) ( string_push_str body `» : ` ) ( string_push_str body ( string_data mt ) ) ( string_push_str body `\n` )
        = f + f 1
    }
    ( string_push_str out `/-- The struct ` ) ( string_push_str out ( string_data ( string_substr t 1 - n 1 ) ) ) ( string_push_str out ` of the source. -/\nstructure ` ) ( string_push_str out ( string_data ( __fm_mtyname ty ) ) )
    ( string_push_str out ` where\n` ) ( string_push_str out ( string_data body ) ) ( string_push_str out `  deriving Inhabited\n\n` )
    ^ @ !String String { T out }
}

// A bundle's Model.lean (AGORA-1022): of the values IR `text`, P and the
// checker's verdict on it, VP and vp_erase, the model and model_main_eq.
@ fmodel_bundle s text → !String String {
    : CoreIR ir \ ( core_read text )
    : String head \ ( fm_vterm_text text 2 )
    ^ ( fmodel_gen ir ( string_data head ) F )
}
