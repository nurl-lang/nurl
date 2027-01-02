// tolean.nu — nurlc's core IR as a program of formal/A2's calculus, for
// the verified checker of formal/C to decide (AGORA-1020). It began as the
// NURL port of the translation AGORA-975 wrote in Python, held to it byte
// for byte; that prototype is retired (AGORA-1048: no Python mirror of a
// NURL component), and this file is the translation. Its term is compared
// with formal/C's own elaborator, `elabIR`, over the corpus
// (tools/ncore/elab_parity.sh); a bundle with `Elab.lean` has the term the
// kernel built itself (Cert.elab), and only one without it rests on this
// file (the `translation` ledger row).
//
//   ( tolean_translate core_text ) → !String String
//
// T: the Lean file (`import C.A2Prog` … the `#eval` of the checker's
// verdict), as the prototype prints it on stdout. F: why the program is not
// translated, as the prototype prints it after `unsupported: `; or, starting
// `internal: `, a core IR this reader cannot read, where the prototype stops
// with an exception (the translation panics there, and tolean_translate
// recovers).
//
// Each function here is named after the prototype's, and its comments say
// why the
// translation is what it is. In short: a function's body is a block
// whose statements are A2's, each binding scoped over the rest of its
// list; numbers are A2's integers, a String or a Vec of numbers a buffer,
// a raw string bound from a literal or a fresh string owned text and one
// that holds a view a slice; a struct is its fields in pairs, an option a
// sum, a `% Drop` type A2's destructor type, a closure a package of its
// type's interface; the standard library's calls are A2's constructs
// (`intrinsic`). Anything else is unsupported, and the program is not
// emitted.
//
// Beyond the prototype (A3, AGORA-1020): a program that spawns
// (`thread_spawn_owned` in a function of its own) is translated for A3's
// checker (`C.certOK3B P spawns entry 1`, formal/C/Cert3.lean): a thread
// handle and its error enum are integers, a result `{ i1, T, E }` is
// `sum E T` (the error the first variant, as an option's None), a channel
// share (`Channel_share`) is A2's `lockClone` (a binding bound from
// another one moves it, as nurlc says: one owner), and a spawned closure is of class `send`: its captures held by value (numbers,
// Vecs of numbers, channel shares), none by name. Each closure code spawned
// gets a spawn wrapper, a function that takes the closure over (`sink`) and
// calls it; the spawn is a call of the wrapper (A3 runs it as a thread,
// `def spawns` lists the wrappers), and its result the ok variant around a
// handle; `thread_join` reads the handle and answers a number. A program
// that does not spawn is translated exactly as the prototype translates it.
//
// Intentional deviations from the prototype (fail closed on malformed IR):
// where the prototype reads a core IR nurlc never prints as if it were well
// formed, this translator refuses it (`internal: malformed …`, exit 1 of
// `nurl-cert translate`), before translating the function:
// - a statement whose operand count is below 0 or exceeds the operand
//   words it has, or is short of them (all but `agg`, whose type follows)
//   (`call`, `closure`, `callind`, `scalar`, `agg`), or whose count is not
//   a number: the prototype takes the words there are (`eval call f 1` became
//   a call of no argument), or stops where it first reads the count;
// - a block opener (`scope`, `if`, `loop`, `match`, `foreach`, `defer`)
//   with no `end` before the function's end, and a closer out of place
//   (an `end` with no block open, an `else` not in an `if`, an `arm` not
//   in a `match`, a `loopcond` not in a `loop`): the prototype ran an unclosed
//   block to the function's end. An empty `scope` … `end` stays valid.
// - a variable id below 0 in a statement (`malformed: …`), and in the
//   core IR's records (coreir.nu: a count below 0, a function left open, a
//   variable's id below 0 or kind outside 0–3, a type's counts past its
//   line).
// (A limit, not a choice: a variable id past core_id_max, or a count or
// parameter number past 64 bits, which the prototype reads as an unbounded
// integer, is refused here too.)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/panic.nu`
$ `util.nu`
$ `coreir.nu`
$ `marks.nu`

// ── Text ─────────────────────────────────────────────────────────────

@ __eq s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

@ __sw s a s p → b { ^ != 0 ( nurl_str_starts a p ) }

@ __ew s a s p → b { ^ != 0 ( nurl_str_ends a p ) }

@ __has s a s needle → b { ^ >= ( nurl_str_find a needle ) 0 }

@ __ns i x → String {
    : String o ( string_new )
    ( string_push_int o x )
    ^ o
}

// a[from:to], with Python's rules: a negative end counts from the end,
// an end past either side is clamped.
@ __sl s a i from i to → String {
    : i n ( nurl_str_len a )
    : ~ i x from
    ? < x 0 { = x + n x } {}
    ? < x 0 { = x 0 } {}
    ? > x n { = x n } {}
    : ~ i y to
    ? < y 0 { = y + n y } {}
    ? < y 0 { = y 0 } {}
    ? > y n { = y n } {}
    : String o ( string_new )
    ? < x y { ( string_push_window o ( slice_of_str a ) x - y x ) } {}
    ^ o
}

@ __from s a i from → String { ^ ( __sl a from ( nurl_str_len a ) ) }

// `t.lstrip("%")`
@ __lstrip_pct s a → String {
    : ( Slice u ) t ( slice_of_str a )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ & < k n == ( slice_byte t k ) 37 { = k + k 1 }
    ^ ( __from a k )
}

// `a[k:].isdigit()`: not empty, and every byte a digit.
@ __isdig_from s a i k → b {
    : ( Slice u ) t ( slice_of_str a )
    : i n ( slice_len [u] t )
    ? >= k n { ^ F } {}
    : ~ i j k
    ~ < j n {
        : i c ( slice_byte t j )
        ? | < c 48 > c 57 { ^ F } {}
        = j + j 1
    }
    ^ T
}

@ __isdig s a → b { ^ ( __isdig_from a 0 ) }

// `op.startswith("v") and op[1:].isdigit()`: a whole variable.
@ __vref s op → b { ^ & ( __sw op `v` ) ( __isdig_from op 1 ) }

// `int(a[k:])` of an id, where the prototype's `int` would stop the run on
// anything but a number. (Python's integers have no bound: an id past
// core_id_max, which nurlc never prints, stops this run too: A2's
// numbering of it is printed, and would not fit.)
@ __pint_from s a i k → i {
    : String x ( __from a k )
    ?? ( core_parse_int ( string_data x ) ) {
        T v → {
            ? > v ( core_id_max ) { ( panic `internal: a variable id past the bound the core IR keeps to (2^62)` ) } {}
            ? < v 0 { ( panic `internal: malformed: a variable id below 0` ) } {}
            ^ v
        }
        F → {}
    }
    ( panic `internal: a number expected in the core IR` )
    ^ 0
}

// Python's `int()` syntax (core_parse_int's), whatever the size.
@ __int_syntax s a → b {
    : ( Slice u ) t ( slice_of_str a )
    : ~ i n ( slice_len [u] t )
    : ~ i k 0
    ~ & < k n ( core_is_ws ( slice_byte t k ) ) { = k + k 1 }
    ~ & > n k ( core_is_ws ( slice_byte t - n 1 ) ) { = n - n 1 }
    ? & < k n | == ( slice_byte t k ) 45 == ( slice_byte t k ) 43 { = k + k 1 } {}
    ? >= k n { ^ F } {}
    : ~ b prev F
    ~ < k n {
        : i c ( slice_byte t k )
        ? == c 95 {
            ? | ! prev >= + k 1 n { ^ F } {}
            = prev F
        } {
            ? | < c 48 > c 57 { ^ F } {}
            = prev T
        }
        = k + k 1
    }
    ^ prev
}

// A count (`call f n`, `agg - n`, …): `int()`, where one past 64 bits is
// read as the largest (or smallest) count, which compares as Python's
// unbounded one does with every count the IR can hold.
@ __pcount s a → i {
    ?? ( core_parse_int a ) {
        T v → { ^ v }
        F → {}
    }
    ? ! ( __int_syntax a ) { ( panic `internal: a number expected in the core IR` ) } {}
    ? ( __has a `-` ) { ^ - -9223372036854775807 1 } {}
    ^ 9223372036854775807
}

// A number of digits (`isdigit` checked) as an index, or -1 past 64 bits:
// then it is no parameter's (the prototype compares it with the count).
@ __pidx s a → i {
    ^ ?? ( core_parse_int a ) {
        T v → v
        F → -1
    }
}

@ __pint s a → i { ^ ( __pint_from a 0 ) }

// Is `a` the text `v<k>`?
@ __is_v s a i k → b {
    : ( Slice u ) t ( slice_of_str a )
    : ~ i j ( slice_len [u] t )
    ? | | < j 2 != ( slice_byte t 0 ) 118 < k 0 { ^ F } {}
    // Its digits from the last one on, and none too many.
    : ~ i x k
    ~ > j 1 {
        = j - j 1
        ? != ( slice_byte t j ) + 48 % x 10 { ^ F } {}
        = x / x 10
        ? == x 0 { ^ == j 1 } {}
    }
    ^ F
}

// `tpl` with each `%` replaced by the next argument.
@ __fmt s tpl s a s b s c s d s e s f → String {
    : ( Slice u ) t ( slice_of_str tpl )
    : i n ( slice_len [u] t )
    : String o ( string_with_cap + + + + + + n ( nurl_str_len a ) ( nurl_str_len b ) ( nurl_str_len c ) ( nurl_str_len d )
    ( nurl_str_len e ) ( nurl_str_len f ) )
    : ~ i k 0
    : ~ i st 0
    : ~ i q 0
    ~ < k n {
        ? == ( slice_byte t k ) 37 {
            ( string_push_window o t st - k st )
            ? == q 0 { ( string_push_str o a ) } {
                ? == q 1 { ( string_push_str o b ) } {
                    ? == q 2 { ( string_push_str o c ) } {
                        ? == q 3 { ( string_push_str o d ) } {
                            ? == q 4 { ( string_push_str o e ) } { ( string_push_str o f ) }
                        }
                    }
                }
            }
            = q + q 1
            = st + k 1
        } {}
        = k + k 1
    }
    ( string_push_window o t st - n st )
    ^ o
}

@ __f1 s tpl s a → String { ^ ( __fmt tpl a `` `` `` `` `` ) }

@ __f2 s tpl s a s b → String { ^ ( __fmt tpl a b `` `` `` `` ) }

@ __f3 s tpl s a s b s c → String { ^ ( __fmt tpl a b c `` `` `` ) }

@ __f4 s tpl s a s b s c s d → String { ^ ( __fmt tpl a b c d `` `` ) }

@ __f5 s tpl s a s b s c s d s e → String { ^ ( __fmt tpl a b c d e `` ) }

@ __f6 s tpl s a s b s c s d s e s f → String { ^ ( __fmt tpl a b c d e f ) }

// "%" + t
@ __pct s t → String {
    : String o ( string_from `%` )
    ( string_push_str o t )
    ^ o
}

@ __int_ty s t → b {
    ? | | | ( __eq t `i64` ) ( __eq t `i1` ) ( __eq t `i32` ) ( __eq t `i16` ) { ^ T } {}
    ? | | | ( __eq t `i8` ) ( __eq t `void` ) ( __eq t `u64` ) ( __eq t `u32` ) { ^ T } {}
    ? | | | ( __eq t `u16` ) ( __eq t `u8` ) ( __eq t `f64` ) ( __eq t `f32` ) { ^ T } {}
    ? | ( __eq t `double` ) ( __eq t `float` ) { ^ T } {}
    // (AGORA-2234) a SIMD vector: a value of numbers, by the language's name
    // and by LLVM's
    ? | | ( __eq t `v128` ) ( __eq t `v256` ) ( __eq t `v512` ) { ^ T } {}
    ^ | | ( __eq t `<4 x i32>` ) ( __eq t `<4 x i64>` ) ( __eq t `<8 x i64>` )
}

@ __sc s t → b { ^ | | ( __eq t `i` ) ( __eq t `u` ) ( __eq t `b` ) }

@ __opener s w → b { ^ ( core_opener w ) }

@ __in ( Vec i ) v i x → b {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? == ( vec_at [i] v k ) x { ^ T } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-1187) The arms of a match on a number: two or more, `_` the
// last, every other an integer literal (digits, a `-` before them), as
// nurlc prints a literal pattern; or (AGORA-1573) a bool's, `T` and `F`,
// either of them last in place of `_` (C.Elab's intArmsB).
@ __int_arms ( Vec String ) arms → b {
    : i na ( vec_len [String] arms )
    ? < na 2 { ^ F } {}
    : ~ b tf T
    : ~ i z 0
    ~ < z na {
        : s an ( string_data ( vec_at [String] arms z ) )
        ? ! | | ( __eq an `T` ) ( __eq an `F` ) & == z - na 1 ( __eq an `_` ) { = tf F } {}
        = z + z 1
    }
    ? tf { ^ T } {}
    ? ! ( __eq ( string_data ( vec_at [String] arms - na 1 ) ) `_` ) { ^ F } {}
    : ~ i q 0
    ~ < q - na 1 {
        : s an ( string_data ( vec_at [String] arms q ) )
        : i st ? ( __sw an `-` ) 1 0
        ? ! ( __isdig_from an st ) { ^ F } {}
        = q + q 1
    }
    ^ T
}

// (AGORA-1319) The index of `x` in `v`; -1 where it is none.
@ __sidx ( Vec String ) v s x → i {
    : i n ( vec_len [String] v )
    : ~ i k 0
    ~ < k n {
        ? ( __eq ( string_data ( vec_at [String] v k ) ) x ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// (AGORA-1339) No two of `v` the same (C.Elab's nodupB).
@ __nodup ( Vec String ) v → b {
    : i n ( vec_len [String] v )
    : ~ i q 0
    ~ < q n {
        : ~ i z + q 1
        ~ < z n {
            ? ( __eq ( string_data ( vec_at [String] v q ) ) ( string_data ( vec_at [String] v z ) ) ) { ^ F } {}
            = z + z 1
        }
        = q + q 1
    }
    ^ T
}

@ __sin ( Vec String ) v s x → b {
    : i n ( vec_len [String] v )
    : ~ i k 0
    ~ < k n {
        ? ( __eq ( string_data ( vec_at [String] v k ) ) x ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __hs String x → i { ^ ( hash_string ( string_data x ) ) }

@ __es String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) }

@ __mget ( HashMap String i ) mp s key → i {
    ^ ?? ( map_get_with [String i s] mp key \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
        T v → v
        F → -1
    }
}

@ __mset ( HashMap String i ) mp s key i v → v {
    : ?i _o ( map_set [String i] mp ( string_from key ) v \ String x → i { ^ ( __hs x ) } \ String a String b → b { ^ ( __es a b ) } )
}

// ── The module ───────────────────────────────────────────────────────

// What every function's translation reads, set up before the first one.
// AGORA-1111: the values mode. The translation of a values IR (`nurlc
// --emit-core=values`) writes, at the three places a number's value is
// left `.any` (a constant, a computation, a join's declaration), the value
// layer's expression whose erasure is that very text (formal/F: `.k`, `.bin`,
// `.un`). Everything else it writes is text the value layer reads as its
// own A2 forms, so the term it writes in this mode, read as an `F.VProg`,
// erases to the plain mode's `Prog` (`F.VProg.erase VP = P`, by `rfl`). Set
// only for one translation, by `tolean_translate_values`.
: ~ b g_tl_vals F
// (AGORA-1644) Is the translation one of the two halves of a functional model,
// the values term or the plain one it erases to (tolean_translate_erased)?
// Then a struct of numbers alone is what it was before its numbers were copied
// as numbers from nowhere: the value layer keeps the numbers themselves, and
// the two are one text only where neither copies.
: ~ b g_tl_pair F
// (AGORA-1305) The translation takes in library bodies the IR holds whole
// and translates them (`__lib_body_whole`), as it does only where that makes
// the whole term one with nothing assumed (`__translate`); unset, every
// library function taken in is a stub, its body unread.
: ~ b g_tl_bodies F
// (AGORA-1305) The last `__translate1`: refused, or a term with stubs.
: ~ b g_tl_partial F
// AGORA-1243: a literal's raw text bound by an immutable binding, or handed
// to a view parameter, is its static text (`Rhs.slit`), as nurlc compiles
// it. AGORA-1252: in the values mode too, with the bytes a values IR
// carries (`.slit [bytes]`, F's value layer holds static blocks, F.SInv); a
// plain core IR carries none (`.slit []`, C.Elab's term).
: ~ b g_tl_static T
// (AGORA-1111) the rvalue just translated is a checked operator of the
// values IR (`div`, `rem`, `shl`, `shr`): a point where the run may panic,
// F.guard's `.ite .any .panic .skip` before its binding in the plain term
: ~ b g_tl_chk F

// The binding `st` of the rvalue just translated, after its panic point
// when it has one (F.guard: the value layer's term erases to the same).
@ __guarded s st → String {
    ? g_tl_chk { = g_tl_chk F ^ ( __f1 `(.seq (.ite .any .panic .skip) %)` st ) } {}
    ^ ( string_from st )
}

: TlMod {
    CoreIR ir
    // the program's functions (no file of the standard library's), as
    // records of ir.fns: the prototype's FNS
    ( Vec i ) prog
    // a program function's name → its index (A2's `Prog`): NAMES
    ( HashMap String i ) names
    // the types with a destructor A2 runs: DTOR_TYS
    ( HashMap String i ) dtor
    // per program function: each variable's flags (in the order of its
    // CoreFn's `vids`), and the parameters the walk inferred consumed or
    // kept, which are marked `sink` (4) unless `inout`
    ( Vec ( Vec i ) ) flg
    ( Vec ( Vec i ) ) sinkp
    // per program function (closure code): MOVED_CAPS, the captures every
    // literal of it moves into the environment
    ( Vec ( Vec i ) ) moved
    // A3 (beyond the prototype): does the program spawn (`thread_spawn_owned`
    // in a function of its own)? Only then are threads, results, channel
    // shares and spawned closures translated: a program that does not
    // spawn is translated exactly as the prototype translates it.
    b threaded
    // per program function: the closure values (core ids) a spawn takes,
    // through their `use` copies back to their literal, and each one's code
    ( Vec ( Vec i ) ) sendv
    ( Vec ( Vec i ) ) sendc
    // the closure codes spawned (program indices), in the order first seen:
    // spawn wrapper j is the one of spawned[j]
    ( Vec i ) spawned
    // per program function: why its spawns are not translated ("" none)
    ( Vec String ) serr
    // AGORA-1054: per program function, whether it is a run-once closure's
    // code (`__take_scan`), and the closure values (core ids) that hold one
    ( Vec b ) takec
    ( Vec ( Vec i ) ) takev
    // AGORA-2038: per program function, the closure values (core ids) it only
    // calls, whose code gives a binding captured by name a new value
    // (`__direct_vals`): each id, then the line of its literal
    ( Vec ( Vec i ) ) directv
    // AGORA-1054: per closure type (its LLVM type, as a literal's binding
    // has it), what its codes do to their parameters (`__clo_unions`):
    // per parameter, the union of their summaries' changes (1 drops, 2
    // reallocs, 4 ireallocs, 8 mutates), and the union of their `vholds`
    // pairs (h * 65536 + k); and each function's entry (-1: no closure code)
    ( Vec String ) cu_ty
    ( Vec ( Vec i ) ) cu_mask
    ( Vec ( Vec i ) ) cu_pair
    ( Vec i ) code_cu
    // AGORA-1054: per closure code, its captures that lend (`__lend_caps`):
    // a String or a Vec of numbers its environment holds as a view of the
    // literal's parameter, not as its own (nurlc's __capture_lends: a
    // parameter the function does not take as `sink`, never owned or
    // copied by the environment)
    ( Vec ( Vec i ) ) lendcap
    // AGORA-1187: per closure code, its static captures (`__stat_caps`):
    // raw text every literal of it takes from an immutable binding of a
    // literal, which nurlc binds to the literal's constant and copies into
    // the environment as that pointer: a view of static text the
    // environment holds by value, `(.slice .int)`
    ( Vec ( Vec i ) ) statcap
    // AGORA-1293: per program function, its closure values a library
    // function takes over to keep (`__cell_scan`): of class `send`, as a
    // closure held in a cell's payload is
    ( Vec ( Vec i ) ) cellv
    // AGORA-1293: per function of the IR (`ir.fns`), does its own body, as
    // nurlc wrote it, call a closure (a `callind` line)? Read before a
    // library function taken in has its statements left out (`__lib_calls`)
    ( Vec b ) libclo
    // AGORA-1319: the closure types the program copies whose environments
    // own nothing (`__lent_scan`): A2's class `lent`
    ( Vec String ) lentty
    // (AGORA-1187) each library function `__mod_settle` left out, and why
    // its stub could not be built, two by two: a call of it names the
    // reason, not only that it is not in the program
    ( Vec String ) exclwhy
    // (AGORA-1676) does a function of the program's own store into a field
    // of a struct (`__field_stored`)? Then A2 tracks no number a struct's
    // field holds, as it tracks none a buffer holds: every read of one is a
    // number the model does not know (`.any`), so a store of one changes
    // nothing A2 sees, and ends no view of the struct's other fields.
    // (C.Elab's CloTab.nst.)
    b nst
    // (AGORA-1644) The parameters taken `inout` that change as a whole, or may
    // (`__keeps_inout`), by `<function> <number>`. (C.Elab's CloTab.kio.)
    ( HashMap String i ) kio
    // (AGORA-1625) What `__slice_param_d` answered, by function, parameter and
    // the depth it was asked at: 0 for no, 1 for yes.
    ( HashMap i i ) slpd
    // What was asked of a variable, and the answer (`__told`): read off the
    // functions' lines as they stand.
    ( HashMap i i ) told
    // (AGORA-2136) Does a library function write numbers through a view
    // (`__num_writes`), and a function of the program's own read an element
    // of a slice as the model holds it (`__elt_read`)? (C.Elab's CloTab.nwr,
    // CloTab.ner.)
    b nwr
    b ner
    // (AGORA-2151) The parameters, `Vec`s of numbers, that a function of the
    // program's own changes only by writing numbers over numbers
    // (`__nums_written`), by `<function> <number>`: read only, as A2 sees
    // them. (C.Elab's CloTab.nsp.)
    ( HashMap String i ) nsp
    // (AGORA-2282) the parameters of which a function changes some fields and no
    // more (`__fields_changed`), by `<function> <number>`: where in `cfv` the
    // set of their paths is. (C.Elab's CloTab.cfs.)
    ( HashMap String i ) cfi
    ( Vec String ) cfv
}

// What the translation changes as it goes: the closure interfaces and the
// types being expanded (the module's), and the function being translated
// (the prototype's `Fn`).
: TlSt {
    ( Vec String ) clo_list
    i clo_base
    ( Vec String ) expanding
    i p
    i np
    i next
    b has_vmap
    // a closure's numbering: vmap[k] for the variable vmap_ids[k]
    ( Vec i ) vmap_ids
    ( Vec i ) vmap
    i rslot
    ( Vec i ) caps
    b closure
    ( Vec i ) named
    ( Vec i ) prms
    ( Vec i ) lits
    // (AGORA-1639) those of `lits` that read a global, and what each reads
    ( Vec i ) glv
    ( Vec String ) glr
    // copies nurlc makes for the statement translated (__field_var), each
    // bound around it as a literal temporary is: the variable, its `.new`,
    // the loop that fills it
    ( Vec i ) cpv
    ( Vec String ) cpr
    ( Vec String ) cps
    ( Vec i ) elems
    i depth
    String res_ty
    b res_own
    ( Vec i ) views
    ( Vec String ) lends
    // spawn wrapper j's interface (the spawned closure's σ), -1 not yet seen
    ( Vec i ) wsig
    // (AGORA-1009) function ft_p's tables, built once on first need
    // (__ft_build), by a variable's place in its `vids`: the source of its
    // one binding (__bind_once, -1 for none), and whether it is a literal
    // temporary handed back as it is (__agg_ret)
    i ft_p
    ( Vec i ) ft_src
    ( Vec b ) ft_ret
    ( Vec b ) ft_taken
    // …the line of a variable's (first) `let` (-1: none), and whether it
    // is bound once and given no other value (no second `let`, no
    // `foreach`, no `assign` into it)
    ( Vec i ) ft_lline
    ( Vec b ) ft_once
    // (AGORA-1190) the temporaries a call's fresh value only passes
    // through, by id: `let T call …`, `let X use vT`, `drop T` (C.Elab's
    // mvOf); the term binds the value at X (__new_s)
    ( Vec i ) ft_mv
    // …the A2 variables that those are, sorted (__moved_through), as `__var`
    // numbered them by `ft_mvn` entries of `vmap`; -1: not made yet
    ( Vec i ) ft_mvx
    i ft_mvn
    // (AGORA-1009) cursors split at their `assign` (__split_ok): from the
    // `assign` on, variable ren_k[j] is A2 variable ren_v[j] (a stack, the
    // newest last; a SPLIT frame takes its entry off when its rest is made)
    ( Vec i ) ren_k
    ( Vec i ) ren_v
    // (AGORA-1009) the loop elements handed over by `withElem` around the
    // statement walked (__we_ok): each an owner of the loop's body
    ( Vec i ) we
    // (AGORA-1022) the literal temporaries that only pad a value (an
    // option's `none` payload, which no step reads): in the values mode
    // each is a number of its own, `0`, which erases to the same `.any`
    ( Vec i ) pads
    // (AGORA-1129) the function's bindings of a lent result (__lent_holds)
    ( Vec i ) lh
    // (AGORA-1187) per data enum being expanded (`__lean_ty`), whether its
    // own type was met inside it, under a Vec (`rv`): it is then `mus`
    ( Vec b ) rvhit
    // (AGORA-1187) the data enum matches open: each its matched core
    // variable, then the variables v1 … v(n-2) of the tag chain
    // (`__dmatch`), innermost last
    ( Vec ( Vec i ) ) mch
    // (AGORA-1250) each copy nurlc hands a raw-text `sink` parameter
    // (`__nurl_sinkstr`), the term's buffer of the call's own: its call's
    // source line, its argument position and its variable, three by three
    // (`tolean_sink_copies`, for Drops.lean's slot maps)
    ( Vec i ) scopy
    // (AGORA-1286) the function answers per call, owned on some calls
    // and lent on others (__dyncell_fn): its owner cell is parameter `np`,
    // the result slot np + 1, and its own variables one further on
    b dcell
    // AGORA-1293: inside a cell's payload (its depth): a closure type there
    // is of class `send`
    i cellclo
    // (AGORA-1187) the function's slice literals of numbers and their
    // bindings, each an owner of its buffer (__slice_lits)
    ( Vec i ) slo
    // (AGORA-1187) the function's slice parameters of numbers it only reads
    // an element or the length of (__slice_param_ok), and the locals that hold
    // what a call lent (AGORA-1625, __slice_lent): views, `.slice .int`
    ( Vec i ) slp
    // (AGORA-1346) the depth of each loop's body open (the innermost last):
    // `continue` leaves the blocks inside the innermost body and the body's
    // own, `break` the loop's block too (C.Elab's `ld`, `M.loopExit`)
    ( Vec i ) lds
    // (AGORA-2168) for each of them, does a `break` leave it; and is the loop
    // being made one that nothing leaves but a `ret`, in no other loop
    ( Vec b ) lbr
    b lend
    // (…was there one in the function)
    b lnd
    // (AGORA-2136) The loops' element variables that are any number: the
    // program writes numbers through a slice, which its term does not show
    // (__num_writes).
    ( Vec i ) anyx
    // (AGORA-2201) the names that hold a borrow on some paths and a value of
    // their own on others (__own_names): each with the A2 variable of the
    // owner beside it, which the name is a borrow of there
    ( Vec i ) ow_k
    ( Vec i ) ow_v
}

// (temporaries bound before a statement: A2 variable, right-hand side)
: Pre {
    ( Vec i ) t
    ( Vec String ) r
}

@ __pre_new → Pre { ^ @ Pre { ( vec_new [i] ) ( vec_new [String] ) } }

@ __pre_add Pre pre i t s r → v {
    ( vec_push [i] . pre t t )
    ( vec_push [String] . pre r ( string_from r ) )
}

@ __cf TlMod m i p → i { ^ ( vec_at [i] . m prog p ) }

@ __name TlMod m i p → s { ^ ( string_data . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) name ) }

@ __file TlMod m i p → s { ^ ( string_data . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) file ) }

@ __ret TlMod m i p → s { ^ ( string_data . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) ret ) }

@ __np TlMod m i p → i { ^ . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) np }

@ __nl TlMod m i p → i { ^ - ( vec_len [i] . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) wstart ) 1 }

@ __nw TlMod m i p i k → i { ^ ( core_nwords ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) k ) }

@ __wd TlMod m i p i k i j → s { ^ ( core_word ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) k j ) }

// The lines of function `p` that name variable `k` (core_lines): `p` is one of the module's,
// whose table `__mod_base_x` has made.
@ __lines TlMod m i p i k → ( Slice i ) { ^ ( core_lines ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) k ) }

// The `end` of the innermost block of function `p` that line `l` lies in, or past its end.
@ __block_end TlMod m i p i l → i {
    : i nl ( __nl m p )
    : ( Vec i ) stop . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) stop
    : i b ( vec_at [i] . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) within l )
    : ~ i e ? < b 0 nl ( vec_at [i] stop b )
    ~ & < e nl ! ( __eq ( __wd m p e 0 ) `end` ) { = e ( vec_at [i] stop e ) }
    ^ e
}

// Is line `l` of function `p` in a loop that opens behind line `a`?
@ __loop_since TlMod m i p i a i l → b {
    : ( Vec i ) within . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) within
    : ~ i u ( vec_at [i] within l )
    ~ > u a {
        ? | ( __eq ( __wd m p u 0 ) `loop` ) ( __eq ( __wd m p u 0 ) `foreach` ) { ^ T } {}
        = u ( vec_at [i] within u )
    }
    ^ F
}

// The first line `let <id> …` of function `p` with three words or more, or past its end.
@ __bound_at TlMod m i p i id → i {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p id 0 )
    ~ & < l nl ! & & >= ( __nw m p l ) 3 ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) id { = l ( __next_line m p id + l 1 ) }
    ^ l
}

// Does a line of function `p` give variable `id` another value, whole?
@ __reassigned TlMod m i p i id → b {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p id 0 )
    ~ < l nl {
        ? & & >= ( __nw m p l ) 2 ( __eq ( __wd m p l 0 ) `assign` ) ( __is_v ( __wd m p l 1 ) id ) { ^ T } {}
        = l ( __next_line m p id + l 1 )
    }
    ^ F
}

// The first line of function `p` from `l` on that names one of the variables `ks`, or past
// its end.
@ __next_any TlMod m i p ( Vec i ) ks i l → i {
    : ~ i z ( __nl m p )
    ~ k ks {
        : i x ( __next_line m p k l )
        ? < x z { = z x } {}
    }
    ^ z
}

// The lines of function `p` that name one of the variables `ks`, in order, each once.
@ __lines_any TlMod m i p ( Vec i ) ks → ( Vec i ) {
    : ( Vec i ) all ( vec_new [i] )
    ~ k ks {
        : ( Slice i ) ls ( __lines m p k )
        : ~ i q 0
        ~ < q ( slice_len [i] ls ) { ( vec_push [i] all ( slice_at [i] ls q ) ) = q + q 1 }
    }
    ? == ( vec_len [i] ks ) 1 { ^ all } {}
    ^ ( core_sorted all )
}

// The first line of function `p` from `l` on that names variable `k` (__lines), or past its
// end where none does: a walk that looks for what is done with `k` goes from one to the next.
@ __next_line TlMod m i p i k i l → i {
    : ( Slice i ) ls ( __lines m p k )
    : ~ i lo 0
    : ~ i hi ( slice_len [i] ls )
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < ( slice_at [i] ls mid ) l { = lo + mid 1 } { = hi mid }
    }
    ^ ? < lo ( slice_len [i] ls ) ( slice_at [i] ls lo ) ( __nl m p )
}

@ __vix TlMod m i p i id → i { ^ ( core_var ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) id ) }

@ __vhas TlMod m i p i id → b { ^ >= ( __vix m p id ) 0 }

// fn["vars"].get(id, d)
@ __vtyd TlMod m i p i id s d → s {
    : i k ( __vix m p id )
    ? < k 0 { ^ d } {}
    ^ ( string_data . ( vec_at [CoreVar] . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) vars k ) ty )
}

// fn["vars"][id]: the prototype stops on a variable the function does not have.
@ __vty TlMod m i p i id → s {
    ? ! ( __vhas m p id ) { ( panic `internal: a variable the function does not declare` ) } {}
    ^ ( __vtyd m p id `` )
}

// fn["kind"].get(id): -1 for none
@ __vkind TlMod m i p i id → i {
    : i k ( __vix m p id )
    ? < k 0 { ^ -1 } {}
    ^ . ( vec_at [CoreVar] . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) vars k ) kind
}

// The flags of variable `id`'s own `v` line (a parameter's declared
// `sink` is 4 there), without what the walk's summary adds (__vflags).
@ __vflags_raw TlMod m i p i id → i {
    : i k ( __vix m p id )
    ? < k 0 { ^ 0 } {}
    ^ . ( vec_at [CoreVar] . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) vars k ) flags
}

// What is asked of one variable of a function again and again, and what the module's lines
// alone answer, is worked out once (`TlMod.told`): the questions, and how far each may look
// (up to 7) added.
: i ASK_JOIN 0
: i ASK_FRESH 8
: i ASK_CAPTURED 16
: i ASK_ASSIGNED 17
: i ASK_ROOT 18
: i ASK_LENT 19

@ __told_key TlMod m i p i id i q → i {
    : i k ( core_var_pos ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) id )
    ^ ? < k 0 -1 + * + * p 1073741824 k 32 q
}

// The answer kept to question `q` on variable `id` of function `p`: 1 yes, 0 no, -1 not asked
// yet (or `id` is none of its variables, for which none is kept).
@ __told TlMod m i p i id i q → i {
    : i key ( __told_key m p id q )
    ^ ? < key 0 -1 ?? ( map_get [i i] . m told key \ i x → i { ^ x } \ i a i b → b { ^ == a b } ) { T v → v F → -1 }
}

@ __tell TlMod m i p i id i q b yes → b {
    : i key ( __told_key m p id q )
    ? >= key 0 { : ?i _o ( map_set [i i] . m told key ? yes 1 0 \ i x → i { ^ x } \ i a i b → b { ^ == a b } ) } {}
    ^ yes
}

// Does a line of function `p` assign variable `id`, or a part of it?
@ __ever_assigned TlMod m i p i id → b {
    : i known ( __told m p id ASK_ASSIGNED )
    ? >= known 0 { ^ == known 1 } {}
    : ~ b yes F
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p id 0 )
    ~ < l nl {
        ? & & ! yes >= ( __nw m p l ) 2 ( __eq ( __wd m p l 0 ) `assign` ) { = yes == ( __root_id ( __wd m p l 1 ) ) id } {}
        = l ( __next_line m p id + l 1 )
    }
    ^ ( __tell m p id ASK_ASSIGNED yes )
}

// AGORA-1243: is variable `id` raw text nurlc binds a literal's constant to,
// untracked (nurlc.nu's gen_let: only a mutable binding, flag 1, gets an
// `nurl_strdup` copy of a literal, and CPCOPY 512 marks one codegen copied)?
// A named binding, `i8*`, that no closure literal of the function captures,
// but as a static capture (AGORA-1187, `__stat_caps`): any other capture is
// no view (C.capOKB), so a binding captured so keeps its owned buffer.
// (C.Elab's litViewB.)
@ __lit_view TlMod m i p i id → b {
    ? ! ( __vhas m p id ) { ^ F } {}
    : i fl ( __vflags_raw m p id )
    ? ! g_tl_static { ^ F } {}
    ^ & & & & == ( __vkind m p id ) 1 ( __eq ( __vtyd m p id `` ) `i8*` ) == 0 & fl 1 == 0 & fl 512 ( __lit_capt_static m p id )
}

// (AGORA-1187) Is `id` the join of a `?` / `??` of raw text whose every
// arm is a literal (`let id none`, each `assign vId use c`: nurlc's core IR
// shows each arm's static text)? nurlc joins the literals' constants (a
// phi of their addresses) and copies none: the join is a view of static
// text, as an immutable binding of a literal is (__lit_view). Nothing else
// gives it a value, and no closure captures it. (C.Elab's litJoinB.)
@ __lit_join TlMod m i p i id → b { ^ ( __lit_join_d m p id 4 ) }

// (AGORA-1187) …whose arms may give it, besides a literal, another join of
// literals (a nested `?` of literals: `? a `x` ? b `y` `z``), to a depth of
// `d` (C.Elab's litJoinD)
@ __lit_join_d TlMod m i p i id i d → b {
    ? | ! ( __vhas m p id ) ! g_tl_static { ^ F } {}
    ? ! ( __eq ( __vtyd m p id `` ) `i8*` ) { ^ F } {}
    : i known ( __told m p id + ASK_JOIN d )
    ? >= known 0 { ^ == known 1 } {}
    ^ ( __tell m p id + ASK_JOIN d ( __lit_join_at m p id d ) )
}

// (AGORA-1187) Is `id` a join of literals whose arms give it a literal, or, with `d` above 0,
// the value of a join of the depth below (another one than `id`)?
@ __lit_join_at TlMod m i p i id i d → b {
    // (each binding and store named by the number its word parses to, as
    // C.Elab's idOf / varOf read it: a word spelled another way names the
    // same variable)
    : ~ b decl F
    : ~ i nasg 0
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p id 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? > nw 1 {
            : s w0 ( __wd m p l 0 )
            : s w1 ( __wd m p l 1 )
            ? & ( __eq w0 `let` ) == ( __nid w1 ) id {
                ? | decl | < nw 3 ! ( __eq ( __wd m p l 2 ) `none` ) { ^ F } {}
                = decl T
            } {}
            ? & & ( __eq w0 `assign` ) ( __vref w1 ) == ( __nid ( string_data ( __from w1 1 ) ) ) id {
                ? | < nw 4 ! ( __eq ( __wd m p l 2 ) `use` ) { ^ F } {}
                : s w3 ( __wd m p l 3 )
                : ~ b okv ( __eq w3 `c` )
                ? & & ! okv > d 0 ( __vref w3 ) {
                    : i jv ( __nid ( string_data ( __from w3 1 ) ) )
                    = okv & != jv id ( __lit_join_d m p jv - d 1 )
                } {}
                ? ! okv { ^ F } {}
                = nasg + nasg 1
            } {}
        } {}
        = l ( __next_line m p id + l 1 )
    }
    ^ & & decl > nasg 0 ! ( __lit_captured m p id )
}

// (AGORA-1187) Is `id` a join of views: raw text a `let id none` declares
// once, whose every arm gives it a literal or a binding that is a view
// (`t.views`, raw text of no owner's of its own), and no closure captures?
// nurlc's slot holds the address an arm stores, copies nothing and frees
// nothing: a view, of static text or of what that arm's view views. (Not
// static: a join of literals, __lit_join, is.) (C.Elab's viewJoinB.)
@ __view_join TlMod m inout TlSt t i id → b {
    : i p . t p
    ? | ! ( __vhas m p id ) ! g_tl_static { ^ F } {}
    ? ! ( __eq ( __vtyd m p id `` ) `i8*` ) { ^ F } {}
    : ~ b decl F
    : ~ i nasg 0
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p id 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? > nw 1 {
            : s w0 ( __wd m p l 0 )
            : s w1 ( __wd m p l 1 )
            ? & ( __eq w0 `let` ) == ( __nid w1 ) id {
                ? | decl | < nw 3 ! ( __eq ( __wd m p l 2 ) `none` ) { ^ F } {}
                = decl T
            } {}
            ? & & ( __eq w0 `assign` ) ( __vref w1 ) == ( __nid ( string_data ( __from w1 1 ) ) ) id {
                ? | < nw 4 ! ( __eq ( __wd m p l 2 ) `use` ) { ^ F } {}
                : s w3 ( __wd m p l 3 )
                : ~ b okv ( __eq w3 `c` )
                ? & ! okv ( __vref w3 ) {
                    : i jv ( __nid ( string_data ( __from w3 1 ) ) )
                    = okv & != jv id ( __in . t views jv )
                } {}
                ? ! okv { ^ F } {}
                = nasg + nasg 1
            } {}
        } {}
        = l ( __next_line m p id + l 1 )
    }
    ^ & & decl > nasg 0 ! ( __lit_captured m p id )
}

// (AGORA-1187) Does operand `op` name a join of literals (__lit_join), or
// a binding that a `let … use` chain of immutable views gives one's value
// (__raw_alias)? (C.Elab's staticJoinRefB.)
@ __static_join_ref TlMod m i p s op → b {
    ? ! ( __vref op ) { ^ F } {}
    : ~ i k ( __pint_from op 1 )
    : i nl ( __nl m p )
    : ~ i hops 0
    ~ < hops nl {
        ? ( __lit_join m p k ) { ^ T } {}
        // (the binding `let k use vY` gives `k` its value, if one does)
        : ~ i y -1
        : ~ i l ( __next_line m p k 0 )
        ~ < l nl {
            ? & & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `use` ) {
                ? & == ( __nid ( __wd m p l 1 ) ) k ( __vref ( __wd m p l 3 ) ) { = y ( __pint_from ( __wd m p l 3 ) 1 ) } {}
            } {}
            = l ( __next_line m p k + l 1 )
        }
        ? < y 0 { ^ F } {}
        // (`k` an immutable binding of raw text no codegen copied; its source
        // a binding __raw_alias takes, or the join itself, a temporary)
        : i fk ( __vflags_raw m p k )
        : b kok & & & & == ( __vkind m p k ) 1 ( __eq ( __vtyd m p k `` ) `i8*` ) == 0 & fk 1 == 0 & fk 512 ! ( __lit_captured m p k )
        ? ! & kok | ( __raw_alias m p k y ) ( __lit_join m p y ) { ^ F } {}
        = k y
        = hops + hops 1
    }
    ^ F
}

// The bindings `let j use v<id>` lines of function `p` make of variable `id`, put behind `out`,
// those that are not in it yet.
@ __bound_to TlMod m i p i id inout ( Vec i ) out → v {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p id 0 )
    ~ < l nl {
        ? & & & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) {
            : i j ( __pint ( __wd m p l 1 ) )
            ? & == ( __pint_from ( __wd m p l 3 ) 1 ) id ! ( __in out j ) { ( vec_push [i] out j ) } {}
        } {}
        = l ( __next_line m p id + l 1 )
    }
}

// Is closure literal line `l` one that captures variable `id` itself?
@ __captures_at TlMod m i p i l i id → b {
    : i nw ( __nw m p l )
    ? | <= nw 5 ! & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `closure` ) { ^ F } {}
    : ~ i q 5
    ~ < q nw {
        : s w ( __wd m p l q )
        ? ( __vref w ) { ? == ( __pint_from w 1 ) id { ^ T } {} } {}
        = q + q 1
    }
    ^ F
}

// AGORA-1253: is `let j use vY` an alias nurlc binds as a view of Y's raw
// text: `j` a named immutable `i8*` binding codegen gave no copy of its own
// (as __lit_view asks, closures included), `Y` a named binding or a
// parameter of `i8*`, not `inout`? (gen_let copies only a mutable binding's
// value; `Y` stays the owner and frees it.) A temporary's value moves into
// its binding instead. (C.Elab's rawAliasB.)
@ __raw_alias TlMod m i p i j i y → b {
    ? | ! ( __vhas m p j ) ! ( __vhas m p y ) { ^ F } {}
    : i fj ( __vflags_raw m p j )
    : i ky ( __vkind m p y )
    ^ & & & & & & == ( __vkind m p j ) 1 ( __eq ( __vtyd m p j `` ) `i8*` ) == 0 & fj 1 == 0 & fj 512 ! ( __lit_captured m p j )
    & ( __eq ( __vtyd m p y `` ) `i8*` ) | == ky 0 == ky 1 == 0 & ( __vflags_raw m p y ) 2
}

// Does a closure literal of function `p` (`let k closure f n v…`) capture
// variable `id`, or a binding a `let … use` chain gives `id`'s value (which
// shares its classification as a view, __view_vars)? (C.Elab's
// litCapturedB.)
@ __lit_captured TlMod m i p i id → b {
    : i known ( __told m p id ASK_CAPTURED )
    ? >= known 0 { ^ == known 1 } {}
    // `id` and what a `let … use` chain gives its value (C.Elab's litAliases), and for each
    // of them the one it was reached from.
    : ~ ( Vec i ) al ( vec_new [i] )
    : ( Vec i ) from ( __vec1 -1 )
    ( vec_push [i] al id )
    : ~ i q 0
    ~ < q ( vec_len [i] al ) {
        : i a ( vec_at [i] al q )
        : i ka ? == q 0 -1 ( __told m p a ASK_CAPTURED )
        : ~ b hit == ka 1
        ? < ka 0 {
            : i nl ( __nl m p )
            : ~ i l ( __next_line m p a 0 )
            ~ < l nl {
                = hit | hit ( __captures_at m p l a )
                = l ( __next_line m p a + l 1 )
            }
        } {}
        ? hit {
            : ~ i x q
            ~ >= x 0 { ( __tell m p ( vec_at [i] al x ) ASK_CAPTURED T ) = x ( vec_at [i] from x ) }
            ^ T
        } {}
        ? < ka 0 {
            ( __bound_to m p a al )
            ~ < ( vec_len [i] from ) ( vec_len [i] al ) { ( vec_push [i] from q ) }
        } {}
        = q + q 1
    }
    ~ a al { ( __tell m p a ASK_CAPTURED F ) }
    ^ F
}

// (AGORA-1187) Does every closure literal of function `p` that captures
// `id`, or a binding a `let … use` chain gives `id`'s value, capture `id`
// itself as a static capture of its code (`__stat_cap`)? (C.Elab's
// litCaptStaticB.)
@ __lit_capt_static TlMod m i p i id → b {
    ? ! ( __lit_captured m p id ) { ^ T } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p id 0 )
    ~ < l nl {
        ? ( __captures_at m p l id ) {
            : i nw ( __nw m p l )
            : i q ( __mget . m names ( __wd m p l 3 ) )
            : ( Vec i ) ck ? >= q 0 ( __cap_ids m q ) ( vec_new [i] )
            : ~ i a 5
            ~ < a nw {
                : s w ( __wd m p l a )
                ? ( __vref w ) {
                    ? == ( __pint_from w 1 ) id {
                        ? | < q 0 >= - a 5 ( vec_len [i] ck ) { ^ F } {}
                        ? ! ( __stat_cap m q ( vec_at [i] ck - a 5 ) ) { ^ F } {}
                    } {}
                } {}
                = a + a 1
            }
        } {}
        = l ( __next_line m p id + l 1 )
    }
    // (and none of the bindings it gives its value is captured)
    : ~ ( Vec i ) al ( vec_new [i] )
    ( vec_push [i] al id )
    : ~ i q 0
    ~ < q ( vec_len [i] al ) {
        : i a ( vec_at [i] al q )
        ? & > q 0 ( __lit_captured m p a ) {
            : i nl ( __nl m p )
            : ~ i l ( __next_line m p a 0 )
            ~ < l nl {
                ? ( __captures_at m p l a ) { ^ F } {}
                = l ( __next_line m p a + l 1 )
            }
        } {}
        ? | == q 0 ( __lit_captured m p a ) { ( __bound_to m p a al ) } {}
        = q + q 1
    }
    ^ T
}

// The captures of closure code `q` (its variables of kind 3), in order.
@ __cap_ids TlMod m i q → ( Vec i ) {
    : ( Vec i ) ids ( __ids_sorted m q )
    : ( Vec i ) ck ( vec_new [i] )
    : i ni ( vec_len [i] ids )
    : ~ i j 0
    ~ < j ni { ? == ( __vkind m q ( vec_at [i] ids j ) ) 3 { ( vec_push [i] ck ( vec_at [i] ids j ) ) } {} = j + j 1 }
    ^ ck
}

// (AGORA-1187) Is `id` a binding of function `p` nurlc binds to a literal's
// constant: named, immutable raw text with no copy of its own (__lit_view's
// flags), whose one `let` is `let id use c` and which nothing assigns?
// (C.Elab's litBoundB.)
@ __lit_bound TlMod m i p i id → b {
    ? | ! ( __vhas m p id ) ! g_tl_static { ^ F } {}
    : i fl ( __vflags_raw m p id )
    ? ! & & & == ( __vkind m p id ) 1 ( __eq ( __vtyd m p id `` ) `i8*` ) == 0 & fl 1 == 0 & fl 512 { ^ F } {}
    : i nl ( __nl m p )
    : ~ i nb 0
    : ~ b lit F
    : ~ i l ( __next_line m p id 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? > nw 1 {
            : s w0 ( __wd m p l 0 )
            ? & ( __eq w0 `let` ) == ( __nid ( __wd m p l 1 ) ) id {
                = nb + nb 1
                ? & >= nw 4 & ( __eq ( __wd m p l 2 ) `use` ) ( __eq ( __wd m p l 3 ) `c` ) { = lit T } {}
            } {}
            ? & ( __eq w0 `assign` ) ( __is_v ( __wd m p l 1 ) id ) { ^ F } {}
        } {}
        = l ( __next_line m p id + l 1 )
    }
    ^ & lit == nb 1
}

// AGORA-1187: each closure code's static captures (TlMod.statcap): a
// capture of raw text (`i8*`) that every literal of the code takes from a
// binding of its function nurlc binds to a literal's constant
// (`__lit_bound`), or from a raw string parameter of it (not a closure's
// code) that it only reads (`__view_param`), where the code is no spawned one (a `send` environment
// holds no view) and no run-once one, holds no lending capture there, and
// neither takes the capture by pointer (flag 8) nor changes it or gives it
// a new value. nurlc's environment holds the constant's address, or the
// parameter's: a view, by value, of static text or of what the parameter
// views. (C.Elab's statCaps.)
@ __stat_caps TlMod m → ( Vec ( Vec i ) ) {
    : i nf ( vec_len [i] . m prog )
    : ( Vec ( Vec i ) ) yes ( vec_new [( Vec i )] )
    : ( Vec ( Vec i ) ) no ( vec_new [( Vec i )] )
    : ~ i p 0
    ~ < p nf { ( vec_push [( Vec i )] yes ( vec_new [i] ) ) ( vec_push [( Vec i )] no ( vec_new [i] ) ) = p + p 1 }
    = p 0
    ~ < p nf {
        : i nl ( __nl m p )
        : ~ i l 0
        ~ < l nl {
            : i nw ( __nw m p l )
            ? & & > nw 3 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `closure` ) {
                : i q ( __mget . m names ( __wd m p l 3 ) )
                ? >= q 0 {
                    : ( Vec i ) ck ( __cap_ids m q )
                    : i nck ( vec_len [i] ck )
                    : b codeok & ! & . m threaded ( __in . m spawned q ) ! ( vec_at [b] . m takec q )
                    : ~ i j 0
                    ~ < j nck {
                        : i k ( vec_at [i] ck j )
                        ? ( __eq ( __vtyd m q k `` ) `i8*` ) {
                            : s w ? < + 5 j nw ( __wd m p l + 5 j ) ``
                            : ~ b st F
                            ? & codeok ( __vref w ) {
                                : i sid ( __pint_from w 1 )
                                // (or a raw string parameter the function
                                // only reads, a view: the environment holds
                                // a copy of it, `retclo` where it is handed
                                // back)
                                : b vpar & & & ! ( __sw ( __name m p ) `__closure_` ) == ( __vkind m p sid ) 0 ( __eq ( __vtyd m p sid `` ) `i8*` ) ( __view_param m p sid )
                                = st & & & & | ( __lit_bound m p sid ) vpar == 0 & ( __vflags m q k ) 8 ! ( __changes m q k ) ! ( __replaces m q k ) ! ( __lends_cap m q k )
                            } {}
                            : ( Vec i ) yq ( vec_clone [i] ( vec_at [( Vec i )] yes q ) )
                            : ( Vec i ) nq ( vec_clone [i] ( vec_at [( Vec i )] no q ) )
                            ? st {
                                ? ! ( __in yq k ) { ( vec_push [i] yq k ) ( vec_set [( Vec i )] yes q yq ) } {}
                            } {
                                ? ! ( __in nq k ) { ( vec_push [i] nq k ) ( vec_set [( Vec i )] no q nq ) } {}
                            }
                        } {}
                        = j + j 1
                    }
                } {}
            } {}
            = l + l 1
        }
        = p + p 1
    }
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    = p 0
    ~ < p nf {
        : ( Vec i ) o ( vec_new [i] )
        : ( Vec i ) yq ( vec_clone [i] ( vec_at [( Vec i )] yes p ) )
        : i ny ( vec_len [i] yq )
        : ~ i j 0
        ~ < j ny { ? ! ( __in ( vec_at [( Vec i )] no p ) ( vec_at [i] yq j ) ) { ( vec_push [i] o ( vec_at [i] yq j ) ) } {} = j + j 1 }
        ( vec_push [( Vec i )] out o )
        = p + p 1
    }
    ^ out
}

// Is capture `k` of closure code `q` a static one (`__stat_caps`)?
@ __stat_cap TlMod m i q i k → b { ^ & & >= q 0 < q ( vec_len [( Vec i )] . m statcap ) ( __in ( vec_at [( Vec i )] . m statcap q ) k ) }

// fn["flags"].get(id, 0)
@ __vflags TlMod m i p i id → i {
    : i k ( core_var_pos ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) id )
    : i base ? < k 0 0 ( vec_at [i] ( vec_at [( Vec i )] . m flg p ) k )
    ? & ( __in ( vec_at [( Vec i )] . m sinkp p ) id ) == 0 & base 2 { ^ | base 4 } {}
    ^ base
}

// The ids of fn["vars"], in increasing order.
@ __ids_sorted TlMod m i p → ( Vec i ) { ^ ( vec_clone [i] . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) vids ) }

// The ids of fn["vars"], in the order of their first `v` line.
@ __ids_order TlMod m i p → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m p ) )
    : i n ( vec_len [CoreVar] . fn vars )
    // (seen, by the id's place in `vids`)
    : ( Vec b ) seen ( vec_new [b] )
    : ~ i k 0
    ~ < k ( vec_len [i] . fn vids ) { ( vec_push [b] seen F ) = k + k 1 }
    = k 0
    ~ < k n {
        : i id . ( vec_at [CoreVar] . fn vars k ) id
        : i q ( core_var_pos fn id )
        ? ! ( vec_at [b] seen q ) {
            ( vec_put [b] seen q T )
            ( vec_push [i] out id )
        } {}
        = k + k 1
    }
    ^ out
}

// A statement of the function being translated, by reference: k ≥ 0 its
// body's line k, k < 0 that line (-k - 1), a `ret`, turned `retnx`.
// Word j of it: a word the statement does not have stops the run, as
// the prototype's list index does (`__lws`: "" for it).
@ __lw TlMod m i p i r i j → s {
    ? >= j ( __lnw m p r ) { ( panic `internal: a word the core IR's statement does not have` ) } {}
    ^ ( __lws m p r j )
}

// (`head[k - 1]` is read: the statement has k words, or the run stops)
@ __need TlMod m i p i r i k → v {
    ? < ( __lnw m p r ) k { ( panic `internal: a word the core IR's statement does not have` ) } {}
}

@ __lws TlMod m i p i r i j → s {
    ? < r 0 {
        ? == j 0 { ^ `retnx` } {}
        ^ ( __wd m p - -1 r j )
    } {}
    ^ ( __wd m p r j )
}

@ __lnw TlMod m i p i r → i { ^ ( __nw m p ? < r 0 - -1 r r ) }

// SUMS.get(f, {}).get(key, d)
@ __sval TlMod m s f s key s d → s {
    : i si ( core_sum_index . m ir f )
    ? < si 0 { ^ d } {}
    : CoreSum sm ( vec_at [CoreSum] . . m ir sums si )
    : i k ( core_sum_key sm key )
    ? < k 0 { ^ d } {}
    ^ ( string_data ( vec_at [String] . sm vals k ) )
}

@ __shas TlMod m s f s key → b {
    : i si ( core_sum_index . m ir f )
    ? < si 0 { ^ F } {}
    ^ >= ( core_sum_key ( vec_at [CoreSum] . . m ir sums si ) key ) 0
}

@ __u TlMod m i p s msg → String { ^ ( __f2 `%: %` ( __name m p ) msg ) }

// ── Types ────────────────────────────────────────────────────────────

// borrowed: does function `f` hand back a value that views what it was
// handed (its summary: `ret_unowned=1`, or `rviews` naming a parameter)?
// (A `ret_owned` marker: it hands over a fresh result.)
@ __borrowed TlMod m s f → b {
    ? ( __shas m f `ret_owned` ) { ^ F } {}
    ? ( __eq ( __sval m f `ret_unowned` `` ) `1` ) { ^ T } {}
    : s rv ( __sval m f `rviews` `:` )
    ^ ! | ( __eq rv `:` ) ( __eq rv `` )
}

// (AGORA-1270) Does `f`'s result view nothing it was handed: its summary
// says `ret_unowned=1`, no `ret_owned`, and the walk answered `rviews=:`,
// no parameter (an unanswered `rviews` is not taken), and it records no
// way the result may come from a parameter (`__static_dep_keys`): a raw
// text handed back as it was given (`ret_alias`, `retpass`, `retptr`), or
// lent from one (`lsrc`, `lkind`, `retlend`, `retpart`, …), has `rviews=:`
// too. A global is a constant from a literal, so such a result is static
// text. `staticViewB` in C/Elab.lean is the same test.
@ __static_view TlMod m s f → b {
    ? ( __shas m f `ret_owned` ) { ^ F } {}
    ? ! ( __eq ( __sval m f `ret_unowned` `` ) `1` ) { ^ F } {}
    ? ! ( __eq ( __sval m f `rviews` `` ) `:` ) { ^ F } {}
    : ( Vec String ) dk ( string_split ( string_from `ret_alias lsrc lkind retlend retpart retptr retpass retread retdyn retclo retcap retcloeff ret_borrow vcopies` ) ` ` )
    : ~ i k 0
    ~ < k ( vec_len [String] dk ) {
        ? ( __shas m f ( string_data ( vec_at [String] dk k ) ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// view_deps: what `f`'s result may view, as A2 dependencies: `^k` the
// elements' insides (`inner`), `k` its own buffer or handle (`view`,
// `self`); `%k` (a copy of argument k's views) is not translated.
@ __view_deps TlMod m s f ( Vec i ) ks ( Vec String ) kinds → !v String {
    : String rv ( string_from ( __sval m f `rviews` `:` ) )
    : ( Slice u ) t ( slice_of_str ( string_data rv ) )
    : i n ( slice_len [u] t )
    : ~ i a 0
    ~ & < a n == ( slice_byte t a ) 58 { = a + a 1 }
    : ~ b more T
    ~ more {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 44 { = z + z 1 }
        : ~ i x a
        ~ & < x z ( core_is_ws ( slice_byte t x ) ) { = x + x 1 }
        : ~ i y z
        ~ & > y x ( core_is_ws ( slice_byte t - y 1 ) ) { = y - y 1 }
        ? < x y {
            : String tok ( string_new )
            ( string_push_window tok t x - y x )
            : s tk ( string_data tok )
            ? ( __sw tk `%` ) {
                ^ @ !v String { F ( __f2 `%: a result holding a copy of argument %'s views` f ( string_data ( __from tk 1 ) ) ) }
            } {}
            ? & ( __sw tk `^` ) ( __isdig_from tk 1 ) {
                : i k ( __pidx ( string_data ( __from tk 1 ) ) )
                ? >= k 0 {
                    ( vec_push [i] ks k )
                    ( vec_push [String] kinds ( string_from `.inner` ) )
                } {}
            } {
                ? ( __isdig tk ) {
                    : i k ( __pidx tk )
                    ? >= k 0 {
                        ( vec_push [i] ks k )
                        ( vec_push [String] kinds ( string_from `.view` ) )
                        ( vec_push [i] ks k )
                        ( vec_push [String] kinds ( string_from `.self` ) )
                    } {}
                } {
                    ^ @ !v String { F ( __f2 `%: rviews %` f tk ) }
                }
            }
        } {}
        ? < z n { = a + z 1 } { = more F }
    }
    ^ @ !v String { T }
}

// clo_sig: a closure type's interface (`{ R (i8*, A…)*, i8* }`): its
// result, then its arguments, pushed onto `out` (each an IR type with no
// nested aggregate); F where `ty` is not a closure type.
@ __clo_sig s ty ( Vec String ) out → !b String {
    : ( Vec b ) adr ( vec_new [b] )
    ^ ( __clo_sig2 ty out adr )
}

// (AGORA-1319) __clo_sig, and in `adr`, for each of the result and the
// arguments in order, whether it is an argument passed by its address
// (`%P addrspace(0)*`, one the closure takes `inout`: C.Elab's cloAddrsB)
@ __clo_sig2 s ty ( Vec String ) out ( Vec b ) adr → !b String {
    ? ! & & ( __sw ty `{ ` ) ( __ew ty `, i8* }` ) ( __has ty ` (i8*` ) { ^ @ !b String { T F } } {}
    : String head ( __sl ty 2 -7 )
    : s hd ( string_data head )
    : i at ( nurl_str_find hd ` (i8*` )
    : String r ? < at 0 ( string_from hd ) ( __sl hd 0 at )
    : String rest ? < at 0 ( string_new ) ( __from hd + at 5 )
    ? ! ( __ew ( string_data rest ) `)*` ) { ^ @ !b String { F ( __f1 `closure type %` ty ) } } {}
    : String ins ( __sl ( string_data rest ) 0 -2 )
    : ( Vec String ) all ( vec_new [String] )
    ( vec_push [String] all r )
    : ( Slice u ) t ( slice_of_str ( string_data ins ) )
    : i n ( slice_len [u] t )
    : ~ i a 0
    : ~ b more T
    ~ more {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 44 { = z + z 1 }
        : ~ i x a
        ~ & < x z ( core_is_ws ( slice_byte t x ) ) { = x + x 1 }
        : ~ i y z
        ~ & > y x ( core_is_ws ( slice_byte t - y 1 ) ) { = y - y 1 }
        ? < x y {
            : String w ( string_new )
            ( string_push_window w t x - y x )
            ( vec_push [String] all w )
        } {}
        ? < z n { = a + z 1 } { = more F }
    }
    // a raw string a closure hands back is a view (AGORA-1187: its
    // interface's result, which nurlc's caller copies, `__nurl_ownstr`;
    // __callind) - in the values mode, which reads no such copy, not
    // translated; one it takes is lent (AGORA-1260: its interface's `.inp`
    // view, as a function's raw parameter, where its codes' union says no
    // code takes it over)
    ? & g_tl_vals ( __eq ( string_data ( vec_at [String] all 0 ) ) `i8*` ) { ^ @ !b String { F ( __f1 `closure type %: a raw string result` ty ) } } {}
    : i na ( vec_len [String] all )
    : ~ i k 0
    // (AGORA-1319) an argument the closure takes `inout` is passed by its
    // address, `%P addrspace(0)*`: a value of `%P` all the same, which the
    // interface takes at the mode its codes' union says (C.Elab's cloArgB)
    ( vec_push [b] adr F )
    = k 1
    ~ < k na {
        : s x ( string_data ( vec_at [String] all k ) )
        : i xl ( nurl_str_len x )
        : ~ b ad F
        ? & & > xl 14 ( __sw x `%` ) ( __ew x ` addrspace(0)*` ) {
            : String pt ( __sl x 0 - xl 14 )
            ? ! | | | ( __has ( string_data pt ) `*` ) ( __has ( string_data pt ) `{` ) ( __has ( string_data pt ) `(` ) ( __has ( string_data pt ) ` ` ) {
                ( vec_put [String] all k pt )
                = ad T
            } {}
        } {}
        ( vec_push [b] adr ad )
        = k + k 1
    }
    = k 0
    ~ < k na {
        : s x ( string_data ( vec_at [String] all k ) )
        // (AGORA-1187: the result, cut at the first ` (i8*`, may be a
        // nested type with no closure in it, `{ i1, %Json, %E }`; an
        // argument, split at each comma, may not)
        : b nest & ( __has x `{` ) | > k 0 ( __has x `(` )
        ? | | nest ( __has x `(` ) & ( __has x `*` ) ! ( __eq x `i8*` ) {
            ^ @ !b String { F ( __f1 `closure type %: a nested or pointer type` ty ) }
        } {}
        = k + k 1
    }
    = k 0
    ~ < k na {
        ( vec_push [String] out ( string_clone ( vec_at [String] all k ) ) )
        = k + k 1
    }
    ^ @ !b String { T T }
}

@ __is_clo s ty → !b String {
    : ( Vec String ) sig ( vec_new [String] )
    ^ ( __clo_sig ty sig )
}

// clo_index: the interface Fn index of closure type `ty` (one per type,
// after the program's own functions, in the order first seen).
@ __clo_index inout TlSt t s ty → i {
    : i n ( vec_len [String] . t clo_list )
    : ~ i k 0
    ~ < k n {
        ? ( __eq ( string_data ( vec_at [String] . t clo_list k ) ) ty ) { ^ + . t clo_base k } {}
        = k + k 1
    }
    ( vec_push [String] . t clo_list ( string_from ty ) )
    ^ + . t clo_base n
}

// (AGORA-1187) The closure types a function's translation meets, in its
// order (C.Elab's cloScanT): its variables' and its result's (as
// `__fn_sig_init` reads them before the body), then those of its closure
// values (`__clo_meet_vals`, as `__fn_init` does). A function given a stub
// meets them too, so the program's interfaces, and the index of each,
// are the program's, whichever of its functions are translated.
@ __clo_meet TlMod m inout TlSt t i p → v {
    : ( Vec i ) order ( __ids_order m p )
    : ~ i j 0
    ~ < j ( vec_len [i] order ) {
        ( __clo_meet_ty m t ( __vty m p ( vec_at [i] order j ) ) 0 )
        = j + j 1
    }
    ( __clo_meet_ty m t ( __ret m p ) 0 )
    ( __clo_meet_vals m t p )
    // (AGORA-1293) the `send` interface of the closure values a library
    // function keeps (`__cell_scan`)
    : ( Vec i ) cv ( vec_at [( Vec i )] . m cellv p )
    : ~ i cj 0
    ~ < cj ( vec_len [i] cv ) { ( __clo_meet_ty m t ( __vty m p ( vec_at [i] cv cj ) ) 1 ) = cj + cj 1 }
}

// The interfaces of function `p`'s closure values: the `send` one of each it
// spawns, then the run-once one of each of its run-once values. Met before the
// body, whatever order the body is translated in.
@ __clo_meet_vals TlMod m inout TlSt t i p → v {
    : ( Vec i ) sv ( vec_at [( Vec i )] . m sendv p )
    : ( Vec i ) tv ( vec_at [( Vec i )] . m takev p )
    // (AGORA-1368) a value both spawned and run-once meets the one
    // interface that says both (`send:take:`, class `send` with the
    // receiver `inout .replace`), not the two one-prefix ones
    // (AGORA-1840: each value meets its own; a function may spawn one
    // run-once closure and call another)
    ? . m threaded {
        : ~ i sj 0
        ~ < sj ( vec_len [i] sv ) {
            : i s0 ( vec_at [i] sv sj )
            ( __clo_meet_ty m t ( __vty m p s0 ) ? ( __in tv s0 ) 3 1 )
            = sj + sj 1
        }
    } {}
    : ~ i tj 0
    ~ < tj ( vec_len [i] tv ) {
        : i t0 ( vec_at [i] tv tj )
        ? ! & . m threaded ( __in sv t0 ) { ( __clo_meet_ty m t ( __vty m p t0 ) 2 ) } {}
        = tj + tj 1
    }
}

// One type of `__clo_meet`: a closure type whose arguments and result
// the translation takes (`__lean_ty`'s closure rule), at class `any` (0),
// `send` (1), run-once (2) or run-once and spawned (3); any other type
// meets none.
@ __clo_meet_ty TlMod m inout TlSt t s ty i cls → v {
    : ( Vec String ) sig ( vec_new [String] )
    ?? ( __clo_sig ty sig ) {
        T isclo → {
            ? isclo {
                : i nexp ( vec_len [String] . t expanding )
                : ~ b ok T
                : ~ i k 0
                ~ & ok < k ( vec_len [String] sig ) {
                    ?? ( __lean_ty m t ( string_data ( vec_at [String] sig k ) ) ) { T _x → {} F _e → { = ok F } }
                    = k + k 1
                }
                : b _t ( vec_truncate [String] . t expanding nexp )
                ? ok {
                    ? == cls 0 {
                        // (AGORA-1319: a type of class `lent` has its interface there)
                        ? ( __lent_ty m ty ) { : i _l ( __clo_index_lent t ty ) } { : i _a ( __clo_index t ty ) }
                    } {
                        ? == cls 1 { : i _b ( __clo_index_send t ty ) } {
                            ? == cls 2 { : i _c ( __clo_index_take t ty ) } { : i _d ( __clo_index_stake t ty ) }
                        }
                    }
                } {}
            } {}
        }
        F _e → {}
    }
}

// The interface index of closure type `ty` taken at class `send` (A3: a
// spawned closure's): an interface of its own, apart from the type's `any`
// one (clo_list holds it as `send:` + ty).
@ __clo_index_send inout TlSt t s ty → i {
    : String k ( __f1 `send:%` ty )
    ^ ( __clo_index t ( string_data k ) )
}

// The interface index of closure type `ty` of a run-once closure
// (AGORA-1054): an interface of its own, whose receiver is `inout
// .replace` (clo_list holds it as `take:` + ty).
@ __clo_index_take inout TlSt t s ty → i {
    : String k ( __f1 `take:%` ty )
    ^ ( __clo_index t ( string_data k ) )
}

// (AGORA-1368) The interface index of closure type `ty` of a run-once
// closure that is also spawned: an interface of its own, whose receiver
// is `inout .replace` (run-once, AGORA-1054) at class `send` (spawned,
// A3) — the two one-prefix interfaces cannot say both (clo_list holds it
// as `send:take:` + ty).
@ __clo_index_stake inout TlSt t s ty → i {
    : String k ( __f1 `send:take:%` ty )
    ^ ( __clo_index t ( string_data k ) )
}

// (AGORA-1319) The interface index of closure type `ty` at class `lent`
// (clo_list holds it as `lent:` + ty).
@ __clo_index_lent inout TlSt t s ty → i {
    : String k ( __f1 `lent:%` ty )
    ^ ( __clo_index t ( string_data k ) )
}

// no_clo: a type inside another (an element, a payload, a field, a
// channel's element) is no closure: nurlc copies a closure stored in a
// value (`nurl_closure_own_copy`, `nurl_closure_adopt`), which the core IR
// does not show. (AGORA-1293) Unless the function being translated makes
// no such copy (`g_tl_cloval`, __clo_copy_site): a value holding closures
// it only binds, hands on, lends or drops is A2's (`.fn` inside a struct,
// an enum or a Vec, `Ty.ok`), each closure the one package it is.
: ~ b g_tl_cloval F
// (AGORA-1187) T once __fn_sig_init has made the function's result a view
// of the parameters its raw text points into (__rptr_lends): a stub's, which
// __fn_stub takes
: ~ b g_tl_rptr F
// (AGORA-1187) T once __fn_sig_init has made the function's result a struct
// holding views of the raw-text parameters it keeps there (__svr_ks)
: ~ b g_tl_svr F

// (AGORA-1644) T once the translation has met a core IR it can not read: what
// it then answers is `internal: …`. (`__emit` clears it for each function, and
// what it is at the end is of the reason the whole translation gives.)
: ~ b g_tl_unread F

// Is the reason the last translation gave that the core IR can not be read?
@ tolean_unread → b { ^ g_tl_unread }

@ __no_clo s ty → !v String {
    : b c \ ( __is_clo ty )
    ? & c ! g_tl_cloval { ^ @ !v String { F ( __f1 `a closure inside a value (%)` ty ) } } {}
    ^ @ !v String { T }
}

// Is `y` a closure literal that captures nothing, `let y closure f 0`, bound once?
@ __bare_once TlMod m i p i y → b {
    : ( Slice i ) ls ( __lines m p y )
    : ~ i lets 0
    : ~ b bare F
    : ~ i q 0
    ~ < q ( slice_len [i] ls ) {
        : i l ( slice_at [i] ls q )
        : i nw ( __nw m p l )
        ? & & >= nw 3 ( __eq ( __wd m p l 0 ) `let` ) == ( __pint ( __wd m p l 1 ) ) y {
            = lets + lets 1
            ? & & == nw 5 ( __eq ( __wd m p l 2 ) `closure` ) ( __eq ( __wd m p l 4 ) `0` ) { = bare T } {}
        } {}
        = q + q 1
    }
    ^ & bare == lets 1
}

// (AGORA-1293) Does function `p` store a closure into a value, or read one
// out of one, where nurlc copies it (mem_clo_into_store; its engine reads
// every such store as the value's own copy): a literal (`agg`) with a
// closure operand, a closure stored into a field (`assign vX/… use vC`),
// read out of a value (`let k use vX/…`, a payload), or handed to a Vec's
// store (`vec_push`, `vec_set`, `vec_put`)?
@ __clo_copy_site TlMod m i p → b {
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m p l )
        ? > nw 2 {
            : s w0 ( __wd m p l 0 )
            : s w2 ? > nw 2 ( __wd m p l 2 ) ``
            : ~ b dclo F
            ? & ( __eq w0 `let` ) ( __vhas m p ( __pint ( __wd m p l 1 ) ) ) {
                = dclo ?? ( __is_clo ( __vtyd m p ( __pint ( __wd m p l 1 ) ) `` ) ) { T x → x F _ → T }
            } {}
            // (a closure read out of a value: a path, or a payload)
            ? & dclo | ( __eq w2 `payload` ) & ( __eq w2 `use` ) & > nw 3 ( __has ( __wd m p l 3 ) `/` ) { ^ T } {}
            : ~ b store | ( __eq w2 `agg` ) & ( __eq w0 `assign` ) ( __has ( __wd m p l 1 ) `/` )
            : ~ i c 0
            ~ < c nw { ? ( __eq ( __wd m p l c ) `call` ) { = store | | ( __sw ( __wd m p l + c 1 ) `vec_push__` ) ( __sw ( __wd m p l + c 1 ) `vec_set__` ) ( __sw ( __wd m p l + c 1 ) `vec_put__` ) } {} = c + c 1 }
            ? store {
                : ~ i q 2
                ~ < q nw {
                    : s w ( __wd m p l q )
                    ? & ( __vref w ) ! ( __has w `/` ) {
                        : i y ( __pint_from w 1 )
                        ? ( __vhas m p y ) {
                            : b yc ?? ( __is_clo ( __vtyd m p y `` ) ) { T x → x F _ → T }
                            // (a literal that captures nothing stored as it
                            // is made: nurlc adopts no capture, copies
                            // nothing)
                            ? & yc ! ( __bare_once m p y ) { ^ T } {}
                        } {}
                    } {}
                    = q + q 1
                }
            } {}
        } {}
        = l + l 1
    }
    ^ F
}

// struct_fields: the `ty` record of struct `ty` (the name with its `%`), or -1.
@ __sfields TlMod m s ty → i {
    ? ( __sw ty `%` ) { ^ ( core_ty_index . m ir ty ) } {}
    : String k ( __pct ty )
    ^ ( core_ty_index . m ir ( string_data k ) )
}

@ __nf TlMod m i fs → i { ^ ( vec_len [String] . ( vec_at [CoreTy] . . m ir tys fs ) ftys ) }

@ __fty TlMod m i fs i k → s { ^ ( string_data ( vec_at [String] . ( vec_at [CoreTy] . . m ir tys fs ) ftys k ) ) }

@ __fnm TlMod m i fs i k → s { ^ ( string_data ( vec_at [String] . ( vec_at [CoreTy] . . m ir tys fs ) fnames k ) ) }

// dict(fs)[f]: the type of field `f` (the last of that name), or -1.
@ __field_ix TlMod m i fs s f → i {
    : ~ i k - ( __nf m fs ) 1
    ~ >= k 0 {
        ? ( __eq ( __fnm m fs k ) f ) { ^ k } {}
        = k - k 1
    }
    ^ -1
}

@ __dtor_has TlMod m s ty → b { ^ >= ( __mget . m dtor ty ) 0 }

// is_dtor: a type with a destructor (named with or without its `%`).
@ __is_dtor TlMod m s ty → b {
    ? ( __dtor_has m ty ) { ^ T } {}
    : String k ( __pct ty )
    ^ ( __dtor_has m ( string_data k ) )
}

@ __expanding TlSt t s ty → b { ^ ( __sin . t expanding ty ) }

@ __exp_pop inout TlSt t → v { : ?String _o ( vec_pop [String] . t expanding ) }

// dtor_field_ty: a destructor struct's field type: a raw string held in a
// value is a view of the text it was made from (MEMORY.md §2.13), a slice.
@ __dtor_field_ty TlMod m inout TlSt t s ft → !String String {
    ? ( __eq ft `i8*` ) { ^ @ !String String { T ( string_from `(.slice .int)` ) } } {}
    // (AGORA-1187) a slice of numbers (`[i`, `{ T*, i64 }`): the struct's
    // own buffer, a copy of the slice its literal was given (MEMORY.md §1:
    // a binding stored into a literal is deep-copied, nurlc's
    // __nurl_clone_sl), released with the struct (its `__dropif_T`): A2's
    // `.vec .int` (C.Elab's fieldTyR)
    ? ( __num_slice_ty m ft ) { ^ @ !String String { T ( string_from `(.vec .int)` ) } } {}
    ^ ( __lean_ty m t ft )
}

// Is `ty` a type the standard library defines (its `ty` line's `l`), or
// one with no `ty` line? Its raw pointers are the library's to manage, not
// views of text (AGORA-1101).
// (AGORA-1299) Is `ty` the standard library's `Box T` (`%Box__T`, its `ty`
// line's base `Box`, one type argument, the library's drops)?
@ __std_box TlMod m s ty → b {
    ? ! ( __sw ty `%Box__` ) { ^ F } {}
    : i k ( core_ty_index . m ir ty )
    ? < k 0 { ^ F } {}
    : CoreTy ct ( vec_at [CoreTy] . . m ir tys k )
    ^ & & ( __eq ( string_data . ct base ) `Box` ) == ( vec_len [String] . ct targs ) 1 ( __has ( string_data . ct drops ) `l` )
}

@ __lib_ty TlMod m s ty → b {
    : i k ( core_ty_index . m ir ty )
    ? < k 0 { ^ T } {}
    : CoreTy ct ( vec_at [CoreTy] . . m ir tys k )
    ^ ( __has ( string_data . ct drops ) `l` )
}

// (AGORA-1304) Is `ty` a share of a standard library handle's state that
// holds and runs nothing of the program's own: its `ty` line says `s`
// (nurlc's __core_lib_state), and `l`, and not `k`? None without a line.
@ __lib_state TlMod m s ty → b {
    : i k ( core_ty_index . m ir ty )
    ? < k 0 { ^ F } {}
    ^ ( __lib_state_drops ( string_data . ( vec_at [CoreTy] . . m ir tys k ) drops ) )
}

@ __lib_state_drops s d → b { ^ & & ( __has d `s` ) ( __has d `l` ) ! ( __has d `k` ) }

// (AGORA-1644) Is `ty` a handle of the standard library that holds values of
// the program's own and runs none of its code where it is copied or released
// (`o` on its `ty` line, nurlc's __core_lib_opaque: an `( Arc Impl )`, a
// `( HashMap String Entry )`)? Its state is not the term's to see. (C.Elab's
// opaqueTy.)
@ __lib_opaque TlMod m s ty → b {
    : i k ( core_ty_index . m ir ty )
    ? < k 0 { ^ F } {}
    ^ ( __lib_opaque_drops ( string_data . ( vec_at [CoreTy] . . m ir tys k ) drops ) )
}

@ __lib_opaque_drops s d → b { ^ & & | ( __has d `o` ) ( __has d `p` ) ( __has d `l` ) ! ( __has d `k` ) }

// Its A2 type: a share, as a library state's (`__lib_share_ty`), where a
// copy of it is one (`h`); else an owned buffer of such shares, `.vec (.cell
// .int)`, made and released once, lent and handed on whole. (Of shares and
// not of numbers: a result lent out of one is no view a stub's signature
// could state, and the rule on what holds a cell share refuses it,
// __fn_stub.)
@ __lib_opaque_ty TlMod m s ty → String {
    : s d ( string_data . ( vec_at [CoreTy] . . m ir tys ( core_ty_index . m ir ty ) ) drops )
    ^ ? ( __has d `h` ) ( __lib_share_ty m ty ) ( string_from `(.vec (.cell .int))` )
}

// (AGORA-1639) The A2 type of such a share: a lock block's, `.lk .int`,
// where the `ty` line says that two threads may use the shares at once
// (`t`: a `Mutex`, a `Locked T`, an `Arc T`, an `Atomic`, a `TcpListener`),
// a type that synchronises itself (`Ty.sync`); else a cell's, `.cell .int`
// (a `Regex`, a `File`). Neither's payload is the program's to see.
// (C.Elab's `libShareTy`.)
@ __lib_share_ty TlMod m s ty → String {
    : s d ( string_data . ( vec_at [CoreTy] . . m ir tys ( core_ty_index . m ir ty ) ) drops )
    ^ ( string_from ? ( __has d `t` ) `(.lk .int)` `(.cell .int)` )
}

// Is A2 type `x` (its text) a share: of a library handle's state, or an
// `Arc`'s?
@ __lib_share s x → b { ^ | | ( __eq x `(.cell .int)` ) ( __eq x `(.lk .int)` ) ( __sw x `(.arc ` ) }

// The term that binds a new share of one of these.
@ __share_clone s x → s {
    ^ ? ( __sw x `(.arc ` ) `(.letv % (.arcClone %) %)` ? ( __eq x `(.lk .int)` ) `(.letv % (.lockClone %) %)` `(.letv % (.cellClone %) %)`
}

// (AGORA-1738) The payload's A2 type of `ty`, the standard library's `Arc T`
// (its `ty` line: base `Arc`, one argument, `l`, `h` and `t`, no `k`), where
// all of T is written out: numbers, buffers, structs, enums, locks and
// `Arc`s of these; else the empty string, or, inside another `Arc`'s
// payload, a refusal, which makes that one no such type either. So a type
// has one picture everywhere, a question of T alone: T is written out from
// the start, whatever is being expanded but the `Arc`s around it (a list
// through `Arc`s is met again and refused). (C.Elab's `arcPay`, `arcPayB`.)
@ __arc_pay TlMod m inout TlSt t s ty → !String String {
    : b in ( __expanding t `[arc` )
    ? ( __expanding t ty ) { ^ @ !String String { F ( __f1 `type %, recursive` ty ) } } {}
    : i sk ( core_ty_index . m ir ty )
    ? < sk 0 { ^ @ !String String { T ( string_new ) } } {}
    : CoreTy sct ( vec_at [CoreTy] . . m ir tys sk )
    : s d ( string_data . sct drops )
    ? | != ( vec_len [String] . sct targs ) 1 ! & & & ( __eq ( string_data . sct base ) `Arc` ) ( __has d `l` ) & ( __has d `h` ) ( __has d `t` ) ! ( __has d `k` ) { ^ @ !String String { T ( string_new ) } } {}
    : s pay ( string_data ( vec_at [String] . sct targs 0 ) )
    : b raw | | ( __has pay `i8*` ) ( __eq pay `s` ) | ( __eq pay `str` ) ( __eq pay `%str` )
    ? ! raw {
        : ( Vec String ) was ( vec_clone [String] . t expanding )
        : i nw ( vec_len [String] was )
        : i nclo ( vec_len [String] . t clo_list )
        : i nrv ( vec_len [b] . t rvhit )
        ( vec_clear [String] . t expanding )
        ( vec_push [String] . t expanding ( string_from `[arc` ) )
        ( vec_push [String] . t expanding ( string_from ty ) )
        : ~ i k 0
        ~ < k nw {
            ? ( __sw ( string_data ( vec_at [String] was k ) ) `%Arc__` ) { ( vec_push [String] . t expanding ( string_clone ( vec_at [String] was k ) ) ) } {}
            = k + k 1
        }
        : !String String xr ( __lean_ty m t pay )
        ( vec_clear [String] . t expanding )
        = k 0
        ~ < k nw { ( vec_push [String] . t expanding ( string_clone ( vec_at [String] was k ) ) ) = k + k 1 }
        ?? xr {
            T x → { ? ( __arc_pay_ok ( string_data x ) ) { ^ @ !String String { T x } } {} }
            F _e → {}
        }
        // (what a payload that is not taken met leaves no trace)
        : b _a ( vec_truncate [String] . t clo_list nclo )
        : b _b ( vec_truncate [b] . t rvhit nrv )
    } {}
    ? in { ^ @ !String String { F ( __f1 `type %: the payload of an Arc inside another's` ty ) } } {}
    ^ @ !String String { T ( string_new ) }
}

// Is A2 type `x` (its text) one an `Arc`'s payload may be: `__cell_pay_ok`'s,
// with no closure and no cell share (which two threads may not use at once)?
@ __arc_pay_ok s x → b { ^ & & ( __cell_pay_ok x ) ! ( __has x `.fn ` ) ! ( __has x `.cell ` ) }

// Is it a `Vec` of them?
@ __lib_share_vec s x → b { ^ | ( __eq x `(.vec (.cell .int))` ) ( __eq x `(.vec (.lk .int))` ) }

// (AGORA-1644) Is A2 type `ty` a slice whose elements hold views, at any
// depth but behind a share: a type no field may be of (A2's `Ty.ok`)?
// (C.Elab's `Ty.sliceFlat`, `Ty.holdsView`.)
@ __deep_view s ty → b {
    ? ! ( __sw ty `(.slice ` ) { ^ F } {}
    : ( Slice u ) t ( slice_of_str ty )
    : i n ( slice_len [u] t )
    : ~ i k 1
    ~ < k n {
        ? == ( slice_byte t k ) 46 {
            : i e ? < + k 9 n + k 9 n
            : String w ( __sl ty k e )
            : s ws ( string_data w )
            ? & > k 1 | | ( __sw ws `.slice ` ) ( __sw ws `.any` ) ( __sw ws `.lent` ) { ^ T } {}
            ? ( __sw ws `.arc ` ) { = k ( __ty_end ty - k 1 ) } {}
        } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-2240) A type is written out in full: eight variants of the level below
// at each of nine levels are 8^9 parts, each of them walked. So a struct or an
// enum of over a million bytes has no type, and no type above it is built.
// (Of a type of 700 kB Lean still checks the program, in half a minute.)
@ __too_long String x → b { ^ > ( string_len x ) 1048576 }

// _struct_ty: a struct, its fields nested in pairs to the right; `dt`:
// a destructor struct's fields (dtor_field_ty), else lean_ty's. A raw
// string field (`i8*`) is a view of the text it was made from in a
// destructor struct and in any struct of the program's own (`own`,
// MEMORY.md §2.13: safe code stores no fresh string there, EG_FRESHSTR);
// in one of the standard library's it is a pointer the library manages,
// refused (AGORA-1101).
@ __struct_ty TlMod m inout TlSt t i fs b dt b own → !String String {
    : i nf ( __nf m fs )
    ? ! | dt own {
        : ~ i k 0
        ~ < k nf {
            ? ( __eq ( __fty m fs k ) `i8*` ) { ^ @ !String String { F ( __f1 `type %: a raw string held in a field of the standard library's type` ( string_data . ( vec_at [CoreTy] . . m ir tys fs ) name ) ) } } {}
            = k + k 1
        }
    } {}
    : s last ( __fty m fs - nf 1 )
    \ ( __no_clo last )
    : ~ String acc ? | dt own \ ( __dtor_field_ty m t last ) \ ( __lean_ty m t last )
    ? & > nf 1 ( __deep_view ( string_data acc ) ) { ^ @ !String String { F ( __f1 `type %: a field that is a slice of values holding views` ( string_data . ( vec_at [CoreTy] . . m ir tys fs ) name ) ) } } {}
    : ~ i k - nf 2
    ~ >= k 0 {
        : s ft ( __fty m fs k )
        \ ( __no_clo ft )
        : String x ? | dt own \ ( __dtor_field_ty m t ft ) \ ( __lean_ty m t ft )
        ? ( __deep_view ( string_data x ) ) { ^ @ !String String { F ( __f1 `type %: a field that is a slice of values holding views` ( string_data . ( vec_at [CoreTy] . . m ir tys fs ) name ) ) } } {}
        = acc ( __f2 `(.prod % %)` ( string_data x ) ( string_data acc ) )
        = k - k 1
    }
    ? ( __too_long acc ) { ^ @ !String String { F ( __f1 `type %: too large to write out` ( string_data . ( vec_at [CoreTy] . . m ir tys fs ) name ) ) } } {}
    ^ @ !String String { T acc }
}

// dtor_of's `f`: the index of the destructor of type `ty` (`drop__T`), -1 none.
@ __dtor_f TlMod m s ty → i {
    : String st ( __lstrip_pct ty )
    : String k ( __f1 `drop__%` ( string_data st ) )
    ^ ( __mget . m names ( string_data k ) )
}

// dtor_of's `u`: a type with a `% Drop` of the program's own, its struct
// as A2's `Ty.dtor f u`; a struct of one field padded with an integer
// (`prod u int`): A2's destructor types are of a struct.
@ __dtor_of TlMod m inout TlSt t s ty → !String String {
    // A handle of the program's own whose `ty` line says `k` (AGORA-1068):
    // its copy, share, trace or crossing hook is code the binary runs where
    // the core IR shows no call, so no function with a value of it is
    // translated, whatever destructor it has.
    ? == ( __mget . m dtor ty ) 2 {
        ^ @ !String String { F ( __f1 `type %, a handle of the program's own: a hook of it (copy, share, trace or crossing) runs where the core IR shows no call` ty ) }
    } {}
    : i f ( __dtor_f m ty )
    : i fs ( __sfields m ty )
    ? | | < f 0 < fs 0 == 0 ( __nf m fs ) {
        ^ @ !String String { F ( __f1 `type %, with a destructor A2's translation does not see` ty ) }
    } {}
    : i nf ( __nf m fs )
    : ~ i k 0
    ~ < k nf {
        : s ft ( __fty m fs k )
        : String key ? ( __sw ft `%` ) ( string_from ft ) ( __pct ft )
        ? ( __dtor_has m ( string_data key ) ) {
            ^ @ !String String { F ( __f2 `type %, holding a value of a destructor type (%)` ty ft ) }
        } {}
        = k + k 1
    }
    ( vec_push [String] . t expanding ( string_from ty ) )
    : ~ String u ( string_new )
    ? == nf 1 {
        : String x \ ( __dtor_field_ty m t ( __fty m fs 0 ) )
        = u ( __f1 `(.prod % .int)` ( string_data x ) )
    } {
        = u \ ( __struct_ty m t fs T F )
    }
    ( __exp_pop t )
    ^ @ !String String { T u }
}

// chan_elem: a channel's element type, where it holds no destructor
// value: an integer, a String, a Vec of integers, or (AGORA-1644) any named
// type built of numbers, buffers, structs, enums and shares alone: no view,
// no closure (`__plain_pay`; C.Elab's chanElemTy).
@ __chan_elem TlMod m inout TlSt t s ty → !String String {
    ? | | ( __int_ty ty ) ( __sc ty ) | ( __eq ty `String` ) ( __eq ty `%String` ) { ^ ( __lean_ty m t ty ) } {}
    : String st ( __lstrip_pct ty )
    ? & ( __sw ( string_data st ) `Vec__` ) ( __int_ty ( string_data ( __from ( string_data st ) 5 ) ) ) { ^ ( __lean_ty m t ty ) } {}
    ?? ( __lean_ty m t ( string_data ( __f1 `%%` ( string_data st ) ) ) ) {
        T x → { ? ( __plain_pay ( string_data x ) ) { ^ @ !String String { T x } } {} }
        F _ → {}
    }
    ^ @ !String String { F ( __f1 `a channel of %` ty ) }
}

// A result's members (`T, E` of `{ i1, T, E }`): the index of the comma
// between them at the top level, or -1 (an option's one member).
@ __result_split s inner → i {
    : ( Slice u ) t ( slice_of_str inner )
    : i n ( slice_len [u] t )
    : ~ i d 0
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? | == c 123 == c 40 { = d + d 1 } {}
        ? | == c 125 == c 41 { = d - d 1 } {}
        ? & & == d 0 == c 44 < + k 1 n { ? == ( slice_byte t + k 1 ) 32 { ^ k } {} } {}
        = k + k 1
    }
    ^ -1
}

// Is `ty` a result type (`{ i1, T, E }`)?
// (AGORA-1187) Is `ty` an option, `{ i1, T }` with one member (not a
// result's two)?
@ __opt_ty s ty → b {
    ? ! & ( __sw ty `{ i1, ` ) ( __ew ty ` }` ) { ^ F } {}
    ^ ! ( __is_result ty )
}

// The number a word of digits alone parses to (C.Elab's idOf: no sign, no
// other byte), -1 for any other word.
@ __nid s w → i { ^ ? ( __isdig_from w 0 ) ( __pidx w ) -1 }

// The variable a word `v<k>` or `v<k>/…` names (its root's number, as it
// parses: C.Elab's vref / rootOf), -1 for any other word.
// (AGORA-1326: read in place, no copy of the digits made: every statement's
// every word is asked this where a payload is judged; an id of 18 digits
// or more goes through core_parse_int as before)
@ __root_id s w → i {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    ? | < n 2 != ( slice_byte t 0 ) 118 { ^ -1 } {}
    : ~ i j 1
    : ~ i v 0
    ~ & < j n != ( slice_byte t j ) 47 {
        : i c ( slice_byte t j )
        ? | < c 48 > c 57 { ^ -1 } {}
        ? >= j 18 { ^ ( __root_id_long w ) } {}
        = v + * v 10 - c 48
        = j + j 1
    }
    ? == j 1 { ^ -1 } {}
    ^ v
}

@ __root_id_long s w → i {
    : i sl ( nurl_str_find w `/` )
    : String ds ? < sl 0 ( __from w 1 ) ( __sl w 1 sl )
    ? | == 0 ( string_len ds ) ! ( __isdig_from ( string_data ds ) 0 ) { ^ -1 } {}
    ^ ( __nid ( string_data ds ) )
}

// (AGORA-1187) Is variable `k` of function `p` named by no statement but
// the `let` that binds it: no word `v<k>` or `v<k>/…`, and no `drop k`?
// (Each by the number its word parses to: `v01` names variable 1.)
// (AGORA-1299) …but an option's `None` made of it, `let y agg F 1 vk` of an
// option `y` (an early return `\` of a `None`): that `None` is made of a
// temporary, its payload not read (__rhs's `agg`; C.Elab's payloadNoneB).
@ __unnamed TlMod m i p i k → b {
    : ( Slice i ) ls ( __lines m p k )
    : ~ i q 0
    ~ < q ( slice_len [i] ls ) {
        : i l ( slice_at [i] ls q )
        : i nw ( __nw m p l )
        ? & >= nw 2 & ( __eq ( __wd m p l 0 ) `drop` ) == ( __nid ( __wd m p l 1 ) ) k { ^ F } {}
        : ~ i j 0
        ? & & >= nw 6 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 2 ) `agg` ) & ( __eq ( __wd m p l 3 ) `F` ) ( __eq ( __wd m p l 4 ) `1` ) {
            ? & ( __vref ( __wd m p l 5 ) ) >= ( __nid ( __wd m p l 1 ) ) 0 {
                ? & == ( __pint_from ( __wd m p l 5 ) 1 ) k ( __opt_ty ( __vtyd m p ( __nid ( __wd m p l 1 ) ) `` ) ) { = j 6 } {}
            } {}
        } {}
        ~ < j nw {
            : s w ( __wd m p l j )
            ? == ( __root_id w ) k { ^ F } {}
            = j + j 1
        }
        = q + q 1
    }
    ^ T
}

// (AGORA-1326) How the program's function `f` takes its argument `j`:
// 1 taken over (a `sink`, declared or by the walk's summary and not
// `inout`: __vflags' bit 4), 0 lent (neither `sink` nor `inout`), -1 for an
// `inout` one, or one past its parameters. Of a function not in the
// program its summary says what it takes over (`string_free`, `vec_free`:
// a `sink`; `vec_push`'s value: kept) and by its silence, or where it has
// none, what it only reads or changes in place. (C.Elab's argTakenB.)
@ __arg_taken TlMod m s f i j → i {
    : i fi ( __mget . m names f )
    ? < fi 0 {
        ? | ( __sum_has_word m f `sink` j ) & ( __sum_has_word m f `keeps` j ) ! ( __svr_keep_m m f j ) { ^ 1 } {}
        ^ 0
    } {}
    ? >= j ( __np m fi ) { ^ -1 } {}
    : i fl ( __vflags m fi j )
    ? != 0 & fl 4 { ^ 1 } {}
    ? != 0 & fl 2 { ^ -1 } {}
    ^ 0
}

// (AGORA-1326) The number of arguments of statement `l` of function `p`, a
// call (`eval call f n …`, `let j call f n …`), that name variable `k`,
// when each is the whole variable (`vk`, no field path) handed to a
// parameter of the program's function taken over (`want` 1) or lent
// (`want` 0); -1 when another word names `k` or `l` is no call. (C.Elab's
// argsOfN.)
@ __args_of TlMod m i p i k i want i l → i {
    : i nw ( __nw m p l )
    : ~ i off -1
    ? & >= nw 4 & ( __eq ( __wd m p l 0 ) `eval` ) ( __eq ( __wd m p l 1 ) `call` ) { = off 1 } {}
    ? & >= nw 5 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `call` ) { = off 2 } {}
    ? < off 0 { ^ -1 } {}
    : s f ( __wd m p l + off 1 )
    : ~ i cnt 0
    : ~ i j + off 3
    ~ < j nw {
        : s o ( __wd m p l j )
        ? == ( __root_id o ) k {
            ? ! & & ( __vref o ) == ( __pint_from o 1 ) k == ( __arg_taken m f - j + off 3 ) want { ^ -1 } {}
            = cnt + cnt 1
        } {}
        = j + j 1
    }
    ^ cnt
}

// Does statement `l` of function `p` move variable `k` whole, and name it
// nowhere else: into another binding (`let j use vk`, `assign vj use vk`;
// not a `: ~` cursor `j`, which borrows it), into a literal (`let j agg T 1
// vk`), or (AGORA-1644) back to the caller (`ret vk`)? (C.Elab's
// movesWholeB.)
@ __moves_whole TlMod m i p i k i l → b {
    : i nw ( __nw m p l )
    : s w0 ( __wd m p l 0 )
    ? == nw 2 { ^ & | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) ( __is_var ( __wd m p l 1 ) k ) } {}
    ? == nw 4 {
        ? ! & | ( __eq w0 `let` ) ( __eq w0 `assign` ) & ( __eq ( __wd m p l 2 ) `use` ) ( __is_var ( __wd m p l 3 ) k ) { ^ F } {}
        // (…but not a `: ~` cursor bound to it, `let j use vk` of a named
        // mutable `j`: a borrow of it, as __rhs binds one, the option left
        // whole)
        : i dj ( __nid ( __wd m p l 1 ) )
        : i kk ( __vkind m p k )
        ^ ! & & & ( __eq w0 `let` ) == ( __vkind m p dj ) 1 != 0 & ( __vflags_raw m p dj ) 1 | == kk 0 == kk 1
    } {}
    ? | < nw 5 ! & ( __eq w0 `let` ) ( __eq ( __wd m p l 2 ) `agg` ) { ^ F } {}
    : i n ( __pcount ( __wd m p l 4 ) )
    : ~ i hits 0
    : ~ i j 0
    ~ & < j n < + 5 j nw {
        : s o ( __wd m p l + 5 j )
        ? == ( __root_id o ) k {
            ? ! ( __is_var o k ) { ^ F } {}
            = hits + hits 1
        } {}
        = j + j 1
    }
    ^ == hits 1
}

// (AGORA-1644) Does variable `k`, an option or a result, hold what a call
// lends (`: ?String o ( vec_get [String] v n )`), through bindings (`d`: how
// many are followed)? Its payload is not the function's to move out:
// `?? o { T x → x F → ( string_new ) }` answers a lend on some runs and a
// value of its own on others, which nurlc's join tells apart at run time and
// A2's bindings do not. (A chain longer than `d`: yes, so that nothing is
// moved out undecided.) (C.Elab's enumLentB.)
@ __enum_lent TlMod m i p i k i d → b {
    ? <= d 0 { ^ T } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) k {
            : s h ( __wd m p l 2 )
            : s w ( __wd m p l 3 )
            // (AGORA-2030: or on some calls, an answer in an owner cell;
            // AGORA-2104: or an answer that holds nothing on the others,
            // json_obj_get's `None`: a lend, as the call's own result is)
            ? ( __eq h `call` ) {
                ? & ( __eq ( __sval m w `retdyn` `` ) `1` ) ( __shas m w `lkind` ) { ^ T } {}
                ^ & ! ( __shas m w `retost` ) ( __call_lends m w )
            } {}
            ^ & & ( __eq h `use` ) ( __vref w ) ( __enum_lent m p ( __pint_from w 1 ) - d 1 )
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ F
}

// (AGORA-2244) Is variable `k`, no number, a payload, at any depth, of what a
// call lends (__enum_lent)? (C.Elab's partLentB.)
@ __part_lent TlMod m inout TlSt t i k → b {
    ?? ( __vlean m t k ) { T ty → { ? ( __eq ( string_data ty ) `.int` ) { ^ F } {} } F _ → {} }
    : i p . t p
    : ~ i x k
    : ~ i hops 0
    : i nl ( __nl m p )
    ~ <= hops nl {
        : ~ i y -1
        : ~ i l ( __next_line m p x 0 )
        ~ & < y 0 < l nl {
            ? & & > ( __nw m p l ) 3 ( __eq ( __wd m p l 0 ) `let` ) & ( __is_id ( __wd m p l 1 ) x ) ( __eq ( __wd m p l 2 ) `payload` ) { = y ( __var_id ( __wd m p l 3 ) ) } {}
            = l ( __next_line m p x + l 1 )
        }
        ? < y 0 { ^ & > hops 0 ( __enum_lent m p x 8 ) } {}
        = x y
        = hops + hops 1
    }
    ^ T
}

// (AGORA-1304) Is variable `k` of function `p`, of a type that has
// something to release (its `ty` line's drops start `1`), taken over whole
// by the last statement naming it: a move (__moves_whole), or (AGORA-1326) a
// call handing it whole, once, to a parameter taken over (a `sink`); and is
// every statement before it but the `let` that binds it a call lending it
// whole (__args_of)? nurlc moves such a payload out of its enum (its own
// slot, its drop flag set down there), A2's match by value. (AGORA-1644) One
// of the statements before the last may take it over too, where its block
// then leaves the function: `( zip_close za ) ^ …`; and one may read its
// fields. (C.Elab's payloadTakenB.)
@ __payload_taken TlMod m i p i k → b {
    // (AGORA-2030: lent out of a value that is lent itself, and handed back by
    // a function that answers through an owner cell)
    ? & ( __dyncell_fn m p ( __name m p ) ) ( __dc_lent m p ( __np m p ) k ) { ^ F } {}
    : i ti ( core_ty_index . m ir ( __vtyd m p k `` ) )
    ? < ti 0 { ^ F } {}
    ? ! ( __sw ( string_data . ( vec_at [CoreTy] . . m ir tys ti ) drops ) `1` ) { ^ F } {}
    : i nl ( __nl m p )
    // (the last statement naming it, and whether every one before it lends
    // it whole to a call: no list kept)
    : ~ i last -1
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        : ~ b hit F
        ? & >= nw 2 & ( __eq ( __wd m p l 0 ) `drop` ) == ( __nid ( __wd m p l 1 ) ) k { = hit T } {}
        : ~ i j 0
        ~ & ! hit < j nw {
            ? == ( __root_id ( __wd m p l j ) ) k { = hit T } {}
            = j + j 1
        }
        ? hit {
            ? >= last 0 {
                ? & & < ( __args_of m p k 0 last ) 1 ! & | ( __moves_whole m p k last ) == ( __args_of m p k 1 last ) 1 ( __leaves m p last ) ! ( __names_fields m p k last ) { ^ F } {}
            } {}
            = last l
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ? < last 0 { ^ F } {}
    ^ | ( __moves_whole m p k last ) == ( __args_of m p k 1 last ) 1
}

// (AGORA-1644) Does line `l`, no `drop`, name of variable `k` only what its
// fields hold? (C.Elab's takenWalkB.)
@ __names_fields TlMod m i p i k i l → b {
    ? ( __eq ( __wd m p l 0 ) `drop` ) { ^ F } {}
    : i nw ( __nw m p l )
    : ~ i j 0
    ~ < j nw {
        : s w ( __wd m p l j )
        ? & == ( __root_id w ) k ( __vref w ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// (AGORA-1644) Does the block line `l` is in leave the function, by a `ret`
// of its own after it? (C.Elab's leavesFnB.)
@ __leaves TlMod m i p i l → b {
    : i nl ( __nl m p )
    : ~ i d 0
    : ~ i q + l 1
    ~ < q nl {
        : s w ? > ( __nw m p q ) 0 ( __wd m p q 0 ) ``
        ? ( __opener w ) { = d + d 1 } {
            ? ( __eq w `end` ) {
                ? == d 0 { ^ F } {}
                = d - d 1
            } {
                ? & == d 0 | ( __eq w `ret` ) ( __eq w `retnx` ) { ^ T } {}
            }
        }
        = q + q 1
    }
    ^ F
}

// (AGORA-1187) Is variable `k` of function `p` an option's or a result's
// payload a match lends: bound by `let k payload vY T 0`, and not taken out
// of its enum (__payload_taken), which only a local's may be, no
// parameter's? (C.Elab's payloadLentB.)
@ __payload_lent TlMod m i p i k → b {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & == ( __nw m p l ) 6 ( __eq ( __wd m p l 0 ) `let` ) & == ( __nid ( __wd m p l 1 ) ) k ( __eq ( __wd m p l 2 ) `payload` ) {
            ? ! & & ( __eq ( __wd m p l 4 ) `T` ) ( __eq ( __wd m p l 5 ) `0` ) ( __vref ( __wd m p l 3 ) ) { ^ F } {}
            ^ | < ( __pint_from ( __wd m p l 3 ) 1 ) ( __np m p ) ! ( __payload_taken m p k )
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ F
}

// (AGORA-1299) Is variable `k` of function `p`, of no type (`""`), the `F`
// side's payload of what `\` hands back early: bound by
// `let k payload vY F 0` of a result `vY` (its error), or of an option `vY`
// and named nowhere else but in an option's `None` made of it (__unnamed)?
// __rhs binds it to that side (`.getl`: the error, or the `None` side's
// number), whose type is `vY`'s to say, so its own is not asked. (C.Elab's
// nonePayB.)
@ __none_pay TlMod m i p i k → b {
    ? ! ( __eq ( __vtyd m p k `-` ) `` ) { ^ F } {}
    : i nl ( __nl m p )
    : ~ b found F
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & == ( __nw m p l ) 6 ( __eq ( __wd m p l 0 ) `let` ) & == ( __nid ( __wd m p l 1 ) ) k ( __eq ( __wd m p l 2 ) `payload` ) {
            ? & & ( __eq ( __wd m p l 4 ) `F` ) ( __eq ( __wd m p l 5 ) `0` ) ( __vref ( __wd m p l 3 ) ) {
                : s yty ( __vtyd m p ( __pint_from ( __wd m p l 3 ) 1 ) `` )
                ? ( __is_result yty ) { ^ T } {}
                ? ( __opt_ty yty ) { = found T } {}
            } {}
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ & found ( __unnamed m p k )
}

@ __is_result s ty → b {
    ? ! & ( __sw ty `{ i1, ` ) ( __ew ty ` }` ) { ^ F } {}
    : String inner ( __sl ty 6 -2 )
    ^ >= ( __result_split ( string_data inner ) ) 0
}

// (AGORA-2252) Is a value of type `ty` numbers alone, so that a copy of one holds
// nothing of where it was read: a number, an enum of numbers, or a struct of such,
// `n` deep? (C.Elab's plainB.)
@ __nums_copy TlMod m s ty i n → b {
    ? == n 0 { ^ F } {}
    ? | ( __int_ty ty ) ( __scalar_enum m ty ) { ^ T } {}
    : i k ( core_ty_index . m ir ty )
    ? < k 0 { ^ F } {}
    : ( Vec String ) ftys . ( vec_at [CoreTy] . . m ir tys k ) ftys
    : i nf ( vec_len [String] ftys )
    ? | == nf 0 ! ( __sw ty `%` ) { ^ F } {}
    : ~ i j 0
    ~ < j nf {
        ? ! ( __nums_copy m ( string_data ( vec_at [String] ftys j ) ) - n 1 ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// %ThreadErr (A3): an enum whose variants carry only numbers, an integer.
@ __scalar_enum TlMod m s ty → b {
    : i k ( core_ty_index . m ir ty )
    ? < k 0 { ^ F } {}
    : CoreTy ct ( vec_at [CoreTy] . . m ir tys k )
    ? > ( vec_len [String] . ct ftys ) 0 { ^ F } {}
    : i n ( vec_len [String] . ct vtys )
    : ~ i j 0
    ~ < j n {
        : s x ( string_data ( vec_at [String] . ct vtys j ) )
        ? ! | ( __int_ty x ) ( __sc x ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// (AGORA-1187) A data enum: the index of its type in the IR, -1 for any
// other type. An enum (no fields) of two variants or more whose payloads
// are not all numbers (`__scalar_enum`'s, an integer).
@ __denum TlMod m s ty → i {
    : i k ( core_ty_index . m ir ty )
    ? < k 0 { ^ -1 } {}
    : CoreTy ct ( vec_at [CoreTy] . . m ir tys k )
    ? > ( vec_len [String] . ct ftys ) 0 { ^ -1 } {}
    ? < ( vec_len [String] . ct vnames ) 2 { ^ -1 } {}
    ? ( __scalar_enum m ty ) { ^ -1 } {}
    ^ k
}

// (AGORA-1187) An enum of two variants or more none of which carries a
// value (no fields, no payloads): its index in the IR, -1 for any other
// type. A number, its tag (`__scalar_enum`); a match on it chooses an arm.
@ __plain_enum TlMod m s ty → i {
    : i k ( core_ty_index . m ir ty )
    ? < k 0 { ^ -1 } {}
    : CoreTy ct ( vec_at [CoreTy] . . m ir tys k )
    ? | > ( vec_len [String] . ct ftys ) 0 < ( vec_len [String] . ct vnames ) 2 { ^ -1 } {}
    // (AGORA-1317: …or carry numbers alone, `Add i i`: a number each, which
    // the model does not track either, read as one, __rhs's `payload`)
    : i n ( vec_len [String] . ct vtys )
    : ~ i j 0
    ~ < j n {
        : s x ( string_data ( vec_at [String] . ct vtys j ) )
        ? ! | ( __int_ty x ) ( __sc x ) { ^ -1 } {}
        = j + j 1
    }
    ^ k
}

// (AGORA-1187) Variant `v`'s payload types of data enum `k`: [a, b) of vtys.
@ __dv_a TlMod m i k i v → i { ^ ( vec_at [i] . ( vec_at [CoreTy] . . m ir tys k ) vstart v ) }

@ __dv_b TlMod m i k i v → i { ^ ( vec_at [i] . ( vec_at [CoreTy] . . m ir tys k ) vstart + v 1 ) }

@ __dv_ty TlMod m i k i j → s { ^ ( string_data ( vec_at [String] . ( vec_at [CoreTy] . . m ir tys k ) vtys j ) ) }

@ __dv_n TlMod m i k → i { ^ ( vec_len [String] . ( vec_at [CoreTy] . . m ir tys k ) vnames ) }

// (AGORA-1187) The variant of data enum `k` named `name`, -1 for none.
@ __dv_ix TlMod m i k s name → i {
    : CoreTy ct ( vec_at [CoreTy] . . m ir tys k )
    : i n ( vec_len [String] . ct vnames )
    : ~ i v 0
    ~ < v n {
        ? ( __eq ( string_data ( vec_at [String] . ct vnames v ) ) name ) { ^ v } {}
        = v + v 1
    }
    ^ -1
}

// (AGORA-1187) A data enum met again inside its own expansion: the
// recursive type's own `rv` (A2's `Ty.inst`), when a `Vec` lies between
// (`[vec`, A2's `Ty.guardR`: each unfolding one heap node deeper) and no
// other data enum does (whose `rv` it would be).
@ __enum_rv TlMod m inout TlSt t s t2 → !String String {
    : i ne ( vec_len [String] . t expanding )
    : ~ b vec F
    : ~ i k - ne 1
    ~ >= k 0 {
        : s e ( string_data ( vec_at [String] . t expanding k ) )
        ? ( __eq e `[vec` ) { = vec T } {
            ? ( __eq e t2 ) {
                ? ! vec { ^ @ !String String { F ( __f1 `type %, recursive outside a Vec` t2 ) } } {}
                : i nh ( vec_len [b] . t rvhit )
                ( vec_put [b] . t rvhit - nh 1 T )
                ^ @ !String String { T ( string_from `.rv` ) }
            } {}
            ? >= ( __denum m e ) 0 { ^ @ !String String { F ( __f1 `type %, recursive through another enum` t2 ) } } {}
        }
        = k - k 1
    }
    ^ @ !String String { F ( __f1 `type %, recursive` t2 ) }
}

// (AGORA-1416) Is struct `t2` met again inside its own expansion with no data
// enum begun since? With one, the expansion ends there: that enum met again is
// its own `rv` (__enum_rv). `( Dict Json )` holds a `Json`, whose object holds a
// `( Dict Json )`.
@ __expanding_since_enum TlMod m inout TlSt t s t2 → b {
    : ~ i k - ( vec_len [String] . t expanding ) 1
    ~ >= k 0 {
        : s e ( string_data ( vec_at [String] . t expanding k ) )
        ? ( __eq e t2 ) { ^ T } {}
        ? >= ( __denum m e ) 0 { ^ F } {}
        = k - k 1
    }
    ^ F
}

// (AGORA-1187) Plain data of a recursive type's body (A2's `Ty.plainR`):
// numbers, `Vec`s, pairs, sums and `rv`, read off its text.
@ __plain_r s x → b {
    : i n ( nurl_str_len x )
    : ~ i k 0
    ~ < k n {
        ? == ( nurl_str_get x k ) 46 {
            : ~ i e + k 1
            ~ & < e n | & >= ( nurl_str_get x e ) 97 <= ( nurl_str_get x e ) 122 & >= ( nurl_str_get x e ) 65 <= ( nurl_str_get x e ) 90 { = e + e 1 }
            : String w ( __sl x + k 1 e )
            : s ws ( string_data w )
            ? ! | | | | | ( __eq ws `int` ) ( __eq ws `vec` ) ( __eq ws `prod` ) ( __eq ws `sum` ) ( __eq ws `rv` ) ( __eq ws `mus` ) { ^ F } {}
            = k e
        } { = k + k 1 }
    }
    ^ T
}

// (AGORA-1187) Data enum `k` (named t2) as A2's type: its variants'
// payloads, in order, nested in sums to the right (`sum P0 (sum P1 …)`);
// a payload of no value a number, of one its type, of more their pairs
// nested to the right, as a struct's fields. One whose own type is met
// inside it, under a `Vec`, is `mus` of that sum, its `rv` the type
// itself (A2's `Ty.ok`: plain data, `rv` under a `Vec`).
@ __enum_ty TlMod m inout TlSt t s t2 i k → !String String {
    : i nv ( __dv_n m k )
    ( vec_push [String] . t expanding ( string_from t2 ) )
    ( vec_push [b] . t rvhit F )
    : ( Vec String ) ps ( vec_new [String] )
    : ~ i v 0
    ~ < v nv {
        : i a ( __dv_a m k v )
        : i b ( __dv_b m k v )
        : ( Vec String ) fs ( vec_new [String] )
        : ~ i j a
        ~ < j b {
            : s ft ( __dv_ty m k j )
            \ ( __no_clo ft )
            // (a raw string held in a value is a view, as an option's)
            // (a closure's type names its environment pointer `i8*`: no
            // raw text, AGORA-1293)
            : b fclo \ ( __is_clo ft )
            ? & ! fclo ( __has ft `i8*` ) { ^ @ !String String { F ( __f1 `type %: a raw string held in a variant` t2 ) } } {}
            : String x \ ( __lean_ty m t ft )
            ( vec_push [String] fs x )
            = j + j 1
        }
        : i nf ( vec_len [String] fs )
        ? == nf 0 { ( vec_push [String] ps ( string_from `.int` ) ) } {
            : ~ String acc ( string_clone ( vec_at [String] fs - nf 1 ) )
            : ~ i q - nf 2
            ~ >= q 0 {
                = acc ( __f2 `(.prod % %)` ( string_data ( vec_at [String] fs q ) ) ( string_data acc ) )
                = q - q 1
            }
            ( vec_push [String] ps acc )
        }
        = v + v 1
    }
    : ~ String acc ( string_clone ( vec_at [String] ps - nv 1 ) )
    : ~ i q - nv 2
    ~ >= q 0 {
        = acc ( __f2 `(.sum % %)` ( string_data ( vec_at [String] ps q ) ) ( string_data acc ) )
        = q - q 1
    }
    ? ( __too_long acc ) { ^ @ !String String { F ( __f1 `type %: too large to write out` t2 ) } } {}
    : ?b hit ( vec_pop [b] . t rvhit )
    ( __exp_pop t )
    : b rec ?? hit { T h → h F → F }
    ? rec {
        ? ! ( __plain_r ( string_data acc ) ) { ^ @ !String String { F ( __f1 `type %: a recursive enum holding more than numbers, Vecs, structs and enums` t2 ) } } {}
        ^ @ !String String { T ( __f1 `(.mus %` ( string_data ( __from ( string_data acc ) 5 ) ) ) }
    } {}
    ^ @ !String String { T acc }
}

// (AGORA-1625) The type of an option's or a result's payload: `__lean_ty`'s,
// or, of a slice of numbers, the buffer that the enum owns (a literal moves
// into it, and its drop releases it). (C.Elab's payR.)
@ __payload_ty TlMod m inout TlSt t s ty → !String String {
    ? ( __num_slice_ty m ty ) { ^ @ !String String { T ( string_from `(.vec .int)` ) } } {}
    ^ ( __lean_ty m t ty )
}

// lean_ty: an IR type as an A2 type.
@ __lean_ty TlMod m inout TlSt t s ty → !String String {
    : String ls ( __lstrip_pct ty )
    ? | ( __int_ty ( string_data ls ) ) ( __sc ty ) {
        // (a scalar: A2's int, its value no part of the memory model)
        ^ @ !String String { T ( string_from `.int` ) }
    } {}
    ? ( __eq ty `i8*` ) {
        // a raw string bound from a literal or a fresh string: owned text,
        // A2's buffer of bytes (MEMORY.md §1)
        ^ @ !String String { T ( string_from `(.vec .int)` ) }
    } {}
    : ( Vec String ) sig ( vec_new [String] )
    : b isclo \ ( __clo_sig ty sig )
    ? isclo {
        // a closure: code and an environment it owns, of the program's
        // interface for its type; class `any`
        : i ns ( vec_len [String] sig )
        : ~ i k 0
        ~ < k ns {
            : String _x \ ( __lean_ty m t ( string_data ( vec_at [String] sig k ) ) )
            = k + k 1
        }
        // (AGORA-1293: in a cell's payload, of class `send`: what a library
        // function keeps there, `__cell_scan`)
        ? > . t cellclo 0 {
            : i cs ( __clo_index_send t ty )
            ^ @ !String String { T ( __f1 `(.fn [%] .send)` ( string_data ( __ns cs ) ) ) }
        } {}
        // (AGORA-1319: one the program copies, whose environments own
        // nothing: class `lent`, an interface of its own)
        ? ( __lent_ty m ty ) {
            : i cl ( __clo_index_lent t ty )
            ^ @ !String String { T ( __f1 `(.fn [%] .lent)` ( string_data ( __ns cl ) ) ) }
        } {}
        : i ci ( __clo_index t ty )
        ^ @ !String String { T ( __f1 `(.fn [%] .any)` ( string_data ( __ns ci ) ) ) }
    } {}
    ? & ( __sw ty `{ i1, ` ) ( __ew ty ` }` ) {
        // A3: a result `{ i1, T, E }` is `sum E T`: the error (F) the first
        // variant, as an option's None, the value (T) the second
        : String inner ( __sl ty 6 -2 )
        : i cm ( __result_split ( string_data inner ) )
        ? >= cm 0 {
            : String a ( __sl ( string_data inner ) 0 cm )
            : String e ( __from ( string_data inner ) + cm 2 )
            \ ( __no_clo ( string_data a ) )
            \ ( __no_clo ( string_data e ) )
            // (a raw string held in a value is a view, MEMORY.md §2.13, not
            // translated yet, as a struct field's: also one nested in a
            // member, an option of raw text inside a result)
            // (a closure member names its environment pointer `i8*`: no raw
            // text, AGORA-1293)
            : b aclo \ ( __is_clo ( string_data a ) )
            : b eclo \ ( __is_clo ( string_data e ) )
            // (nor a slice of numbers of a byte, `{ i8*, i64 }`)
            : b aok | aclo ( __num_slice_ty m ( string_data a ) )
            : b eok | eclo ( __num_slice_ty m ( string_data e ) )
            ? | & ! aok ( __has ( string_data a ) `i8*` ) & ! eok ( __has ( string_data e ) `i8*` ) {
                ^ @ !String String { F ( __f1 `type %: a raw string held in a result` ty ) }
            } {}
            : String le \ ( __payload_ty m t ( string_data e ) )
            : String la \ ( __payload_ty m t ( string_data a ) )
            ^ @ !String String { T ( __f2 `(.sum % %)` ( string_data le ) ( string_data la ) ) }
        } {}
    } {}
    ? & ( __sw ty `{ i1, ` ) ( __ew ty ` }` ) {
        // an option: `sum int t`, None the first variant
        : String inner ( __sl ty 6 -2 )
        \ ( __no_clo ( string_data inner ) )
        // (a raw string held in a value is a view, MEMORY.md §2.13, not
        // translated yet, as a struct field's; AGORA-1045)
        ? ( __eq ( string_data inner ) `i8*` ) {
            ^ @ !String String { F ( __f1 `type %: a raw string held in an option` ty ) }
        } {}
        : String x \ ( __payload_ty m t ( string_data inner ) )
        ^ @ !String String { T ( __f1 `(.sum .int %)` ( string_data x ) ) }
    } {}
    // (a type argument's name, inside another: `%Vec__String`)
    : String tt ? ( __sw ty `%` ) ( string_from ty ) ( __pct ty )
    : s t2 ( string_data tt )
    ? . m threaded {
        // A3: a thread's handle is an integer (A3 has none: modelling no
        // join only adds interleavings)
        ? ( __eq t2 `%Thread` ) { ^ @ !String String { T ( string_from `.int` ) } } {}
        ? ( __eq t2 `%ThreadErr` ) {
            ? ! ( __scalar_enum m t2 ) { ^ @ !String String { F ( string_from `type %ThreadErr: an enum holding more than numbers` ) } } {}
        } {}
    } {}
    // an enum whose variants carry only numbers (%ThreadErr, %IoErr,
    // %NetErr): an integer, its tag; not one with a destructor, which is
    // A2's `Ty.dtor` (below)
    ? & ( __scalar_enum m t2 ) ! ( __dtor_has m t2 ) { ^ @ !String String { T ( string_from `.int` ) } } {}
    // (AGORA-1299) the standard library's `Box T` (stdlib/core/box.nu): a
    // block of one `T`, A2's `Vec` of one element (B.box_new_refines)
    ? | ( __sw t2 `%Vec__` ) ( __std_box m t2 ) {
        : String inner ( __elem_name m ( string_data ( __from t2 6 ) ) )
        \ ( __no_clo ( string_data inner ) )
        // (AGORA-1187: a data enum met again below holds its own type
        // under a Vec, `__enum_rv`)
        ( vec_push [String] . t expanding ( string_from `[vec` ) )
        : String x \ ( __lean_ty m t ( string_data inner ) )
        ( __exp_pop t )
        // (A type is written out in full: eight Vecs of the level below at
        // each of ten levels are 8^10 parts, more than any memory holds.)
        ? > ( string_len x ) 65536 { ^ @ !String String { F ( __f1 `type %: too large to write out` t2 ) } } {}
        ^ @ !String String { T ( __f1 `(.vec %)` ( string_data x ) ) }
    } {}
    ? ( __sw t2 `%Channel__` ) {
        // A3.4: a `Channel A` is a lock share whose payload is its queue
        // and its closed flag, `lk (prod (vec A) int)`
        : String el \ ( __chan_elem m t ( string_data ( __from t2 10 ) ) )
        ^ @ !String String { T ( __f1 `(.lk (.prod (.vec %) .int))` ( string_data el ) ) }
    } {}
    // (AGORA-1738) the standard library's `Arc T`, where all of T can be
    // written out: A3.1's share of a frozen payload. Of anything else an
    // opaque share, as below.
    ? ( __sw t2 `%Arc__` ) {
        : String ap \ ( __arc_pay m t t2 )
        ? > ( string_len ap ) 0 { ^ @ !String String { T ( __f1 `(.arc %)` ( string_data ap ) ) } } {}
    } {}
    // (AGORA-1304) a share of a standard library handle's state that holds
    // and runs nothing of the program's own (`__lib_state`: a `TcpConn`, a
    // `Regex`, a `Response`, the `( Shared T )` inside each): A2's share of a
    // cell (`Ty.cell`). Its state is the library's: the program reaches it
    // only through the library's functions (assumed stubs, which change it
    // in place through any share, as a cell's payload is changed), a copy is
    // a call the IR shows (`S_share`), and dropping the last share runs the
    // library's code alone. (AGORA-1639: one two threads may use at once is a
    // lock block's share, `__lib_share_ty`.) The payload is not the
    // program's to see: a
    // number. A stub's result that views it stays refused (`__fn_stub`).
    // (`%Thread`, a number where the program spawns, is not taken.)
    ? & ( __lib_state m t2 ) ! ( __eq t2 `%Thread` ) { ^ @ !String String { T ( __lib_share_ty m t2 ) } } {}
    ? ( __sw t2 `%Shared__` ) {
        // (AGORA-1187) the standard library's `Shared T` (stdlib/core/rcbox.nu:
        // a counted handle to one state that the library changes in place
        // through any share, Send and not Sync): A3.5's cell share, `cell T`.
        // Its `ctl` field is a pointer the library manages, not a view. A
        // payload a cell may not hold (`Ty.ok`: a view, a closure, a
        // destructor value) is left untranslated (`__cell_pay_ok`), and so
        // is raw text anywhere in its name (its lowering, a buffer's, could
        // not tell a view from owned text: as a field's and a variant's,
        // it is refused) and a payload met inside itself.
        : i sk ( core_ty_index . m ir t2 )
        ? >= sk 0 {
            : CoreTy sct ( vec_at [CoreTy] . . m ir tys sk )
            ? & & ( __eq ( string_data . sct base ) `Shared` ) == ( vec_len [String] . sct targs ) 1 ( __has ( string_data . sct drops ) `l` ) {
                : s pay ( string_data ( vec_at [String] . sct targs 0 ) )
                ? | | ( __has pay `i8*` ) ( __eq pay `s` ) | ( __eq pay `str` ) ( __eq pay `%str` ) {
                    ^ @ !String String { F ( __f1 `type %: raw text in a cell's payload` t2 ) }
                } {}
                ? ( __expanding t t2 ) { ^ @ !String String { F ( __f1 `type %, recursive` t2 ) } } {}
                : i nexp ( vec_len [String] . t expanding )
                ( vec_push [String] . t expanding ( string_from t2 ) )
                = . t cellclo + . t cellclo 1
                : !String String xr ( __lean_ty m t pay )
                = . t cellclo - . t cellclo 1
                : b _t ( vec_truncate [String] . t expanding nexp )
                : String x \ xr
                ? ! ( __cell_pay_ok ( string_data x ) ) {
                    ^ @ !String String { F ( __f1 `type %: a payload a cell may not hold` t2 ) }
                } {}
                ^ @ !String String { T ( __f1 `(.cell %)` ( string_data x ) ) }
            } {}
        } {}
    } {}
    // (AGORA-1644) a library handle that holds values of the program's
    ? ( __lib_opaque m t2 ) { ^ @ !String String { T ( __lib_opaque_ty m t2 ) } } {}
    ? | ( __eq t2 `%str` ) ( __eq t2 `str` ) {
        // a raw string held in a value is a view of a buffer someone else owns
        ^ @ !String String { T ( string_from `(.slice .int)` ) }
    } {}
    ? ( __eq t2 `%String` ) { ^ @ !String String { T ( string_from `(.vec .int)` ) } } {}
    ? ( __sw t2 `%Slice__` ) {
        : String x \ ( __lean_ty m t ( string_data ( __from t2 8 ) ) )
        ^ @ !String String { T ( __f1 `(.slice %)` ( string_data x ) ) }
    } {}
    : i dk ( __denum m t2 )
    ? & >= dk 0 ! ( __dtor_has m t2 ) {
        // (AGORA-1187) a data enum
        ? ( __expanding t t2 ) { ^ ( __enum_rv m t t2 ) } {}
        ^ ( __enum_ty m t t2 dk )
    } {}
    ? ( __dtor_has m t2 ) {
        // A2's destructor type (`Ty.dtor f u`): its values are bound by
        // `letd`, whose scope's end runs `f` on them
        ? ( __expanding t t2 ) { ^ @ !String String { F ( __f1 `type %, recursive` t2 ) } } {}
        : i f ( __dtor_f m t2 )
        : String u \ ( __dtor_of m t t2 )
        ^ @ !String String { T ( __f2 `(.dtor % %)` ( string_data ( __ns f ) ) ( string_data u ) ) }
    } {}
    : i fs ( __sfields m t2 )
    ? & >= fs 0 ( __expanding_since_enum m t t2 ) { ^ @ !String String { F ( __f1 `type %, recursive` t2 ) } } {}
    ? >= fs 0 {
        : i nf ( __nf m fs )
        // (a raw string held in a struct field is a view of the text it was
        // made from, in a struct of the program's own; in one of the
        // standard library's, a pointer the library manages - AGORA-1101)
        : b own ! ( __lib_ty m t2 )
        ? & == nf 1 ( __eq ( __fty m fs 0 ) `i8*` ) {
            ? own { ^ @ !String String { T ( string_from `(.slice .int)` ) } } {}
            ^ @ !String String { F ( __f1 `type %: a raw string held in a field of the standard library's type` t2 ) }
        } {}
        ? == nf 1 {
            // a struct of one field: A2 has no one-element tuple, so it is its field
            ( vec_push [String] . t expanding ( string_from t2 ) )
            \ ( __no_clo ( __fty m fs 0 ) )
            : String x \ ( __lean_ty m t ( __fty m fs 0 ) )
            ( __exp_pop t )
            ^ @ !String String { T x }
        } {}
        ? >= nf 2 {
            ( vec_push [String] . t expanding ( string_from t2 ) )
            : String x \ ( __struct_ty m t fs F own )
            ( __exp_pop t )
            ^ @ !String String { T x }
        } {}
    } {}
    ^ @ !String String { F ( __f1 `type %` t2 ) }
}

// The A2 type of `ty` (`__lean_ty`), or the empty string where it has none;
// what such a try met leaves no trace (the types being expanded, the
// closures' interfaces).
@ __lean_ty_try TlMod m inout TlSt t s ty → String {
    : i nexp ( vec_len [String] . t expanding )
    : i nclo ( vec_len [String] . t clo_list )
    : i nrv ( vec_len [b] . t rvhit )
    ?? ( __lean_ty m t ty ) { T x → { ^ x } F _e → {} }
    : b _a ( vec_truncate [String] . t expanding nexp )
    : b _b ( vec_truncate [String] . t clo_list nclo )
    : b _c ( vec_truncate [b] . t rvhit nrv )
    ^ ( string_new )
}

// (AGORA-2244) The element type that the last part of an instance's name names
// (`%Vec__String`, `vec_push__String`). An option or a result has no type of its
// mangled name (`%opt_String`): the type's own line says what it is, its one
// type argument (`{ i1, %String }`). (C.Elab's elemW.)
@ __elem_name TlMod m s name → String {
    ? ! | ( __sw name `opt_` ) ( __sw name `rs_` ) { ^ ( string_from name ) } {}
    : ~ i h 0
    ~ < h 2 {
        : String of ( string_from ? == h 0 `%Vec__` `%Box__` )
        ( string_push_str of name )
        : i k ( core_ty_index . m ir ( string_data of ) )
        ? >= k 0 {
            : CoreTy ct ( vec_at [CoreTy] . . m ir tys k )
            ? == ( vec_len [String] . ct targs ) 1 {
                : s a ( string_data ( vec_at [String] . ct targs 0 ) )
                ? ( __sw a `{ i1, ` ) { ^ ( string_from a ) } {}
            } {}
        } {}
        = h + h 1
    }
    ^ ( string_from name )
}

// vec_elem: `vec_push__i64` → the element type of the instance.
@ __vec_elem TlMod m inout TlSt t s f s prefix → !String String {
    ^ ( __lean_ty m t ( string_data ( __elem_name m ( string_data ( __from f ( nurl_str_len prefix ) ) ) ) ) )
}

// AGORA-1054: each closure code's lending captures (TlMod.lendcap): a
// capture its environment owns by the core IR's flag (CORE_VF_ENVOWN,
// 2048: a closure returned where it is made), a String or a Vec of
// numbers, that every literal of the code takes from a parameter of its
// function the function does not take as `sink`. nurlc's environment
// holds such a capture as the parameter's handle, owned by the caller
// (gen_env_allocation: `__capture_lends`, no copy and no release): the
// translation holds a view of it (`(.slice .int)`), and the function's
// result holds that view (`retclo`). (C.Elab's lendCaps.)
// (AGORA-1644) So is one of any other closure, which nurlc's environment
// holds as the parameter's handle too, where neither the function nor the
// code changes it (`__cap_of_lent`): A2's capture by name is of a binding
// that owns its slot, and a borrowed parameter stays as it is for the whole
// scope, so it is captured by a view (A2.CapsOK).
@ __cap_of_lent TlMod m i p i sid i q i k → b {
    ? ! ( __borrowed_param m p sid ) { ^ F } {}
    ^ & & == 0 & ( __vflags m q k ) 8 ! ( __changes m q k ) ! ( __replaces m q k )
}

// (AGORA-1644) Is variable `k` of function `p`, no closure's code, a
// parameter it borrows and changes in no way (its A2 mode `.inp`)?
// (C.Elab's borrowedParam.)
@ __borrowed_param TlMod m i p i k → b {
    ? | != ( __vkind m p k ) 0 ( __sw ( __name m p ) `__closure_` ) { ^ F } {}
    ? != 0 & ( __vflags m p k ) 6 { ^ F } {}
    ^ ! ( __changed_by m ( __name m p ) k )
}

@ __lend_caps TlMod m → ( Vec ( Vec i ) ) {
    : i nf ( vec_len [i] . m prog )
    : ( Vec ( Vec i ) ) yes ( vec_new [( Vec i )] )
    : ( Vec ( Vec i ) ) no ( vec_new [( Vec i )] )
    : ~ i p 0
    ~ < p nf { ( vec_push [( Vec i )] yes ( vec_new [i] ) ) ( vec_push [( Vec i )] no ( vec_new [i] ) ) = p + p 1 }
    = p 0
    ~ < p nf {
        : i nl ( __nl m p )
        : ~ i l 0
        ~ < l nl {
            : i nw ( __nw m p l )
            ? & & > nw 3 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `closure` ) {
                : i q ( __mget . m names ( __wd m p l 3 ) )
                ? >= q 0 {
                    : ( Vec i ) ids ( __ids_sorted m q )
                    : ( Vec i ) ck ( vec_new [i] )
                    : i ni ( vec_len [i] ids )
                    : ~ i j 0
                    ~ < j ni { ? == ( __vkind m q ( vec_at [i] ids j ) ) 3 { ( vec_push [i] ck ( vec_at [i] ids j ) ) } {} = j + j 1 }
                    : i nck ( vec_len [i] ck )
                    = j 0
                    ~ < j nck {
                        : i k ( vec_at [i] ck j )
                        : s kty ( __vtyd m q k `` )
                        ? | ( __eq kty `%String` ) ( __eq kty `%Vec__i64` ) {
                            : s w ? < + 5 j nw ( __wd m p l + 5 j ) ``
                            : ~ b lend F
                            ? ( __vref w ) {
                                : i sid ( __pint_from w 1 )
                                = lend & & == ( __vkind m p sid ) 0 == 0 & ( __vflags m p sid ) 4
                                | != 0 & ( __vflags m q k ) 2048 ( __cap_of_lent m p sid q k )
                            } {}
                            : ( Vec i ) yq ( vec_clone [i] ( vec_at [( Vec i )] yes q ) )
                            : ( Vec i ) nq ( vec_clone [i] ( vec_at [( Vec i )] no q ) )
                            ? lend {
                                ? ! ( __in yq k ) { ( vec_push [i] yq k ) ( vec_set [( Vec i )] yes q yq ) } {}
                            } {
                                ? ! ( __in nq k ) { ( vec_push [i] nq k ) ( vec_set [( Vec i )] no q nq ) } {}
                            }
                        } {}
                        = j + j 1
                    }
                } {}
            } {}
            = l + l 1
        }
        = p + p 1
    }
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    = p 0
    ~ < p nf {
        : ( Vec i ) o ( vec_new [i] )
        : ( Vec i ) yq ( vec_clone [i] ( vec_at [( Vec i )] yes p ) )
        : i ny ( vec_len [i] yq )
        : ~ i j 0
        ~ < j ny { ? ! ( __in ( vec_at [( Vec i )] no p ) ( vec_at [i] yq j ) ) { ( vec_push [i] o ( vec_at [i] yq j ) ) } {} = j + j 1 }
        ( vec_push [( Vec i )] out o )
        = p + p 1
    }
    ^ out
}

// Is variable `k` of the closure code being translated one of its
// lending captures?
// (AGORA-1187) Is library function `p` the standard library's element read
// of a `Vec` of library handle shares (`vec_get__T` of stdlib/core/vec.nu;
// `vec_at` is an intrinsic), its parameter 0 of A2 type `cty`, `(.vec
// (.cell .int))`: its result lends an element, the share itself? (C.Elab's
// fnStubElab, `shareElem`.)
@ __share_elem_read TlMod m i p s cty → b {
    ? ! ( __lib_share_vec cty ) { ^ F } {}
    ? ! ( __eq ( __file m p ) `stdlib/core/vec.nu` ) { ^ F } {}
    : s nm ( __name m p )
    ^ ( __sw nm `vec_get__` )
}

@ __lend_var TlMod m inout TlSt t i k → b { ^ & == ( __vkind m . t p k ) 3 ( __lends_cap m . t p k ) }

// Is capture `k` of closure code `q` a lending one (`__lend_caps`)?
@ __lends_cap TlMod m i q i k → b { ^ & & >= q 0 < q ( vec_len [( Vec i )] . m lendcap ) ( __in ( vec_at [( Vec i )] . m lendcap q ) k ) }

// cap_ty: a capture by value's A2 type, where the translation follows it:
// a number, a buffer of numbers (a String, a `Vec` of numbers), or a
// buffer of such buffers (a `Vec` of Strings).
// A3: a spawned closure's capture may also be a channel's share
// (`lk …`), held by value (the spawned code `q`). (AGORA-1293) And a
// library handle's share (`cell …`, a `TcpConn`, a `PNCounter`): captured
// by name or moved into the environment, as any capture is (no copy the
// core IR does not show), a share A2 types like any owner of it.
@ __cap_ty TlMod m inout TlSt t i q s ty → !String String {
    : String lt \ ( __lean_ty m t ty )
    ? | | ( __eq ( string_data lt ) `.int` ) ( __eq ( string_data lt ) `(.vec .int)` ) ( __eq ( string_data lt ) `(.vec (.vec .int))` ) { ^ @ !String String { T lt } } {}
    ? & & . m threaded ( __in . m spawned q ) ( __sw ( string_data lt ) `(.lk ` ) { ^ @ !String String { T lt } } {}
    ? | ( __sw ( string_data lt ) `(.cell ` ) ( __lib_share ( string_data lt ) ) { ^ @ !String String { T lt } } {}
    // (AGORA-1187) …or a `Vec` of them (a `Vec Regex`)
    ? ( __lib_share_vec ( string_data lt ) ) { ^ @ !String String { T lt } } {}
    // (AGORA-1319) a closure of class `lent`: the literal's copy of it
    // (`Rhs.dup`, nurlc's `nurl_closure_clone`), moved into the environment
    ? & ( __sw ( string_data lt ) `(.fn [` ) ( __ew ( string_data lt ) `] .lent)` ) { ^ @ !String String { T lt } } {}
    // (AGORA-1644) any other type that holds no view and no closure
    ? ( __plain_pay ( string_data lt ) ) { ^ @ !String String { T lt } } {}
    ^ @ !String String { F ( __f1 `a capture of type %` ty ) }
}

@ __by_name TlMod m inout TlSt t i q s ty → !b String {
    : String c \ ( __cap_ty m t q ty )
    ^ @ !b String { T ! ( __eq ( string_data c ) `.int` ) }
}

// named_cap: is capture `k` of closure code `q` one by name? A buffer is,
// unless its env owns it (CORE_VF_ENVOWN, 2048: AGORA-978; or CORE_VF_TAKEN,
// 64: the literal took it over from its binding, AGORA-1840).
@ __named_cap TlMod m inout TlSt t i q i k → !b String {
    // (AGORA-1187: a static capture is held by value, __stat_caps)
    ? ( __stat_cap m q k ) { ^ @ !b String { T F } } {}
    // (AGORA-1644: a lending capture is, as a view, __lend_caps)
    ? ( __lends_cap m q k ) { ^ @ !b String { T F } } {}
    // (AGORA-1319: a closure of class `lent` is held by value: its copy,
    // nurlc's `nurl_closure_clone`, `Rhs.dup`)
    ? ( __lent_ty m ( __vty m q k ) ) { ^ @ !b String { T F } } {}
    : b bn \ ( __by_name m t q ( __vty m q k ) )
    ^ @ !b String { T & bn == 0 & ( __vflags m q k ) 2112 }
}

// Does line `l` of function `q` change what variable `k` holds in place: 1, a call
// of a buffer changer handed it; 2, a call of any function whose summary says it
// changes the buffer it is handed there (`buf`: `k` is a buffer); 0, no.
// (C.Elab's lineChanges.)
@ __line_changes TlMod m i q i l i k b buf → i {
    : i nw ( __nw m q l )
    : ~ i i 0
    ~ & < i nw ! ( __eq ( __wd m q l i ) `call` ) { = i + i 1 }
    ? ! & < i nw > nw + i 3 { ^ 0 } {}
    : s f ( __wd m q l + i 1 )
    : b vecf | | | | | | ( __sw f `vec_push__` ) ( __sw f `vec_clear__` ) ( __sw f `vec_truncate__` ) ( __sw f `vec_reserve__` ) ( __sw f `vec_set__` ) ( __sw f `vec_put__` ) ( __sw f `vec_shrink_to_fit__` )
    ? & | vecf | | ( __sw f `string_push_str` ) ( __sw f `string_push_char` ) ( __sw f `string_push_int` ) ( __is_v ( __wd m q l + i 3 ) k ) { ^ 1 } {}
    ? ! buf { ^ 0 } {}
    : ~ i j + i 3
    ~ < j nw {
        ? ( __is_v ( __wd m q l j ) k ) { ? ( __changed_by m f - j + i 3 ) { ^ 2 } {} } {}
        = j + j 1
    }
    ^ 0
}

// changes: does closure code `q` change capture `k` in place: a call of a
// buffer changer handed it, or (AGORA-1656) of any function whose summary
// says it changes the buffer it is handed there (`__summary_change`:
// box_set, a function of the program's that pushes)?
@ __changes TlMod m i q i k → b {
    : i nl ( __nl m q )
    // (a String, a Vec or a Box: a handle of another kind is changed under
    // its own lock or count, and raw text is a view)
    : s kt ( __vtyd m q k `` )
    : b buf | | ( __eq kt `%String` ) ( __sw kt `%Vec__` ) ( __sw kt `%Box__` )
    // (AGORA-1830) nurlc's own answer (`capmut`), for one of those or a value
    // of the program's own type: what no call of a line shows
    ? | buf & ( __sw kt `%` ) ! ( __lib_ty m kt ) {
        ? ( __sum_has_word m ( __name m q ) `capmut` k ) { ^ T } {}
    } {}
    : ~ i l 0
    ~ < l nl {
        ? > ( __line_changes m q l k buf ) 0 { ^ T } {}
        = l + l 1
    }
    ^ F
}

// replaces: does closure code `q` give its capture `k` a new value (a line
// `assign v<k> …`: `= p …` of a binding it captured by pointer)? AGORA-1095.
@ __replaces TlMod m i q i k → b {
    : i nl ( __nl m q )
    : ~ i l 0
    ~ < l nl {
        ? & > ( __nw m q l ) 1 ( __eq ( __wd m q l 0 ) `assign` ) {
            ? ( __is_v ( __wd m q l 1 ) k ) { ^ T } {}
        } {}
        = l + l 1
    }
    ^ F
}

// cap_mode: a capture by name's A2 mode in closure code `q`: read only
// (`inp`), or, taken by pointer or changed in place, `inout` at `drop`;
// one the code gives a new value, `inout` at `replace` (AGORA-1095).
@ __cap_mode TlMod m inout TlSt t i q i k → !String String {
    ? & == 0 & ( __vflags m q k ) 8 ! ( __changes m q k ) { ^ @ !String String { T ( string_from `.inp` ) } } {}
    : String c \ ( __cap_ty m t q ( __vty m q k ) )
    // (AGORA-1830: or a struct or an enum that owns something, changed in
    // place through a handle in it; not one taken by pointer, whose fields
    // the code may give other values)
    : b part & & == 0 & ( __vflags m q k ) 8 | ( __sw ( string_data c ) `(.prod ` ) ( __sw ( string_data c ) `(.sum ` ) ! ( __nums_only ( string_data c ) )
    ? ! | part ( __sw ( string_data c ) `(.vec ` ) { ^ @ !String String { F ( __u m q `a capture the closure changes, of a type that owns no buffer the term shows` ) } } {}
    ? ( __replaces m q k ) { ^ @ !String String { T ( string_from `(.inout .replace)` ) } } {}
    ^ @ !String String { T ( string_from `(.inout .drop)` ) }
}

// env_ty: a closure environment of captures of A2 types `tys`.
@ __env_ty ( Vec String ) tys → String {
    : i n ( vec_len [String] tys )
    ? == n 0 { ^ ( string_from `.int` ) } {}
    : ~ String acc ( string_clone ( vec_at [String] tys - n 1 ) )
    : ~ i k - n 2
    ~ >= k 0 {
        = acc ( __f2 `(.prod % %)` ( string_data ( vec_at [String] tys k ) ) ( string_data acc ) )
        = k - k 1
    }
    ^ acc
}

// fn_sigma: `(.fn [σ] .any)` → σ (also `.send`, and AGORA-1319 `.lent`).
@ __fn_sigma s ty → !i String {
    : ( Slice u ) t ( slice_of_str ty )
    : i n ( slice_len [u] t )
    : b tail_ok | | ( __ew ty `] .any)` ) ( __ew ty `] .send)` ) ( __ew ty `] .lent)` )
    : i tl ? ( __ew ty `] .any)` ) 7 8
    ? & ( __sw ty `(.fn [` ) tail_ok {
        : ~ i k 6
        : ~ i v 0
        ~ & < k n & >= ( slice_byte t k ) 48 <= ( slice_byte t k ) 57 {
            = v + * v 10 - ( slice_byte t k ) 48
            = k + k 1
        }
        ? & > k 6 == + k tl n { ^ @ !i String { T v } } {}
    } {}
    ^ @ !i String { F ( __f1 `a call through a value of type %` ty ) }
}

// is_moved: is capture `j` (in the code's order) of closure code `q`
// moved into the environment by every literal of it?
@ __is_moved TlMod m i q i j → b { ^ ( __in ( vec_at [( Vec i )] . m moved q ) j ) }

// summary_change: the A2 bound of what function `p` does to parameter `i`
// through the handle, from the walk's summary, or "" for nothing.
@ __sum_has_word TlMod m s f s key i i → b {
    // (read in place: each word of digits alone is a number)
    : ( Slice u ) t ( slice_of_str ( __sval m f key `` ) )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ < k n {
        ~ & < k n ( core_is_ws ( slice_byte t k ) ) { = k + k 1 }
        : i a k
        : ~ i v 0
        : ~ b num T
        ~ & < k n ! ( core_is_ws ( slice_byte t k ) ) {
            : i c ( slice_byte t k )
            ? & >= c 48 <= c 57 { = v + * v 10 - c 48 } { = num F }
            // (no number is written with a zero in front)
            ? & & == k a == c 48 & < + k 1 n ! ( core_is_ws ( slice_byte t ? < + k 1 n + k 1 k ) ) { = num F } {}
            = k + k 1
        }
        ? & & > k a num == v i { ^ T } {}
    }
    ^ F
}

// Is every word of `f`'s summary value `key` a parameter index below `n`
// (C.Elab's `wordsBelow`)? No value: yes.
@ __sum_words_below TlMod m s f s key i n → b {
    : String v ( string_from ( __sval m f key `` ) )
    : ( Vec String ) ws ( vec_new [String] )
    : ( Slice u ) t ( slice_of_str ( string_data v ) )
    ( core_split_words t 0 ( slice_len [u] t ) ws )
    : i nw ( vec_len [String] ws )
    : ~ i k 0
    ~ < k nw {
        : ( Slice u ) w ( string_bytes ( vec_at [String] ws k ) )
        : i nb ( slice_len [u] w )
        // (a number written as nurlc writes one: no leading zero, so the
        // word read back by its text (`__sum_has_word`) is the same index;
        // C.Elab's `wordsBelow` asks the same)
        ? & > nb 1 == ( slice_byte w 0 ) 48 { ^ F } {}
        : ~ i x 0
        : ~ i q 0
        ~ < q nb {
            : i c ( slice_byte w q )
            ? | < c 48 > c 57 { ^ F } {}
            = x + * x 10 - c 48
            ? >= x n { ^ F } {}
            = q + q 1
        }
        = k + k 1
    }
    ^ T
}

// Does `f`'s summary say that it releases what its parameter `i` holds, or a
// part of it (AGORA-1716: a word `0.p.rows`, the place from the parameter's
// number on)? (C.Elab's dropsB.)
@ __sum_drops TlMod m s f i i → b {
    ? ( __sum_has_word m f `drops` i ) { ^ T } {}
    : String v ( string_from ( __sval m f `drops` `` ) )
    : ( Vec String ) ws ( vec_new [String] )
    : ( Slice u ) t ( slice_of_str ( string_data v ) )
    ( core_split_words t 0 ( slice_len [u] t ) ws )
    : String pre ( __f1 `%.` ( string_data ( __ns i ) ) )
    : i nw ( vec_len [String] ws )
    : ~ i k 0
    ~ < k nw {
        ? ( __sw ( string_data ( vec_at [String] ws k ) ) ( string_data pre ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __summary_change TlMod m s f i i → String {
    : b d ( __sum_drops m f i )
    : b r ( __sum_has_word m f `reallocs` i )
    : b ir ( __sum_has_word m f `ireallocs` i )
    : b mu ( __sum_has_word m f `mutates` i )
    ? | | d mu & r ir { ^ ( string_from `.drop` ) } {}
    ? r { ^ ( string_from `.realloc` ) } {}
    ? ir { ^ ( string_from `.dropIn` ) } {}
    ^ ( string_new )
}

// Does `f`'s summary say it changes what its parameter `i` is handed, its own
// buffer or, through what the caller lends, something in it (`thru`,
// AGORA-1830)? (C.Elab's changedB.)
@ __changed_by TlMod m s f i i → b {
    ^ | > ( string_len ( __summary_change m f i ) ) 0 ( __sum_has_word m f `thru` i )
}

// (AGORA-1676) Does `f`'s summary, which names its parameter `i` changed
// (`inout`), say no more: none of its buffers dropped, moved, written or
// replaced, the value given no other, and no view left in a parameter? Then
// numbers in fields are all that changes. (C.Elab's numsChangedB.)
@ __nums_changed TlMod m s f i i → b {
    ? | > ( string_len ( __summary_change m f i ) ) 0 ( __sum_has_word m f `replaces` i ) { ^ F } {}
    ^ ( __eq ( __sval m f `vkeeps` `` ) `:` )
}

// (AGORA-1644) Is A2 type `ty` a struct of numbers alone, at any depth?
// (C.Elab's numsProdB.)
@ __nums_prod s ty → b {
    ^ & & ( __sw ty `(.prod ` ) ( __nums_only ty ) ! ( __has ty `.sum` )
}

// (AGORA-1644) Is A2 type `ty` numbers and views of numbers alone, at any
// depth, and no choice: a reader over bytes? (C.Elab's numsViewsB.)
@ __nums_views s ty → b {
    : String flat ( string_replace ( string_from ty ) `(.slice .int)` `.int` )
    : s ft ( string_data flat )
    ^ & ( __nums_only ft ) ! ( __has ft `.sum` )
}

// (AGORA-1644) The type of variable `k` where it is a struct of numbers
// alone, or "": handed back, it is a value of the function's own, whoever
// the numbers were read from (an element `vec_get` lent, a parameter). The
// values IR keeps the numbers themselves, and so the value. (C.Elab's
// numsCopyTy.)
@ __nums_copied TlMod m inout TlSt t i k → String {
    ? | ! . t res_own g_tl_pair { ^ ( string_new ) } {}
    ?? ( __vlean m t k ) {
        T ty → { ? ( __nums_prod ( string_data ty ) ) { ^ ty } {} }
        F _ → {}
    }
    ^ ( string_new )
}

// (AGORA-2170) Does the function hand back raw text that is its own on some
// paths and a literal on all the others (its summary's `ret_text=1`), as an
// owned result? (C.Elab's retTextB.)
@ __ret_text TlMod m TlSt t → b { ^ & . t res_own ( __eq ( __sval m ( __name m . t p ) `ret_text` `` ) `1` ) }

// (AGORA-1669) Is variable `k`, handed back, copied by nurlc there: raw text
// the term has as a view, where the function's answer is the caller's own on
// every call (its summary's `ret_owned=str`), or on all but those that hand
// back a literal (`ret_text=1`, AGORA-2170)? A buffer handed over that
// someone else owns would be released twice. (C.Elab's retCopyB.)
@ __ret_copied TlMod m inout TlSt t i k → b {
    ? >= ( __own_hand m t k ) 0 { ^ T } {}
    ? > ( string_len ( __nums_copied m t k ) ) 0 { ^ T } {}
    ? | ! . t res_own ! ( __eq ( __vtyd m . t p k `` ) `i8*` ) { ^ F } {}
    ? ! | ( __eq ( __sval m ( __name m . t p ) `ret_owned` `` ) `str` ) ( __ret_text m t ) { ^ F } {}
    ^ ?? ( __vlean m t k ) {
        T ty → ( __eq ( string_data ty ) `(.slice .int)` )
        F _ → F
    }
}

// ── A function (the prototype's `Fn`) ────────────────────────────────────

@ __var TlSt t i k → i {
    : ~ i rj - ( vec_len [i] . t ren_k ) 1
    ~ >= rj 0 {
        ? == ( vec_at [i] . t ren_k rj ) k { ^ ( vec_at [i] . t ren_v rj ) } {}
        = rj - rj 1
    }
    ? . t has_vmap {
        : i q ( core_bsearch . t vmap_ids k )
        ? < q 0 { ( panic `internal: a closure's variable the function does not declare` ) } {}
        : i v ( vec_at [i] . t vmap q )
        ? < v 0 { ( panic `internal: a closure's variable the function does not declare` ) } {}
        ^ v
    } {}
    ^ ? < k . t np k + k ? . t dcell 2 1
}

@ __pvar TlMod m TlSt t s op → !i String {
    ? ( __sw op `g:` ) { ^ @ !i String { F ( __u m . t p ( string_data ( __f1 `a use of the global % that the translation does not cover` ( string_data ( __from op 2 ) ) ) ) ) } } {}
    ? ! ( __vref op ) { ^ @ !i String { F ( __u m . t p ( string_data ( __f1 `the place % where a variable is needed` op ) ) ) } } {}
    ^ @ !i String { T ( __var t ( __pint_from op 1 ) ) }
}

@ __fresh inout TlSt t → i {
    = . t next + . t next 1
    ^ - . t next 1
}

// lit_temp: an integer temporary holding a number the IR does not track,
// bound (`.expr .any`) around the statement that consumes it (__stmts).
@ __lit_temp inout TlSt t → i {
    : i x ( __fresh t )
    ( vec_push [i] . t lits x )
    ^ x
}

// (AGORA-1644) Is `f` a function of the program that hands back raw text lent
// from its parameters on every call (`ret_borrow=1`, `lkind`; not
// `__borrowed`, `ret_owned` or answering per call)? Its result is a view of
// them. (C.Elab's rawLentB.)
@ __raw_lent TlMod m s f → b {
    : i q ( __mget . m names f )
    ? < q 0 { ^ F } {}
    ^ & & & ( __eq ( __ret m q ) `i8*` ) ! ( __sw f `__closure_` ) ! ( __borrowed m f ) & & & ( __eq ( __sval m f `ret_borrow` `` ) `1` ) > ( nurl_str_len ( __sval m f `lkind` `` ) ) 0 ! ( __shas m f `ret_owned` ) ! ( __shas m f `retdyn` )
}

// (AGORA-2267) Does `f` answer with raw text of its own on some calls and with
// its parameters' on others, through an owner cell (`__dyncell_fn`)? Its result
// is a view, of the cell's buffer or of them. (C.Elab's textCellB.)
@ __text_cell TlMod m s f → b {
    : i q ( __mget . m names f )
    ? < q 0 { ^ F } {}
    ^ & ( __eq ( __ret m q ) `i8*` ) ( __dyncell_fn m q f )
}

// view_vars: the raw-string variables that hold a view, not their own
// text: bound from `string_data` or from a call whose result is
// borrowed, or handed one (`use`).
@ __view_vars TlMod m inout TlSt t → v {
    : i p . t p
    : i nl ( __nl m p )
    : ~ b changed T
    ~ changed {
        = changed F
        : ~ i l 0
        ~ < l nl {
            : i nw ( __nw m p l )
            : ~ i v 0
            : ~ b hit F
            ? & >= nw 4 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `call` ) {
                : s f ( __wd m p l 3 )
                // (AGORA-1187: not a struct handed back holding views of
                // raw-text parameters, owned: __svr_fn; C.Elab's letCallOk)
                ? | | ( __eq f `string_data` ) ( __eq f `vec_at__str` ) | | & ( __borrowed m f ) ! ( __svr_fn m f ) ( __raw_lent m f ) ( __text_cell m f ) {
                    = v ( __pint ( __wd m p l 1 ) )
                    = hit T
                } {}
            } {
                ? & >= nw 4 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `use` ) {
                    : s op ( __wd m p l 3 )
                    ? ( __vref op ) {
                        : i va ( __pint ( __wd m p l 1 ) )
                        : i vy ( __pint_from op 1 )
                        // (AGORA-1253: an immutable binding of another
                        // binding's raw text, or a parameter's, is a view of
                        // it: nurlc copies it for no one and moves nothing)
                        ? | ( __in . t views vy ) ( __raw_alias m p va vy ) {
                            = v va
                            = hit T
                        } {}
                    } {
                        // AGORA-1243: an immutable named binding of a
                        // literal is a view of the literal's static text:
                        // nurlc binds the constant, copies it for no one
                        // and frees nothing (a mutable one, bit 1, or one
                        // codegen copied, CPCOPY 512, owns a copy)
                        : i j ( __pint ( __wd m p l 1 ) )
                        ? & ( __eq op `c` ) ( __lit_view m p j ) {
                            = v j
                            = hit T
                        } {}
                    }
                } {}
            }
            // (AGORA-1187) the join of raw text whose arms are literals
            ? & & ! hit >= nw 3 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `none` ) {
                : i jv ( __pint ( __wd m p l 1 ) )
                // (or of views: __view_join)
                ? | ( __lit_join m p jv ) ( __view_join m t jv ) {
                    = v jv
                    = hit T
                } {}
            } {}
            ? & hit ! ( __in . t views v ) {
                ( vec_push [i] . t views v )
                = changed T
            } {}
            = l + l 1
        }
    }
}

// lent_holds: the variables holding the result of a call that lends an
// argument whole (__lends_whole), or a `Slice` that borrows one
// (__slice_lent_hit, AGORA-1193), and every one a `let … use` binds it to:
// each is a borrow of the arguments (AGORA-1129).
@ __lent_holds TlMod m i p → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i nl ( __nl m p )
    : ~ b changed T
    ~ changed {
        = changed F
        : ~ i l 0
        ~ < l nl {
            ? & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) {
                : i j ( __pint ( __wd m p l 1 ) )
                ? ! ( __in out j ) {
                    : s w2 ( __wd m p l 2 )
                    : s op ( __wd m p l 3 )
                    : ~ b add F
                    ? ( __eq w2 `call` ) {
                        = add | | ( __lends_whole m op ) ( __lends_dyn m p j op ) ( __slice_lent_hit m p l op T ( vec_new [i] ) )
                    } {}
                    ? & ( __eq w2 `use` ) ( __vref op ) { = add ( __in out ( __pint_from op 1 ) ) } {}
                    ? add { ( vec_push [i] out j ) = changed T } {}
                } {}
            } {}
            = l + l 1
        }
    }
    ^ out
}

// (AGORA-1129) Does the call at line l, of `f`, hand it an argument its
// `lkind` says the result lends that names a variable of `out`?
@ __lent_hit TlMod m i p i l s f ( Vec i ) out → b {
    : ( Slice u ) lk ( slice_of_str ( __sval m f `lkind` `` ) )
    : i nw ( __nw m p l )
    : ~ i j 0
    ~ < + 5 j nw {
        ? & < j ( slice_len [u] lk ) != 48 ( slice_byte lk j ) {
            : s arg ( __wd m p l + 5 j )
            : i sl ( nurl_str_find arg `/` )
            : String base ? < sl 0 ( string_from arg ) ( __sl arg 0 sl )
            : ~ i q 0
            ~ < q ( vec_len [i] out ) {
                ? ( __is_v ( string_data base ) ( vec_at [i] out q ) ) { ^ T } {}
                = q + q 1
            }
        } {}
        = j + j 1
    }
    ^ F
}

// (AGORA-1193) Does the call at line l, of `f`, binding `j`, hand back a
// `Slice` of numbers that borrows its argument `i`, as __fn_sig_init reads
// the callee's summary: `lkind` names it (with `retlend` or `ret_alias`), or
// `retptr` does? C.Elab's `sliceLent`.
@ __slice_lent_at TlMod m i p i j s f i i → b {
    : s ty ( __vtyd m p j `` )
    ? ! ( __sw ty `%Slice__` ) { ^ F } {}
    : String el ( __sl ty 8 ( nurl_str_len ty ) )
    ? ! ( __int_ty ( string_data el ) ) { ^ F } {}
    ? ( __sum_has_word m f `retptr` i ) { ^ T } {}
    ? ! | ( __shas m f `retlend` ) ( __shas m f `ret_alias` ) { ^ F } {}
    : ( Slice u ) lk ( slice_of_str ( __sval m f `lkind` `` ) )
    ^ & < i ( slice_len [u] lk ) != 48 ( slice_byte lk i )
}

// (AGORA-1193) Does the call at line l, of `f`, bind its `Slice` result,
// a borrow of an argument (__slice_lent_at), and, where `out` is given, name
// a variable of `out` in an argument it borrows?
@ __slice_lent_hit TlMod m i p i l s f b any ( Vec i ) out → b {
    : i j ( __pint ( __wd m p l 1 ) )
    : i nw ( __nw m p l )
    : ~ i a 0
    ~ < + 5 a nw {
        ? ( __slice_lent_at m p j f a ) {
            ? any { ^ T } {}
            : s arg ( __wd m p l + 5 a )
            : i sl ( nurl_str_find arg `/` )
            : String base ? < sl 0 ( string_from arg ) ( __sl arg 0 sl )
            : ~ i q 0
            ~ < q ( vec_len [i] out ) {
                ? ( __is_v ( string_data base ) ( vec_at [i] out q ) ) { ^ T } {}
                = q + q 1
            }
        } {}
        = a + a 1
    }
    ^ F
}

// views_of: `k` and the variables that may view it. What makes a variable a view of
// another names that one, on the line that binds it: so the lines that name each one
// found are looked at, and no others.
@ __views_of TlMod m TlSt t i k → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ( vec_push [i] out k )
    : ~ i at 0
    ~ < at ( vec_len [i] out ) {
        : ( Slice i ) ls ( __lines m . t p ( vec_at [i] out at ) )
        : ~ i q 0
        ~ < q ( slice_len [i] ls ) { ( __view_line m t k ( slice_at [i] ls q ) out ) = q + q 1 }
        = at + at 1
    }
    ^ out
}

// …line `l`: the variable it binds goes to `out` if it may view one of `out` by it.
@ __view_line TlMod m TlSt t i k i l ( Vec i ) out → v {
    : i p . t p
    : i nw ( __nw m p l )
    ? & >= nw 3 ( __eq ( __wd m p l 0 ) `let` ) {
        : i j ( __pint ( __wd m p l 1 ) )
        ? ! ( __in out j ) {
            // args = {a.split("/")[0] for a in w[3:]}: does one name a variable of `out`?
            : ~ b hit F
            // (…and whether one names a variable of `out` other than
            // `k` itself: a view of `k`, or a value holding one)
            : ~ b hit2 F
            : i no ( vec_len [i] out )
            : ~ i a 3
            ~ & < a nw ! hit2 {
                : s arg ( __wd m p l a )
                : i sl ( nurl_str_find arg `/` )
                : String base ? < sl 0 ( string_from arg ) ( __sl arg 0 sl )
                : ~ i q 0
                ~ & < q no ! hit2 {
                    ? ( __is_v ( string_data base ) ( vec_at [i] out q ) ) {
                        = hit T
                        ? != ( vec_at [i] out q ) k { = hit2 T } {}
                    } {}
                    = q + q 1
                }
                = a + a 1
            }
            : s w2a ( __wd m p l 2 )
            ? & & hit2 | ( __eq w2a `agg` ) ( __eq w2a `use` ) ! ( __int_ty ( __vtyd m p j `` ) ) {
                // (AGORA-1101: a literal holding a view of `k`, or a
                // copy of a value holding one, views `k` - a struct
                // with a raw-text field; a `use` of `k` itself is a
                // move, not a view, and a number holds none;
                // CodeRabbit on github#2572)
                ( vec_push [i] out j )
                = hit F
            } {}
            ? hit {
                : s w2 ( __wd m p l 2 )
                // (AGORA-1187: an enum's or an option's payload, lent
                // where its arm matched, unless a number, which is
                // copied out: a view of the matched variable; C.Elab's
                // `viewEdges` reads it so)
                ? & ( __eq w2 `payload` ) ! ( __int_ty ( __vtyd m p j `` ) ) {
                    ( vec_push [i] out j )
                } {}
                ? ( __eq w2 `call` ) {
                    : s f ( __wd m p l 3 )
                    // (AGORA-1270: static text, `__static_view`,
                    // views none of the arguments)
                    // (AGORA-1319: a result that keeps copies of
                    // the `lent` closures it is handed, __clo_ret_lent,
                    // views none of the arguments: each is a copy)
                    ? | | | | ( __sw f `string_data` ) ( __sw f `slice_from_vec__` ) ( __sw f `vec_at__` ) ( __sw f `slice_at__` ) & & ( __borrowed m f ) ! ( __static_view m f ) ! ( __lent_ret_name m f ) {
                        ( vec_push [i] out j )
                    } {
                        // (…or one whose result lends an argument
                        // whole, __lends_whole: a borrow of the ones
                        // its `lkind` names - unless what is dropped
                        // is a lent binding itself, AGORA-1129)
                        ? & & | ( __lends_whole m f ) ( __lends_dyn m p j f ) ! ( __in . t lh k ) ( __lent_hit m p l f out ) {
                            ( vec_push [i] out j )
                        } {
                            // (…or a `Slice` handed back that
                            // borrows an argument, AGORA-1193: of
                            // the ones its summary names, `retptr`
                            // too, besides any it lends whole)
                            ? & ! ( __in . t lh k ) ( __slice_lent_hit m p l f F out ) {
                                ( vec_push [i] out j )
                            } {}
                        }
                    }
                } {
                    // (a raw view temporary, or a binding of a lent
                    // result, __lent_holds - when what is dropped is
                    // not one itself, whose drop releases nothing)
                    : b lent & ( __in . t lh j ) ! ( __in . t lh k )
                    // (…or a cursor: a named binding without the
                    // owning flag over a variable that is not a
                    // temporary nor a lent binding, AGORA-1129)
                    : s op ( __wd m p l 3 )
                    : ~ b cur F
                    ? & & == ( __vkind m p j ) 1 == 0 & ( __vflags_raw m p j ) 4096 ( __vref op ) {
                        : i y ( __pint_from op 1 )
                        = cur & != 2 ( __vkind m p y ) ! ( __in . t lh y )
                    } {}
                    // (…or a name for a field, AGORA-2252, whoever holds the
                    // struct; numbers copied out of one view nothing)
                    ? & & & == ( __vkind m p j ) 1 == 0 & ( __vflags_raw m p j ) 4096 ( __has op `/` ) ! ( __nums_copy m ( __vtyd m p j `` ) 8 ) { = cur T } {}
                    ? & ( __eq w2 `use` ) | | & == ( __vkind m p j ) 2 ( __in . t views j ) lent cur {
                        ( vec_push [i] out j )
                    } {}
                }
            } {}
        } {}
    } {}
    // (AGORA-1187) a join of views given a value (`assign vJ use …`,
    // `J` a view, __view_vars' join): a copy, a view of what the
    // value views (C.Elab's viewEdges)
    ? & & >= nw 4 ( __eq ( __wd m p l 0 ) `assign` ) & ( __vref ( __wd m p l 1 ) ) ( __eq ( __wd m p l 2 ) `use` ) {
        : i jv ( __pint_from ( __wd m p l 1 ) 1 )
        ? & ! ( __in out jv ) ( __in . t views jv ) {
            : ~ b ahit F
            : ~ i a 3
            ~ & < a nw ! ahit {
                : i ra ( __root_id ( __wd m p l a ) )
                // (a copy: through a variable other than `k`, whose
                // own drop, a view's, releases nothing of it)
                ? & & >= ra 0 != ra k ( __in out ra ) { = ahit T } {}
                = a + a 1
            }
            ? ahit {
                ( vec_push [i] out jv )
            } {}
        } {}
    } {}
}

// vlean: variable `k`'s A2 type: a raw string that holds a view is a slice.
@ __vlean TlMod m inout TlSt t i k → !String String {
    : s ty ( __vty m . t p k )
    // (AGORA-1187) a slice literal of numbers, or its binding: an owned
    // buffer (__slice_lits)
    ? ( __in . t slo k ) {
        : String el ( __lit_slice_el m t ( __vty m . t p k ) )
        ^ @ !String String { T ( __f1 `(.vec %)` ( string_data el ) ) }
    } {}
    ? ( __in . t slp k ) { ^ @ !String String { T ( string_from `(.slice .int)` ) } } {}
    // AGORA-1054: a lending capture is a view of its literal's parameter
    ? & & . t closure == ( __vkind m . t p k ) 3 ( __lends_cap m . t p k ) { ^ @ !String String { T ( string_from `(.slice .int)` ) } } {}
    // AGORA-1054: a run-once closure's value is of its interface's type
    ? ( __in ( vec_at [( Vec i )] . m takev . t p ) k ) {
        : ( Vec String ) tsig ( vec_new [String] )
        : b tclo \ ( __clo_sig ty tsig )
        ? tclo {
            : i tns ( vec_len [String] tsig )
            : ~ i tj 0
            ~ < tj tns {
                : String _x \ ( __lean_ty m t ( string_data ( vec_at [String] tsig tj ) ) )
                = tj + tj 1
            }
            // (AGORA-1368: run-once and spawned: the one interface that
            // says both, at class `send` — the `take:` one alone says
            // `any`, which no spawn wrapper's `send` parameter takes)
            ? ( __in ( vec_at [( Vec i )] . m sendv . t p ) k ) {
                : i tcis ( __clo_index_stake t ty )
                ^ @ !String String { T ( __f1 `(.fn [%] .send)` ( string_data ( __ns tcis ) ) ) }
            } {
                : i tci ( __clo_index_take t ty )
                ^ @ !String String { T ( __f1 `(.fn [%] .any)` ( string_data ( __ns tci ) ) ) }
            }
        } {}
    } {}
    ? & ( __eq ty `i8*` ) ( __in . t views k ) { ^ @ !String String { T ( string_from `(.slice .int)` ) } } {}
    ? | & . m threaded ( __in ( vec_at [( Vec i )] . m sendv . t p ) k ) ( __in ( vec_at [( Vec i )] . m cellv . t p ) k ) {
        // A3: a closure value a spawn takes is of class `send` (its
        // environment holds no view and nothing by name: `.fn ms .send`);
        // AGORA-1293: so is one a library function takes over to keep
        // (`__cell_scan`)
        : ( Vec String ) sig ( vec_new [String] )
        : b isclo \ ( __clo_sig ty sig )
        ? isclo {
            : i ns ( vec_len [String] sig )
            : ~ i j 0
            ~ < j ns {
                : String _x \ ( __lean_ty m t ( string_data ( vec_at [String] sig j ) ) )
                = j + j 1
            }
            : i ci ( __clo_index_send t ty )
            ^ @ !String String { T ( __f1 `(.fn [%] .send)` ( string_data ( __ns ci ) ) ) }
        } {}
    } {}
    ^ ( __lean_ty m t ty )
}

// (AGORA-1351) Is local `k` bound by `:` to a cursor over `y`: a borrow of
// it (__rhs's `.borrow`, the same conditions)?
@ __cursor TlMod m TlSt t i k i y → b { ^ ( __cursor_at m . t p . t views k y ) }

@ __cursor_at TlMod m i p ( Vec i ) views i k i y → b {
    ? ! & ( __vhas m p y ) ( __vhas m p k ) { ^ F } {}
    : i ky ( __vkind m p y )
    : i fy ( __vflags m p y )
    ? | != ( __vkind m p k ) 1 ( __int_ty ( __vtyd m p y `` ) ) { ^ F } {}
    ^ | & & != 0 & ( __vflags m p k ) 1 | == ky 0 == ky 1 ! ( __in views y )
    & & == ky 0 != 0 & fy 2 == 0 & fy 4
}

// (AGORA-1644) Does the body bind a cursor over its variable `y`, whole?
// (C.Elab's cursorOfB.)
@ __cursor_of TlMod m TlSt t i y → b { ^ ( __cursor_of_at m . t p . t views y ) }

@ __cursor_of_at TlMod m i p ( Vec i ) views i y → b {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p y 0 )
    ~ < l nl {
        ? & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 2 ) `use` ) ( __is_var ( __wd m p l 3 ) y ) {
            ? ( __cursor_at m p views ( __nid ( __wd m p l 1 ) ) y ) { ^ T } {}
        } {}
        // (AGORA-2252: or a name for a field of it)
        ? & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 2 ) `use` ) ( __is_place_under ( __wd m p l 3 ) y ) {
            : i k ( __nid ( __wd m p l 1 ) )
            ? & & == 1 ( __vkind m p k ) == 0 & ( __vflags_raw m p k ) 4096 ! ( __int_ty ( __vtyd m p k `` ) ) { ^ T } {}
        } {}
        = l ( __next_line m p y + l 1 )
    }
    ^ F
}

// (AGORA-1644) Does the binding `let k use vY` of a mutable name hand `vY`
// over: a local that owns (its drop flag, 4096), which no other line of the
// body names but its own binding and `drop`, where the body hands `k` back,
// a value of the caller's own? nurlc's flag goes with it, and it is one value
// under a second name from there on. (C.Elab's movedOnB.)
@ __moved_on TlMod m TlSt t i k i y → b {
    : i p . t p
    ? | | . t closure ! . t res_own ! & ( __vhas m p y ) ( __vhas m p k ) { ^ F } {}
    ? | | | != ( __vkind m p y ) 1 != ( __vflags m p y ) 4096 != ( __vkind m p k ) 1 == 0 & ( __vflags m p k ) 1 { ^ F } {}
    : i nl ( __nl m p )
    : ~ i uses 0
    : ~ b back F
    : ~ i d 0
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m p l )
        : s w0 ( __wd m p l 0 )
        // (inside a loop the binding runs again, on a value handed over)
        ? | ( __eq w0 `loop` ) ( __eq w0 `foreach` ) { ^ F } {}
        ? & == nw 2 & | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) ( __is_var ( __wd m p l 1 ) k ) { = back T } {}
        ? ( __eq w0 `drop` ) {} {
            : ~ i j ? ( __eq w0 `let` ) 2 1
            ~ < j nw {
                ? == ( __root_id ( __wd m p l j ) ) y { = uses + uses 1 } {}
                = j + j 1
            }
        }
        = l + l 1
    }
    ^ & back == uses 1
}

// (AGORA-1351) Is the variable `op` a local bound to a borrow: a payload a
// match lends (not one it takes out of its enum, __payload_taken), or a
// cursor over another binding (__cursor)? A push into it is a change
// through a borrow. (C.Elab's restOf, at the binding.)
@ __bound_lent TlMod m TlSt t s op → b {
    ? ! ( __vref op ) { ^ F } {}
    : i p . t p
    : i k ( __pint_from op 1 )
    // (a cursor given a value of its own by `=` is another A2 variable, an
    // owner, from there on: `ren_k`)
    ? | < k ( __np m p ) ( __in . t ren_k k ) { ^ F } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & > ( __nw m p l ) 1 ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) k {
            : i nw ( __nw m p l )
            // (AGORA-2252: a name for a field)
            ? & & == nw 4 ( __eq ( __wd m p l 2 ) `use` ) ( __has ( __wd m p l 3 ) `/` ) { ^ ( __field_name m t k ( __vtyd m p k `` ) ) } {}
            ? | < nw 4 ! ( __vref ( __wd m p l 3 ) ) { ^ F } {}
            : i y ( __pint_from ( __wd m p l 3 ) 1 )
            ? & == nw 6 ( __eq ( __wd m p l 2 ) `payload` ) {
                : s vn ( __wd m p l 4 )
                : b t0 & ( __eq ( __wd m p l 5 ) `0` ) | ( __eq vn `T` ) & ( __eq vn `F` ) ( __is_result ( __vtyd m p y `` ) )
                ^ ! & & t0 >= y ( __np m p ) ( __payload_taken m p k )
            } {}
            // (as __rhs binds it: AGORA-2201, another name of a borrow with an
            // owner beside it; and a value handed over for good is no borrow)
            ? ! & == nw 4 ( __eq ( __wd m p l 2 ) `use` ) { ^ F } {}
            ^ | >= ( __own_var t y ) 0 & ( __cursor m t k y ) ! ( __moved_on m t k y )
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ F
}

// (AGORA-1351) Is a push into `op` a change through a borrow in a body the
// translation leaves out: `op` a field of a struct, or a local bound to
// one, to a payload a match lends, to what a call lends, to a cursor over
// another binding (__cursor), or (`d`) to a temporary of one of them? The
// stub's `hasThru` must be the body's (formal/C/Complete.lean). (C.Elab's
// stubPushB.)
@ __push_lent TlMod m TlSt t s op i d → b {
    // (AGORA-1644: into a field of a struct of the frame's own, as
    // __push_field has it, it is none)
    ? ( __has op `/` ) { ^ ! ( __own_root m . t p ( __root_id op ) ) } {}
    ? ! ( __vref op ) { ^ F } {}
    : i p . t p
    : i k ( __pint_from op 1 )
    ? < k ( __np m p ) { ^ F } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & > ( __nw m p l ) 3 ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) k {
            : s w2 ( __wd m p l 2 )
            : s w3 ( __wd m p l 3 )
            ? ( __eq w2 `call` ) {
                // (a struct holding views of raw text it was handed is owned)
                ^ | | | ( __sw w3 `vec_at__` ) ( __sw w3 `box_get__` ) ( __sw w3 `arc_get__` ) & ( __borrowed m w3 ) ! ( __svr_fn m w3 )
            } {}
            ? ! | ( __eq w2 `payload` ) ( __eq w2 `use` ) { ^ F } {}
            ? ( __has w3 `/` ) { ^ T } {}
            ? ( __eq w2 `payload` ) { ^ ( __bound_lent m t op ) } {}
            ? ! ( __vref w3 ) { ^ F } {}
            : i y ( __pint_from w3 1 )
            ? & & > d 0 >= y ( __np m p ) == ( __vkind m p y ) 2 { ^ ( __push_lent m t w3 0 ) } {}
            ^ ( __cursor m t k y )
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ F
}

// (AGORA-1351) Is the variable `op` given a value by an `assign`? (C.Elab's
// assignedB.)
@ __assigned TlMod m i p s op → b {
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        ? & & > ( __nw m p l ) 1 ( __eq ( __wd m p l 0 ) `assign` ) ( __eq ( __wd m p l 1 ) op ) { ^ T } {}
        = l + l 1
    }
    ^ F
}

// (AGORA-1351) What a result of A2 type `rt` holds, `hs` what its summary
// says it lends: a borrowed one (`own` false) of a type that holds no view
// holds none (A2's `Fn.resFree`): what it borrows, its path says. (C.Elab's
// freeHolds.)
@ __free_holds s own s rt String hs → String {
    ? | | == 0 ( string_len hs ) ( __eq own `true` ) ( __eq rt `.int` ) { ^ hs } {}
    // (AGORA-1676) nor does a slice of numbers, or raw text: it is a view, and
    // what it points into its lends say; its elements hold nothing
    ? ( __eq rt `(.slice .int)` ) { ^ ( string_new ) } {}
    : ( Slice u ) t ( slice_of_str rt )
    ? ( cert_ty_holds_view t ) { ^ hs } {}
    ^ ( string_new )
}

// (AGORA-1677) Is `op` a place (`v3/n`), not a slice's length or element,
// that holds a number? (C.Elab's numPlaceB.)
@ __num_place TlMod m TlSt t s op → b {
    ? | ! ( __has op `/` ) > ( string_len ( __slice_num_rhs t op ) ) 0 { ^ F } {}
    ?? ( __vty_place m t op ) {
        T fty → { ^ | ( __int_ty ( string_data fty ) ) & ( __scalar_enum m ( string_data fty ) ) ! ( __dtor_has m ( string_data fty ) ) }
        F _ → { ^ F }
    }
}

// (AGORA-1677) The place `op`, a struct's field that holds a number, read
// out through the pairs into a temporary of `pre`; any other is refused.
// (C.Elab's numFieldS.)
@ __num_field TlMod m inout TlSt t s op Pre pre → !i String {
    : String fty \ ( __vty_place m t op )
    ? ! | ( __int_ty ( string_data fty ) ) & ( __scalar_enum m ( string_data fty ) ) ! ( __dtor_has m ( string_data fty ) ) {
        ^ @ !i String { F ( __u m . t p ( string_data ( __f1 `the place % where a variable is needed` op ) ) ) }
    } {}
    ^ ( __field_temp m t op pre )
}

// (AGORA-1677) Is variable `k` of function `p` a `: ~` cursor over another
// binding: bound by `let k use vY` of a parameter or a local, and mutable?
// (C.Elab's cursorLetB.)
@ __cursor_let TlMod m i p i k → b {
    ? | != ( __vkind m p k ) 1 == 0 & ( __vflags_raw m p k ) 1 { ^ F } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) k ( __eq ( __wd m p l 2 ) `use` ) {
            ? ! ( __vref ( __wd m p l 3 ) ) { ^ F } {}
            : i ky ( __vkind m p ( __pint_from ( __wd m p l 3 ) 1 ) )
            ^ | == ky 0 == ky 1
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ F
}

// (AGORA-1677) `vec_push` of A2 variable `y` (core operand `yop`) into the
// Vec that A2 variable `v` reads out of a struct's field: the element as
// `vec_push`'s own rule takes it (raw text held as a view, a share a match
// lends cloned), the push through a borrow of the field. (C.Elab's
// pushFieldS.)
@ __push_field TlMod m inout TlSt t s f i root i v i y s yop s rest → !String String {
    : i p . t p
    : String el \ ( __vec_elem m t f `vec_push__` )
    // (AGORA-1644: of a struct of the frame's own, a fresh one)
    : b own ( __own_root m p root )
    // (A2 ends a cursor over the struct, `: ~ P y x`, with a push through a
    // borrow of a part of what it views, and has no such push of a value
    // with a destructor)
    ? ( __cursor_let m p root ) { ^ @ !String String { F ( __u m p `a push into a field through a cursor` ) } } {}
    ? ( __has ( string_data el ) `(.dtor ` ) { ^ @ !String String { F ( __u m p `a value with a destructor pushed into a field` ) } } {}
    ? & & ( __lib_share ( string_data el ) ) ( __vref yop ) ( __payload_lent m p ( __pint_from yop 1 ) ) {
        : i cv ( __fresh t )
        : String ps ( __edit_through t v ( string_data ( __f1 `(.push %)` ( string_data ( __ns cv ) ) ) ) own )
        : s cfm ( __share_clone ( string_data el ) )
        ^ ( __ok ( __f3 cfm ( string_data ( __ns cv ) ) ( string_data ( __ns y ) ) ( string_data ( __seq ( string_data ps ) rest ) ) ) )
    } {}
    ? ( __eq ( string_data el ) `(.slice .int)` ) {
        ? ( __eq yop `c` ) { ^ @ !String String { F ( __u m p `a literal string held in a Vec (no static strings in A2)` ) } } {}
        // (a view left in a parameter through a borrow of its field: the
        // signature's `outHolds` does not see it, and the body is refused)
        ? < root ( __np m p ) { ^ @ !String String { F ( __u m p `raw text pushed into a field of a parameter` ) } } {}
        : String vl \ ( __vlean m t ( __pint_from yop 1 ) )
        ? ( __eq ( string_data vl ) `(.vec .int)` ) {
            : b fresh \ ( __fresh_text m t yop )
            ? fresh { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a fresh raw string kept by %: nothing releases it` f ) ) ) } } {}
            : i tt ( __fresh t )
            : String ps ( __edit_through t v ( string_data ( __f1 `(.push %)` ( string_data ( __ns tt ) ) ) ) own )
            ^ ( __ok ( __f3 `(.letv % (.view %) %)` ( string_data ( __ns tt ) ) ( string_data ( __ns y ) ) ( string_data ( __seq ( string_data ps ) rest ) ) ) )
        } {}
    } {}
    ^ ( __ok ( __seq ( string_data ( __edit_through t v ( string_data ( __f1 `(.push %)` ( string_data ( __ns y ) ) ) ) own ) ) rest ) )
}

// edit_through: a change of `y`'s elements: through `y` itself when it
// is a loop's borrowed element, else through a borrow of `y`. (AGORA-1298)
// A borrow of the frame's own buffer (`fr`: `__own_fresh`) is a fresh one:
// the change is `edit false`, no change through a borrow its callers see
// (A2's `FreshSrc`, `Stmt.hasThru`).
@ __edit_through inout TlSt t i y s op b fr → String {
    ? ( __in . t elems y ) { ^ ( __f2 `(.edit true % %)` ( string_data ( __ns y ) ) op ) } {}
    : i b ( __fresh t )
    : String bs ( __ns b )
    ^ ( __f5 `(.letv % (.borrow %) (.edit % % %))` ( string_data bs ) ( string_data ( __ns y ) ) ? fr `false` `true` ( string_data bs ) op )
}

// edit_at: a change of the elements of what the operand `op` names, read into
// `y`: through the name itself where that is a borrow (__bound_lent), as a push
// into it is, so that the name is read on after it (AGORA-2167, AGORA-2252).
// (C.Elab's pushThru, which takes the borrow's number before it puts the name in
// its place.)
@ __edit_at TlMod m inout TlSt t s op i y s e → String {
    ? ( __edit_self m t op ) {
        : i _b ( __fresh t )
        ^ ( __f2 `(.edit true % %)` ( string_data ( __ns y ) ) e )
    } {}
    ^ ( __edit_through t y e ( __own_place m . t p op ) )
}

// (the value layer has no change through a borrow)
@ __edit_self TlMod m TlSt t s op → b {
    ? | g_tl_vals ! ( __vref op ) { ^ F } {}
    : s ty ( __vtyd m . t p ( __pint_from op 1 ) `` )
    ^ & | ( __sw ty `%Vec__` ) ( __eq ty `%String` ) ( __bound_lent m t op )
}

// (AGORA-1644) Is the place `op` of the function being translated its frame's
// own: a buffer that __own_fresh takes, or what a field of a struct of its own
// holds (__own_root), however deep? A borrow of a field is as fresh as one of
// the struct, whatever a field beside it views. (C.Elab's ownPlaceB.)
@ __own_place TlMod m i p s op → b {
    ? ( __vref op ) { ^ ( __own_fresh m p op ) } {}
    ^ & ( __has op `/` ) ( __own_root m p ( __root_id op ) )
}

// (AGORA-1644) Is variable `k` a struct of the frame's own: a `sink` or
// `inout` parameter, or a local that its one `let` binds to a literal of the
// body (or to a temporary so bound) and nothing assigns whole? (C.Elab's
// ownRootB.)
@ __own_root TlMod m i p i k → b {
    ? | < k 0 ! ( __vhas m p k ) { ^ F } {}
    ? == ( __vkind m p k ) 0 { ^ != 0 & ( __vflags m p k ) 6 } {}
    : i known ( __told m p k ASK_ROOT )
    ? >= known 0 { ^ == known 1 } {}
    : i j ( __agg_let m p k )
    ^ ( __tell m p k ASK_ROOT ? >= j 0 & == ( __vkind m p j ) 2 == ( __agg_let m p j ) -1 == j -1 )
}

// How the one `let` of local `k`, which nothing assigns whole, binds it: -1 a
// literal, `j` the variable `j` handed over, -2 any other way.
@ __agg_let TlMod m i p i k → i {
    : i nl ( __nl m p )
    : ~ i out -2
    : ~ i nb 0
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? > nw 2 {
            : s w0 ( __wd m p l 0 )
            ? & ( __eq w0 `assign` ) ( __is_v ( __wd m p l 1 ) k ) { ^ -2 } {}
            ? & ( __eq w0 `let` ) == ( __nid ( __wd m p l 1 ) ) k {
                = nb + nb 1
                ? > nb 1 { ^ -2 } {}
                ? ( __eq ( __wd m p l 2 ) `agg` ) { = out -1 } {}
                ? & & == nw 4 ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) { = out ( __pint_from ( __wd m p l 3 ) 1 ) } {}
            } {}
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ out
}

// (AGORA-1298) Is the operand `op` (`v<k>`) of the function being
// translated its frame's own buffer: a `sink` or `inout` parameter (flags
// 4 / 2), or a local whose one `let` makes a fresh buffer (`string_from`,
// `string_new`, `string_with_cap`, `string_substr`, `string_from_slice`, `string_to_lower`,
// `string_to_upper`, `vec_new__…`, `vec_with_cap__…`) or
// moves in one a temporary so made holds, and which
// nothing assigns? A borrow of it is fresh (A2's `FreshSrc`). (C.Elab's
// ownFreshB.)
@ __own_fresh TlMod m i p s op → b {
    ? ! ( __vref op ) { ^ F } {}
    ^ ( __own_fresh_d m p ( __pint_from op 1 ) 3 )
}

// (AGORA-1187) Does a call of `f` hand back a fresh buffer of its own: a
// String or a Vec (`ret` type), lent from no parameter (`__borrowed`
// false, no key of `__lends_any`, no `retdyn`)? (C.Elab's ownedCallB.)
@ __owned_call TlMod m s f → b {
    : i fi ( __mget . m names f )
    ? < fi 0 { ^ F } {}
    : s rt ( __ret m fi )
    ? ! | ( __eq rt `%String` ) ( __sw rt `%Vec__` ) { ^ F } {}
    ? | | ( __borrowed m f ) ( __lends_any m f ) ( __eq ( __sval m f `retdyn` `` ) `1` ) { ^ F } {}
    ^ T
}

@ __own_fresh_d TlMod m i p i k i d → b {
    ? | < d 0 > d 7 { ^ ( __own_fresh_at m p k d ) } {}
    : i known ( __told m p k + ASK_FRESH d )
    ? >= known 0 { ^ == known 1 } {}
    ^ ( __tell m p k + ASK_FRESH d ( __own_fresh_at m p k d ) )
}

@ __own_fresh_at TlMod m i p i k i d → b {
    ? ! ( __vhas m p k ) { ^ F } {}
    : i kd ( __vkind m p k )
    // (a parameter taken `sink` or `inout`; AGORA-1187: or one the
    // translation takes `inout`, a String or a Vec its summary says the
    // function changes, `__mode`, in a function that is no closure's code)
    ? == kd 0 {
        ? != 0 & ( __vflags m p k ) 6 { ^ T } {}
        : s pty ( __vtyd m p k `` )
        ^ & & ! ( __sw ( __name m p ) `__closure_` ) | ( __eq pty `%String` ) ( __sw pty `%Vec__` ) > ( string_len ( __summary_change m ( __name m p ) k ) ) 0
    } {}
    ? | | == d 0 < kd 1 > kd 2 { ^ F } {}
    : i nl ( __nl m p )
    : ~ i nb 0
    : ~ b ok F
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? > nw 1 {
            : s w0 ( __wd m p l 0 )
            // (AGORA-1187: given a new value only by a move of the frame's
            // own fresh buffer, `assign vk use vj`)
            ? & ( __eq w0 `assign` ) ( __is_v ( __wd m p l 1 ) k ) {
                ? ! & & == nw 4 ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) { ^ F } {}
                : i aj ( __pint_from ( __wd m p l 3 ) 1 )
                ? ! & & ( __vhas m p aj ) | == ( __vkind m p aj ) 1 == ( __vkind m p aj ) 2 ( __own_fresh_d m p aj - d 1 ) { ^ F } {}
            } {}
            ? & ( __eq w0 `let` ) == ( __nid ( __wd m p l 1 ) ) k {
                = nb + nb 1
                ? >= nw 4 {
                    : s w2 ( __wd m p l 2 )
                    : s w3 ( __wd m p l 3 )
                    ? & ( __eq w2 `call` ) | | | | | | | | | ( __eq w3 `string_from` ) ( __eq w3 `string_new` ) ( __eq w3 `string_with_cap` ) ( __eq w3 `string_substr` ) ( __eq w3 `string_from_slice` ) ( __eq w3 `string_to_lower` ) ( __eq w3 `string_to_upper` ) ( __sw w3 `vec_new__` ) ( __sw w3 `vec_with_cap__` ) ( __owned_call m w3 ) { = ok T } {}
                    ? & ( __eq w2 `use` ) ( __vref w3 ) {
                        : i j ( __pint_from w3 1 )
                        ? & & ( __vhas m p j ) == ( __vkind m p j ) 2 ( __own_fresh_d m p j - d 1 ) { = ok T } {}
                    } {}
                } {}
            } {}
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ & ok == nb 1
}

// (AGORA-2256) One step more on the path of a field: `true`, the second of a
// pair, or `false`, its first (C.Elab's pathOf).
@ __path_add inout String path s step → v {
    ? > ( string_len path ) 0 { ( string_push_str path `, ` ) } {}
    ( string_push_str path step )
}

// (AGORA-2256) What variable `cur` holds at `path`, read in one step into a
// fresh variable (`Rhs.field`): a loan of that field and no other. An empty
// path is the whole: `cur` (C.Elab's readPath).
@ __path_read inout TlSt t inout String path i cur Pre pre → i {
    ? == ( string_len path ) 0 { ^ cur } {}
    : i x ( __fresh t )
    ( __pre_add pre x ( string_data ( __f2 `.field [%] %` ( string_data path ) ( string_data ( __ns cur ) ) ) ) )
    ( string_clear path )
    ^ x
}

// field_temp: `v/f`, the field read into a temporary by its path through the
// pairs, in one step (AGORA-2256); the bindings it needs are added to `pre`.
// (AGORA-1187) A nested place, `v/f/g`, is one path, each field through its
// own struct's pairs (C.Elab's fieldTemp).
@ __field_temp TlMod m inout TlSt t s op Pre pre → !i String {
    : i p . t p
    : i sl ( nurl_str_find op `/` )
    : String base ( __sl op 0 sl )
    : ~ String rest ( __from op + sl 1 )
    : i b ( __pint_from ( string_data base ) 1 )
    : ~ String bt ( string_from ( __vty m p b ) )
    : ~ i cur ( __var t b )
    : ~ String path ( string_new )
    ~ > ( string_len rest ) 0 {
        : i k2 ( nurl_str_find ( string_data rest ) `/` )
        : String field ? < k2 0 ( string_clone rest ) ( __sl ( string_data rest ) 0 k2 )
        = rest ? < k2 0 ( string_new ) ( __from ( string_data rest ) + k2 1 )
        : i fs ( __sfields m ( string_data bt ) )
        : i nf ? >= fs 0 ( __nf m fs ) 0
        // (AGORA-1644) a slice's own length: A2's of the view, or of the
        // buffer where the slice is one the function owns
        ? & & ( __sw ( string_data bt ) `%Slice__` ) ( __eq ( string_data field ) `len` ) == 0 ( string_len rest ) {
            = cur ( __path_read t path cur pre )
            : i x ( __fresh t )
            ( __pre_add pre x ( string_data ( __f1 ? & == cur ( __var t b ) ( __in . t slo b ) `.expr (.len %)` `.expr (.slen %)` ( string_data ( __ns cur ) ) ) ) )
            = cur x
            = bt ( string_from `i64` )
            // (AGORA-1625) a number of a slice of numbers that a struct holds, a
            // buffer of the struct's own: its length, or an element, bounds-checked
        } { ? & & ( __slice_num_part ( string_data field ) ) == 0 ( string_len rest ) ( __num_slice_ty m ( string_data bt ) ) {
                // (one of a variable's own is __slice_num_rhs's, which the value
                // layer does not have)
                = cur ( __path_read t path cur pre )
                ? & g_tl_vals == cur ( __var t b ) { ^ @ !i String { F ( __u m p `a number read out of a slice (values)` ) } } {}
                : i x ( __fresh t )
                ( __pre_add pre x ( string_data ( __f1 ? ( __eq ( string_data field ) `length` ) `.expr (.len %)` `.at % .any` ( string_data ( __ns cur ) ) ) ) )
                = cur x
                // (`__vty_place`'s: an element's own type)
                : String el ( __sl ( string_data bt ) 2 -8 )
                = bt ? & ! ( __eq ( string_data field ) `length` ) ( __int_ty ( string_data el ) ) el ( string_from `i64` )
            } {
                // (…and its pointer is no value A2 has)
                ? ( __sw ( string_data bt ) `%Slice__` ) { ^ @ !i String { F ( __u m p `a slice's raw pointer` ) } } {}
                // (a destructor struct of one field is padded, `prod u int`: dtor_of)
                : b padded & & >= fs 0 == nf 1 ( __is_dtor m ( string_data bt ) )
                ? & & >= fs 0 == nf 1 ! padded {
                    // (a struct of one field is its field)
                    = bt ( string_from ( __fty m fs 0 ) )
                } {
                    ? | < fs 0 & < nf 2 ! padded { ^ @ !i String { F ( __u m p ( string_data ( __f1 `field of %` ( string_data bt ) ) ) ) } } {}
                    : i n ? padded + nf 1 nf
                    : ~ i i -1
                    : ~ i k 0
                    ~ & < k nf == i -1 {
                        ? ( __eq ( __fnm m fs k ) ( string_data field ) ) { = i k } {}
                        = k + k 1
                    }
                    ? & == i -1 & padded ( __eq ( string_data field ) `(padding)` ) { = i nf } {}
                    ? == i -1 { ( panic `internal: a field its struct does not have` ) } {}
                    // (a nested place goes on only through a field of the program's
                    // struct of two fields or more, read as its pairs: stricter)
                    ? & > ( string_len rest ) 0 | padded >= i nf { ^ @ !i String { F ( __u m p ( string_data ( __f1 `nested field %` op ) ) ) } } {}
                    : ~ i q 0
                    ~ < q i { ( __path_add path `true` ) = q + q 1 }
                    ? < i - n 1 { ( __path_add path `false` ) } {}
                    ? < i nf { = bt ( string_from ( __fty m fs i ) ) } {}
                }
            } }
    }
    = cur ( __path_read t path cur pre )
    // (AGORA-1676: a number a field holds, in a program that stores into
    // one, is any number; `cur` is read all the same, so the struct is live)
    ? & . m nst != cur ( __var t b ) {
        ? ( __eq ( string_data ( __lean_ty_try m t ( string_data bt ) ) ) `.int` ) {
            : i x ( __fresh t )
            ( __pre_add pre x `.expr .any` )
            = cur x
        } {}
    } {}
    ^ @ !i String { T cur }
}

// (AGORA-1187) Is A2 type text `ty` built of numbers alone: `.int`, and
// pairs and sums of such (`(.prod a b)`, `(.sum a b)`)? (C.Elab's
// numsOnlyB.)
@ __nums_only s ty → b {
    : ( Slice u ) s ( slice_of_str ty )
    : i n ( slice_len [u] s )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte s k )
        ? | | == c 40 == c 41 == c 32 { = k + k 1 } {
            ? & <= + k 4 n ( __eq ( string_data ( __sl ty k + k 4 ) ) `.int` ) { = k + k 4 } {
                ? & <= + k 4 n ( __eq ( string_data ( __sl ty k + k 4 ) ) `.sum` ) { = k + k 4 } {
                    ? & <= + k 5 n ( __eq ( string_data ( __sl ty k + k 5 ) ) `.prod` ) { = k + k 5 } { ^ F }
                }
            }
        }
    }
    ^ T
}

// operand: an operand as an A2 expression (`c`, a number the IR does not
// track, read as a literal). `has_pre`: a field may be read into `pre`.
@ __operand TlMod m inout TlSt t s op b has_pre Pre pre → !String String {
    // AGORA-1030: a number the IR does not track is any number (`.any`), so
    // the model's runs include the program's whatever its numbers (a
    // `.lit 0` would make the model take every if's else arm)
    // (AGORA-1120: so is `c<n>`, the literal index of an element read -
    // C.Elab.operandP reads it the same way)
    ? | ( __eq op `c` ) ( __is_cnum op ) { ^ @ !String String { T ( string_from `.any` ) } } {}
    ? & ( __has op `/` ) has_pre {
        : i x \ ( __rd m t op pre )
        // (AGORA-1644) …and so is a field nurlc computes with: a slice's
        // bounds check over one a struct holds, `. ( vec_at … ) spans k`. A
        // slice's number (`v0/spans/length`) is read already.
        ?? ( __is_int m t op ) {
            T int → {
                ? ! int {
                    : String ft \ ( __flean m t op )
                    ? ( __sw ( string_data ft ) `(.slice ` ) { ^ @ !String String { T ( __f1 `(.slen %)` ( string_data ( __ns x ) ) ) } } {}
                    ? ( __sw ( string_data ft ) `(.vec ` ) { ^ @ !String String { T ( __f1 `(.len %)` ( string_data ( __ns x ) ) ) } } {}
                    // (an enum of bare variants is a number, as a variable of one is below)
                    ? & ! ( __eq ( string_data ft ) `.int` ) ( __nums_only ( string_data ft ) ) { ^ @ !String String { T ( string_from `.any` ) } } {}
                } {}
            }
            F _e → {}
        }
        ^ @ !String String { T ( __f1 `(.var %)` ( string_data ( __ns x ) ) ) }
    } {}
    ? ( __vref op ) {
        : i x \ ( __pvar m t op )
        // (AGORA-1187) a view or a buffer where nurlc computes with it (a
        // slice's bounds check, `slice_byte`'s `eval scalar 1 vS`): its
        // length, read live; any other value but a number is not
        // translated (C.Elab's operandE)
        : i k ( __pint_from op 1 )
        ? ( __vhas m . t p k ) {
            : String vt \ ( __vlean m t k )
            ? ( __sw ( string_data vt ) `(.slice ` ) { ^ @ !String String { T ( __f1 `(.slen %)` ( string_data ( __ns x ) ) ) } } {}
            ? ( __sw ( string_data vt ) `(.vec ` ) { ^ @ !String String { T ( __f1 `(.len %)` ( string_data ( __ns x ) ) ) } } {}
            // (AGORA-1187) a value of numbers alone (a struct of them, an
            // option of one: pairs and sums of numbers) that nurlc computes
            // with: it holds no memory, and its numbers are any numbers, as
            // an untracked one's (C.Elab's numsOnlyB)
            ? & ! ( __eq ( string_data vt ) `.int` ) ( __nums_only ( string_data vt ) ) { ^ @ !String String { T ( string_from `.any` ) } } {}
            // (AGORA-1319) a closure of class `lent` an argument's `eval
            // scalar` names (nurlc's sequencing of an argument it already
            // made, with no operation: the values IR gives it none): no
            // memory is read, its number any number
            ? & ( __sw ( string_data vt ) `(.fn [` ) ( __ew ( string_data vt ) `] .lent)` ) { ^ @ !String String { T ( string_from `.any` ) } } {}
            ? ! ( __eq ( string_data vt ) `.int` ) { ^ @ !String String { F ( __u m . t p ( string_data ( __f2 `operand % of type %` op ( string_data vt ) ) ) ) } } {}
        } {}
        ^ @ !String String { T ( __f1 `(.var %)` ( string_data ( __ns x ) ) ) }
    } {}
    ^ @ !String String { F ( __u m . t p ( string_data ( __f1 `operand %` op ) ) ) }
}

@ __operand0 TlMod m inout TlSt t s op → !String String {
    : Pre pre ( __pre_new )
    ^ ( __operand m t op F pre )
}

// vty: the IR type of a place: a variable's, or a field's through its struct.
@ __vty_place TlMod m TlSt t s op → !String String {
    : i p . t p
    : i sl ( nurl_str_find op `/` )
    : String base ? < sl 0 ( string_from op ) ( __sl op 0 sl )
    ? ! ( __vref ( string_data base ) ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `the place %` op ) ) ) } } {}
    : ~ String ty ( string_from ( __vtyd m p ( __pint_from ( string_data base ) 1 ) `i64` ) )
    ? >= sl 0 {
        : String path ( __from op + sl 1 )
        : ( Slice u ) pt ( slice_of_str ( string_data path ) )
        : i n ( slice_len [u] pt )
        : ~ i a 0
        : ~ b more T
        ~ more {
            : ~ i z a
            ~ & < z n != ( slice_byte pt z ) 47 { = z + z 1 }
            ? < a z {
                : String f ( string_new )
                ( string_push_window f pt a - z a )
                // (AGORA-1625: a slice of numbers' length or element, a number)
                ? & ( __slice_num_part ( string_data f ) ) ( __num_slice_ty m ( string_data ty ) ) {
                    ? < z n { ^ @ !String String { F ( __u m p ( string_data ( __f1 `the field path %` op ) ) ) } } {}
                    // (an element's own type: the values layer's operators ask it)
                    ? ( __eq ( string_data f ) `length` ) { ^ @ !String String { T ( string_from `i64` ) } } {}
                    : String el ( __sl ( string_data ty ) 2 -8 )
                    ^ @ !String String { T ? ( __int_ty ( string_data el ) ) el ( string_from `i64` ) }
                } {}
                : i fs ( __sfields m ( string_data ty ) )
                : i fx ? >= fs 0 ( __field_ix m fs ( string_data f ) ) -1
                ? < fx 0 { ^ @ !String String { F ( __u m p ( string_data ( __f1 `the field path %` op ) ) ) } } {}
                = ty ( string_from ( __fty m fs fx ) )
            } {}
            ? < z n { = a + z 1 } { = more F }
        }
    } {}
    ^ @ !String String { T ty }
}

// flean: a field's A2 type: a raw string field of a destructor struct, or
// of any struct of the program's own, is a view (AGORA-1101).
@ __flean TlMod m inout TlSt t s op → !String String {
    : i sl ( nurl_str_find op `/` )
    : String base ? < sl 0 ( string_from op ) ( __sl op 0 sl )
    : s bt ( __vtyd m . t p ( __pint_from ( string_data base ) 1 ) `` )
    : String vt \ ( __vty_place m t op )
    ? | ( __is_dtor m bt ) ! ( __lib_ty m bt ) { ^ ( __dtor_field_ty m t ( string_data vt ) ) } {}
    ^ ( __lean_ty m t ( string_data vt ) )
}

@ __is_int TlMod m TlSt t s op → !b String {
    ? ( __eq op `c` ) { ^ @ !b String { T T } } {}
    : String vt \ ( __vty_place m t op )
    ^ @ !b String { T ( __int_ty ( string_data vt ) ) }
}

// wrap: the bindings `pre` scoped over `st`.
@ __wrap Pre pre s st → String {
    : i n ( vec_len [i] . pre t )
    ? == n 0 { ^ ( string_from st ) } {}
    : String o ( string_new )
    : ~ i k 0
    ~ < k n {
        ( string_push_str o `(.letv ` )
        ( string_push_int o ( vec_at [i] . pre t k ) )
        ( string_push_str o ` (` )
        ( string_push_str o ( string_data ( vec_at [String] . pre r k ) ) )
        ( string_push_str o `) ` )
        = k + k 1
    }
    ( string_push_str o st )
    = k 0
    ~ < k n { ( string_push_char o 41 ) = k + k 1 }
    ^ o
}

@ __seq s a s b → String {
    ? ( __eq b `.skip` ) { ^ ( string_from a ) } {}
    ^ ( __f2 `(.seq % %)` a b )
}

// rw: word j of an rvalue that starts at word `off` of statement `r`.
@ __rw TlMod m TlSt t i r i off i j → s { ^ ( __lw m . t p r + off j ) }

// The values words of statement `r` (after its ` :: `): their number and
// the j-th (AGORA-1111); none for a statement the translation made itself.
@ __nvw TlMod m i p i r → i {
    ? < r 0 { ^ 0 } {}
    ^ ( core_nvwords ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) r )
}

@ __vw TlMod m i p i r i j → s {
    ? < r 0 { ^ `` } {}
    ^ ( core_vword ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) r j )
}

// An operand's IR type (values mode): a variable's, or a field's through
// its struct, `v0/x`; `` for none known.
@ __vty_word TlMod m TlSt t s w → String {
    ? & g_tl_vals >= ( nurl_str_find w `/` ) 0 {
        ?? ( __vty_place m t w ) { T fty → { ^ fty } F _ → { ^ ( string_new ) } }
    } {}
    ? ! ( __vref w ) { ^ ( string_new ) } {}
    ^ ( string_from ( __vtyd m . t p ( __pint_from w 1 ) `` ) )
}

// …as the value layer's `ITy`, or `` for none.
@ __opnd_ity TlMod m TlSt t s w → String {
    : String ty ( __vty_word m t w )
    ^ ( __vity ( string_data ty ) )
}

// A number type as the value layer's `ITy` (`⟨64, true⟩`), or `` for none.
@ __vity s ty → String {
    : ~ i w 0
    ? | ( __eq ty `i64` ) ( __eq ty `u64` ) { = w 64 } {}
    ? | ( __eq ty `i32` ) ( __eq ty `u32` ) { = w 32 } {}
    ? | ( __eq ty `i16` ) ( __eq ty `u16` ) { = w 16 } {}
    ? | ( __eq ty `i8` ) ( __eq ty `u8` ) { = w 8 } {}
    ? ( __eq ty `i1` ) { = w 1 } {}
    ? == w 0 { ^ ( string_new ) } {}
    : String r ( string_from `⟨` )
    ( string_push_int r w )
    ( string_push_str r ? & == ( nurl_str_get ty 0 ) 105 ! ( __eq ty `i1` ) `, true⟩` `, false⟩` )
    ^ r
}

// A constant's canonical number of a type of width `w`, as Lean text.
@ __vcanon s v s ty → String {
    : String r ( string_new )
    ? != ( nurl_str_get v 0 ) 45 { ( string_push_str r v ) ^ r } {}
    : ~ i w 64
    ? | ( __eq ty `i32` ) ( __eq ty `u32` ) { = w 32 } {}
    ? | ( __eq ty `i16` ) ( __eq ty `u16` ) { = w 16 } {}
    ? | ( __eq ty `i8` ) ( __eq ty `u8` ) { = w 8 } {}
    ? ( __eq ty `i1` ) { = w 1 } {}
    ( string_push_str r `(2 ^ ` ) ( string_push_int r w ) ( string_push_str r ` - ` )
    ( string_push_str r ( string_data ( __from v 1 ) ) ) ( string_push_str r `)` )
    ^ r
}

// The value layer's operator of a values-IR operator (`.add`, …), `` none.
@ __vbin s op → s {
    ? ( __eq op `add` ) { ^ `.add` } {}
    ? ( __eq op `sub` ) { ^ `.sub` } {}
    ? ( __eq op `mul` ) { ^ `.mul` } {}
    ? ( __eq op `div` ) { ^ `.div` } {}
    ? ( __eq op `rem` ) { ^ `.rem` } {}
    ? ( __eq op `shl` ) { ^ `.shl` } {}
    ? ( __eq op `shr` ) { ^ `.shr` } {}
    ? ( __eq op `and` ) { ^ `.band` } {}
    ? ( __eq op `or` ) { ^ `.bor` } {}
    ? ( __eq op `xor` ) { ^ `.bxor` } {}
    ? ( __eq op `eq` ) { ^ `.eq` } {}
    ? ( __eq op `ne` ) { ^ `.ne` } {}
    ? ( __eq op `lt` ) { ^ `.lt` } {}
    ? ( __eq op `le` ) { ^ `.le` } {}
    ? ( __eq op `gt` ) { ^ `.gt` } {}
    ? ( __eq op `ge` ) { ^ `.ge` } {}
    ^ ``
}

// `words[base:base + n][k]` of the rvalue at `off`: the operand list's k-th.
@ __opw TlMod m TlSt t i r i off i base i n i k → s {
    ? | >= k n >= + + off base k ( __lnw m . t p r ) { ( panic `internal: an operand the core IR's call does not have` ) } {}
    ^ ( __rw m t r off + base k )
}

@ __isc s op → b { ^ ( __eq op `c` ) }

// `c<n>`: a literal number the IR names, an element read's index (IR
// version 3, AGORA-1120).
@ __is_cnum s op → b {
    : i n ( nurl_str_len op )
    ? | < n 2 != ( nurl_str_get op 0 ) 99 { ^ F } {}
    : ~ i k 1
    ~ < k n {
        : i c ( nurl_str_get op k )
        ? | < c 48 > c 57 { ^ F } {}
        = k + k 1
    }
    ^ T
}

// rhs: an rvalue (the words of statement `r` from `off`) as an A2
// right-hand side, bound to core variable `dest` (`__nil`: none).
// (AGORA-1257) A type an owner declared before its value may have, as
// C.Elab's `undefTy`: a Lean type of numbers, `Vec`s, structs and enums
// alone (`.int`, `.vec`, `.prod`, `.sum`), which holds no view and no
// destructor value, as A2's `StmtT.letu` asks; any other join is refused
// here, which leaves the function to a stub.
@ __undef_ty s lt → b {
    : ( Slice u ) t ( slice_of_str lt )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? | | == c 40 == c 41 == c 32 { = k + k 1 } {
            : ~ i z k
            ~ & < z n & & != ( slice_byte t z ) 40 != ( slice_byte t z ) 41 != ( slice_byte t z ) 32 { = z + z 1 }
            : String w ( string_new )
            ( string_push_window w t k - z k )
            // (AGORA-1187: and a recursive type's, `.mus` / `.mup` of such
            // parts, `.rv` the type itself)
            ? ! | | | ( nc_is w `.int` ) ( nc_is w `.vec` ) | ( nc_is w `.prod` ) ( nc_is w `.sum` ) | | ( nc_is w `.mus` ) ( nc_is w `.mup` ) ( nc_is w `.rv` ) { ^ F } {}
            = k z
        }
    }
    ^ T
}

// (AGORA-1317) Is every payload operand of the variant literal on line r
// (`agg <variant> <n> <op>…`) a constant or a variable of a number type,
// read by no path? (C.Elab's scalarPayloadB.)
@ __scalar_payload TlMod m TlSt t i r i off → b {
    : i p . t p
    : i n ( __pcount ( __rw m t r off 2 ) )
    ? < n 0 { ^ F } {}
    : ~ i j 0
    ~ < j n {
        : s o ( __rw m t r off + 3 j )
        ? ! ( __eq o `c` ) {
            : i y ( __root_id o )
            ? | | | < y 0 ! ( __eq o ( string_data ( __f1 `v%` ( string_data ( __ns y ) ) ) ) ) ! ( __vhas m p y ) ! ( __int_ty ( __vtyd m p y `` ) ) { ^ F } {}
        } {}
        = j + j 1
    }
    ^ T
}

// (AGORA-1323) The index of the field `op` (`vY/f`, one level) names where
// a number may be stored into it in place: Y a struct of the program's
// own of two fields or more, with no destructor, that the function owns
// (a local, kind 1) or takes `inout` (a parameter, kind 0, flag 2), the
// field a number (`.int`); -1 otherwise. (C.Elab's fstoreField.)
@ __fstore_field TlMod m inout TlSt t s op → i {
    : i p . t p
    : i sl ( nurl_str_find op `/` )
    ? < sl 0 { ^ -1 } {}
    : String base ( __sl op 0 sl )
    : String field ( __from op + sl 1 )
    ? ( __has ( string_data field ) `/` ) { ^ -1 } {}
    : i y ( __root_id op )
    ? | < y 0 ! ( __vhas m p y ) { ^ -1 } {}
    ? ! ( __eq ( string_data base ) ( string_data ( __f1 `v%` ( string_data ( __ns y ) ) ) ) ) { ^ -1 } {}
    : i kd ( __vkind m p y )
    : b own | == kd 1 & == kd 0 != 0 & ( __vflags m p y ) 2
    ? ! own { ^ -1 } {}
    : s bt ( __vty m p y )
    ? | ( __is_dtor m bt ) ( __lib_ty m bt ) { ^ -1 } {}
    : i fs ( __sfields m bt )
    ? < fs 0 { ^ -1 } {}
    : i nf ( __nf m fs )
    ? < nf 2 { ^ -1 } {}
    : ~ i k 0
    : ~ i fk -1
    ~ & < k nf < fk 0 { ? ( __eq ( __fnm m fs k ) ( string_data field ) ) { = fk k } {} = k + k 1 }
    ? < fk 0 { ^ -1 } {}
    ?? ( __rd_ty m t op ) {
        T ft → { ? ! ( __eq ( string_data ft ) `.int` ) { ^ -1 } {} }
        F _e → { ^ -1 }
    }
    ^ fk
}

// (AGORA-1676) The statement that stores a number into the place `op`, field
// `k` of `n` of variable `y`: where the program's numbers in fields are not
// tracked (`nst`), the field reached as a read of it is, so the struct is
// live, and nothing changed that A2 sees; else the field replaced in place.
// (C.Elab's fstoreS.)
@ __fstore TlMod m inout TlSt t s op i y i k i n → !String String {
    ? ! . m nst { ^ ( __ok ( __fstore_chain t ( __var t y ) k n ) ) } {}
    : Pre pre ( __pre_new )
    : i _x \ ( __field_temp m t op pre )
    ^ ( __ok ( __wrap pre `.skip` ) )
}

// (AGORA-1323) The statement that stores a number into field `k` of the
// struct in A2 variable `y`, of `n` fields nested in pairs to the right:
// `y` taken apart down to the field (`unpair`, each piece fresh: a, then
// the rest), the field given `.any`, the pairs made again from the inside
// out and assigned to `y`. (C.Elab's fstoreChain.)
@ __fstore_chain inout TlSt t i y i k i n → String {
    : i m ? <= k - n 2 + k 1 - n 1
    : ( Vec i ) av ( vec_new [i] )
    : ( Vec i ) rv ( vec_new [i] )
    ( vec_push [i] rv y )
    : ~ i j 0
    ~ < j m {
        ( vec_push [i] av ( __fresh t ) )
        ( vec_push [i] rv ( __fresh t ) )
        = j + j 1
    }
    : i v ( __fresh t )
    // the innermost pair: the new value beside the rest after it, or the
    // last field's piece beside the new value
    : ( Vec i ) qv ( vec_new [i] )
    : ( Vec String ) qr ( vec_new [String] )
    : i q0 ( __fresh t )
    ( vec_push [i] qv q0 )
    ? <= k - n 2 {
        ( vec_push [String] qr ( __f2 `.pair % %` ( string_data ( __ns v ) ) ( string_data ( __ns ( vec_at [i] rv + k 1 ) ) ) ) )
    } {
        ( vec_push [String] qr ( __f2 `.pair % %` ( string_data ( __ns ( vec_at [i] av - n 2 ) ) ) ( string_data ( __ns v ) ) ) )
    }
    : ~ i jj ? <= k - n 2 - k 1 - n 3
    ~ >= jj 0 {
        : i qn ( __fresh t )
        ( vec_push [String] qr ( __f2 `.pair % %` ( string_data ( __ns ( vec_at [i] av jj ) ) ) ( string_data ( __ns ( vec_at [i] qv - ( vec_len [i] qv ) 1 ) ) ) ) )
        ( vec_push [i] qv qn )
        = jj - jj 1
    }
    : i nq ( vec_len [i] qv )
    : ~ String body ( __f2 `(.assign % (.var %))` ( string_data ( __ns y ) ) ( string_data ( __ns ( vec_at [i] qv - nq 1 ) ) ) )
    = jj - nq 1
    ~ >= jj 0 {
        = body ( __f3 `(.letv % (%) %)` ( string_data ( __ns ( vec_at [i] qv jj ) ) ) ( string_data ( vec_at [String] qr jj ) ) ( string_data body ) )
        = jj - jj 1
    }
    = body ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns v ) ) ( string_data body ) )
    = jj - m 1
    ~ >= jj 0 {
        = body ( __f4 `(.unpair % % % %)` ( string_data ( __ns ( vec_at [i] rv jj ) ) ) ( string_data ( __ns ( vec_at [i] av jj ) ) ) ( string_data ( __ns ( vec_at [i] rv + jj 1 ) ) ) ( string_data body ) )
        = jj - jj 1
    }
    ^ body
}

// (AGORA-1644) Is the literal bound to `dest` one of lent parts? Handed back
// as it is by a function whose result is a lend on every call
// (`resOwn := false`): what it names is its caller's, so nothing moves into
// it, and it is a borrow of all that they are (A2's `Rhs.lent`). (Not a
// struct with a destructor, which has an owner. C.Elab's lentLitB.)
// (AGORA-2030: in a function that answers per call, one nurlc marks so.)
@ __lent_lit TlMod m inout TlSt t i dest → b {
    ? | | . t res_own g_tl_vals == dest ( __nil ) { ^ F } {}
    ? & . t dcell ! ( __agg_lend m . t p dest ) { ^ F } {}
    ? ( __is_dtor m ( __vty m . t p dest ) ) { ^ F } {}
    ^ ( __agg_ret m t dest )
}

// (AGORA-1644) A literal's right-hand side `r` as one of lent parts: `pair`,
// and `inl`, `inr` and `fold` of the one variable they name. (C.Elab's
// lentRhs.)
@ __lent_rhs s r → String {
    ? ( __sw r `.pair ` ) { ^ ( __f1 `.lent %` r ) } {}
    : b l ( __sw r `.inl ` )
    : b f ( __sw r `.fold ` )
    ? ! | | l f ( __sw r `.inr ` ) { ^ ( string_from r ) } {}
    : ( Slice u ) b ( slice_of_str r )
    : i n ( slice_len [u] b )
    // `.inl <v> <type>`, `.fold <v> <type>`; `.inr <type> <v>`
    : ~ i k ? l 5 ? f 6 - n 1
    ? | l f { ~ & < k n != ( slice_byte b k ) 32 { = k + k 1 } } { ~ & > k 0 != ( slice_byte b k ) 32 { = k - k 1 } }
    : String v ? | l f ( __sl r ? l 5 6 k ) ( __from r + k 1 )
    : String ty ? | l f ( __from r + k 1 ) ( __sl r 5 k )
    ^ ( __f4 `.lent (% %) % %` ? l `.inl` ? f `.roll` `.inr` ( string_data ty ) ( string_data v ) ( string_data v ) )
}

// A right-hand side (`__rhs_in`), a literal of lent parts as one.
@ __rhs TlMod m inout TlSt t i r i off i dest b has_pre Pre pre b assign → !String String {
    ? | ! ( __eq ( __rw m t r off 0 ) `agg` ) ! ( __lent_lit m t dest ) { ^ ( __rhs_in m t r off dest has_pre pre assign ) } {}
    : i n0 ( vec_len [i] . pre t )
    : String rv \ ( __rhs_in m t r off dest has_pre pre assign )
    : ~ i k n0
    ~ < k ( vec_len [i] . pre t ) {
        ( vec_put [String] . pre r k ( __lent_rhs ( string_data ( vec_at [String] . pre r k ) ) ) )
        = k + k 1
    }
    ^ ( __ok ( __lent_rhs ( string_data rv ) ) )
}

@ __rhs_in TlMod m inout TlSt t i r i off i dest b has_pre Pre pre b assign → !String String {
    = g_tl_chk F
    : i p . t p
    : s k ( __rw m t r off 0 )
    : s w1 ? | | | ( __eq k `agg` ) ( __eq k `use` ) ( __eq k `payload` ) ( __eq k `scalar` ) ( __rw m t r off 1 ) ``
    ? & & ( __eq k `agg` ) != dest ( __nil ) ( __in . t slo dest ) {
        // (AGORA-1187) a slice literal of numbers: a fresh buffer, each
        // element pushed in order, moved into the literal's temporary
        // (__slice_lits); one literal temporary for its constants, whose
        // values the plain IR does not carry
        : i n ( __pcount ( __rw m t r off 2 ) )
        : i c ( __fresh t )
        : String cs ( __ns c )
        : ~ String lp ( string_new )
        : ~ i lt -1
        : ~ i j - n 1
        ~ >= j 0 {
            : s o ( __rw m t r off + 3 j )
            : ~ i y 0
            ? ( __eq o `c` ) {
                ? < lt 0 { = lt ( __lit_temp t ) } {}
                = y lt
            } { = y \ ( __pvar m t o ) }
            : String ps ( __f2 `(.push % %)` ( string_data cs ) ( string_data ( __ns y ) ) )
            ? == 0 ( string_len lp ) { = lp ps } { = lp ( __seq ( string_data ps ) ( string_data lp ) ) }
            = j - j 1
        }
        : String el ( __lit_slice_el m t ( __vty m p dest ) )
        ( __cp_add t c ( __f1 `.new %` ( string_data el ) ) lp )
        ^ @ !String String { T ( __f1 `.var %` ( string_data cs ) ) }
    } {}
    // (AGORA-1187: by the destination's type first: a data enum's variant
    // named `T` or `F` is its own, not an option's)
    ? & & & ( __eq k `agg` ) | ( __eq w1 `T` ) ( __eq w1 `F` ) != dest ( __nil ) < ( __denum m ( __vty m p dest ) ) 0 {
        // (AGORA-1187) a result's literal: `sum E T`, its error (`F`) the
        // first variant and its value (`T`) the second, each with its
        // payload (read by the type first: with an integer E it would read
        // like an option's, whose None has no payload)
        ? ( __is_result ( __vty m p dest ) ) {
            : s rty ( __vty m p dest )
            : String _whole \ ( __lean_ty m t rty )
            : String inner ( __sl rty 6 -2 )
            : i cm ( __result_split ( string_data inner ) )
            : String sa ( __sl ( string_data inner ) 0 cm )
            : String se ( __from ( string_data inner ) + cm 2 )
            : String le \ ( __payload_ty m t ( string_data se ) )
            : String la \ ( __payload_ty m t ( string_data sa ) )
            : s rop ( __rw m t r off 3 )
            : ~ i rx 0
            ? ( __eq rop `c` ) { = rx ( __lit_temp t ) } {
                : i fx \ ( __field_var m t rop dest )
                = rx fx
            }
            ? ( __eq w1 `F` ) { ^ @ !String String { T ( __f2 `.inl % %` ( string_data ( __ns rx ) ) ( string_data la ) ) } } {}
            ^ @ !String String { T ( __f2 `.inr % %` ( string_data le ) ( string_data ( __ns rx ) ) ) }
        } {}
        : String ty \ ( __lean_ty m t ( __vty m p dest ) )
        ? ! ( __sw ( string_data ty ) `(.sum .int ` ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `aggregate of type %` ( string_data ty ) ) ) ) } } {}
        : String pay ( __sl ( string_data ty ) 11 -1 )
        ? ( __eq w1 `F` ) {
            : i lt ( __lit_temp t )
            // (only the values mode reads it: no record, and no scan of
            // them, in a plain translation)
            ? g_tl_vals { ( vec_push [i] . t pads lt ) } {}
            ^ @ !String String { T ( __f2 `.inl % %` ( string_data ( __ns lt ) ) ( string_data pay ) ) }
        } {}
        : s op ( __rw m t r off 3 )
        ? ( __eq op `c` ) {
            : i lt ( __lit_temp t )
            ^ @ !String String { T ( __f1 `.inr .int %` ( string_data ( __ns lt ) ) ) }
        } {}
        : i x \ ( __field_var m t op dest )
        ^ @ !String String { T ( __f1 `.inr .int %` ( string_data ( __ns x ) ) ) }
    } {}
    ? & & ( __eq k `agg` ) != dest ( __nil ) >= ( __denum m ( __vty m p dest ) ) 0 {
        // (a struct literal's `-` is no variant of a data enum)
        ? ( __eq w1 `-` ) { ^ @ !String String { F ( __u m p `a struct literal of a data enum` ) } } {}
        // (AGORA-1187) a data enum's variant: its payload (a number for
        // none, its value, or its values nested in pairs to the right),
        // then `inl` into the variants after it, then an `inr` past each
        // variant before it; `fold` into a recursive enum
        ? ! has_pre { ^ @ !String String { F ( __u m p `a variant literal where no binding may come before it` ) } } {}
        : s ety ( __vty m p dest )
        : i dk ( __denum m ety )
        : i v ( __dv_ix m dk w1 )
        ? < v 0 { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a variant % of no variant of its type` w1 ) ) ) } } {}
        : String whole \ ( __lean_ty m t ety )
        : i nv ( __dv_n m dk )
        // each variant's payload type, as the enum's own (instantiated:
        // read at the top, a recursive enum's `rv` is the enum)
        : ( Vec String ) ps ( vec_new [String] )
        : ~ i q 0
        ~ < q nv {
            : i a ( __dv_a m dk q )
            : i b ( __dv_b m dk q )
            : ( Vec String ) fs ( vec_new [String] )
            : ~ i j a
            ~ < j b {
                : String x \ ( __lean_ty m t ( __dv_ty m dk j ) )
                ( vec_push [String] fs x )
                = j + j 1
            }
            : i nf ( vec_len [String] fs )
            ? == nf 0 { ( vec_push [String] ps ( string_from `.int` ) ) } {
                : ~ String acc ( string_clone ( vec_at [String] fs - nf 1 ) )
                : ~ i z - nf 2
                ~ >= z 0 { = acc ( __f2 `(.prod % %)` ( string_data ( vec_at [String] fs z ) ) ( string_data acc ) ) = z - z 1 }
                ( vec_push [String] ps acc )
            }
            = q + q 1
        }
        // the payload's value
        : i n ( __pcount ( __rw m t r off 2 ) )
        : i nw ( __lnw m p r )
        : ( Vec i ) vs ( vec_new [i] )
        : ~ i j 0
        ~ & < j n < + + off 3 j nw {
            : s o ( __rw m t r off + 3 j )
            ? ( __eq o `c` ) { ( vec_push [i] vs ( __lit_temp t ) ) } {
                : i x \ ( __field_var m t o dest )
                ( vec_push [i] vs x )
            }
            = j + j 1
        }
        ? != ( vec_len [i] vs ) - ( __dv_b m dk v ) ( __dv_a m dk v ) { ^ @ !String String { F ( __u m p `a variant literal of other than its payload's count` ) } } {}
        : ~ i pv 0
        : i nvs ( vec_len [i] vs )
        ? == nvs 0 { = pv ( __lit_temp t ) } {
            = pv ( vec_at [i] vs - nvs 1 )
            : ~ i z - nvs 2
            ~ >= z 0 {
                : i y ( __fresh t )
                ( __pre_add pre y ( string_data ( __f2 `.pair % %` ( string_data ( __ns ( vec_at [i] vs z ) ) ) ( string_data ( __ns pv ) ) ) ) )
                = pv y
                = z - z 1
            }
        }
        // the sums from variant v outwards: S(q) = sum P(q) S(q+1), S(n-1) = P(n-1)
        : ( Vec String ) ss ( vec_new [String] )
        = q 0
        ~ < q nv { ( vec_push [String] ss ( string_new ) ) = q + q 1 }
        ( vec_put [String] ss - nv 1 ( string_clone ( vec_at [String] ps - nv 1 ) ) )
        = q - nv 2
        ~ >= q 0 {
            ( vec_put [String] ss q ( __f2 `(.sum % %)` ( string_data ( vec_at [String] ps q ) ) ( string_data ( vec_at [String] ss + q 1 ) ) ) )
            = q - q 1
        }
        : ~ String rhs ( string_new )
        : ~ i cur pv
        : ~ i lo v
        ? < v - nv 1 {
            = rhs ( __f2 `.inl % %` ( string_data ( __ns cur ) ) ( string_data ( vec_at [String] ss + v 1 ) ) )
        } {
            = rhs ( __f2 `.inr % %` ( string_data ( vec_at [String] ps - v 1 ) ) ( string_data ( __ns cur ) ) )
            = lo - v 1
        }
        = q - lo 1
        ~ >= q 0 {
            : i y ( __fresh t )
            ( __pre_add pre y ( string_data rhs ) )
            = rhs ( __f2 `.inr % %` ( string_data ( vec_at [String] ps q ) ) ( string_data ( __ns y ) ) )
            = q - q 1
        }
        ? ( __sw ( string_data whole ) `(.mus ` ) {
            : i y ( __fresh t )
            ( __pre_add pre y ( string_data rhs ) )
            = rhs ( __f2 `.fold % %` ( string_data ( __ns y ) ) ( string_data whole ) )
        } {}
        ^ @ !String String { T rhs }
    } {}
    // (AGORA-1317) a payload of an enum whose variants carry numbers alone
    // (__plain_enum), a variant's own: a number the model does not track
    // (not in the values mode: its value)
    ? & & ( __eq k `payload` ) ( __vref w1 ) >= ( __plain_enum m ( __vtyd m p ( __pint_from w1 1 ) `` ) ) 0 {
        : i pk ( __plain_enum m ( __vtyd m p ( __pint_from w1 1 ) `` ) )
        : i v ( __dv_ix m pk ( __rw m t r off 2 ) )
        : i fj ( __pint_from ( __rw m t r off 3 ) 0 )
        ? | | | g_tl_vals < v 0 < fj 0 >= fj - ( __dv_b m pk v ) ( __dv_a m pk v ) { ^ @ !String String { F ( __u m p `a payload of no variant's value` ) } } {}
        ^ @ !String String { T ( string_from `.expr .any` ) }
    } {}
    ? & & ( __eq k `payload` ) ( __vref w1 ) >= ( __denum m ( __vtyd m p ( __pint_from w1 1 ) `` ) ) 0 {
        // (AGORA-1187) a data enum's payload, in the arm of its variant:
        // lent from the tag chain (`getl` of v_k, the last variant `getr` of
        // v(n-2)), a value of several through the pairs (`fst`, `snd`)
        : i cv ( __pint_from w1 1 )
        : i dk ( __denum m ( __vtyd m p cv `` ) )
        : i v ( __dv_ix m dk ( __rw m t r off 2 ) )
        // (a variant of no name of the enum: refused before its fields are
        // read)
        ? < v 0 { ^ @ !String String { F ( __u m p `a payload of no variant's value` ) } } {}
        : i fj ( __pint_from ( __rw m t r off 3 ) 0 )
        : i nv ( __dv_n m dk )
        : i nf - ( __dv_b m dk v ) ( __dv_a m dk v )
        ? | < fj 0 >= fj nf { ^ @ !String String { F ( __u m p `a payload of no variant's value` ) } } {}
        // the innermost open match of that variable
        : i nm ( vec_len [( Vec i )] . t mch )
        : ~ i e - nm 1
        ~ & >= e 0 != ( vec_at [i] ( vec_at [( Vec i )] . t mch e ) 0 ) cv { = e - e 1 }
        ? < e 0 { ^ @ !String String { F ( __u m p `a payload outside a match of its enum` ) } } {}
        : ( Vec i ) ch ( vec_at [( Vec i )] . t mch e )
        // (the arm being walked is variant v's: a payload of another
        // variant, or one read in the default arm, is refused; its
        // projection would panic in A2 where the program reads another
        // variant's bytes. C.Elab's `rhsPayload` asks the same)
        ? != ( vec_at [i] ch + + nv 1 * 3 ( vec_at [i] ch nv ) ) v {
            ^ @ !String String { F ( __u m p `a payload read outside its variant's arm` ) }
        } {}
        : i v0 \ ( __pvar m t w1 )
        // v_k: v0, then the chain's
        : i kk ? < v - nv 1 v - nv 2
        : i vk ? == kk 0 v0 ( vec_at [i] ch kk )
        : String base ( __f1 ? < v - nv 1 `.getl %` `.getr %` ( string_data ( __ns vk ) ) )
        ? == nf 1 { ^ @ !String String { T base } } {}
        ? ! has_pre { ^ @ !String String { F ( __u m p `a payload of several values where no binding may come before it` ) } } {}
        : ~ i x ( __fresh t )
        ( __pre_add pre x ( string_data base ) )
        : i nsnd ? == fj - nf 1 - fj 1 fj
        : ~ i z 0
        ~ < z nsnd {
            : i y ( __fresh t )
            ( __pre_add pre y ( string_data ( __f1 `.snd %` ( string_data ( __ns x ) ) ) ) )
            = x y
            = z + z 1
        }
        ^ @ !String String { T ( __f1 ? == fj - nf 1 `.snd %` `.fst %` ( string_data ( __ns x ) ) ) }
    } {}
    ? & ( __eq k `payload` ) & ( __eq ( __rw m t r off 2 ) `T` ) ( __eq ( __rw m t r off 3 ) `0` ) {
        : i x \ ( __pvar m t w1 )
        // (AGORA-1304) an owner the arm moves out whole (`: ( Vec u ) v ??
        // ( f ) { T x → x … }`, `@ ?R { T x }`), of an option or a result
        // held by a local binding: nurlc takes it out of its enum, A2's
        // match by value (`.taker`, the enum consumed on that path;
        // `__payload_taken`). Lent (`.getr`), its move was a copy of a
        // borrowed owner, which A2 refuses. (C.Elab's payloadTakenB.)
        ? & & ( __vref w1 ) >= ( __pint_from w1 1 ) ( __np m p ) & != dest ( __nil ) ( __payload_taken m p dest ) {
            ? ( __enum_lent m p ( __pint_from w1 1 ) 8 ) {
                ? ( __own_lent m t dest ) { ^ @ !String String { T ( __f1 `.getr %` ( string_data ( __ns x ) ) ) } } {}
                ^ @ !String String { F ( __u m p `a payload of an option a call lent, handed on as the function's own` ) }
            } {}
            ^ @ !String String { T ( __f1 `.taker %` ( string_data ( __ns x ) ) ) }
        } {}
        ? & & ( __vref w1 ) < ( __pint_from w1 1 ) ( __np m p ) & != dest ( __nil ) ( __join_lent m t dest ) {
            ^ @ !String String { F ( __u m p `a borrow given a value of its own on some paths` ) }
        } {}
        ^ @ !String String { T ( __f1 `.getr %` ( string_data ( __ns x ) ) ) }
    } {}
    ? & ( __eq k `payload` ) & ( __eq ( __rw m t r off 2 ) `F` ) ( __eq ( __rw m t r off 3 ) `0` ) {
        // a result's error, its first variant's payload, lent; or taken
        // out of a local binding's, as a `T` arm's is (`.takel`)
        ? & ( __vref w1 ) ( __is_result ( __vtyd m p ( __pint_from w1 1 ) `` ) ) {
            : i x \ ( __pvar m t w1 )
            ? & & >= ( __pint_from w1 1 ) ( __np m p ) != dest ( __nil ) ( __payload_taken m p dest ) {
                ? ( __enum_lent m p ( __pint_from w1 1 ) 8 ) {
                    ? ( __own_lent m t dest ) { ^ @ !String String { T ( __f1 `.getl %` ( string_data ( __ns x ) ) ) } } {}
                    ^ @ !String String { F ( __u m p `a payload of an option a call lent, handed on as the function's own` ) }
                } {}
                ^ @ !String String { T ( __f1 `.takel %` ( string_data ( __ns x ) ) ) }
            } {}
            ? & & ( __vref w1 ) < ( __pint_from w1 1 ) ( __np m p ) & != dest ( __nil ) ( __join_lent m t dest ) {
                ^ @ !String String { F ( __u m p `a borrow given a value of its own on some paths` ) }
            } {}
            ^ @ !String String { T ( __f1 `.getl %` ( string_data ( __ns x ) ) ) }
        } {}
        // (AGORA-1187) an option's `None` arm: no value, but nurlc binds its
        // `_` to the payload's slot, and the binding is named nowhere else
        // (no read, no drop): it is the `None` side, a number, lent
        // (`.getl`). (C.Elab's payloadNoneP.)
        ? & & ( __vref w1 ) != dest ( __nil ) & ( __opt_ty ( __vtyd m p ( __pint_from w1 1 ) `` ) ) ( __unnamed m p dest ) {
            : i x \ ( __pvar m t w1 )
            ^ @ !String String { T ( __f1 `.getl %` ( string_data ( __ns x ) ) ) }
        } {}
    } {}
    ? ( __eq k `none` ) {
        // a slot not yet given a value: a scalar's, or (AGORA-1257) an owner
        // declared before its value, `.undef` of its type (A2's
        // `StmtT.letu`, which asks the type to own, hold no view and no
        // destructor value: the checker refuses any other); the values
        // layer has no such binding yet
        ? != dest ( __nil ) {
            : String lt ? | ( __in . t slo dest ) ( __in . t slp dest ) \ ( __vlean m t dest ) \ ( __lean_ty m t ( __vtyd m p dest `i64` ) )
            ? ! ( __eq ( string_data lt ) `.int` ) {
                // (AGORA-1187) a join of raw text whose every arm is a
                // literal (__lit_join): a view of static text, in both
                // modes - nurlc's slot holds null until an arm stores its
                // literal's address, which no reader sees (the join is read
                // after its arms), so an empty static block stands for it
                // until an arm gives it its own, `Rhs.slit`
                // (and a join of views, __view_join: its arms copy a view in)
                ? & ( __in . t views dest ) | ( __lit_join m p dest ) ( __view_join m t dest ) { ^ @ !String String { T ( string_from `.slit []` ) } } {}
                ? | g_tl_vals ! ( __undef_ty ( string_data lt ) ) { ^ @ !String String { F ( __u m p `an owner bound before its value` ) } } {}
                // (raw text joined before its value otherwise: not an
                // owner's; C.Elab's `rhsNone` is the same rule)
                ? ( __eq ( __vtyd m p dest `` ) `i8*` ) { ^ @ !String String { F ( __u m p `raw text bound before its value` ) } } {}
                ^ @ !String String { T ( __f1 `.undef %` ( string_data lt ) ) }
            } {}
        } {}
        // (values: the join's declaration holds a 0 of its type until an arm
        // gives it its value, an `i64` 0 when it has none - a `void` join,
        // A2's `.int` above; it erases to the same `.any`)
        ? & g_tl_vals != dest ( __nil ) {
            : String vt ( __vity ( __vtyd m p dest `i64` ) )
            ^ @ !String String { T ( __f1 `.expr (.k % 0)` ? > ( string_len vt ) 0 ( string_data vt ) `⟨64, true⟩` ) }
        } {}
        ^ @ !String String { T ( string_from `.expr .any` ) }
    } {}
    ? & & ( __eq k `use` ) ( __eq w1 `c` ) & != dest ( __nil ) & ( __vhas m p dest ) ( __eq ( __vtyd m p dest `` ) `i8*` ) {
        // (the literal's bytes, which a values IR carries; a plain core IR
        // carries none. An `assign`'s operands count its target first: the
        // literal is its second, AGORA-1187)
        : i lix ? assign 1 0
        : String bs ( __vbytes_at m p ? < r 0 - -1 r r lix )
        ? & g_tl_vals == 0 ( string_len bs ) { ^ @ !String String { F ( __u m p `a literal whose bytes the values IR does not carry` ) } } {}
        // AGORA-1243: the `let` of an immutable binding, the literal's
        // static text, lent (`Rhs.slit`, AGORA-980: a block no frame owns
        // and no step frees), as nurlc binds the constant (__lit_view);
        // AGORA-1252: with its bytes, in both modes, where the IR has them
        // (AGORA-1187: and an arm's literal given to a join of literals,
        // __lit_join)
        ? & ( __in . t views dest ) | | ! assign ( __lit_join m p dest ) ( __view_join m t dest ) {
            ^ @ !String String { T ( __f1 `.slit %` ? == 0 ( string_len bs ) `[]` ( string_data bs ) ) }
        } {}
        // a literal: its own copy of the text (values, AGORA-1117: of its
        // bytes)
        ? g_tl_vals { ^ @ !String String { T ( __f1 `.text [.lit %]` ( string_data bs ) ) } } {}
        ^ @ !String String { T ( string_from `.new .int` ) }
    } {}
    ? ( __eq k `use` ) {
        // (AGORA-1187) a number read out of a slice (__slice_num_rhs); the
        // values mode has no read of a view's element, `.sat`: not
        // translated there
        : String nr ( __slice_num_rhs t w1 )
        ? > ( string_len nr ) 0 {
            ? & g_tl_vals ( __sw ( string_data nr ) `.sat` ) { ^ @ !String String { F ( __u m p `an element read of a slice parameter (values)` ) } } {}
            ^ @ !String String { T nr }
        } {}
        // (AGORA-1639) a global set at start: a share of its own
        : String gr ( __glob_rhs m t w1 )
        ? > ( string_len gr ) 0 { ^ @ !String String { T gr } } {}
    } {}
    ? & ( __eq k `use` ) ( __has w1 `/` ) {
        // a field's value: an integer is read through the pairs; an owning
        // one would move out of its struct, which A2 does only by `unpair`
        // (AGORA-1187: a nested place's too, its last field's type by
        // __vty_place; and the length of a field that is a slice of numbers,
        // the struct's own buffer, `__dtor_field_ty`: `.len` of the field
        // lent through the pairs)
        // (a field of its own named `length` is that field: the whole
        // place first)
        : !String String wtr ( __vty_place m t w1 )
        : b wfield ?? wtr { T _y → T F _ → F }
        : b islen & & ( __ew w1 `/length` ) has_pre ! wfield
        : String place ? islen ( __sl w1 0 -7 ) ( string_from w1 )
        : !String String ptr ( __vty_place m t ( string_data place ) )
        : String pty ?? ptr { T y → y F _ → ( string_new ) }
        // (AGORA-2252: and so is a struct of one number, or an enum of bare
        // variants; a struct of more is read and its copy's numbers are any,
        // which the values mode, that computes them, can not say)
        : ~ String plt ( string_new )
        ? & has_pre ! islen { ?? ( __lean_ty m t ( string_data pty ) ) { T y → { = plt y } F _ → {} } } {}
        ? & ! g_tl_vals ( __nums_prod ( string_data plt ) ) {
            : i x \ ( __field_temp m t w1 pre )
            ( __pre_add pre ( __fresh t ) ( string_data ( __f1 `.fst %` ( string_data ( __ns x ) ) ) ) )
            : i nx \ ( __any_nums m t ( string_data plt ) pre )
            ^ @ !String String { T ( __f1 `.var %` ( string_data ( __ns nx ) ) ) }
        } {}
        : b isint & ! islen | ( __int_ty ( string_data pty ) ) ( __eq ( string_data plt ) `.int` )
        : b isvec & & islen ( __has ( string_data place ) `/` ) ( __num_slice_ty m ( string_data pty ) )
        // (AGORA-2252) a name for an owner's field, `: ( Vec T ) l . b lines`:
        // nurlc's binding owns nothing, a borrow of the field lent through the
        // pairs
        ? & & & has_pre ! assign ! islen ( __field_name m t dest ( string_data pty ) ) {
            : i x0 \ ( __field_temp m t w1 pre )
            : i x ? ( __handed_deep m . t p dest ) ( __stepwise t pre x0 ) x0
            ^ @ !String String { T ( __f1 `.borrow %` ( string_data ( __ns x ) ) ) }
        } {}
        ? | ! | isint isvec ! has_pre { ^ @ !String String { F ( __u m p ( string_data ( __f1 `the field % moved or copied` w1 ) ) ) } } {}
        : i x \ ( __field_temp m t ( string_data place ) pre )
        ? isvec { ^ @ !String String { T ( __f1 `.expr (.len %)` ( string_data ( __ns x ) ) ) } } {}
        ^ @ !String String { T ( __f1 `.expr (.var %)` ( string_data ( __ns x ) ) ) }
    } {}
    // (AGORA-2201) a name with an owner beside it, read into a binding: a
    // borrow of it
    ? & & ! assign ( __eq k `use` ) & ( __vref w1 ) >= ( __own_var t ( __pint_from w1 1 ) ) 0 {
        ^ @ !String String { T ( __f1 `.borrow %` ( string_data ( __ns ( __var t ( __pint_from w1 1 ) ) ) ) ) }
    } {}
    ? ( __eq k `use` ) {
        : s op w1
        : ~ b scalar ( __eq op `c` )
        ? ! scalar {
            : String vt \ ( __vty_place m t op )
            = scalar ( __int_ty ( string_data vt ) )
        } {}
        // (AGORA-1644) a value of another type cast to a number (`# i x` of a
        // handle, of a text): its address, which A2 has nothing of
        ? & & & ! scalar ! g_tl_vals != dest ( __nil ) & ( __vhas m p dest ) ( __int_ty ( string_data ( __lstrip_pct ( __vtyd m p dest `` ) ) ) ) { ^ @ !String String { T ( string_from `.expr .any` ) } } {}
        ? ! scalar {
            : i y ( __pint_from op 1 )
            : i ky ( __vkind m p y )
            : i fy ( __vflags m p y )
            : i kd ( __vkind m p dest )
            : i fd ( __vflags m p dest )
            : b y_s ( __eq ( __vtyd m p y `` ) `i8*` )
            : b y_has ( __vhas m p y )
            // (A `: ~` binding of another binding or of a parameter is a
            // cursor, a borrow of it, MEMORY.md §2.3; a temporary's value
            // moves into its holder.)
            // (AGORA-1253: a cursor over a binding that holds a view is a
            // copy of the view, as a view's binding is: there is no buffer
            // of the binding's own to borrow)
            // (AGORA-1644) of a struct of numbers and views alone, a value of
            // its own: the views copied, and nothing of the source's changed by
            // a store into it; so is a name's value read into a temporary: the
            // name keeps its own
            ? & & & ! assign ! g_tl_vals has_pre & | == kd 2 & == kd 1 != 0 & fd 1 | == ky 0 == ky 1 {
                ?? ( __vlean m t y ) {
                    T vty → {
                        ? & ( __nums_views ( string_data vty ) ) ( __has ( string_data vty ) `.slice` ) {
                            ? ( __sw ( string_data vty ) `(.prod ` ) {
                                : i nx \ ( __view_copy m t ( string_data vty ) ( __var t y ) pre )
                                ^ @ !String String { T ( __f1 `.var %` ( string_data ( __ns nx ) ) ) }
                            } {}
                        } {}
                    }
                    F _ → {}
                }
            } {}
            // (AGORA-1644: one handed over for good is a move, __moved_on)
            ? & & & ! assign != dest ( __nil ) & & == kd 1 != 0 & fd 1 | == ky 0 == ky 1 & ! ( __in . t views y ) ! ( __moved_on m t dest y ) {
                ^ @ !String String { T ( __f1 `.borrow %` ( string_data ( __ns ( __var t y ) ) ) ) }
            } {}
            // (AGORA-1644) raw text a parameter lends, copied to a temporary or
            // a binding: another name of the caller's text, a borrow of it
            // (where the parameter is a view already, a copy of the view)
            ? & & & ! assign != dest ( __nil ) & y_s == ky 0 & & == 0 & fy 6 ! ( __in . t views y ) ! ( __in . t views dest ) {
                ^ @ !String String { T ( __f1 `.borrow %` ( string_data ( __ns ( __var t y ) ) ) ) }
            } {}
            // (AGORA-1103) an `inout` parameter has no drop flag to hand its
            // value over from: codegen binds a local to it as a lend (no
            // flag of its own) and frees the old value at the parameter's
            // next assignment. Bound by `:`, the local is a borrow of the
            // parameter, which A2 then keeps from being replaced while the
            // borrow lives; given by `=` to an owner, the owner is turned
            // into a lend, which A2's bindings are not.
            : b y_io & == ky 0 & != 0 & fy 2 == 0 & fy 4
            ? & & & ! assign != dest ( __nil ) == kd 1 y_io {
                ^ @ !String String { T ( __f1 `.borrow %` ( string_data ( __ns ( __var t y ) ) ) ) }
            } {}
            ? & & assign == kd 1 y_io {
                ^ @ !String String { F ( __u m p `an owner given an inout parameter's value` ) }
            } {}
            // (AGORA-1644) a struct of numbers alone given to one: numbers of
            // the target's own, after a read of the value, whoever holds it;
            // so is a name's value read into a temporary: the name keeps its own
            ? & & & | assign & & != dest ( __nil ) == kd 2 | == ky 0 == ky 1 ! g_tl_pair has_pre ! ( __in . t slo y ) {
                ?? ( __vlean m t y ) {
                    T yty → {
                        ? ( __nums_prod ( string_data yty ) ) {
                            ( __pre_add pre ( __fresh t ) ( string_data ( __f1 `.fst %` ( string_data ( __ns ( __var t y ) ) ) ) ) )
                            : i nx \ ( __any_nums m t ( string_data yty ) pre )
                            ^ @ !String String { T ( __f1 `.var %` ( string_data ( __ns nx ) ) ) }
                        } {}
                    }
                    F _ → {}
                }
            } {}
            ? & & assign == ky 0 & & == 0 & fy 6 ! & y_has y_s != kd 0 {
                // a borrowed parameter assigned to a local: an owner turned
                // into a lend, which A2's bindings are not
                ^ @ !String String { F ( __u m p `an owner given a borrowed parameter's value` ) }
            } {}
            // vt.get(y) == vt.get(dest)
            : b d_has ( __vhas m p dest )
            : b same_ty | & ! y_has ! d_has & & y_has d_has ( __eq ( __vtyd m p y `` ) ( __vtyd m p dest `` ) )
            ? & & & assign has_pre == ky 0 & & == 0 & fy 6 == kd 0 & & != 0 & fd 2 same_ty ! & y_has y_s {
                // a borrowed parameter assigned to an `inout` one: codegen
                // copies it, a read of the parameter and a fresh owner
                : String ty \ ( __lean_ty m t ( __vty m p y ) )
                ? ! ( __sw ( string_data ty ) `(.vec ` ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a copy of a % parameter` ( __vty m p y ) ) ) ) } } {}
                : i x ( __fresh t )
                ( __pre_add pre x ( string_data ( __f1 `.expr (.len %)` ( string_data ( __ns ( __var t y ) ) ) ) ) )
                ^ @ !String String { T ( __f1 `.new %` ( string_data ( __sl ( string_data ty ) 6 -1 ) ) ) }
            } {}
            // (AGORA-1187) a join of literals given another one's value: a
            // copy of a view of static text (__lit_join_d)
            ? & & & assign y_s != dest ( __nil ) & ( __lit_join m p dest ) ( __lit_join m p y ) {
                ^ @ !String String { T ( __f1 `.var %` ( string_data ( __ns ( __var t y ) ) ) ) }
            } {}
            // (AGORA-1187) a join of views given a view's value: a copy of the
            // view (__view_join)
            ? & & & assign y_s != dest ( __nil ) & ( __view_join m t dest ) ( __in . t views y ) {
                ^ @ !String String { T ( __f1 `.var %` ( string_data ( __ns ( __var t y ) ) ) ) }
            } {}
            ? & assign & y_has y_s {
                // `= dst src` of raw text copies it, which a move would not be
                ^ @ !String String { F ( __u m p `raw text assigned from another binding` ) }
            } {}
            // (AGORA-1253) a view binding of an owner's raw text: a view of it
            ? & & & & ! assign != dest ( __nil ) y_s ( __in . t views dest ) ! ( __in . t views y ) {
                ^ @ !String String { T ( __f1 `.view %` ( string_data ( __ns ( __var t y ) ) ) ) }
            } {}
            ^ @ !String String { T ( __f1 `.var %` ( string_data ( __ns ( __var t y ) ) ) ) }
        } {}
        : String o \ ( __operand0 m t op )
        ^ @ !String String { T ( __f1 `.expr %` ( string_data o ) ) }
    } {}
    // (AGORA-1187) a variant of an enum whose variants carry only numbers
    // (`@ ClusterErr { ClSerialize }`): A2's `.int`, its tag no part of the
    // memory model (not translated in the values mode: its tag's value)
    // (AGORA-1317: …and its payload, numbers too, `@ Expr { Add a b }`:
    // each a constant or a variable of a number type, read by no path, so
    // the literal holds nothing the memory model tracks: __scalar_payload)
    ? & & & ( __eq k `agg` ) ! ( __eq w1 `-` ) != dest ( __nil ) ( __scalar_enum m ( __vty m p dest ) ) {
        : String st \ ( __lean_ty m t ( __vty m p dest ) )
        ? | | ! ( __eq ( string_data st ) `.int` ) ! ( __scalar_payload m t r off ) g_tl_vals {
            ^ @ !String String { F ( __u m p `a variant literal of an enum of numbers` ) }
        } {}
        ^ @ !String String { T ( string_from `.expr .any` ) }
    } {}
    : b agg_ & & ( __eq k `agg` ) ( __eq w1 `-` ) != dest ( __nil )
    ? agg_ {
        : i n ( __pcount ( __rw m t r off 2 ) )
        ? & == n 1 ( __is_dtor m ( __vty m p dest ) ) {
            // a destructor struct of one field: its field and the padding
            : s op ( __rw m t r off 3 )
            : ~ i v 0
            ? ( __eq op `c` ) { = v ( __lit_temp t ) } { = v \ ( __field_var m t op dest ) }
            : i lt ( __lit_temp t )
            ^ @ !String String { T ( __f2 `.pair % %` ( string_data ( __ns v ) ) ( string_data ( __ns lt ) ) ) }
        } {}
        ? == n 1 {
            // a struct of one field is its field's value
            : s op ( __rw m t r off 3 )
            // (AGORA-1101: a raw string field holds a view, as above)
            : i dfs1 ( __sfields m ( __vty m p dest ) )
            ? & >= dfs1 0 ( __eq ( __fty m dfs1 0 ) `i8*` ) {
                ? ( __eq op `c` ) { ^ @ !String String { F ( __u m p `a string literal held in a struct field` ) } } {}
                : i x1 \ ( __field_var m t op dest )
                : String xt1 \ ( __rd_ty m t op )
                ? ( __sw ( string_data xt1 ) `(.vec` ) {
                    ? ! ( __lit_text m t op ) { ^ @ !String String { F ( __u m p `owned text held in a struct field` ) } } {}
                    ^ @ !String String { T ( __f1 `.view %` ( string_data ( __ns x1 ) ) ) }
                } {}
                ^ @ !String String { T ( __f1 `.var %` ( string_data ( __ns x1 ) ) ) }
            } {}
            : ~ b sc ( __eq op `c` )
            ? ! sc { = sc \ ( __is_int m t op ) } {}
            ? sc {
                : String o \ ( __operand0 m t op )
                ^ @ !String String { T ( __f1 `.expr %` ( string_data o ) ) }
            } {}
            : i x \ ( __field_var m t op dest )
            ^ @ !String String { T ( __f1 `.var %` ( string_data ( __ns x ) ) ) }
        } {}
        // a struct literal: its fields nested in pairs to the right
        : ( Vec i ) vs ( vec_new [i] )
        : i nw ( __lnw m p r )
        // (AGORA-1101: a raw string field of a struct of the program's own
        // holds a view: of the text a view operand already is, or of owned
        // text through a `.view` of it; a string literal has no buffer A2
        // models)
        : i dfs ( __sfields m ( __vty m p dest ) )
        : ~ i j 0
        ~ & < j n < + + off 3 j nw {
            : s o ( __rw m t r off + 3 j )
            : b rawf & >= dfs 0 ( __eq ( __fty m dfs j ) `i8*` )
            ? & rawf ( __eq o `c` ) { ^ @ !String String { F ( __u m p `a string literal held in a struct field` ) } } {}
            ? ( __eq o `c` ) { ( vec_push [i] vs ( __lit_temp t ) ) } {
                // (AGORA-1677: a number another struct's field holds, read
                // out through its pairs)
                : i x ? & & has_pre ! rawf ( __num_place m t o ) \ ( __num_field m t o pre ) \ ( __field_var m t o dest )
                : ~ b viewit F
                ? rawf {
                    : String xt \ ( __rd_ty m t o )
                    = viewit ( __sw ( string_data xt ) `(.vec` )
                } {}
                // (…of owned text only where it is a literal's: a fresh string
                // stored there is handed to nothing, nurlc's EG_FRESHSTR)
                ? & viewit ! ( __lit_text m t o ) { ^ @ !String String { F ( __u m p `owned text held in a struct field` ) } } {}
                ? viewit {
                    : i y ( __fresh t )
                    ( __pre_add pre y ( string_data ( __f1 `.view %` ( string_data ( __ns x ) ) ) ) )
                    ( vec_push [i] vs y )
                } { ( vec_push [i] vs x ) }
            }
            = j + j 1
        }
        ? < n 2 { ^ @ !String String { F ( __u m p ( string_data ( __f1 `struct of % field(s)` ( string_data ( __ns n ) ) ) ) ) } } {}
        // (AGORA-1644) the last fields a literal leaves out are zero:
        // numbers of its own; any other left out is not translated
        ? >= dfs 0 {
            : i nf ( __nf m dfs )
            ~ < j nf {
                ? ! ( __int_ty ( __fty m dfs j ) ) { ^ @ !String String { F ( __u m p `a literal that leaves out a field that is no number` ) } } {}
                ( vec_push [i] vs ( __lit_temp t ) )
                = j + j 1
            }
        } {}
        : i nv ( vec_len [i] vs )
        : ~ i acc ( vec_at [i] vs - nv 1 )
        : ~ i q - nv 2
        ~ >= q 1 {
            : i x ( __fresh t )
            ( __pre_add pre x ( string_data ( __f2 `.pair % %` ( string_data ( __ns ( vec_at [i] vs q ) ) ) ( string_data ( __ns acc ) ) ) ) )
            = acc x
            = q - q 1
        }
        ^ @ !String String { T ( __f2 `.pair % %` ( string_data ( __ns ( vec_at [i] vs 0 ) ) ) ( string_data ( __ns acc ) ) ) }
    } {}
    ? ( __eq k `scalar` ) {
        : i n ( __pcount w1 )
        : i nw ( __lnw m p r )
        : ( Vec String ) ops ( vec_new [String] )
        : ~ i j 0
        ~ & < j n < + + off 2 j nw {
            : String o \ ( __operand m t ( __rw m t r off + 2 j ) has_pre pre )
            ( vec_push [String] ops o )
            = j + j 1
        }
        : ~ String e ( string_from `(.lit 0)` )
        : i no ( vec_len [String] ops )
        = j 0
        ~ < j no {
            = e ( __f2 `(.add % %)` ( string_data e ) ( string_data ( vec_at [String] ops j ) ) )
            = j + j 1
        }
        // AGORA-1030: the IR says which numbers a computation reads, not what
        // it computes: any number, its operands still read (`lt e 0` is 0)
        // (AGORA-1111: a values IR says what; the value layer's expression
        // erases to the same text)
        ? > ( __nvw m p r ) 0 {
            : s vop ( __vw m p r 0 )
            ? & & g_tl_vals == no 0 ( __eq vop `const` ) {
                : s cty ( __vw m p r 1 )
                : String it ( __vity cty )
                ? > ( string_len it ) 0 {
                    ^ @ !String String { T ( __f2 `.expr (.k % %)` ( string_data it ) ( string_data ( __vcanon ( __vw m p r 2 ) cty ) ) ) }
                } {}
            } {}
            : s w0 ? > no 0 ( __rw m t r off 2 ) ``
            : String oty ( __opnd_ity m t w0 )
            // (plain mode: a checked operator's panic point goes before the
            // statement whatever its operands are - a field's type unknown
            // here too; the values mode names it in the term itself)
            ? & ! g_tl_vals == no 2 {
                = g_tl_chk | | ( __eq vop `div` ) ( __eq vop `rem` ) | ( __eq vop `shl` ) ( __eq vop `shr` )
            } {}
            ? & == no 2 & > ( string_len oty ) 0 > ( nurl_str_len ( __vbin vop ) ) 0 {
                ? ! g_tl_vals {
                    ^ @ !String String { T ( __f1 `.expr (.add .any (.lt % (.lit 0)))` ( string_data e ) ) }
                } {}
                // (`.bin op t` reads both operands at `t`, the first one's
                // type: the IR binds an operand of another type through a
                // `conv` to the type the operator computes at, so one that
                // is not of it - or a computation whose stated type is not
                // its operands', but a comparison's `i1` - is no term of
                // what the binary computes, and is not translated)
                : String oty2 ( __opnd_ity m t ( __rw m t r off 3 ) )
                : b cmp_op | | | ( __eq vop `eq` ) ( __eq vop `ne` ) | ( __eq vop `lt` ) ( __eq vop `le` ) | ( __eq vop `gt` ) ( __eq vop `ge` )
                : String rity ( __vity ( __vw m p r 1 ) )
                // (an operand of no type known, an untracked `c`, is the
                // operand reader's to refuse or bound)
                ? & > ( string_len oty2 ) 0 | ! ( __eq ( string_data oty ) ( string_data oty2 ) ) & ! cmp_op ! ( __eq ( string_data oty ) ( string_data rity ) ) {
                    : s wa ( __rw m t r off 2 )
                    : s wb ( __rw m t r off 3 )
                    : String ta ( __vty_word m t wa )
                    : String tb ( __vty_word m t wb )
                    : String why ( __f6 `operands of another type than the operator's: % % of % (%) and % (%)` vop ( __vw m p r 1 ) wa ( string_data ta ) wb ( string_data tb ) )
                    ^ @ !String String { F ( __u m p ( string_data why ) ) }
                } {}
                ^ @ !String String { T ( __f4 `.expr (.bin % % % %)` ( __vbin vop ) ( string_data oty ) ( string_data ( vec_at [String] ops 0 ) ) ( string_data ( vec_at [String] ops 1 ) ) ) }
            } {}
            ? & & g_tl_vals == no 1 > ( string_len oty ) 0 {
                ? | ( __eq vop `not` ) ( __eq vop `bnot` ) {
                    ^ @ !String String { T ( __f2 `.expr (.un .bnot % %)` ( string_data oty ) ( string_data ( vec_at [String] ops 0 ) ) ) }
                } {}
                ? ( __eq vop `conv` ) {
                    : String to ( __vity ( __vw m p r 1 ) )
                    ? > ( string_len to ) 0 {
                        ^ @ !String String { T ( __f3 `.expr (.un (.conv %) % %)` ( string_data to ) ( string_data oty ) ( string_data ( vec_at [String] ops 0 ) ) ) }
                    } {}
                } {}
            } {}
        } {}
        ? == no 0 { ^ @ !String String { T ( string_from `.expr .any` ) } } {}
        ^ @ !String String { T ( __f1 `.expr (.add .any (.lt % (.lit 0)))` ( string_data e ) ) }
    } {}
    ^ @ !String String { F ( __u m p ( string_data ( __f1 `rvalue %` k ) ) ) }
}

// ── Copies nurlc makes into a value of the function's own ──────────────

// Is word `w` the id `k` as nurlc prints it (`let <k> …`; C.Elab's idW)?
@ __is_id s w i k → b { ^ ( __eq w ( string_data ( __ns k ) ) ) }

// …the variable `v<k>` (C.Elab's varW)?
@ __is_var s w i k → b { ^ ( __eq w ( string_data ( __f1 `v%` ( string_data ( __ns k ) ) ) ) ) }

// …a place under it, `v<k>/…` (C.Elab's placeW)?
@ __is_place_under s w i k → b { ^ ( __sw w ( string_data ( __f1 `v%/` ( string_data ( __ns k ) ) ) ) ) }

// Is word `w` a variable as nurlc prints it, `v<k>`: k, else -1.
@ __var_id s w → i {
    ? ! ( __vref w ) { ^ -1 } {}
    : i k ( __pint_from w 1 )
    ? ! ( __is_var w k ) { ^ -1 } {}
    ^ k
}

// …and a place, `v<k>` or `v<k>/…`: k, else -1.
@ __place_id s w → i {
    : i sl ( nurl_str_find w `/` )
    ? < sl 0 { ^ ( __var_id w ) } {}
    : String r ( __sl w 0 sl )
    ^ ( __var_id ( string_data r ) )
}

// Function p's tables (TlSt.ft_*), built in one pass over its lines and
// kept until another function asks: the costs of the questions below are
// then a lookup, not a pass a question. (A long function asked once a
// literal's operand was quadratic in its length: nurlc's own core IR.)
//   ft_src: the variable's one binding, as __bind_once reads it: the Z of
//     its only `let y use vZ`, -1 where it has no such one, more than one
//     `let`, a `foreach` that binds it or an `assign` that stores into it;
//   ft_ret: a literal temporary handed back as it is: `ret vT`, or an
//     operand of a literal that is (the least such set, C.Elab's aggRet);
//   ft_taken: a literal temporary that the statement after its `let`
//     (past `line`s) hands to a call (C.Elab's aggTaken).
@ __ft_build TlMod m inout TlSt t → v {
    : i p . t p
    ? == . t ft_p p { ^ } {}
    : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m p ) )
    : i nv ( vec_len [i] . fn vids )
    : ( Vec i ) lets ( vec_new [i] )
    : ( Vec i ) src ( vec_new [i] )
    : ( Vec b ) bad ( vec_new [b] )
    : ( Vec b ) ret ( vec_new [b] )
    : ( Vec b ) taken ( vec_new [b] )
    : ( Vec b ) tseen ( vec_new [b] )
    : ( Vec i ) lline ( vec_new [i] )
    : ( Vec b ) once ( vec_new [b] )
    : ( Vec i ) mv ( vec_new [i] )
    : ~ i k 0
    ~ < k nv { ( vec_push [i] lets 0 ) ( vec_push [i] src -1 ) ( vec_push [b] bad F ) ( vec_push [b] ret F ) ( vec_push [b] taken F ) ( vec_push [b] tseen F ) ( vec_push [i] lline -1 ) ( vec_push [b] once F ) = k + k 1 }
    : ( Vec i ) aggs ( vec_new [i] )
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m p l )
        ? > nw 1 {
            : s w0 ( __wd m p l 0 )
            : s w1 ( __wd m p l 1 )
            ? & ( __eq w0 `let` ) ( __isdig w1 ) {
                : i y ( __pint w1 )
                : i q ( core_var_pos fn y )
                ? & & & & & & > nw 2 < + l 2 nl ( __eq ( __wd m p l 2 ) `call` ) ( __is_id w1 y ) == ( __nw m p + l 1 ) 4 == ( __nw m p + l 2 ) 2 == ( __vkind m p y ) 2 {
                    // (AGORA-1190, C.Elab's mvOf: its value moved into a
                    // binding by the next statement, then dropped)
                    ? & & & & ( __eq ( __wd m p + l 1 0 ) `let` ) ( __eq ( __wd m p + l 1 2 ) `use` ) == ( __var_id ( __wd m p + l 1 3 ) ) y ( __eq ( __wd m p + l 2 0 ) `drop` ) ( __is_id ( __wd m p + l 2 1 ) y ) { ( vec_push [i] mv y ) } {}
                } {}
                ? & >= q 0 ( __is_id w1 y ) {
                    ( vec_put [i] lets q + ( vec_at [i] lets q ) 1 )
                    ? == ( vec_at [i] lets q ) 1 { ( vec_put [i] lline q l ) } {}
                    ? & & == nw 4 ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) { ( vec_put [i] src q ( __pint_from ( __wd m p l 3 ) 1 ) ) } { ( vec_put [i] src q -1 ) }
                } {}
                ? & > nw 2 ( __eq ( __wd m p l 2 ) `agg` ) {
                    ( vec_push [i] aggs l )
                    // (its first `let`: is the next statement a call it is
                    // an argument of?)
                    : i qa ( core_var_pos fn y )
                    ? & & >= qa 0 ( __is_id w1 y ) ! ( vec_at [b] tseen qa ) {
                        ( vec_put [b] tseen qa T )
                        ( vec_put [b] taken qa ( __taken_at m p l y ) )
                    } {}
                } {}
            } {}
            ? & ( __eq w0 `foreach` ) ( __isdig w1 ) {
                : i y ( __pint w1 )
                : i q ( core_var_pos fn y )
                ? & >= q 0 ( __is_id w1 y ) { ( vec_put [b] bad q T ) } {}
            } {}
            ? ( __eq w0 `assign` ) {
                : i y ( __place_id w1 )
                : i q ? < y 0 -1 ( core_var_pos fn y )
                ? >= q 0 { ( vec_put [b] bad q T ) } {}
            } {}
            ? & == nw 2 ( __eq w0 `ret` ) {
                : i y ( __var_id w1 )
                : i q ? < y 0 -1 ( core_var_pos fn y )
                ? >= q 0 { ( vec_put [b] ret q T ) } {}
            } {}
        } {}
        = l + l 1
    }
    // (handed back through the literals that are, to a fixed point)
    : ~ b changed T
    ~ changed {
        = changed F
        : ~ i a 0
        ~ < a ( vec_len [i] aggs ) {
            : i la ( vec_at [i] aggs a )
            : i qk ( core_var_pos fn ( __pint ( __wd m p la 1 ) ) )
            ? & >= qk 0 ( vec_at [b] ret qk ) {
                : i nw ( __nw m p la )
                : ~ i j 5
                ~ < j nw {
                    : i y ( __var_id ( __wd m p la j ) )
                    : i q ? < y 0 -1 ( core_var_pos fn y )
                    ? & >= q 0 ! ( vec_at [b] ret q ) { ( vec_put [b] ret q T ) = changed T } {}
                    = j + j 1
                }
            } {}
            = a + a 1
        }
    }
    = k 0
    ~ < k nv {
        ? | != ( vec_at [i] lets k ) 1 ( vec_at [b] bad k ) { ( vec_put [i] src k -1 ) } { ( vec_put [b] once k T ) }
        = k + k 1
    }
    = . t ft_p p
    = . t ft_src src
    = . t ft_ret ret
    = . t ft_taken taken
    = . t ft_lline lline
    = . t ft_once once
    = . t ft_mv mv
    = . t ft_mvn -1
}

// Is A2 variable `x` one of the temporaries a value only passes through (ft_mv)? (None of
// them is a cursor that `ren_k` renames: it is a call's temporary, dropped at once.)
@ __moved_through inout TlSt t i x → b {
    : i n ? . t has_vmap ( vec_len [i] . t vmap ) 0
    ? != . t ft_mvn n {
        : ( Vec i ) xs ( vec_new [i] )
        : ~ i j 0
        ~ < j ( vec_len [i] . t ft_mv ) { ( vec_push [i] xs ( __var t ( vec_at [i] . t ft_mv j ) ) ) = j + j 1 }
        ( sort_by [i] xs \ i a i b → i { ^ - a b } )
        = . t ft_mvx xs
        = . t ft_mvn n
    } {}
    ^ >= ( core_bsearch . t ft_mvx x ) 0
}

// (AGORA-1190, C.Elab's newS) A fresh value, right-hand side `rhs`
// (`.new el`; in the values mode its value, `.text [...]`), bound at A2
// variable `x` around `rest` - or, `x` a temporary the value only passes
// through (ft_mv) and `rest` its move into a binding Y, `(.letv Y (.var x)
// S)`, bound at Y: `(.letv Y (rhs) S)`. nurlc's codegen makes such a value
// in the binding's slot, and the temporary has none. Both modes bind it at
// Y: the values term erases to the certificate's (vp_erase).
@ __new_s TlMod m inout TlSt t i x s rhs s rest → String {
    ( __ft_build m t )
    : String xs ( __ns x )
    : b hit ( __moved_through t x )
    ? & hit ( __sw rest `(.letv ` ) {
        // (read in place: `rest` is the whole term after this binding)
        : ( Slice u ) r ( slice_of_str rest )
        : i n ( slice_len [u] r )
        : ~ i k 7
        : ~ b go T
        ~ go { ? < k n { : i c ( slice_byte r k ) ? & >= c 48 <= c 57 { = k + k 1 } { = go F } } { = go F } }
        : String mid ( __f1 ` (.var %) ` ( string_data xs ) )
        : ( Slice u ) ms ( slice_of_str ( string_data mid ) )
        : i mn ( slice_len [u] ms )
        ? & > k 7 <= + k mn n {
            : ~ b same T
            : ~ i q 0
            ~ & same < q mn { ? != ( slice_byte r + k q ) ( slice_byte ms q ) { = same F } {} = q + q 1 }
            ? same {
                : String o ( string_with_cap + + n ( nurl_str_len rhs ) 4 )
                ( string_push_window o r 0 k )
                ( string_push_str o ` (` )
                ( string_push_str o rhs )
                ( string_push_str o `) ` )
                ( string_push_window o r + k mn - - n k mn )
                ^ o
            } {}
        } {}
    } {}
    ^ ( __f3 `(.letv % (%) %)` ( string_data xs ) rhs rest )
}

// A `: ~` cursor given a value of its own (AGORA-1009): `assign vY use vT`
// (statement sr), T a temporary, Y a cursor of a `Vec` or a `String`
// bound once, `let Y use vZ` (Z a parameter or a mutable binding), in the
// same list as this `assign` and before it, and given no other value: no
// other `assign` or `foreach` names it, no closure literal captures it.
// From the `assign` on, nurlc's Y owns what it was given and lends what it
// was over no more: the rest of the list reads a fresh A2 variable, bound
// to the value (a SPLIT frame), where A2's `assign` of an owner to a borrow
// has no rule. T, or -1 where it is no such `assign`. (C.Elab's splitOK.)
@ __split_ok TlMod m inout TlSt t i sr → i {
    : i p . t p
    ? != ( __lnw m p sr ) 4 { ^ -1 } {}
    ? ! & ( __eq ( __lw m p sr 2 ) `use` ) ( __vref ( __lw m p sr 3 ) ) { ^ -1 } {}
    : i y ( __var_id ( __lw m p sr 1 ) )
    ? < y 0 { ^ -1 } {}
    : i tv ( __pint_from ( __lw m p sr 3 ) 1 )
    ? != ( __vkind m p tv ) 2 { ^ -1 } {}
    ? | != ( __vkind m p y ) 1 == 0 & ( __vflags m p y ) 1 { ^ -1 } {}
    : s irty ( __vtyd m p y `` )
    ? ! | ( __sw irty `%Vec__` ) ( __eq irty `%String` ) { ^ -1 } {}
    : i nl ( __nl m p )
    : ~ i lk -1
    : ~ i la -1
    : ~ i l ( __next_line m p y 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? > nw 1 {
            : s w0 ( __wd m p l 0 )
            : s w1 ( __wd m p l 1 )
            ? & ( __eq w0 `let` ) ( __is_id w1 y ) {
                ? >= lk 0 { ^ -1 } {}
                ? ! & & == nw 4 ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) { ^ -1 } {}
                : i z ( __pint_from ( __wd m p l 3 ) 1 )
                : i kz ( __vkind m p z )
                // (a parameter the function does not take, or a mutable
                // binding: C.Elab's paramOrCursor; AGORA-1054: or, in a
                // closure's code, a capture, which it reads as it reads a
                // parameter it does not take: given a value of its own, the
                // cursor leaves the capture as it was)
                ? ! | | & == kz 0 == 0 & ( __vflags m p z ) 4 & == kz 1 != 0 & ( __vflags m p z ) 1 & . t closure == kz 3 { ^ -1 } {}
                = lk l
            } {}
            ? & ( __eq w0 `foreach` ) ( __is_id w1 y ) { ^ -1 } {}
            ? & ( __eq w0 `assign` ) >= ( __place_id w1 ) 0 {
                ? == ( __place_id w1 ) y {
                    ? | >= la 0 ! ( __is_var w1 y ) { ^ -1 } {}
                    = la l
                } {}
            } {}
            ? & > nw 2 ( __eq ( __wd m p l 2 ) `closure` ) {
                : ~ i j 3
                ~ < j nw {
                    ? ( __is_var ( __wd m p l j ) y ) { ^ -1 } {}
                    = j + j 1
                }
            } {}
        } {}
        = l ( __next_line m p y + l 1 )
    }
    : i rr ? < sr 0 - -1 sr sr
    ? | | < lk 0 != la rr >= lk la { ^ -1 } {}
    // (in the same list: between them every block opened is closed, and
    // none around the `let` ends)
    : ~ i depth 0
    = l + lk 1
    ~ < l la {
        : s w ( __wd m p l 0 )
        ? ( __opener w ) { = depth + depth 1 } {
            ? | | | ( __eq w `end` ) ( __eq w `else` ) ( __eq w `arm` ) ( __eq w `loopcond` ) {
                ? == depth 0 { ^ -1 } {}
                ? ( __eq w `end` ) { = depth - depth 1 } {}
            } {}
        }
        = l + l 1
    }
    ? != depth 0 { ^ -1 } {}
    ^ tv
}

// (AGORA-2102) Is `assign vY use vT` (statement sr) an owner given to a borrow:
// T a temporary or a binding with a drop flag of its own (4096), Y a `: ~`
// cursor that `__rhs` binds to a borrow (`let Y use vZ`, Z a parameter or a
// binding, no view, not handed over for good, __moved_on), of a type that is no
// number and no struct of numbers and views alone? (C.Elab's
// borrowGivenOwnerB.)
@ __borrow_given_owner TlMod m inout TlSt t i sr i y → b {
    : i p . t p
    ? != ( __lnw m p sr ) 4 { ^ F } {}
    ? ! & ( __eq ( __lw m p sr 2 ) `use` ) ( __vref ( __lw m p sr 3 ) ) { ^ F } {}
    ? | != ( __vkind m p y ) 1 == 0 & ( __vflags m p y ) 1 { ^ F } {}
    : i tv ( __pint_from ( __lw m p sr 3 ) 1 )
    ? ! | == ( __vkind m p tv ) 2 & == ( __vkind m p tv ) 1 != 0 & ( __vflags_raw m p tv ) 4096 { ^ F } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p y 0 )
    ~ < l nl {
        ? & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __is_id ( __wd m p l 1 ) y ) {
            ? ! & ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) { ^ F } {}
            : i z ( __pint_from ( __wd m p l 3 ) 1 )
            : i kz ( __vkind m p z )
            ? | ! | == kz 0 == kz 1 | ( __in . t views z ) ( __moved_on m t y z ) { ^ F } {}
            ^ ?? ( __vlean m t z ) {
                T ty → ! | ( __eq ( string_data ty ) `.int` ) ( __nums_views ( string_data ty ) )
                F _ → F
            }
        } {}
        = l ( __next_line m p y + l 1 )
    }
    ^ F
}

// (AGORA-2201) The A2 variable of the owner beside name `k`, -1 where it has
// none (__own_names).
@ __own_var TlSt t i k → i {
    : ~ i j 0
    ~ < j ( vec_len [i] . t ow_k ) {
        ? == ( vec_at [i] . t ow_k j ) k { ^ ( vec_at [i] . t ow_v j ) } {}
        = j + j 1
    }
    ^ -1
}

// (AGORA-2233) Is the owner beside `k` one that an earlier name binds? (The
// name comes ahead of the joins that share its owner.)
@ __own_shared TlSt t i k → b {
    : ~ i j 0
    ~ < j ( vec_len [i] . t ow_k ) {
        ? == ( vec_at [i] . t ow_v j ) ( __own_var t k ) { ^ != ( vec_at [i] . t ow_k j ) k } {}
        = j + j 1
    }
    ^ F
}

// (AGORA-2233) The owner of what `k` hands on: the one beside `k`, or beside
// the join that `k` is bound to (`: String r ?? … `); -1 without one. (C.Elab's
// ownHand.)
@ __own_hand TlMod m TlSt t i k → i {
    ? == ( vec_len [i] . t ow_k ) 0 { ^ -1 } {}
    : i o ( __own_var t k )
    ? >= o 0 { ^ o } {}
    : i p . t p
    : i l ( __let_line m p k )
    ? | < l 0 ! & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) { ^ -1 } {}
    : i x ( __pint_from ( __wd m p l 3 ) 1 )
    ^ ? == ( __vkind m p x ) 2 ( __own_var t x ) -1
}

// (AGORA-2233) What nurlc hands over for a name `k` with an owner `o` beside
// it, given to `to`: the owner's value where the name's drop flag is up, a copy
// of what the name borrows where it is down. Which of the two a run takes the
// term leaves open (`.any`): after either the name is a borrow of nothing.
// (C.Elab's ownHandS.)
@ __own_hand_st TlMod m inout TlSt t i k i o i to → !String String {
    ? g_tl_vals { ^ @ !String String { F ( __u m . t p `an owner bound before its value` ) } } {}
    : String ty \ ( __vlean m t k )
    : i d ( __fresh t )
    : String put ( __f2 `(.assign % (.var %))` ( string_data ( __ns to ) ) ( string_data ( __ns d ) ) )
    : String cp \ ( __deep_copy m t d ( __var t k ) ( string_data ty ) ( string_data put ) )
    ^ @ !String String { T ( __f3 `(.ite .any (.assign % (.var %)) %)` ( string_data ( __ns to ) ) ( string_data ( __ns o ) ) ( string_data cp ) ) }
}

// …as the operand of the statement that takes it, bound around it (t.cpv).
@ __own_hand_var TlMod m inout TlSt t i k i o → !i String {
    : i h ( __fresh t )
    : String st \ ( __own_hand_st m t k o h )
    : String ty \ ( __vlean m t k )
    ( __cp_add t h ( __f1 `.undef %` ( string_data ty ) ) st )
    ^ @ !i String { T h }
}

// The line of variable `k`'s first `let` in function `p`, -1 without one.
@ __let_line TlMod m i p i k → i {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & > ( __nw m p l ) 2 ( __eq ( __wd m p l 0 ) `let` ) ( __is_id ( __wd m p l 1 ) k ) { ^ l } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ -1
}

// (AGORA-2201) What `assign vX use vZ` gives a name that holds a borrow on
// some paths and a value of its own on others: 0 a borrow (a parameter only
// read, or a payload a match lends: of a parameter, of an option or a result
// a call lent, or read in place), 1 a value of the function's own (a
// temporary or a binding with a drop flag, 4096, made by a literal or by a
// call that lends nothing; a payload taken out of an enum of its own), -1
// neither is known. (C.Elab's ownGiven.)
@ __own_given TlMod m i p i z → i {
    : i kz ( __vkind m p z )
    ? == kz 0 { ^ ? == 0 & ( __vflags m p z ) 6 0 -1 } {}
    ? ! | == kz 1 == kz 2 { ^ -1 } {}
    : i l ( __let_line m p z )
    ? < l 0 { ^ -1 } {}
    : s h ( __wd m p l 2 )
    ? ( __eq h `payload` ) {
        ? | != ( __nw m p l ) 6 ! ( __vref ( __wd m p l 3 ) ) { ^ -1 } {}
        : i o ( __pint_from ( __wd m p l 3 ) 1 )
        : s vn ( __wd m p l 4 )
        ? ! & ( __eq ( __wd m p l 5 ) `0` ) | ( __eq vn `T` ) & ( __eq vn `F` ) ( __is_result ( __vtyd m p o `` ) ) { ^ -1 } {}
        ? | < o ( __np m p ) ! ( __payload_taken m p z ) { ^ 0 } {}
        ^ ? ( __enum_lent m p o 8 ) 0 1
    } {}
    ? ! | == kz 2 != 0 & ( __vflags_raw m p z ) 4096 { ^ -1 } {}
    ? ( __eq h `agg` ) { ^ 1 } {}
    ? & ( __eq h `call` ) > ( __nw m p l ) 3 {
        : s f ( __wd m p l 3 )
        ^ ? | ( __call_lends m f ) ( __eq ( __sval m f `retdyn` `` ) `1` ) -1 1
    } {}
    // (a binding of a temporary such a call made)
    ? & & & == kz 1 ( __eq h `use` ) ( __vref ( __wd m p l 3 ) ) == ( __vkind m p ( __pint_from ( __wd m p l 3 ) 1 ) ) 2 {
        ^ ? == ( __own_given m p ( __pint_from ( __wd m p l 3 ) 1 ) ) 1 1 -1
    } {}
    ^ -1
}

// (AGORA-2201) Is `z` a borrow given to a name with an owner beside it?
// (C.Elab's ownLent.)
@ __own_lent TlMod m TlSt t i z → b {
    ? == ( vec_len [i] . t ow_k ) 0 { ^ F } {}
    // (a join given to a name whose owner it shares: a borrow of it)
    ? >= ( __own_var t z ) 0 { ^ T } {}
    : i p . t p
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p z 0 )
    ~ < l nl {
        ? & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `assign` ) & ( __eq ( __wd m p l 2 ) `use` ) ( __is_var ( __wd m p l 3 ) z ) {
            ? & ( __vref ( __wd m p l 1 ) ) >= ( __own_var t ( __pint_from ( __wd m p l 1 ) 1 ) ) 0 { ^ == ( __own_given m p z ) 0 } {}
        } {}
        = l ( __next_line m p z + l 1 )
    }
    ^ F
}

// (AGORA-2233) Is name `x` of function `p` given and handed on no more after
// line `l`, in no loop that its binding is not in: does every later line that
// names it drop it, or (`read`) lend it to a call or hand it back? (C.Elab's
// ownDoneB.)
@ __own_done TlMod m i p i x i l b read → b {
    ? ( __loop_since m p ( __let_line m p x ) l ) { ^ F } {}
    : i nl ( __nl m p )
    : ~ i a ( __next_line m p x + l 1 )
    ~ < a nl {
        : i nw ( __nw m p a )
        : s w ? > nw 0 ( __wd m p a 0 ) ``
        ? ! | ( __eq w `drop` ) & read | & == nw 2 | ( __eq w `ret` ) ( __eq w `retnx` ) >= ( __args_of m p x 0 a ) 1 { ^ F } {}
        = a ( __next_line m p x + a 1 )
    }
    ^ T
}

// (AGORA-2233) Does line `l` of function `p` hand variable `x` on, whole and
// once, to an owner: back to the caller, as an answer of the caller's own; to a
// parameter of the program's function that takes it over; into a `Vec`; into a
// literal that keeps no field as a lend (1024)? nurlc hands over the value where
// the name's drop flag is up, and a copy where it is down (`__nurl_cloneif`),
// and takes the flag down. (C.Elab's ownHandsB.)
@ __own_hands TlMod m TlSt t i x i l → b {
    : i p . t p
    : i nw ( __nw m p l )
    : s w0 ( __wd m p l 0 )
    ? == nw 2 { ^ & & . t res_own | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) ( __is_var ( __wd m p l 1 ) x ) } {}
    ? & & & == nw 6 ( __eq w0 `eval` ) ( __eq ( __wd m p l 1 ) `call` ) ( __sw ( __wd m p l 2 ) `vec_push__` ) {
        // (nurlc takes the name for a borrow of the element then, which may be
        // read on: the last line that names it)
        ^ & & ( __is_var ( __wd m p l 5 ) x ) != ( __root_id ( __wd m p l 4 ) ) x ( __own_done m p x l F )
    } {}
    ? & & >= nw 5 ( __eq w0 `let` ) ( __eq ( __wd m p l 2 ) `agg` ) {
        ^ & == 0 & ( __vflags m p ( __nid ( __wd m p l 1 ) ) ) 1024 ( __moves_whole m p x l )
    } {}
    : s f ? & > nw 3 ( __eq w0 `eval` ) ( __wd m p l 2 ) ? & > nw 4 ( __eq w0 `let` ) ( __wd m p l 3 ) ``
    ^ & >= ( __mget . m names f ) 0 == ( __args_of m p x 1 l ) 1
}

// (AGORA-2233) Is `z`, a payload of a parameter's option or result, given to a
// join of a type that owns, with no owner beside it? The join would own on some
// paths what it borrows on this one. (C.Elab's joinLentB.)
@ __join_lent TlMod m TlSt t i z → b {
    : i p . t p
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p z 0 )
    ~ < l nl {
        ? & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `assign` ) & ( __vref ( __wd m p l 1 ) ) & ( __eq ( __wd m p l 2 ) `use` ) ( __is_var ( __wd m p l 3 ) z ) {
            : i y ( __pint_from ( __wd m p l 1 ) 1 )
            : i ti ( core_ty_index . m ir ( __vtyd m p y `` ) )
            ? & & == ( __vkind m p y ) 2 >= ti 0 < ( __own_var t y ) 0 { ? ( __sw ( string_data . ( vec_at [CoreTy] . . m ir tys ti ) drops ) `1` ) { ^ T } {} } {}
        } {}
        = l ( __next_line m p z + l 1 )
    }
    ^ F
}

// (AGORA-2233) What may a call change through the `: ~` name `x` (__own_reads'
// `still`)? Nothing where a value given to it is a payload a match lends, or a
// join: the term's borrow of one has no such right. (C.Elab's ownStill.)
@ __own_still TlMod m i p i x → i {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p x 0 )
    ~ < l nl {
        ? & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `assign` ) & ( __is_var ( __wd m p l 1 ) x ) ( __vref ( __wd m p l 3 ) ) {
            : i z ( __pint_from ( __wd m p l 3 ) 1 )
            ? & != ( __vkind m p z ) 0 != ( __own_given m p z ) 1 { ^ 2 } {}
        } {}
        = l ( __next_line m p x + l 1 )
    }
    ^ 1
}

// (AGORA-2201) Is every line of the function that names `x` one that only
// reads it whole: its `drop`, a call that lends it (__args_of), its own
// `let`, a join of no value (`void`), where `top` a value given to it, and a
// binding of it (`let k use vX`, `: `) that is only read so in its turn?
// (AGORA-2233) Or, where `hand`, one that hands it on whole (__own_hands), and
// a join given to the name `to`, whose owner it shares (-1: to none). The
// binding of a join is its name, and may be handed on. `still`: may a call it
// is lent to change what it holds (__line_changes): 1 a buffer changer may; 2 none
// (__own_still). (C.Elab's ownReads.)
@ __own_reads TlMod m TlSt t i x b top b hand i to i still → b {
    : i p . t p
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p x 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        : s w0 ? > nw 0 ( __wd m p l 0 ) ``
        : b own & > nw 1 | & ( __eq w0 `let` ) ( __is_id ( __wd m p l 1 ) x ) | & ( __eq w0 `drop` ) == ( __nid ( __wd m p l 1 ) ) x & & top ( __eq w0 `assign` ) ( __is_var ( __wd m p l 1 ) x )
        // (a join of no value takes nothing)
        : b asg & & == nw 4 ( __eq w0 `assign` ) ( __vref ( __wd m p l 1 ) )
        : b nothing & asg ( __eq ( __vtyd m p ( __pint_from ( __wd m p l 1 ) 1 ) `` ) `void` )
        : b given & & & asg >= to 0 ( __is_var ( __wd m p l 1 ) to ) & ( __eq ( __wd m p l 2 ) `use` ) ( __is_var ( __wd m p l 3 ) x )
        : ~ b hit F
        : ~ i j ? own 2 1
        ~ < j nw {
            ? == ( __root_id ( __wd m p l j ) ) x { = hit T } {}
            = j + j 1
        }
        ? & & hit ! | nothing given ! & ! own | & >= ( __args_of m p x 0 l ) 1 <= + still ( __line_changes m p l x T ) 2 & hand ( __own_hands m t x l ) {
            ? ! & & & top == nw 4 ( __eq w0 `let` ) & ( __eq ( __wd m p l 2 ) `use` ) ( __is_var ( __wd m p l 3 ) x ) { ^ F } {}
            // (a second name of a `: ~` one: nurlc gives it the value, and the
            // name is a borrow of it, good after the next value comes)
            ? & == ( __vkind m p x ) 1 ! ( __own_done m p x l T ) { ^ F } {}
            : i k ( __nid ( __wd m p l 1 ) )
            ? ! & & == ( __vkind m p k ) 1 == 0 & ( __vflags m p k ) 1 ( __own_reads m t k F == ( __vkind m p x ) 2 -1 still ) { ^ F } {}
        } {}
        = l ( __next_line m p x + l 1 )
    }
    ^ T
}

// (AGORA-2201) Is every value given to `x`, bound at line `ll`, a variable of
// its type that is a borrow or a value of the function's own (__own_given)?
// (AGORA-2233) Or a join of such values that is given to `x` and named nowhere
// else, which shares the owner beside `x` and goes into `grp`. (`d`: how deep
// joins are followed.) -1: no; 1: yes, and one of the values is the reason for
// an owner, a payload a call lent or, for a cursor (`cur`: a borrow from its
// binding on), a value of the function's own; 0: yes, and none is. (C.Elab's
// ownAsg.)
@ __own_asg TlMod m inout TlSt t i x i ll b cur i d inout ( Vec i ) grp → i {
    : i p . t p
    : s ty ( __vtyd m p x `` )
    // (up to where the block of the binding itself ends: nothing gives after it)
    : i end ( __block_end m p ll )
    : ~ i why 0
    : ~ i l ( __next_line m p x + ll 1 )
    ~ < l end {
        : i nw ( __nw m p l )
        : s w ? > nw 0 ( __wd m p l 0 ) ``
        ? & & > nw 1 ( __eq w `assign` ) == ( __root_id ( __wd m p l 1 ) ) x {
            ? ! & & & == nw 4 ( __is_var ( __wd m p l 1 ) x ) ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) { ^ -1 } {}
            ? >= ( __split_ok m t l ) 0 { ^ -1 } {}
            : i z ( __pint_from ( __wd m p l 3 ) 1 )
            ? ! ( __eq ( __vtyd m p z `` ) ty ) { ^ -1 } {}
            : i g ( __own_given m p z )
            : i lz ( __let_line m p z )
            ? < g 0 {
                ? | | | <= d 0 < lz ll ! & == ( __vkind m p z ) 2 & == ( __nw m p lz ) 3 ( __eq ( __wd m p lz 2 ) `none` ) ! ( __own_reads m t z T F x 2 ) { ^ -1 } {}
                : i gz ( __own_asg m t z lz cur - d 1 grp )
                ? < gz 0 { ^ -1 } {}
                ? == gz 1 { = why 1 } {}
                ( vec_push [i] grp z )
            } {
                ? cur { ? == g 1 { = why 1 } {} } {
                    ? & & == g 0 >= lz 0 & ( __eq ( __wd m p lz 2 ) `payload` ) ( __payload_taken m p z ) { = why 1 } {}
                }
            }
        } {}
        = l ( __next_line m p x + l 1 )
    }
    ^ why
}

// (AGORA-2201) The names of the function that hold a borrow on some paths and
// a value of their own on others, or lent payloads alone: a join (`: String r
// ?? ( get k ) { T x → x F → ( string_new ) }`), and a `: ~` cursor given a
// value of its own in a block (__borrow_given_owner). A binding of A2's is one
// or the other, so each has an owner beside it, bound fresh around it: a value
// of the function's own goes to the owner, and the name is a borrow always.
// Only a name that is read whole, or handed on whole (__own_reads): one changed
// has no term. A join given to such a name shares its owner (AGORA-2233: `??
// ( get v ) { T x → x F → ?? ( get w ) { … } }`), which outlives both. The owners
// take the numbers before the function's first temporary (__made_let wants its
// own one after another).
// Not in a closure's code, where the function answers through an owner cell,
// or in the values mode. (C.Elab's ownNames.)
@ __own_names TlMod m inout TlSt t → v {
    ? | | . t closure . t dcell g_tl_vals { ^ } {}
    : i p . t p
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m p l )
        ? & & >= nw 3 ( __eq ( __wd m p l 0 ) `let` ) | & == nw 3 ( __eq ( __wd m p l 2 ) `none` ) & == nw 4 ( __eq ( __wd m p l 2 ) `use` ) {
            : i x ( __nid ( __wd m p l 1 ) )
            : b cur == nw 4
            : b cand & >= x 0 ? cur & == ( __vkind m p x ) 1 != 0 & ( __vflags m p x ) 1 == ( __vkind m p x ) 2
            // (raw text has joins of its own, __lit_join, __view_join)
            ? & & cand ! | ( __int_ty ( __vtyd m p x `` ) ) ( __eq ( __vtyd m p x `` ) `i8*` ) == ( __let_line m p x ) l {
                : ~ b ok ! cur
                ? cur {
                    : ~ i a ( __next_line m p x + l 1 )
                    ~ & ! ok < a nl {
                        ? & & == ( __nw m p a ) 4 ( __eq ( __wd m p a 0 ) `assign` ) ( __is_var ( __wd m p a 1 ) x ) {
                            ? ( __borrow_given_owner m t a x ) { = ok T } {}
                        } {}
                        = a ( __next_line m p x + a 1 )
                    }
                } {}
                : ~ ( Vec i ) grp ( vec_new [i] )
                ? & & ok == ( __own_asg m t x l cur 8 grp ) 1 ( __own_reads m t x T T -1 ? cur ( __own_still m p x ) 2 ) {
                    : String ty ( __lean_ty_try m t ( __vtyd m p x `` ) )
                    : i n ? | == ( string_len ty ) 0 | ( __eq ( string_data ty ) `.int` ) ( __nums_views ( string_data ty ) ) -1 ( __made_n ( string_data ty ) )
                    ? >= n 0 {
                        ( vec_push [i] . t ow_k x )
                        ( vec_push [i] . t ow_v . t next )
                        : ~ i q 0
                        ~ < q ( vec_len [i] grp ) {
                            ( vec_push [i] . t ow_k ( vec_at [i] grp q ) )
                            ( vec_push [i] . t ow_v . t next )
                            = q + q 1
                        }
                        = . t next + + . t next n 1
                    } {}
                } {}
            } {}
        } {}
        = l + l 1
    }
}

// The variable a `: ~` cursor `y` is bound from: `y`'s only `let`, `let y
// use vZ`, where no `foreach` binds `y` and no `assign` stores into it (a
// cursor never given another value), and Z a parameter or a mutable
// binding. -1 else. (C.Elab's bindOnce.)
@ __bind_once TlMod m inout TlSt t i y → i {
    ( __ft_build m t )
    : i p . t p
    : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m p ) )
    : i q ( core_var_pos fn y )
    ? < q 0 { ^ -1 } {}
    : i z ( vec_at [i] . t ft_src q )
    ? < z 0 { ^ -1 } {}
    : i kz ( __vkind m p z )
    ? ! | == kz 0 & == kz 1 != 0 & ( __vflags m p z ) 1 { ^ -1 } {}
    ^ z
}

// The parameter variable `y` names in function `p`: `y` itself if it is
// a parameter the function does not take (no `sink`, declared or the
// walk's), or the parameter a `: ~` cursor of it is over (__bind_once: a
// cursor of a cursor too). -1 else. (C.Elab's curParam.)
@ __cur_param TlMod m inout TlSt t i y0 → i {
    : i p . t p
    : ~ i y y0
    : ~ i fuel 64
    ~ > fuel 0 {
        : i ky ( __vkind m p y )
        ? == ky 0 {
            ? != 0 & ( __vflags m p y ) 4 { ^ -1 } {}
            ^ y
        } {}
        // (a cursor over a parameter, in a function that has one)
        ? | | != ky 1 == 0 & ( __vflags m p y ) 1 == ( __np m p ) 0 { ^ -1 } {}
        : i z ( __bind_once m t y )
        ? < z 0 { ^ -1 } {}
        = y z
        = fuel - fuel 1
    }
    ^ -1
}

// Is the literal bound to temporary `tv` handed back as it is — `ret vT`,
// or an operand of a literal that is (nurlc's agg_returned/agg_nested,
// whose fields are lent to the caller, not copied)? (C.Elab's aggRet;
// __ft_build's table.)
@ __agg_ret TlMod m inout TlSt t i tv → b {
    ( __ft_build m t )
    : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m . t p ) )
    : i q ( core_var_pos fn tv )
    ? < q 0 { ^ F } {}
    ^ ( vec_at [b] . t ft_ret q )
}

// Is the literal bound to temporary `tv` an argument of the call the
// statement after it makes (`let tv agg …`, then `eval call f n … vT …` or
// `let x call f n … vT …`, `line`s between)? (C.Elab's aggTaken;
// __ft_build's table, from __taken_at at the literal's first `let`.)
@ __agg_taken_by_call TlMod m inout TlSt t i tv → b {
    ( __ft_build m t )
    : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m . t p ) )
    : i q ( core_var_pos fn tv )
    ? < q 0 { ^ F } {}
    ^ ( vec_at [b] . t ft_taken q )
}

// The statement after line l (past `line`s): a call with `vT` among its
// arguments?
@ __taken_at TlMod m i p i l i tv → b {
    : i nl ( __nl m p )
    : ~ i q + l 1
    ~ & < q nl & > ( __nw m p q ) 0 ( __eq ( __wd m p q 0 ) `line` ) { = q + q 1 }
    ? >= q nl { ^ F } {}
    : i qw ( __nw m p q )
    : ~ i k -1
    ? & > qw 1 & ( __eq ( __wd m p q 0 ) `eval` ) ( __eq ( __wd m p q 1 ) `call` ) { = k 4 } {}
    ? & > qw 2 & ( __eq ( __wd m p q 0 ) `let` ) ( __eq ( __wd m p q 2 ) `call` ) { = k 5 } {}
    ? < k 0 { ^ F } {}
    ~ < k qw {
        ? ( __is_var ( __wd m p q k ) tv ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// ── A loop that changes its element: A2's withElem (AGORA-1009) ────────

// Is the call at line l one that changes its first operand's buffer (a
// push, a clear, a cut, a reserve, a shrink, a String grown)?
@ __changer s f → b {
    ^ | | | | | | | ( __sw f `vec_push__` ) ( __sw f `vec_clear__` ) ( __sw f `vec_truncate__` ) ( __sw f `vec_reserve__` ) ( __sw f `vec_shrink_to_fit__` ) ( __sw f `string_push` ) ( __sw f `vec_set__` ) ( __sw f `vec_put__` )
}

// Does program function `fi` (`f`) change what its parameter `j` is
// handed: a `sink` or `inout` one, declared or as its summary says
// (__mode's facts)?
@ __param_changes TlMod m i fi s f i j → b {
    ? != 0 & ( __vflags m fi j ) 6 { ^ T } {}
    ^ > ( string_len ( __summary_change m f j ) ) 0
}

// Does a call of `f` (program function `fi`, -1 for none) release what
// its argument `j` is handed, or take it over as a declared `sink`? A `~`
// loop's element handed so leaves its container: nurlc empties its slot
// (__fe_slot_now; the zero handle reads as an empty buffer) every time.
// Not a `sink` only the walk infers, nor a library push's value: there
// nurlc may hand the callee a copy and leave the element in its slot.
// (AGORA-1060)
@ __elem_sunk TlMod m i fi s f i j → b {
    ? & == j 0 | ( __eq f `string_free` ) ( __sw f `vec_free__` ) { ^ T } {}
    ? < fi 0 { ^ F } {}
    ^ != 0 & ( __vflags_raw m fi j ) 4
}

// Does the body ls[a+1 .. k-1] change the element `x` (or a `: ~` cursor
// bound over it in the body): its buffer changed by a library call, `x`
// handed to a program function, `x` released or taken over by a `sink`
// (__elem_sunk), or a loop over it whose body changes its own element?
@ __elem_changed TlMod m inout TlSt t ( Vec i ) ls i a i k i x i fuel → b {
    ? == fuel 0 { ^ F } {}
    : i p . t p
    : ( Vec i ) names ( vec_new [i] )
    ( vec_push [i] names x )
    : ~ i j + a 1
    ~ < j k {
        : i l ( vec_at [i] ls j )
        : i ll ? < l 0 - -1 l l
        : i nw ( __nw m p ll )
        ? & & == nw 4 ( __eq ( __wd m p ll 0 ) `let` ) ( __eq ( __wd m p ll 2 ) `use` ) {
            : i src ( __var_id ( __wd m p ll 3 ) )
            ? & >= src 0 ( __in names src ) {
                : i c ( __pint ( __wd m p ll 1 ) )
                ? & == ( __vkind m p c ) 1 != 0 & ( __vflags m p c ) 1 { ( vec_push [i] names c ) } {}
            } {}
        } {}
        : ~ i k0 -1
        ? & > nw 3 & ( __eq ( __wd m p ll 0 ) `eval` ) ( __eq ( __wd m p ll 1 ) `call` ) { = k0 2 } {}
        ? & > nw 4 & ( __eq ( __wd m p ll 0 ) `let` ) ( __eq ( __wd m p ll 2 ) `call` ) { = k0 3 } {}
        ? >= k0 0 {
            : s f ( __wd m p ll k0 )
            : i fi ( __mget . m names f )
            : ~ i q + k0 2
            ~ < q nw {
                : i v ( __var_id ( __wd m p ll q ) )
                ? & >= v 0 ( __in names v ) {
                    ? & == v x ( __elem_sunk m fi f - q + k0 2 ) { ^ T } {}
                    // (a program function changes what it is handed only
                    // where its parameter is `sink` or `inout`, declared or
                    // its summary's: one it only reads changes nothing)
                    ? & >= fi 0 ( __param_changes m fi f - q + k0 2 ) { ^ T } {}
                    ? & ( __changer f ) == q + k0 2 { ^ T } {}
                } {}
                = q + q 1
            }
        } {}
        ? & == nw 3 ( __eq ( __wd m p ll 0 ) `foreach` ) {
            : i ov ( __var_id ( __wd m p ll 2 ) )
            ? & >= ov 0 ( __in names ov ) {
                : i k2 ( __block_of m p ls + j 1 k )
                ? ( __elem_changed m t ls j k2 ( __pint ( __wd m p ll 1 ) ) - fuel 1 ) { ^ T } {}
            } {}
        } {}
        = j + j 1
    }
    ^ F
}

// Is variable `v` given no value in function p's body: no `assign` into
// it, whole or a place under it? (AGORA-1060)
@ __never_assigned TlMod m i p i v → b {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p v 0 )
    ~ < l nl {
        ? & > ( __nw m p l ) 1 ( __eq ( __wd m p l 0 ) `assign` ) {
            ? == ( __place_id ( __wd m p l 1 ) ) v { ^ F } {}
        } {}
        = l ( __next_line m p v + l 1 )
    }
    ^ T
}

// AGORA-1060: does the statement ls[j] consume the element `x`: release
// it or hand it to a declared `sink` (__elem_sunk), or run a loop over it
// that consumes its own element (ls[k]: the end of the enclosing body)?
// A scan that runs out of fuel (loops nested past it) answers yes: then
// the path check holds the element to what a release asks, and the loop
// ends its container, never the other way round.
@ __consumes_at TlMod m inout TlSt t ( Vec i ) ls i j i k i x i fuel → b {
    ? == fuel 0 { ^ T } {}
    : i p . t p
    : i l ( vec_at [i] ls j )
    : i nw ( __lnw m p l )
    : s w0 ( __lw m p l 0 )
    : ~ i k0 -1
    ? & > nw 3 & ( __eq w0 `eval` ) ( __eq ( __lw m p l 1 ) `call` ) { = k0 2 } {}
    ? & > nw 4 & ( __eq w0 `let` ) ( __eq ( __lw m p l 2 ) `call` ) { = k0 3 } {}
    ? >= k0 0 {
        : s f ( __lw m p l k0 )
        : i fi ( __mget . m names f )
        : ~ i q + k0 2
        ~ < q nw {
            ? & ( __is_var ( __lw m p l q ) x ) ( __elem_sunk m fi f - q + k0 2 ) { ^ T } {}
            = q + q 1
        }
    } {}
    ? & == nw 3 ( __eq w0 `foreach` ) {
        ? ( __is_var ( __lw m p l 2 ) x ) {
            : i k2 ( __block_of m p ls + j 1 k )
            ^ ( __elem_consumed m t ls j k2 ( __pint ( __lw m p l 1 ) ) - fuel 1 )
        } {}
    } {}
    ^ F
}

// AGORA-1060: does the body ls[a+1 .. k-1] consume its element `x`?
@ __elem_consumed TlMod m inout TlSt t ( Vec i ) ls i a i k i x i fuel → b {
    : ~ i j + a 1
    ~ < j k {
        ? ( __consumes_at m t ls j k x fuel ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

// AGORA-1060: is `x` named on a path that runs after ls[s], to the end of
// the round (ls[k])? A branch beside the one that holds ls[s] (an `else`,
// or another `arm`, at the lowest depth the walk has reached) runs instead
// of it, and is skipped.
@ __named_after TlMod m i p ( Vec i ) ls i s i k i x → b {
    : ~ i d 0
    : ~ i mn 0
    : ~ i q + s 1
    ~ < q k {
        : i l ( vec_at [i] ls q )
        : s w0 ( __lw m p l 0 )
        ? & & < mn 0 == d mn | ( __eq w0 `else` ) ( __eq w0 `arm` ) {
            = q ( __block_of m p ls + q 1 k )
        } {
            : i nw ( __lnw m p l )
            : ~ i z 0
            ~ < z nw {
                : s w ( __lw m p l z )
                ? | ( __is_var w x ) ( __is_place_under w x ) { ^ T } {}
                = z + z 1
            }
            ? ( __opener w0 ) { = d + d 1 } {
                ? ( __eq w0 `end` ) {
                    = d - d 1
                    ? < d mn { = mn d } {}
                } {}
            }
            = q + q 1
        }
    }
    ^ F
}

// AGORA-1060: where the body ls[a+1 .. k-1] consumes its element `x`,
// nothing on a path after it names `x`, and it is no statement of a loop
// inside the body (whose next round would). The element A2 is then given
// in its place (__we_refill) is seen by nothing but its container, which
// the loop takes over (FEW).
@ __consume_path_ok TlMod m inout TlSt t ( Vec i ) ls i a i k i x → b {
    : i p . t p
    : ( Vec b ) st ( vec_new [b] )
    : ~ i j + a 1
    ~ < j k {
        : s w0 ( __lw m p ( vec_at [i] ls j ) 0 )
        ? ( __consumes_at m t ls j k x 16 ) {
            : ~ i z 0
            ~ < z ( vec_len [b] st ) {
                ? ( vec_at [b] st z ) { ^ F } {}
                = z + z 1
            }
            : ~ i s j
            ? ( __eq w0 `foreach` ) { = s ( __block_of m p ls + j 1 k ) } {}
            ? ( __named_after m p ls s k x ) { ^ F } {}
        } {}
        ? ( __opener w0 ) { ( vec_push [b] st | ( __eq w0 `loop` ) ( __eq w0 `foreach` ) ) } {
            ? ( __eq w0 `end` ) { : ?b _p ( vec_pop [b] st ) } {}
        }
        = j + j 1
    }
    ^ T
}

// `foreach x v` (ls[a], its `end` ls[k]) as A2's withElem, each element
// handed over to the body and given back after it: where the body changes
// the element (__elem_changed), `v` is an owner of this function's (a
// local bound once from a value of its own, or an element an outer loop
// hands over so) that the body does not name, and the element is no
// number. The body may leave the loop (`break`, `continue`, `ret`): nurlc
// leaves the element in place, and A2's withElem gives it back on an exit
// through its frame (AGORA-1058: `Stmt.give`, `ExitAt.give`).
@ __we_ok TlMod m inout TlSt t ( Vec i ) ls i a i k i v i x → b {
    : i p . t p
    : i vk ( __vkind m p v )
    ? == vk 0 {
        // (AGORA-1060) a parameter the function takes over (`sink`,
        // declared or the walk's, not `inout`: A2's `.own`), given no
        // other value in the body
        : i vf ( __vflags m p v )
        ? | == 0 & vf 4 != 0 & vf 2 { ^ F } {}
        ? ! ( __never_assigned m p v ) { ^ F } {}
    } {
        ? != vk 1 { ^ F } {}
        ? ! ( __in . t we v ) {
            ? ! ( __fonce m t v ) { ^ F } {}
            : i lv ( __flline m t v )
            ? < lv 0 { ^ F } {}
            : s w2 ( __wd m p lv 2 )
            ? ( __eq w2 `use` ) {
                : i z ( __fsrc m t v )
                ? | < z 0 != ( __vkind m p z ) 2 { ^ F } {}
            } {
                ? ! | ( __eq w2 `call` ) ( __eq w2 `agg` ) { ^ F } {}
            }
        } {}
    }
    : s xty ( __vtyd m p x `` )
    ? ! | ( __sw xty `%Vec__` ) ( __eq xty `%String` ) { ^ F } {}
    : ~ i j + a 1
    ~ < j k {
        : i l ( vec_at [i] ls j )
        : i ll ? < l 0 - -1 l l
        : i nw ( __nw m p ll )
        : ~ i q 0
        ~ < q nw {
            : s w ( __wd m p ll q )
            ? | ( __is_var w v ) ( __is_place_under w v ) { ^ F } {}
            = q + q 1
        }
        = j + j 1
    }
    ? ! ( __elem_changed m t ls a k x 16 ) { ^ F } {}
    // (AGORA-1060: a body that consumes its element names it on no path
    // after that, __consume_path_ok)
    ? ( __elem_consumed m t ls a k x 16 ) { ^ ( __consume_path_ok m t ls a k x ) } {}
    ^ T
}

// ── A cursor over a local owner, stored by value (AGORA-1009) ─────────

// Variable k's place in function t.p's `vids` (-1: none), and its tables.
@ __fpos TlMod m inout TlSt t i k → i {
    : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m . t p ) )
    ^ ( core_var_pos fn k )
}

@ __fsrc TlMod m inout TlSt t i k → i {
    ( __ft_build m t )
    : i q ( __fpos m t k )
    ? < q 0 { ^ -1 } {}
    ^ ( vec_at [i] . t ft_src q )
}

@ __fonce TlMod m inout TlSt t i k → b {
    ( __ft_build m t )
    : i q ( __fpos m t k )
    ? < q 0 { ^ F } {}
    ^ ( vec_at [b] . t ft_once q )
}

@ __flline TlMod m inout TlSt t i k → i {
    ( __ft_build m t )
    : i q ( __fpos m t k )
    ? < q 0 { ^ -1 } {}
    ^ ( vec_at [i] . t ft_lline q )
}

// The local binding a `: ~` cursor `y` is over, through cursors of
// cursors (each a mutable binding bound once, `let y use vZ`): one bound
// once and given no other value, itself no second name of a binding. -1
// else (a cursor over a parameter is __cur_param's). (C.Elab's mvRoot.)
@ __mv_root TlMod m inout TlSt t i y0 → i {
    : i p . t p
    // (a cursor of a `Vec` or a `String`: every caller asks that)
    : s yty0 ( __vtyd m p y0 `` )
    ? ! | ( __sw yty0 `%Vec__` ) ( __eq yty0 `%String` ) { ^ -1 } {}
    : ~ i y y0
    : ~ i fuel 64
    ~ > fuel 0 {
        ? | != ( __vkind m p y ) 1 == 0 & ( __vflags m p y ) 1 { ^ -1 } {}
        : i z ( __fsrc m t y )
        ? < z 0 { ^ -1 } {}
        ? != ( __vkind m p z ) 1 { ^ -1 } {}
        : i zz ( __fsrc m t z )
        : b zcur & & != 0 & ( __vflags m p z ) 1 >= zz 0 | == ( __vkind m p zz ) 0 == ( __vkind m p zz ) 1
        ? zcur { = y z = fuel - fuel 1 } {
            // (a loop element `withElem` hands over: the body's own owner)
            ? ( __in . t we z ) { ^ z } {}
            ? ! ( __fonce m t z ) { ^ -1 } {}
            : i lz ( __flline m t z )
            ? < lz 0 { ^ -1 } {}
            : s w2 ( __wd m p lz 2 )
            // (an owner of its own: bound from a temporary, a call or a
            // literal, or a match's payload; not another binding's name)
            ? ( __eq w2 `use` ) { ? | < zz 0 != ( __vkind m p zz ) 2 { ^ -1 } {} } {
                ? ! | | ( __eq w2 `call` ) ( __eq w2 `agg` ) ( __eq w2 `payload` ) { ^ -1 } {}
            }
            ^ z
        }
    }
    ^ -1
}

// The option a root bound by `let z payload vO T 0` is the payload of: O,
// a local owner bound once; -1 for a root that is no payload.
@ __mv_payload TlMod m inout TlSt t i z → i {
    : i p . t p
    : i lz ( __flline m t z )
    ? | < lz 0 != ( __nw m p lz ) 6 { ^ -1 } {}
    ? ! & & ( __eq ( __wd m p lz 2 ) `payload` ) ( __eq ( __wd m p lz 4 ) `T` ) ( __eq ( __wd m p lz 5 ) `0` ) { ^ -1 } {}
    : i o ( __var_id ( __wd m p lz 3 ) )
    ? < o 0 { ^ -1 } {}
    ? | != ( __vkind m p o ) 1 ! ( __fonce m t o ) { ^ -1 } {}
    ^ o
}

// (AGORA-2030) The owners that a `?` or `??` of raw text, declared at line `lj`
// (`let vJ none`), has made in its arms and that outlive them: a call's
// `String` or `Vec`, bound once, which nurlc keeps to the end of the
// enclosing statement (CORE_VF 16) because the join's value may view it, `?
// c ( string_data ( name n ) ) ```. The term declares each before the join
// (`.undef`) and gives it its value in the arm. One in an arm of an outer
// join is declared at that one. Not in the values layer, which has
// no such binding. (C.Elab's armTemps.)
@ __arm_temps TlMod m i p i lj i j → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ? | g_tl_vals g_tl_pair { ^ out } {}
    ? ! & & == ( __vkind m p j ) 2 ( __eq ( __vtyd m p j `` ) `i8*` ) ( __eq ( __wd m p lj 2 ) `none` ) { ^ out } {}
    : i nl ( __nl m p )
    : ~ i la -1
    : ~ i l ( __next_line m p j lj )
    ~ < l nl {
        ? & > ( __nw m p l ) 1 ( __eq ( __wd m p l 0 ) `assign` ) { ? ( __is_var ( __wd m p l 1 ) j ) { = la l } {} } {}
        = l ( __next_line m p j + l 1 )
    }
    = l + lj 1
    ~ < l la {
        ? & & > ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `call` ) {
            : i k ( __nid ( __wd m p l 1 ) )
            ? & == ( __arm_line m p k ) l == ( __arm_join m p l ) lj { ( vec_push [i] out k ) } {}
        } {}
        = l + l 1
    }
    ^ out
}

// The line that binds `k`, where it is such a temporary; -1 else.
@ __arm_line TlMod m i p i k → i {
    ? | | < k 0 ! ( __vhas m p k ) != ( __vkind m p k ) 2 { ^ -1 } {}
    ? == 0 & ( __vflags_raw m p k ) 16 { ^ -1 } {}
    : s ty ( __vtyd m p k `` )
    ? ! | ( __eq ty `%String` ) ( __sw ty `%Vec__` ) { ^ -1 } {}
    : i nl ( __nl m p )
    : ~ i at -1
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & > ( __nw m p l ) 1 | ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 0 ) `foreach` ) ( __is_id ( __wd m p l 1 ) k ) {
            ? >= at 0 { ^ -1 } {}
            // (what the call lends, `vec_at`'s element, stays where it is)
            ? & & > ( __nw m p l ) 3 ( __eq ( __wd m p l 2 ) `call` ) ( __call_lends m ( __wd m p l 3 ) ) { ^ -1 } {}
            = at l
        } {}
        ? & > ( __nw m p l ) 1 ( __eq ( __wd m p l 0 ) `assign` ) { ? ( __is_var ( __wd m p l 1 ) k ) { ^ -1 } {} } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ at
}

// The line that declares the outermost join of raw text that line `lk` lies in
// the arms of; -1 for none.
@ __arm_join TlMod m i p i lk → i {
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l lk {
        ? & & == ( __nw m p l ) 3 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `none` ) {
            : i j ( __nid ( __wd m p l 1 ) )
            ? & & & >= j 0 ( __vhas m p j ) == ( __vkind m p j ) 2 ( __eq ( __vtyd m p j `` ) `i8*` ) {
                : ~ i q ( __next_line m p j + lk 1 )
                ~ < q nl {
                    ? & > ( __nw m p q ) 1 ( __eq ( __wd m p q 0 ) `assign` ) { ? ( __is_var ( __wd m p q 1 ) j ) { ^ l } {} } {}
                    = q ( __next_line m p j + q 1 )
                }
            } {}
        } {}
        = l + l 1
    }
    ^ -1
}

@ __arm_temp TlMod m i p i k → b {
    ? | g_tl_vals g_tl_pair { ^ F } {}
    : i l ( __arm_line m p k )
    ? < l 0 { ^ F } {}
    ^ >= ( __arm_join m p l ) 0
}

// (AGORA-2016) Is variable `y`, of type `ty`, a number, raw text or a closure:
// one that a second name copies, or that has rules of its own (a view's copy,
// CORE_VF_SECOND)?
@ __is_num_or_clo TlMod m inout TlSt t i y s ty → b {
    ? ( __num_slice_ty m ty ) { ^ F } {}
    ? ! | ( __sw ty `%` ) ( __sw ty `{ i1, ` ) { ^ T } {}
    ?? ( __vlean m t y ) { T vl → { ^ ( __eq ( string_data vl ) `.int` ) } F _e → { ^ F } }
}

// (AGORA-2016) Is the local `k` a second name of a value that another binding
// owns, which nurlc makes a borrow of it: a `: ~` binding of a named value
// (`: ~ T k y`, or a `?` whose arm names one), or any name given to a
// parameter that the function does not take over (`: T k y`)? The owner
// releases the value whatever becomes of `k`, so nurlc lets no `sink` have it;
// a `:` name of a local takes the value over. A name given another value later
// may own that one: no answer, F. (C.Elab's secondName.)
@ __second_name TlMod m i p i k i fuel → b {
    ? | | <= fuel 0 ! ( __vhas m p k ) != ( __vkind m p k ) 1 { ^ F } {}
    : b mut != 0 & ( __vflags m p k ) 1
    : ~ i src -1
    : ~ i nb 0
    : ( Slice i ) ks_l ( __lines m p k )
    : ~ i q 0
    ~ < q ( slice_len [i] ks_l ) {
        : i l ( slice_at [i] ks_l q )
        : i nw ( __nw m p l )
        ? & > nw 1 ( __eq ( __wd m p l 0 ) `assign` ) { ? ( __is_var ( __wd m p l 1 ) k ) { ^ F } {} } {}
        ? & & > nw 1 ( __eq ( __wd m p l 0 ) `let` ) ( __is_id ( __wd m p l 1 ) k ) {
            = nb + nb 1
            ? & == nw 4 ( __eq ( __wd m p l 2 ) `use` ) { = src ( __var_id ( __wd m p l 3 ) ) } {}
        } {}
        = q + q 1
    }
    ? | | != nb 1 < src 0 ! ( __vhas m p src ) { ^ F } {}
    : i ks ( __vkind m p src )
    ? == ks 0 { ^ | mut == 0 & ( __vflags_raw m p src ) 4 } {}
    ? == ks 1 { ^ | mut ( __second_name m p src - fuel 1 ) } {}
    ? ! & mut == ks 2 { ^ F } {}
    // (a join: its temporary bound to nothing, a name in one of its arms)
    : ~ b join F
    : ~ b named F
    : ( Slice i ) src_l ( __lines m p src )
    = q 0
    ~ < q ( slice_len [i] src_l ) {
        : i l ( slice_at [i] src_l q )
        : i nw ( __nw m p l )
        ? & & == nw 3 ( __eq ( __wd m p l 0 ) `let` ) & ( __is_id ( __wd m p l 1 ) src ) ( __eq ( __wd m p l 2 ) `none` ) { = join T } {}
        ? & & == nw 4 ( __eq ( __wd m p l 0 ) `assign` ) & ( __is_var ( __wd m p l 1 ) src ) ( __eq ( __wd m p l 2 ) `use` ) {
            : i n ( __var_id ( __wd m p l 3 ) )
            ? & >= n 0 ( __vhas m p n ) { ? | == ( __vkind m p n ) 0 == ( __vkind m p n ) 1 { = named T } {} } {}
        } {}
        = q + q 1
    }
    ^ & join named
}

// The lines that store `y` by value, in order: a literal naming it (`let K
// agg … vY …`) or a `vec_push` of it (`eval call vec_push__… 2 vD vY`).
@ __mv_sites TlMod m i p i y → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p y 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? & & > nw 5 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `agg` ) {
            : ~ b has F
            : ~ i j 5
            ~ < j nw { ? ( __is_var ( __wd m p l j ) y ) { = has T } {} = j + j 1 }
            ? has { ( vec_push [i] out l ) } {}
        } {}
        ? & & == nw 6 ( __eq ( __wd m p l 0 ) `eval` ) & ( __eq ( __wd m p l 1 ) `call` ) ( __sw ( __wd m p l 2 ) `vec_push__` ) {
            ? ( __is_var ( __wd m p l 5 ) y ) { ( vec_push [i] out l ) } {}
        } {}
        = l ( __next_line m p y + l 1 )
    }
    ^ out
}

// Lines a+1 .. b-1 close every block they open, and none around line a
// ends (an `end`, `else`, `arm` or a loop's `loopcond` at depth 0): line b
// is in line a's list.
@ __same_list TlMod m i p i a i b → b {
    : ~ i depth 0
    : ~ i l + a 1
    ~ < l b {
        : s w ( __wd m p l 0 )
        ? ( __opener w ) { = depth + depth 1 } {
            ? | | | ( __eq w `end` ) ( __eq w `else` ) ( __eq w `arm` ) ( __eq w `loopcond` ) {
                ? == depth 0 { ^ F } {}
                ? ( __eq w `end` ) { = depth - depth 1 } {}
            } {}
        }
        = l + l 1
    }
    ^ == depth 0
}

// No line a+1 .. b-1 names variable h (`vH`, `vH/…`).
@ __not_named TlMod m i p i a i b i h → b {
    : ~ i l + a 1
    ~ < l b {
        : i nw ( __nw m p l )
        : ~ i j 0
        ~ < j nw {
            : s w ( __wd m p l j )
            ? | ( __is_var w h ) ( __is_place_under w h ) { ^ F } {}
            = j + j 1
        }
        = l + l 1
    }
    ^ T
}

// A copy (or a read) the statement makes before it runs: `x`, bound to
// `r` and filled by `lp` (`` for none) around it (t.cpv, __stmts).
@ __cp_add inout TlSt t i x String r String lp → v {
    ( vec_push [i] . t cpv x )
    ( vec_push [String] . t cpr r )
    ( vec_push [String] . t cps lp )
}

// Is core variable `y` a `: ~` cursor over a local owner, which a store may
// move the owner through (__mv_operand)? (C.Elab's `cur` of a store.)
@ __store_cursor TlMod m inout TlSt t i y → b {
    : s irty ( __vtyd m . t p y `` )
    ^ & | ( __sw irty `%Vec__` ) ( __eq irty `%String` ) >= ( __mv_root m t y ) 0
}

// Operand `op` of the store at line `cur` (a literal's field, a
// `vec_push`'s element): where it is a `: ~` cursor over a local owner,
// what nurlc stores (check.py's "cm" hand-over). Its first store by value
// moves the owner through it (the owner's variable; a match's payload is
// taken out of its option, `.taker`); a later one copies the value from
// where it went: the field of the literal's holder, or the element of the
// `Vec` it was pushed into, read there, where nothing names that holder in
// between. Every store in the cursor's own list. The variable stored, as
// __pvar answers for any other operand. (C.Elab's mvOperand.)
@ __mv_operand TlMod m inout TlSt t s op i cur → !i String {
    : i x \ ( __pvar m t op )
    : i p . t p
    : i y ( __pint_from op 1 )
    : i oh ( __own_hand m t y )
    ? >= oh 0 { ^ ( __own_hand_var m t y oh ) } {}
    : s irty ( __vtyd m p y `` )
    ? ! | ( __sw irty `%Vec__` ) ( __eq irty `%String` ) { ^ @ !i String { T x } } {}
    : i root ( __mv_root m t y )
    ? < root 0 { ^ @ !i String { T x } } {}
    : i o ( __mv_payload m t root )
    : ( Vec i ) sites ( __mv_sites m p y )
    ? == ( vec_len [i] sites ) 0 { ^ @ !i String { T x } } {}
    : i first ( vec_at [i] sites 0 )
    : i ly ( __flline m t y )
    ? | | < ly 0 >= ly first < cur first { ^ @ !i String { T x } } {}
    ? | ! ( __same_list m p ly first ) ! ( __same_list m p ly cur ) { ^ @ !i String { T x } } {}
    ? == cur first {
        ? < o 0 { ^ @ !i String { T ( __var t root ) } } {}
        : i pv ( __fresh t )
        ( __cp_add t pv ( __f1 `.taker %` ( string_data ( __ns ( __var t o ) ) ) ) ( string_new ) )
        ^ @ !i String { T pv }
    } {}
    // (a later store: a copy of what the first one stored, where it went)
    : String ty \ ( __lean_ty m t irty )
    ? ! ( __sw ( string_data ty ) `(.vec ` ) { ^ @ !i String { T x } } {}
    : String el ( __sl ( string_data ty ) 6 -1 )
    : ~ i src -1
    ? & ( __eq ( __wd m p first 0 ) `let` ) ( __eq ( __wd m p first 2 ) `agg` ) {
        // (a struct's literal: an option's or a result's, whose layout is
        // no struct's, is not read here)
        ? ! ( __eq ( __wd m p first 3 ) `-` ) { ^ @ !i String { T x } } {}
        : i k1 ( __pint ( __wd m p first 1 ) )
        : i nf ( __pint ( __wd m p first 4 ) )
        : i nl ( __nl m p )
        : ~ i q + first 1
        ~ & < q nl & > ( __nw m p q ) 0 ( __eq ( __wd m p q 0 ) `line` ) { = q + q 1 }
        ? >= q nl { ^ @ !i String { T x } } {}
        ? ! & & == ( __nw m p q ) 4 & ( __eq ( __wd m p q 0 ) `let` ) ( __eq ( __wd m p q 2 ) `use` ) ( __is_var ( __wd m p q 3 ) k1 ) { ^ @ !i String { T x } } {}
        : i h ( __pint ( __wd m p q 1 ) )
        ? ! ( __not_named m p q cur h ) { ^ @ !i String { T x } } {}
        : ~ i fi -1
        : ~ i j 5
        ~ & < j + 5 nf < fi 0 { ? ( __is_var ( __wd m p first j ) y ) { = fi - j 5 } {} = j + j 1 }
        ? < fi 0 { ^ @ !i String { T x } } {}
        : ~ i at ( __var t h )
        ? > nf 1 {
            : ~ i k 0
            ~ < k fi {
                : i s1 ( __fresh t )
                ( __cp_add t s1 ( __f1 `.snd %` ( string_data ( __ns at ) ) ) ( string_new ) )
                = at s1
                = k + k 1
            }
            ? < fi - nf 1 {
                : i f1 ( __fresh t )
                ( __cp_add t f1 ( __f1 `.fst %` ( string_data ( __ns at ) ) ) ( string_new ) )
                = at f1
            } {}
        } {}
        = src at
    } {
        // (pushed: the element of the `Vec` it went into, at any index)
        : i d ( __var_id ( __wd m p first 4 ) )
        ? | < d 0 ! ( __not_named m p first cur d ) { ^ @ !i String { T x } } {}
        : i e ( __fresh t )
        ( __cp_add t e ( __f1 `.at % .any` ( string_data ( __ns ( __var t d ) ) ) ) ( string_new ) )
        = src e
    }
    : i c ( __fresh t )
    : String lp \ ( __copy_loop m t c src ( string_data el ) )
    ( __cp_add t c ( __f1 `.new %` ( string_data el ) ) lp )
    ^ @ !i String { T c }
}

// The loop that gives `x`, a fresh `Vec` of element type `el` (A2's
// spelling), a copy of `y`'s elements, read in order: a number or a view
// pushed as it is, a `Vec` copied in its turn (a `String`'s text is a
// `Vec` of numbers), a struct or an enum copied in its turn (AGORA-1187,
// __deep_copy). Another element type: F (not translated).
@ __copy_loop TlMod m inout TlSt t i x i y s el → !String String {
    : i ix ( __fresh t )
    : i e ( __fresh t )
    : ~ String body ( string_new )
    ? | ( __eq el `.int` ) ( __sw el `(.slice ` ) {
        = body ( __f2 `(.push % %)` ( string_data ( __ns x ) ) ( string_data ( __ns e ) ) )
    } {
        ? | ( __sw el `(.prod ` ) ( __sw el `(.sum ` ) {
            : i x2 ( __fresh t )
            : String ps ( __f2 `(.push % %)` ( string_data ( __ns x ) ) ( string_data ( __ns x2 ) ) )
            = body \ ( __deep_copy m t x2 e el ( string_data ps ) )
        } {
            ? ! ( __sw el `(.vec ` ) { ^ @ !String String { F ( __u m . t p ( string_data ( __f1 `a copy of a Vec of %` el ) ) ) } } {}
            : String el2 ( __sl el 6 -1 )
            : i x2 ( __fresh t )
            : String inner \ ( __copy_loop m t x2 e ( string_data el2 ) )
            = body ( __f3 `(.letv % (.new %) (.seq % ` ( string_data ( __ns x2 ) ) ( string_data el2 ) ( string_data inner ) )
            ( string_push_str body ( string_data ( __f2 `(.push % %)))` ( string_data ( __ns x ) ) ( string_data ( __ns x2 ) ) ) ) )
        }
    }
    : String i_ ( __ns ix )
    : String head ( __f4 `(.block (.letv % (.expr (.lit 0)) (.loop (.ite (.lt (.var %) (.len %)) (.block (.letv % ` ( string_data i_ ) ( string_data i_ ) ( string_data ( __ns y ) ) ( string_data ( __ns e ) ) )
    ( string_push_str head ( string_data ( __f2 `(.at % (.var %)) ` ( string_data ( __ns y ) ) ( string_data i_ ) ) ) )
    ( string_push_str head ( string_data ( __f2 `(.seq (.assign % (.expr (.add (.var %) (.lit 1)))) ` ( string_data i_ ) ( string_data i_ ) ) ) )
    ( string_push_str head ( string_data body ) )
    ( string_push_str head `))) (.exit 0)))))` )
    ^ @ !String String { T head }
}

// (AGORA-1625) `__copy_loop` of the numbers of a view `y`: its length and its
// elements are read through the view. (C.Elab's copyViewLoop.)
@ __copy_view_loop inout TlSt t i x i y → String {
    : String i_ ( __ns ( __fresh t ) )
    : String e ( __ns ( __fresh t ) )
    : String ys ( __ns y )
    : String o ( __f4 `(.block (.letv % (.expr (.lit 0)) (.loop (.ite (.lt (.var %) (.slen %)) (.block (.letv % ` ( string_data i_ ) ( string_data i_ ) ( string_data ys ) ( string_data e ) )
    ( string_push_str o ( string_data ( __f2 `(.sat % (.var %)) ` ( string_data ys ) ( string_data i_ ) ) ) )
    ( string_push_str o ( string_data ( __f2 `(.seq (.assign % (.expr (.add (.var %) (.lit 1)))) ` ( string_data i_ ) ( string_data i_ ) ) ) )
    ( string_push_str o ( string_data ( __f2 `(.push % %)` ( string_data ( __ns x ) ) ( string_data e ) ) ) )
    ( string_push_str o `))) (.exit 0)))))` )
    ^ o
}

// The end of the term of A2's spelling that starts at `k` of `str`: past
// its closing paren, or at the space or paren that ends a word.
@ __term_end s str i k → i {
    : ( Slice u ) r ( slice_of_str str )
    : i n ( slice_len [u] r )
    : ~ i j k
    ? & < j n == ( slice_byte r j ) 40 {
        : ~ i d 0
        ~ < j n {
            : i c ( slice_byte r j )
            ? == c 40 { = d + d 1 } {}
            ? == c 41 {
                = d - d 1
                ? == d 0 { ^ + j 1 } {}
            } {}
            = j + j 1
        }
        ^ j
    } {}
    ~ & < j n & != ( slice_byte r j ) 32 != ( slice_byte r j ) 41 { = j + j 1 }
    ^ j
}

// A type of numbers, buffers, structs and enums of them, with no view and
// no closure in it (AGORA-1187; C.Elab's plainTy).
@ __plain s ty → b {
    ? ( __eq ty `.int` ) { ^ T } {}
    ? ( __sw ty `(.vec ` ) { ^ ( __plain ( string_data ( __sl ty 6 -1 ) ) ) } {}
    ? ( __sw ty `(.sum ` ) {
        : i se ( __term_end ty 6 )
        ^ & ( __plain ( string_data ( __sl ty 6 se ) ) ) ( __plain ( string_data ( __sl ty + se 1 -1 ) ) )
    } {}
    ? ! ( __sw ty `(.prod ` ) { ^ F } {}
    : i ae ( __term_end ty 7 )
    ^ & ( __plain ( string_data ( __sl ty 7 ae ) ) ) ( __plain ( string_data ( __sl ty + ae 1 -1 ) ) )
}

// (AGORA-1324) A recursive enum's unfolding, `(.mus  a b)` read as
// `(.sum a b')`, b' its second side with each `.rv` the type itself (A2's
// `Ty.undtor`, `.inst`); "" where its first side holds an `.rv`, or its
// second another recursive type (whose `.rv`s are its own: `.inst` does
// not enter it). (C.Elab's muUnfold.)
@ __mu_unfold s ty → String {
    : String u ( __f1 `(.sum%` ( string_data ( __from ty 6 ) ) )
    : i se ( __term_end ( string_data u ) 6 )
    : String a ( __sl ( string_data u ) 6 se )
    : String b ( __sl ( string_data u ) + se 1 -1 )
    ? | | ( __has ( string_data a ) `.rv` ) ( __has ( string_data b ) `(.mus ` ) ( __has ( string_data b ) `(.mup ` ) { ^ ( string_new ) } {}
    : String bi ( string_replace b `.rv` ty )
    ^ ( __f2 `(.sum % %)` ( string_data a ) ( string_data bi ) )
}

// How many variables __made_let binds for a fresh value of type `ty`: one
// for a number or an empty buffer, a struct's parts' and its own; -1 for
// another type (AGORA-1187; C.Elab's madeN).
@ __made_n s ty → i {
    ? ( __eq ty `.int` ) { ^ 1 } {}
    // (AGORA-1324) a recursive enum: its unfolding's first variant, of a
    // fresh first payload, folded (__mu_unfold); one whose second side
    // holds another recursive type is not unfolded here
    ? ( __sw ty `(.mus ` ) {
        : String u ( __mu_unfold ty )
        ? == 0 ( string_len u ) { ^ -1 } {}
        : i ns ( __made_n ( string_data u ) )
        ^ ? < ns 0 -1 + ns 1
    } {}
    ? ( __sw ty `(.vec ` ) { ^ ? ( __plain ( string_data ( __sl ty 6 -1 ) ) ) 1 -1 } {}
    // (an enum: its first variant, of a fresh first payload; the second's
    // type is only named, `.inl y b`: a result `{ i1, T, E }`'s error side)
    ? ( __sw ty `(.sum ` ) {
        : i se ( __term_end ty 6 )
        : i ns ( __made_n ( string_data ( __sl ty 6 se ) ) )
        ^ ? < ns 0 -1 + ns 1
    } {}
    ? ! ( __sw ty `(.prod ` ) { ^ -1 } {}
    : i ae ( __term_end ty 7 )
    : i na ( __made_n ( string_data ( __sl ty 7 ae ) ) )
    : i nb ( __made_n ( string_data ( __sl ty + ae 1 -1 ) ) )
    ? | < na 0 < nb 0 { ^ -1 } {}
    ^ + + na nb 1
}

// A fresh value of type `ty` bound to `k` around `st`: a number, an empty
// buffer, a struct's parts bound to the variables after `k` (its first
// part's, then its second's) and paired (AGORA-1187: a closure
// interface's result; C.Elab's madeLet).
@ __made_let i k s st s ty → String {
    ? ( __eq ty `.int` ) { ^ ( __f2 `(.letv % (.expr (.lit 0)) %)` ( string_data ( __ns k ) ) st ) } {}
    ? ( __sw ty `(.mus ` ) {
        // (the fresh unfolding at k + 1, folded into k: `.fold`)
        : String fo ( __f3 `(.letv % (.fold % %) ` ( string_data ( __ns k ) ) ( string_data ( __ns + k 1 ) ) ty )
        ( string_push_str fo st )
        ( string_push_str fo `)` )
        ^ ( __made_let + k 1 ( string_data fo ) ( string_data ( __mu_unfold ty ) ) )
    } {}
    ? ( __sw ty `(.vec ` ) { ^ ( __f3 `(.letv % (.new %) %)` ( string_data ( __ns k ) ) ( string_data ( __sl ty 6 -1 ) ) st ) } {}
    ? ( __sw ty `(.sum ` ) {
        : i se ( __term_end ty 6 )
        : String a ( __sl ty 6 se )
        : String b ( __sl ty + se 1 -1 )
        : String il ( __f4 `(.letv % (.inl % %) %)` ( string_data ( __ns k ) ) ( string_data ( __ns + k 1 ) ) ( string_data b ) st )
        ^ ( __made_let + k 1 ( string_data il ) ( string_data a ) )
    } {}
    : i ae ( __term_end ty 7 )
    : String a ( __sl ty 7 ae )
    : String b ( __sl ty + ae 1 -1 )
    : i na ( __made_n ( string_data a ) )
    : i kb + + k 1 ? < na 0 0 na
    : String pr ( __f4 `(.letv % (.pair % %) %)` ( string_data ( __ns k ) ) ( string_data ( __ns + k 1 ) ) ( string_data ( __ns kb ) ) st )
    : String sb ( __made_let kb ( string_data pr ) ( string_data b ) )
    ^ ( __made_let + k 1 ( string_data sb ) ( string_data a ) )
}

// deep_copy (AGORA-1187): `x` bound, ahead of `rest`, to a fresh copy of
// `y`, a value of A2 type `ty` that `y` owns or lends: a number read, a
// `Vec` copied element by element (__copy_loop), a struct part by part
// through the lends of its pairs (`.fst`, `.snd`), the copies paired.
// nurlc's value clone of a struct, `nurl_strdup` (gen_ret's
// mem_emit_cloneif), is this copy. Another type (a view, an enum, a
// recursive type): F. (C.Elab's deepCopy, its fresh variables taken in
// the same order.)
@ __deep_copy TlMod m inout TlSt t i x i y s ty s rest → !String String {
    ? ( __eq ty `.int` ) {
        ^ @ !String String { T ( __f3 `(.letv % (.expr (.var %)) %)` ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) }
    } {}
    // (AGORA-2246: of a handle, one more share of what it shares)
    ? ( __lib_share ty ) {
        ^ @ !String String { T ( __f3 ( __share_clone ty ) ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) }
    } {}
    ? ( __sw ty `(.vec ` ) {
        : String el ( __sl ty 6 -1 )
        : String lp \ ( __copy_loop m t x y ( string_data el ) )
        ^ @ !String String { T ( __f4 `(.letv % (.new %) (.seq % %))` ( string_data ( __ns x ) ) ( string_data el ) ( string_data lp ) rest ) }
    } {}
    ? ( __sw ty `(.sum ` ) {
        // (an enum: `x` declared before its value, `.undef`, as a value
        // join's; the tag tested, the payload lent (`.getl`, `.getr`),
        // copied in its turn and put back in the same variant; not in the
        // values mode, whose `F.VRhs` has no owner bound before its value,
        // as `__rhs` refuses one)
        ? g_tl_vals { ^ @ !String String { F ( __u m . t p `an owner bound before its value` ) } } {}
        : i se ( __term_end ty 6 )
        : String sa ( __sl ty 6 se )
        : String sb ( __sl ty + se 1 -1 )
        : i ga ( __fresh t )
        : i ya ( __fresh t )
        : i gb ( __fresh t )
        : i yb ( __fresh t )
        : String la ( __f3 `(.assign % (.inl % %))` ( string_data ( __ns x ) ) ( string_data ( __ns ya ) ) ( string_data sb ) )
        : String ca \ ( __deep_copy m t ya ga ( string_data sa ) ( string_data la ) )
        : String lb ( __f3 `(.assign % (.inr % %))` ( string_data ( __ns x ) ) ( string_data sa ) ( string_data ( __ns yb ) ) )
        : String cb \ ( __deep_copy m t yb gb ( string_data sb ) ( string_data lb ) )
        : String ys ( __ns y )
        : String o ( __f2 `(.letv % (.undef %) (.seq (.ite (.isl ` ( string_data ( __ns x ) ) ty )
        ( string_push_str o ( string_data ( __f3 `%) (.letv % (.getl %) ` ( string_data ys ) ( string_data ( __ns ga ) ) ( string_data ys ) ) ) )
        ( string_push_str o ( string_data ca ) )
        ( string_push_str o ( string_data ( __f3 `) (.letv % (.getr %) ` ( string_data ( __ns gb ) ) ( string_data ys ) `` ) ) )
        ( string_push_str o ( string_data cb ) )
        ( string_push_str o `)) ` )
        ( string_push_str o rest )
        ( string_push_str o `))` )
        ^ @ !String String { T o }
    } {}
    ? ! ( __sw ty `(.prod ` ) { ^ @ !String String { F ( __u m . t p ( string_data ( __f1 `a copy of a %` ty ) ) ) } } {}
    : i ae ( __term_end ty 7 )
    : String a ( __sl ty 7 ae )
    : String b ( __sl ty + ae 1 -1 )
    : i fa ( __fresh t )
    : i xa ( __fresh t )
    : i fb ( __fresh t )
    : i xb ( __fresh t )
    : String pr ( __f4 `(.letv % (.pair % %) %)` ( string_data ( __ns x ) ) ( string_data ( __ns xa ) ) ( string_data ( __ns xb ) ) rest )
    : String cb \ ( __deep_copy m t xb fb ( string_data b ) ( string_data pr ) )
    : String sb ( __f2 `(.letv % (.snd %) ` ( string_data ( __ns fb ) ) ( string_data ( __ns y ) ) )
    ( string_push_str sb ( string_data cb ) )
    ( string_push_str sb `)` )
    : String ca \ ( __deep_copy m t xa fa ( string_data a ) ( string_data sb ) )
    : String sa ( __f2 `(.letv % (.fst %) ` ( string_data ( __ns fa ) ) ( string_data ( __ns y ) ) )
    ( string_push_str sa ( string_data ca ) )
    ( string_push_str sa `)` )
    ^ @ !String String { T sa }
}

// An operand of a literal bound to `dest`: its A2 variable, or, where
// nurlc copies it into the literal, a fresh variable given the copy first
// (`t.cpv`, bound around the statement, __stmts). nurlc copies a parameter
// it does not take, named in a literal it does not hand back as it is
// (fld_param_copy), and a `: ~` cursor over one (__cursor_lent_local,
// agora #824): the literal owns its copy, the caller still owns its value.
// (A `Vec` or a `String`, copied whole: not raw text, which a literal
// keeps as a view, nor a value of another type.) (C.Elab's fieldVarS: the
// checks that read no line first, then the cursor's binding, then the
// literal's use.)
@ __field_var TlMod m inout TlSt t s op i dest → !i String {
    // (AGORA-1639: a global set at start, a share of its own)
    : String gr ( __glob_rhs m t op )
    ? > ( string_len gr ) 0 { ^ @ !i String { T ( __glob_temp t gr ) } } {}
    : i x \ ( __pvar m t op )
    : i p . t p
    : i y ( __pint_from op 1 )
    : i oh ( __own_hand m t y )
    ? >= oh 0 { ^ ( __own_hand_var m t y oh ) } {}
    : s irty ( __vtyd m p y `` )
    // (AGORA-1644) a literal of lent parts: a borrow of what it names
    ? ( __lent_lit m t dest ) {
        : i c ( __fresh t )
        ( __cp_add t c ( __f1 `.var %` ( string_data ( __ns x ) ) ) ( string_new ) )
        ^ @ !i String { T c }
    } {}
    // (AGORA-1187) a slice literal's binding given to a struct literal's
    // field of a slice of numbers: nurlc copies it in (__nurl_clone_sl),
    // and the binding keeps its own buffer (__slice_lit_bind's `agg` use)
    // (AGORA-1625: into an option or a result it moves, __slice_into_opt)
    ? & & ( __in . t slo y ) ( __num_slice_ty m irty ) & == ( __vkind m p y ) 2 ( __sw ( __vtyd m p dest `` ) `{ i1, ` ) { ^ @ !i String { T x } } {}
    ? & ( __in . t slo y ) ( __num_slice_ty m irty ) {
        : i c ( __fresh t )
        : String lp \ ( __copy_loop m t c x `.int` )
        ( __cp_add t c ( string_from `.new .int` ) lp )
        ^ @ !i String { T c }
    } {}
    // (AGORA-1625) …and so is one the function was lent, read through the view
    ? & ( __in . t slp y ) ( __num_slice_ty m irty ) {
        : i c ( __fresh t )
        : String lp ( __copy_view_loop t c x )
        ( __cp_add t c ( string_from `.new .int` ) lp )
        ^ @ !i String { T c }
    } {}
    // (AGORA-1644) a binding's struct of numbers alone: copied, and the
    // binding keeps its own
    ? ( __nums_field m t y ) {
        : String nty \ ( __vlean m t y )
        : Pre np ( __pre_new )
        ( __pre_add np ( __fresh t ) ( string_data ( __f1 `.fst %` ( string_data ( __ns x ) ) ) ) )
        : i nx \ ( __any_nums m t ( string_data nty ) np )
        : ~ i q 0
        ~ < q ( vec_len [i] . np t ) {
            ( __cp_add t ( vec_at [i] . np t q ) ( string_clone ( vec_at [String] . np r q ) ) ( string_new ) )
            = q + q 1
        }
        ^ @ !i String { T nx }
    } {}
    // (AGORA-2259) a loop's element: the Vec keeps its own
    : b each ( __loop_elem m t y )
    ? | each ! | ( __sw irty `%Vec__` ) ( __eq irty `%String` ) {
        // (AGORA-1644) a struct or an enum the parameter lends: copied whole
        ? ! | each ( __copied_field m t y dest ) { ^ @ !i String { T x } } {}
        // (the value layer has no place given its value later, `.undef`)
        ? g_tl_vals { ^ @ !i String { F ( __u m p `a struct or an enum copied into a literal (values)` ) } } {}
        : String dty \ ( __lean_ty m t irty )
        ? & each ! ( __undef_ty ( string_data dty ) ) { ^ @ !i String { F ( __u m p `a loop's element of a type that holds a view or a handle, copied into a literal` ) } } {}
        : i c ( __fresh t )
        : i d ( __fresh t )
        : String st \ ( __deep_copy m t d x ( string_data dty ) ( string_data ( __f2 `(.assign % (.var %))` ( string_data ( __ns c ) ) ( string_data ( __ns d ) ) ) ) )
        ( __cp_add t c ( __f1 `.undef %` ( string_data dty ) ) st )
        ^ @ !i String { T c }
    } {}
    : i ky ( __vkind m p y )
    // (AGORA-2258: or a capture that the literal copies)
    : b cap ( __cap_copied m p y dest )
    ? ! | | cap & == ky 0 == 0 & ( __vflags m p y ) 4 & == ky 1 != 0 & ( __vflags m p y ) 1 { ^ @ !i String { T x } } {}
    ? & ! cap ( __agg_ret m t dest ) { ^ @ !i String { T x } } {}
    ? & ! cap < ( __cur_param m t y ) 0 {
        // (not over a parameter: a cursor over a local owner, maybe)
        ? & != 0 & ( __vflags m p dest ) 1024 ! ( __agg_taken_by_call m t dest ) { ^ @ !i String { T x } } {}
        ^ ( __mv_operand m t op ( __flline m t dest ) )
    } {}
    // (A literal nurlc marks as keeping a field the lend it is,
    // CORE_VF_AGGLEND, is a lend only handed back as it is: taken by anything
    // else it is copied there (check.py's lit_lendcopy). Read as copied at
    // the field only where a call takes it in the statement that builds it,
    // where nothing comes between.)
    ? & != 0 & ( __vflags m p dest ) 1024 ! ( __agg_taken_by_call m t dest ) { ^ @ !i String { T x } } {}
    : String ty \ ( __lean_ty m t irty )
    ? ! ( __sw ( string_data ty ) `(.vec ` ) { ^ @ !i String { T x } } {}
    : String el ( __sl ( string_data ty ) 6 -1 )
    : i c ( __fresh t )
    : String lp \ ( __copy_loop m t c x ( string_data el ) )
    ( vec_push [i] . t cpv c )
    ( vec_push [String] . t cpr ( __f1 `.new %` ( string_data el ) ) )
    ( vec_push [String] . t cps lp )
    ^ @ !i String { T c }
}

// (AGORA-1644) Is `y`, a field of the literal bound to `dest`, a parameter the
// function does not take, of a struct or an enum that nurlc's clone graph
// copies (`c` on its `ty` line) and that holds no view and no handle? The
// literal is not handed back, nor lent it: `__field_var`'s conditions of a
// `Vec`. Or (AGORA-2258) a capture of such a type that the literal copies
// (`__cap_copied`)? (C.Elab's fieldCopyB.)
@ __copied_field TlMod m inout TlSt t i y i dest → b {
    : i p . t p
    : b cap ( __cap_copied m p y dest )
    ? & ! cap | != ( __vkind m p y ) 0 != 0 & ( __vflags m p y ) 4 { ^ F } {}
    : i k ( core_ty_index . m ir ( __vtyd m p y `` ) )
    ? < k 0 { ^ F } {}
    ? ! ( __has ( string_data . ( vec_at [CoreTy] . . m ir tys k ) drops ) `c` ) { ^ F } {}
    ? & ! cap ( __agg_ret m t dest ) { ^ F } {}
    ? & != 0 & ( __vflags m p dest ) 1024 ! ( __agg_taken_by_call m t dest ) { ^ F } {}
    ^ ?? ( __lean_ty m t ( __vtyd m p y `` ) ) {
        T ty → & ( __undef_ty ( string_data ty ) ) ! | ( __eq ( string_data ty ) `.int` ) ( __sw ( string_data ty ) `(.vec ` )
        F _ → F
    }
}

// (AGORA-2258) Is `y`, a field of the literal bound to `dest`, a capture that
// the closure's body does not take (CORE_VF_TAKEN, 64), and the literal one
// that nurlc copied every field into that it was given lent (64 on a
// temporary), none kept a lend (1024)? The environment keeps the capture for
// the next call. (C.Elab's capCopiedB.)
@ __cap_copied TlMod m i p i y i dest → b {
    ? | != ( __vkind m p y ) 3 != 0 & ( __vflags m p y ) 64 { ^ F } {}
    ^ & == ( __vkind m p dest ) 2 == 64 & ( __vflags m p dest ) + 64 1024
}

// (AGORA-2259) Is `y` the element a `foreach` of function `p` lends, or a name
// for one (`: String y x`, through at most `d` names), neither a cursor nor an
// owner? (C.Elab's loopElemOf.)
@ __loop_elem_of TlMod m i p i y i d → b {
    ? | | <= d 0 != ( __vkind m p y ) 1 != 0 & ( __vflags m p y ) 4097 { ^ F } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p y 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? & > nw 2 ( __is_id ( __wd m p l 1 ) y ) {
            ? & == nw 3 ( __eq ( __wd m p l 0 ) `foreach` ) { ^ T } {}
            ? ( __eq ( __wd m p l 0 ) `let` ) {
                ^ & & & == nw 4 ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) ( __loop_elem_of m p ( __pint_from ( __wd m p l 3 ) 1 ) - d 1 )
            } {}
        } {}
        = l ( __next_line m p y + l 1 )
    }
    ^ F
}

// (AGORA-2259) Is `y` a loop's element of a type that owns what it holds? The Vec keeps its own: an owner it is given to (a `vec_push`, a
// literal's field) is given a copy (nurlc's mem_emit_cloneif). Not of a
// number, of a struct of numbers or of raw text, which are copied as they are, nor
// of a type with a destructor, which has no copy (nurlc refuses the program).
// (C.Elab's loopElemB.)
@ __loop_elem TlMod m inout TlSt t i y → b {
    ? ! ( __loop_elem_of m . t p y 8 ) { ^ F } {}
    ^ ?? ( __vlean m t y ) {
        T ty → ! | | ( __eq ( string_data ty ) `.int` ) | ( __sw ( string_data ty ) `(.slice ` ) ( __has ( string_data ty ) `(.dtor ` ) ( __nums_prod ( string_data ty ) )
        F _ → F
    }
}

// (AGORA-1644) Is `y` a parameter or a named binding of a struct of numbers
// alone? (C.Elab's numsFieldB.)
@ __nums_field TlMod m inout TlSt t i y → b {
    : i ky ( __vkind m . t p y )
    ? | g_tl_pair & != ky 0 != ky 1 { ^ F } {}
    ^ ?? ( __vlean m t y ) { T ty → ( __nums_prod ( string_data ty ) ) F _ → F }
}

// (AGORA-1639) The read of a module global set at start (`g:<name>` of an
// `init` line, the lines numbered in order): `.glob g t`, a new share of
// what it holds (A3.6); "" for any other operand. (C.Elab's globAt.)
@ __glob_rhs TlMod m inout TlSt t s op → String {
    ? | ! ( __sw op `g:` ) g_tl_vals { ^ ( string_new ) } {}
    : ~ i k 0
    ~ < k ( vec_len [CoreInit] . . m ir inits ) {
        : CoreInit gi ( vec_at [CoreInit] . . m ir inits k )
        ? ( __eq ( string_data . gi global ) ( string_data ( __from op 2 ) ) ) {
            ?? ( __lean_ty m t ( string_data . gi ty ) ) {
                // (AGORA-1752: a number, a `FiberLocal`'s key, owns nothing to share:
                // one from nowhere. C.Elab's globRhs)
                T ty → {
                    ? ( __eq ( string_data ty ) `.int` ) { ^ ( string_from `.expr .any` ) } {}
                    ^ ( __f2 `.glob % %` ( string_data ( __ns k ) ) ( string_data ty ) )
                }
                F _ → { ^ ( string_new ) }
            }
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

// That read as a temporary, bound around the statement that consumes it, as
// a literal's is (C.Elab's globTemp).
@ __glob_temp inout TlSt t String rhs → i {
    : i x ( __lit_temp t )
    ( vec_push [i] . t glv x )
    ( vec_push [String] . t glr rhs )
    ^ x
}

@ __argvar TlMod m inout TlSt t s op → !i String {
    ? ( __eq op `c` ) { ^ @ !i String { T ( __lit_temp t ) } } {}
    : String gr ( __glob_rhs m t op )
    ? > ( string_len gr ) 0 { ^ @ !i String { T ( __glob_temp t gr ) } } {}
    ^ ( __pvar m t op )
}

// (AGORA-1187, AGORA-1573) The right-hand side that reads the number `op`
// out of a slice: the length of an owned one's buffer (`t.slo`) or of the
// view a parameter is (`t.slp`), or an element, bounds-checked at an index
// the IR does not carry, or carries (`v3/#1`) and the term does not; "" for
// any other operand. (C.Elab's sliceNumR.)
@ __slice_num_rhs TlSt t s op → String {
    ? ! ( __has op `/` ) { ^ ( string_new ) } {}
    : i k ( __place_id op )
    : b own ( __in . t slo k )
    ? ! | own ( __in . t slp k ) { ^ ( string_new ) } {}
    : String y ( __ns ( __var t k ) )
    ? ( __eq ( string_data ( __from op ( nurl_str_find op `/` ) ) ) `/length` ) { ^ ( __f1 ? own `.expr (.len %)` `.expr (.slen %)` ( string_data y ) ) } {}
    ? ! ( __slice_elt op k ) { ^ ( string_new ) } {}
    ^ ( __f1 ? own `.at % .any` `.sat % .any` ( string_data y ) )
}

// rd: an argument the call only reads: a field (`v3/name`) read through
// the pairs into a temporary of `fpre`, or a whole variable.
@ __rd TlMod m inout TlSt t s op Pre fpre → !i String {
    // (AGORA-1573: a number read out of a slice)
    : String nr ( __slice_num_rhs t op )
    ? & > ( string_len nr ) 0 ! g_tl_vals {
        : i x ( __fresh t )
        ( __pre_add fpre x ( string_data nr ) )
        ^ @ !i String { T x }
    } {}
    ? ( __has op `/` ) { ^ ( __field_temp m t op fpre ) } {}
    // (AGORA-1639: a global set at start, a share of its own)
    : String gr ( __glob_rhs m t op )
    ? > ( string_len gr ) 0 { ^ @ !i String { T ( __glob_temp t gr ) } } {}
    ^ ( __pvar m t op )
}

// An operand's A2 type where it is read: a field's projected type, or the
// variable's.
@ __rd_ty TlMod m inout TlSt t s op → !String String {
    ? ( __has op `/` ) { ^ ( __flean m t op ) } {}
    ^ ( __vlean m t ( __pint_from op 1 ) )
}

// read: a read of raw text, checked live: a view's length or an owner's.
@ __read TlMod m inout TlSt t s f s op Pre fpre → !String String {
    : i y \ ( __rd m t op fpre )
    : String ty \ ( __rd_ty m t op )
    ? ( __sw ( string_data ty ) `(.slice` ) { ^ @ !String String { T ( __f1 `(.slen %)` ( string_data ( __ns y ) ) ) } } {}
    ? ( __sw ( string_data ty ) `(.vec` ) { ^ @ !String String { T ( __f1 `(.len %)` ( string_data ( __ns y ) ) ) } } {}
    ^ @ !String String { F ( __u m . t p ( string_data ( __f2 `% of a %` f ( string_data ty ) ) ) ) }
}

// The runtime's calls that only read (AGORA-1059): each is the reads it
// makes, as `nurl_println` and `nurl_println_int` are.
// A text written out: stdout or stderr, with or without the newline.
@ __rt_text_out s f → b {
    // (AGORA-1187: and libc's `puts`, `nurl_println`'s write)
    ^ | | | | ( __eq f `nurl_println` ) ( __eq f `nurl_print` ) ( __eq f `nurl_eprint` ) ( __eq f `nurl_eprintln` ) ( __eq f `puts` )
}

// A number written out.
@ __rt_num_out s f → b {
    ^ | | | ( __eq f `nurl_println_int` ) ( __eq f `nurl_print_int` ) ( __eq f `nurl_eprint_int` ) ( __eq f `nurl_eprintln_int` )
}

// The host's canvas and audio calls (AGORA-1187: stdlib/ext/canvas.nu,
// audio.nu, audio_out.nu, each over the C runtime's canvas or audio
// device): numbers in, a number or nothing out. Each is the reads of its
// numbers and a number the model does not track; nothing of the
// program's memory is handed to the host (B.summaryTable). Its operand
// count; -1: none of them.
@ __host_num s f → i {
    ? | | | | | ( __eq f `canvas_should_close` ) ( __eq f `canvas_close` ) ( __eq f `canvas_mouse_x` )
    ( __eq f `canvas_mouse_y` ) ( __eq f `canvas_mouse_btn` ) ( __eq f `audio_level` ) { ^ 0 } {}
    ? | | | | ( __eq f `audio_bin_count` ) ( __eq f `audio_peak_bin` ) ( __eq f `audio_centroid` )
    ( __eq f `audio_sample_rate` ) ( __eq f `audio_ready` ) { ^ 0 } {}
    ? | | | ( __eq f `canvas_sleep` ) ( __eq f `audio_bin` ) ( __eq f `audio_freq_of` ) ( __eq f `audio_is_silent` ) { ^ 1 } {}
    ? ( __eq f `audio_out_open` ) { ^ 2 } {}
    ^ -1
}

// The host by number (AGORA-1615: stdlib/std/hostio.nu over the C runtime's
// table of sockets and files): what its operands are, one letter each after
// a `=`: `n` a number, `t` a text it reads, `r` a Vec of numbers it reads,
// `w` one whose elements it writes over, its length unchanged. `` for any
// other function. The host keeps nothing of them. (C.Elab's `hostCallB`,
// the rows of B.summaryTable.)
@ __host_call s f → s {
    ? ! ( __sw f `host_` ) { ^ `` } {}
    ? ( __eq f `host_udp_open` ) { ^ `=tnn` } {}
    ? ( __eq f `host_tcp_open` ) { ^ `=tnn` } {}
    ? ( __eq f `host_port` ) { ^ `=n` } {}
    ? ( __eq f `host_udp_recv` ) { ^ `=nwnww` } {}
    ? ( __eq f `host_udp_reply` ) { ^ `=nrr` } {}
    ? ( __eq f `host_accept` ) { ^ `=nw` } {}
    ? ( __eq f `host_file_open` ) { ^ `=t` } {}
    ? ( __eq f `host_read` ) { ^ `=nwnn` } {}
    ? ( __eq f `host_write` ) { ^ `=nrnn` } {}
    ? ( __eq f `host_close` ) { ^ `=n` } {}
    ? ( __eq f `host_poll` ) { ^ `=rwnn` } {}
    ? ( __eq f `host_catch_signals` ) { ^ `=` } {}
    ? ( __eq f `host_signal` ) { ^ `=` } {}
    ? ( __eq f `host_run_as` ) { ^ `=t` } {}
    ? ( __eq f `host_random` ) { ^ `=` } {}
    ^ ``
}

// Does the host write over a Vec of the call `f`'s?
@ __host_fills s f → b { ^ > ( nurl_str_find ( __host_call f ) `w` ) 0 }

// A host call's operands from `j` on, in order, then `rest`: a number read;
// a text's or a Vec's length read, checked live; a Vec changed through a
// borrow, an element of it any number (as `vec_set`'s). (C.Elab's
// `hostArgsS`, its fresh variables in the same order.)
@ __host_args TlMod m inout TlSt t s f s kinds i r i off i n i j s rest Pre fpre → !String String {
    ? >= j n { ^ ( __ok ( string_from rest ) ) } {}
    : ( Slice u ) kv ( slice_of_str kinds )
    : i kd ( slice_byte kv + j 1 )
    : s o ( __opw m t r off 3 n j )
    ? & ( __isc o ) | == kd 110 == kd 116 { ^ ( __host_args m t f kinds r off n + j 1 rest fpre ) } {}
    ? == kd 110 {
        : Pre pre ( __pre_new )
        : String e \ ( __operand m t o T pre )
        : i y ( __fresh t )
        : String st \ ( __host_args m t f kinds r off n + j 1 rest fpre )
        : String lt ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns y ) ) ( string_data e ) ( string_data st ) )
        ^ ( __ok ( __wrap pre ( string_data lt ) ) )
    } {}
    ? == kd 119 {
        : i c ( __lit_temp t )
        : i y \ ( __rd m t o fpre )
        : String ed ( __edit_at m t o y ( string_data ( __f1 `(.set .any %)` ( string_data ( __ns c ) ) ) ) )
        : String st \ ( __host_args m t f kinds r off n + j 1 rest fpre )
        ^ ( __ok ( __seq ( string_data ed ) ( string_data st ) ) )
    } {}
    : i tt ( __fresh t )
    : String e \ ( __read m t f o fpre )
    : String st \ ( __host_args m t f kinds r off n + j 1 rest fpre )
    ^ ( __ok ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) ) )
}

// A framebuffer or a block of samples handed to the host for the call
// alone (canvas_present, audio_out_push): the Vec's length read, checked
// live, as a text written out is; the host keeps nothing.
@ __host_vec_read s f → b {
    ^ | ( __eq f `canvas_present` ) ( __eq f `audio_out_push` )
}

// Two texts compared or searched: a number answered.
@ __rt_text_cmp s f → b {
    ^ | | | | ( __eq f `nurl_str_eq` ) ( __eq f `nurl_str_cmp` ) ( __eq f `nurl_str_starts` ) ( __eq f `nurl_str_ends` ) ( __eq f `nurl_str_find` )
}

// AGORA-1111: the stdout printer `f` is, in the values mode: 1 a print, 2
// a print and a newline; 0 none (stderr is no event of the model's).
@ __vout s f → i {
    ? | ( __eq f `nurl_print` ) ( __eq f `nurl_print_int` ) { ^ 1 } {}
    ? | | ( __eq f `nurl_println` ) ( __eq f `nurl_println_int` ) ( __eq f `puts` ) { ^ 2 } {}
    ^ 0
}

// The event of a number printed: the value layer's read of variable `w`
// (`v<k>`), typed, or "" when it is none.
@ __vnum TlMod m inout TlSt t s w → String {
    ? ! ( __vref w ) { ^ ( string_new ) } {}
    : i k ( __pint_from w 1 )
    : String it ( __vity ( __vtyd m . t p k `` ) )
    ? == 0 ( string_len it ) { ^ ( string_new ) } {}
    ^ ( __f2 `(.tvar % %)` ( string_data it ) ( string_data ( __ns ( __var t k ) ) ) )
}

// The number `nurl_str_int` was given for the text in variable `w`, the
// operand word of its `let <w> call nurl_str_int 1 <y>`, or "": only when
// statement `r`, which reads the text, follows that conversion with
// nothing between them that runs (`line`, `drop`), so that `y` still holds
// the number the digits are of. Else the text is read as the bytes it
// holds, made when the conversion ran.
@ __vstrint TlMod m TlSt t s w i r → s {
    ? ! ( __vref w ) { ^ `` } {}
    : String ids ( __from w 1 )
    : i p . t p
    : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m p ) )
    : i ns - ( vec_len [i] . fn wstart ) 1
    : ~ i k 0
    ~ < k ns {
        ? & >= ( core_nwords fn k ) 6 & & ( __eq ( core_word fn k 0 ) `let` ) ( __eq ( core_word fn k 2 ) `call` ) ( __eq ( core_word fn k 3 ) `nurl_str_int` ) {
            ? ( __eq ( core_word fn k 1 ) ( string_data ids ) ) {
                ? | < r 0 >= k r { ^ `` } {}
                : ~ i q + k 1
                ~ < q r {
                    : s wq ( core_word fn q 0 )
                    ? ! | | | ( __eq wq `line` ) ( __eq wq `drop` ) ( __eq wq `nop` ) == 0 ( nurl_str_len wq ) { ^ `` } {}
                    = q + q 1
                }
                ^ ( core_word fn k 5 )
            } {}
        } {}
        = k + k 1
    }
    ^ ``
}

// The bytes of statement r's literal (its values word `@0=x<hex>`), as a
// Lean list, a newline after them when `nl`; "" when it has none.
@ __vbytes TlMod m i p i r b nl → String {
    : ~ i q 0
    : i nv ( __nvw m p r )
    ~ < q nv {
        : s vw ( __vw m p r q )
        ? ( __sw vw `@0=x` ) {
            : ( Slice u ) hx ( slice_of_str vw )
            : i n ( slice_len [u] hx )
            // (two digits a byte: an odd count is no literal's)
            ? != 0 % - n 4 2 { ^ ( string_new ) } {}
            : String o ( string_from `[` )
            : ~ i j 4
            ~ < + j 1 n {
                : i hi ( __vhex ( slice_byte hx j ) )
                : i lo ( __vhex ( slice_byte hx + j 1 ) )
                ? | < hi 0 < lo 0 { ^ ( string_new ) } {}
                ? > j 4 { ( string_push_str o `, ` ) } {}
                ( string_push_int o + * hi 16 lo )
                = j + j 2
            }
            ? nl { ( string_push_str o ? > n 4 `, 10` `10` ) } {}
            ( string_push_str o `]` )
            ^ o
        } {}
        = q + q 1
    }
    ^ ( string_new )
}

// AGORA-1117 (values): a text call's pieces, `F.TPart`s in order: a
// literal operand's bytes, or the string a binding holds.
@ __vtext_parts TlMod m inout TlSt t i r i off i n → !String String {
    : i p . t p
    : i rr ? < r 0 - -1 r r
    : ~ String o ( string_new )
    : ~ i j 0
    ~ < j n {
        : s op ( __rw m t r off + 3 j )
        ? > j 0 { ( string_push_str o `, ` ) } {}
        ? ( __eq op `c` ) {
            : String bs ( __vbytes_at m p rr j )
            ? == 0 ( string_len bs ) { ^ @ !String String { F ( __u m p `a literal whose bytes the values IR does not carry` ) } } {}
            ( string_push_str o `.lit ` )
            ( string_push_str o ( string_data bs ) )
        } {
            ? ( __has op `/` ) { ^ @ !String String { F ( __u m p `a field's text as a piece (values)` ) } } {}
            : i y \ ( __pvar m t op )
            ( string_push_str o `.str ` )
            ( string_push_str o ( string_data ( __ns y ) ) )
        }
        = j + j 1
    }
    ^ @ !String String { T o }
}

// AGORA-1117: the bytes of statement r's literal operand k (its values
// word `@k=x<hex>`), as a Lean list; "" when it has none.
@ __vbytes_at TlMod m i p i r i k → String {
    : ~ i q 0
    : i nv ( __nvw m p r )
    : String pre ( string_from `@` )
    ( string_push_int pre k )
    ( string_push_str pre `=x` )
    ~ < q nv {
        : s vw ( __vw m p r q )
        ? ( __sw vw ( string_data pre ) ) {
            : ( Slice u ) hx ( slice_of_str vw )
            : i n ( slice_len [u] hx )
            : i st ( string_len pre )
            // (two digits a byte: an odd count is no literal's)
            ? != 0 % - n st 2 { ^ ( string_new ) } {}
            : String o ( string_from `[` )
            : ~ i j st
            ~ < + j 1 n {
                : i hi ( __vhex ( slice_byte hx j ) )
                : i lo ( __vhex ( slice_byte hx + j 1 ) )
                ? | < hi 0 < lo 0 { ^ ( string_new ) } {}
                ? > j st { ( string_push_str o `, ` ) } {}
                ( string_push_int o + * hi 16 lo )
                = j + j 2
            }
            ( string_push_str o `]` )
            ^ o
        } {}
        = q + q 1
    }
    ^ ( string_new )
}

@ __vhex i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    ? & >= c 97 <= c 102 { ^ - c 87 } {}
    ? & >= c 65 <= c 70 { ^ - c 55 } {}
    ^ -1
}

// (no variable: `x`, `dest` given none; no id can be it, the reader
// bounds them)
@ __nil → i { ^ - -9223372036854775807 1 }

@ __xf inout TlSt t i x → i { ^ ? == x ( __nil ) ( __fresh t ) x }

@ __ok String x → !String String { ^ @ !String String { T x } }

// (AGORA-1187) Is statement `r`, a call at word `off`, `let X call …` (its
// words from 2) whose `X` is a number (`__int_ty` of its type)? The result
// a print gives back, untracked.
@ __num_dest TlMod m inout TlSt t i r i off → b {
    ? != off 2 { ^ F } {}
    ? ! ( __eq ( __rw m t r 0 0 ) `let` ) { ^ F } {}
    : s w1 ( __rw m t r 0 1 )
    ? ! ( __isdig w1 ) { ^ F } {}
    : i id ( __pint w1 )
    ? ! ( __vhas m . t p id ) { ^ F } {}
    ^ ( __int_ty ( __vtyd m . t p id `` ) )
}

// intrinsic: a standard-library call A2 has a construct for (the call's
// words: statement `r` from `off`), into `x` (`__nil`: none), then `rest`; ""
// when it is none.
@ __intrinsic TlMod m inout TlSt t i r i off s rest i x → !String String {
    : Pre fpre ( __pre_new )
    : String got \ ( __intrinsic_ m t r off rest x fpre )
    ? == 0 ( string_len got ) { ^ @ !String String { T got } } {}
    ^ @ !String String { T ( __wrap fpre ( string_data got ) ) }
}

@ __intrinsic_ TlMod m inout TlSt t i r i off s rest i x0 Pre fpre → !String String {
    : i p . t p
    : s f ( __rw m t r off 1 )
    : i n ( __pcount ( __rw m t r off 2 ) )
    : ~ i x x0
    ? & . m threaded ( __eq f `thread_spawn_owned` ) {
        // A3: a spawn is a call of the closure code's spawn wrapper (A3
        // runs a call of a spawned function as a new thread, the call's
        // temporary set to 0); the closure moves to it (its `sink`
        // parameter), and the result is the ok variant around a handle
        ? != n 1 { ^ @ !String String { F ( __u m p `thread_spawn_owned of other than one closure` ) } } {}
        : s op ( __opw m t r off 3 n 0 )
        ? ! ( __vref op ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a spawn of %` op ) ) ) } } {}
        : i id ( __pint_from op 1 )
        : ( Vec i ) sv ( vec_at [( Vec i )] . m sendv p )
        : ~ i q 0
        ~ & < q ( vec_len [i] sv ) != ( vec_at [i] sv q ) id { = q + q 1 }
        ? >= q ( vec_len [i] sv ) { ^ @ !String String { F ( __u m p `a spawned closure whose literal is not in the function` ) } } {}
        : i code ( vec_at [i] ( vec_at [( Vec i )] . m sendc p ) q )
        : ~ i wj 0
        ~ != ( vec_at [i] . m spawned wj ) code { = wj + wj 1 }
        : String vl \ ( __vlean m t id )
        : i sigma \ ( __fn_sigma ( string_data vl ) )
        : i old ( vec_at [i] . t wsig wj )
        ? & >= old 0 != old sigma { ^ @ !String String { F ( __u m p `a closure code spawned at two closure types` ) } } {}
        ( vec_put [i] . t wsig wj sigma )
        : i tt ( __fresh t )
        : i c \ ( __pvar m t op )
        : String w ( __f1 `@W%@` ( string_data ( __ns wj ) ) )
        ? == x ( __nil ) {
            ^ ( __ok ( __f4 `(.letcall % % [%] %)` ( string_data ( __ns tt ) ) ( string_data w ) ( string_data ( __ns c ) ) rest ) )
        } {}
        : i u ( __fresh t )
        : String e \ ( __lean_ty m t `%ThreadErr` )
        : String us ( __ns u )
        : String k2 ( __f4 `(.letv % (.expr (.lit 0)) (.letv % (.inr % %) ` ( string_data us ) ( string_data ( __ns x ) ) ( string_data e ) ( string_data us ) )
        ^ ( __ok ( __f5 `(.letcall % % [%] %%)))` ( string_data ( __ns tt ) ) ( string_data w ) ( string_data ( __ns c ) ) ( string_data k2 ) rest ) )
    } {}
    ? & . m threaded ( __eq f `thread_join` ) {
        // A3: a join reads the handle (an integer) and answers a number
        ? != n 1 { ^ @ !String String { F ( __u m p `thread_join of other than one handle` ) } } {}
        : s op ( __opw m t r off 3 n 0 )
        ? ! ( __vref op ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a join of %` op ) ) ) } } {}
        : i y \ ( __pvar m t op )
        : i u ( __fresh t )
        ? == x ( __nil ) {
            ^ ( __ok ( __f3 `(.letv % (.expr (.var %)) %)` ( string_data ( __ns u ) ) ( string_data ( __ns y ) ) rest ) )
        } {}
        ^ ( __ok ( __f4 `(.letv % (.expr (.var %)) (.letv % (.expr .any) %))` ( string_data ( __ns u ) ) ( string_data ( __ns y ) ) ( string_data ( __ns x ) ) rest ) )
    } {}
    // (a result the call is bound to, a number: `__num_dest`, bound to an
    // untracked number after the reads below; any other is no print's)
    : b ndest | == x ( __nil ) ( __num_dest m t r off )
    : i vo ? g_tl_vals ( __vout f ) 0
    ? & & != vo 0 == n 1 ndest {
        // (values mode, AGORA-1111: the print is an event before its reads:
        // the number, or the literal's bytes, or the number whose digits
        // `nurl_str_int` made; it erases to the reads' translation)
        : s op ( __opw m t r off 3 n 0 )
        : ~ String ev ( string_new )
        ? ( __rt_num_out f ) { = ev ( __vnum m t op ) } {
            ? ( __isc op ) {
                : String bs ( __vbytes m p r == vo 2 )
                ? > ( string_len bs ) 0 { = ev ( __f1 `.texts %` ( string_data bs ) ) } {}
            } {
                : s si ( __vstrint m t op r )
                ? & == 0 ( nurl_str_len si ) ( __vref op ) {
                    // (AGORA-1117: a string a binding holds: its bytes)
                    : i ky ( __pint_from op 1 )
                    : s yty ( __vtyd m . t p ky `` )
                    ? | ( __eq yty `i8*` ) ( __eq yty `%String` ) {
                        = ev ( __f2 `.outv % %` ( string_data ( __ns ( __var t ky ) ) ) ? == vo 2 `true` `false` )
                    } {}
                } { = ev ( __vnum m t si ) }
            }
        }
        ? == 0 ( string_len ev ) { ^ @ !String String { F ( __u m p `a print of no literal, number or number's digits` ) } } {}
        ? & ! ( __sw ( string_data ev ) `.texts` ) ! ( __sw ( string_data ev ) `.outv` ) { = ev ( __f2 `.outs % %` ( string_data ev ) ? == vo 2 `true` `false` ) } {}
        = g_tl_vals F
        : String inner \ ( __intrinsic_ m t r off rest x fpre )
        = g_tl_vals T
        ^ ( __ok ( __f2 `(% %)` ( string_data ev ) ( string_data ? == 0 ( string_len inner ) ( string_from rest ) inner ) ) )
    } {}
    // (AGORA-1187: a result it is bound to, a number, `__num_dest`: an
    // untracked number, bound after the reads; before, the call fell back to
    // `__call`'s retry with no result, which left it unbound)
    : ~ String brest ( string_from rest )
    ? != x ( __nil ) { = brest ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest ) } {}
    ? & & ( __rt_num_out f ) == n 1 ndest {
        // it reads a scalar: nothing of memory to check past the read (a
        // field's, `( nurl_print_int . st n )`, read through the struct's
        // pairs into a temporary of `fpre` first, AGORA-1187)
        ? ( __isc ( __opw m t r off 3 n 0 ) ) { ^ @ !String String { T brest } } {}
        : i y ( __fresh t )
        : String o \ ( __operand m t ( __opw m t r off 3 n 0 ) T fpre )
        ^ ( __ok ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns y ) ) ( string_data o ) ( string_data brest ) ) )
    } {}
    ? & & | ( __rt_text_out f ) ( __host_vec_read f ) == n 1 ndest {
        // it reads its argument: the read checked live (a literal, or
        // (AGORA-1187) a global's text, a constant from a literal: static
        // text, nothing of memory to read; C.Elab's textOutP)
        ? | ( __isc ( __opw m t r off 3 n 0 ) ) & ! g_tl_vals ( __sw ( __opw m t r off 3 n 0 ) `g:` ) { ^ @ !String String { T brest } } {}
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        : String ty \ ( __rd_ty m t ( __opw m t r off 3 n 0 ) )
        : String ys ( __ns y )
        : ~ String e ( __f1 `(.var %)` ( string_data ys ) )
        ? ( __sw ( string_data ty ) `(.slice` ) { = e ( __f1 `(.slen %)` ( string_data ys ) ) } {
            ? ( __sw ( string_data ty ) `(.vec` ) { = e ( __f1 `(.len %)` ( string_data ys ) ) } {}
        }
        : i tt ( __fresh t )
        ^ ( __ok ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data brest ) ) )
    } {}
    ? | | & ( __eq f `nurl_str_cat` ) == n 2 & ( __eq f `nurl_str_cat3` ) == n 3 & ( __eq f `nurl_str_cat4` ) == n 4 {
        // a fresh string from the ones it reads: each read checked live
        = x ( __xf t x )
        : ~ String st ( __new_s m t x `.new .int` rest )
        ? g_tl_vals {
            // (values, AGORA-1117: the text of its pieces, in order)
            : String parts \ ( __vtext_parts m t r off n )
            = st ( __new_s m t x ( string_data ( __f1 `.text [%]` ( string_data parts ) ) ) rest )
        } {}
        : ~ i j 0
        ~ < j n {
            : s op ( __rw m t r off + 3 j )
            ? ! ( __eq op `c` ) {
                : i tt ( __fresh t )
                : String e \ ( __read m t f op fpre )
                = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
            } {}
            = j + j 1
        }
        ^ ( __ok st )
    } {}
    ? & ( __eq f `string_new` ) == n 0 {
        // (AGORA-1306) an empty string: a fresh buffer, its NUL in place
        // (B.string_new_refines); not translated in the values mode yet
        ? g_tl_vals { ^ @ !String String { F ( __u m p `string_new (values)` ) } } {}
        = x ( __xf t x )
        ^ ( __ok ( __new_s m t x `.new .int` rest ) )
    } {}
    ? & | ( __eq f `string_with_cap` ) ( __eq f `rand_hex_str` ) == n 1 {
        // (AGORA-1327: rand_hex_str the same, a fresh String of hex digits
        // or the panic where the C runtime's CSPRNG fails: an assumed row of
        // B.summaryTable, over nurl_rand_fill; C.Elab's intrP)
        // (AGORA-1306) an empty string with room for a count of bytes: the
        // count read first (a number: a field's projection, checked live),
        // then the count or size check's panic, or a fresh buffer bound as
        // string_new binds one (B.string_with_cap_refines; C.Elab's
        // intrStringP); not translated in the values mode yet
        ? g_tl_vals { ^ @ !String String { F ( __u m p `string_with_cap (values)` ) } } {}
        = x ( __xf t x )
        : Pre pre ( __pre_new )
        : String _o \ ( __operand m t ( __opw m t r off 3 n 0 ) T pre )
        : String st ( __f1 `(.ite .any % .panic)` ( string_data ( __new_s m t x `.new .int` rest ) ) )
        ^ ( __ok ( __wrap pre ( string_data st ) ) )
    } {}
    ? & ( __eq f `string_eq` ) == n 2 {
        // (AGORA-1306) two strings compared (B.string_eq_refines): each
        // read, checked live, then a number the model does not track, as
        // nurl_str_eq's; not translated in the values mode yet
        ? g_tl_vals { ^ @ !String String { F ( __u m p `string_eq (values)` ) } } {}
        : ~ String st ? == x ( __nil ) ( string_from rest ) ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest )
        : ~ i j 0
        ~ < j n {
            : s op ( __rw m t r off + 3 j )
            ? ! ( __eq op `c` ) {
                : i tt ( __fresh t )
                : String e \ ( __read m t f op fpre )
                = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
            } {}
            = j + j 1
        }
        ^ ( __ok st )
    } {}
    ? & ( __eq f `nurl_read_line` ) == n 0 {
        // (AGORA-1187) a line of stdin: a fresh string
        // (B.nurl_read_line_refines); the input the values mode does not carry
        ? g_tl_vals { ^ @ !String String { F ( __u m p `a line of stdin (values)` ) } } {}
        = x ( __xf t x )
        ^ ( __ok ( __new_s m t x `.new .int` rest ) )
    } {}
    ? & ( __eq f `nurl_read_file` ) == n 1 {
        // (AGORA-1187) a file's text: a fresh string, its path read first,
        // checked live (B.nurl_read_file_refines; an error ends the
        // process); the file's bytes the values mode does not carry
        ? g_tl_vals { ^ @ !String String { F ( __u m p `a file's text (values)` ) } } {}
        = x ( __xf t x )
        : ~ String st ( __new_s m t x `.new .int` rest )
        : s op ( __rw m t r off 3 )
        ? ! ( __eq op `c` ) {
            : i tt ( __fresh t )
            : String e \ ( __read m t f op fpre )
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
        } {}
        ^ ( __ok st )
    } {}
    ? | & ( __rt_text_cmp f ) == n 2 & ( __eq f `nurl_str_to_int` ) == n 1 {
        // it reads its text arguments, each read checked live, and answers
        // a number the model does not track (AGORA-1030's `.any`)
        : ~ String st ? == x ( __nil ) ( string_from rest ) ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest )
        : ~ i j 0
        ~ < j n {
            : s op ( __rw m t r off + 3 j )
            ? ! ( __eq op `c` ) {
                : i tt ( __fresh t )
                : String e \ ( __read m t f op fpre )
                = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
            } {}
            = j + j 1
        }
        ^ ( __ok st )
    } {}
    ? & | | ( __eq f `slice_byte` ) ( __eq f `nurl_str_get` ) ( __eq f `string_get` ) == n 2 {
        // (AGORA-1015) the byte at an index of the view, or 0 past its end
        // (no panic): the view's read, checked live, then a number the
        // model does not track (B.slice_byte_refines); the index is a number,
        // its operand read first (a field's projection, checked live).
        // (AGORA-1337) nurl_str_get's the same, of a text
        // (B.nurl_str_get_refines); (AGORA-1327) string_get's of a
        // String, its length read (B.string_get_refines)
        : Pre pre ( __pre_new )
        : String _o \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre )
        : ~ String st ? == x ( __nil ) ( string_from rest ) ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest )
        : s op ( __opw m t r off 3 n 0 )
        ? ! ( __eq op `c` ) {
            : i tt ( __fresh t )
            : String e \ ( __read m t f op fpre )
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
        } {}
        ^ ( __ok ( __wrap pre ( string_data st ) ) )
    } {}
    ? & ( __eq f `slice_index_unquoted` ) == n 3 {
        // (AGORA-1312) the first index of the view at or past a number
        // holding a quote, a backslash or a control byte, or -1: as
        // slice_byte's, the two numbers' operands read first (a field's
        // projection, checked live), then the view's read, checked live,
        // then a number the model does not track
        // (B.slice_index_unquoted_refines; C.Elab's intrSliceP); not
        // translated in the values mode yet
        ? g_tl_vals { ^ @ !String String { F ( __u m p `slice_index_unquoted (values)` ) } } {}
        : Pre pre ( __pre_new )
        : String _o1 \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre )
        : String _o2 \ ( __operand m t ( __opw m t r off 3 n 2 ) T pre )
        : ~ String st ? == x ( __nil ) ( string_from rest ) ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest )
        : s op ( __opw m t r off 3 n 0 )
        ? ! ( __eq op `c` ) {
            : i tt ( __fresh t )
            : String e \ ( __read m t f op fpre )
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
        } {}
        ^ ( __ok ( __wrap pre ( string_data st ) ) )
    } {}
    ? & | ( __eq f `nurl_is_nan` ) ( __eq f `nurl_is_inf` ) == n 1 {
        // (AGORA-1310) the runtime's class of a double (isnan, isinf): the
        // number read, then a number the model does not track
        // (B.nurl_is_nan_refines, B.nurl_is_inf_refines)
        : ~ String st ? == x ( __nil ) ( string_from rest ) ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest )
        : s o ( __opw m t r off 3 n 0 )
        ? ! ( __isc o ) {
            : i y ( __fresh t )
            : String e \ ( __operand0 m t o )
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns y ) ) ( string_data e ) ( string_data st ) )
        } {}
        ^ ( __ok st )
    } {}
    ? & | | ( __eq f `nurl_free_count` ) ( __eq f `nurl_alloc_count` ) ( __eq f `nurl_argv_count` ) == n 0 {
        // the runtime's counters, and (AGORA-1187) the count of the
        // process's arguments: a number the model does not track
        ? == x ( __nil ) { ^ ( __ok ( string_from rest ) ) } {}
        ^ ( __ok ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest ) )
    } {}
    : s hk ( __host_call f )
    ? & > ( nurl_str_len hk ) 0 == n - ( nurl_str_len hk ) 1 {
        // (AGORA-1615) a call of the host by number: what it does with each
        // operand, then a number the model does not track
        ? g_tl_vals { ^ @ !String String { F ( __u m p ( string_data ( __f1 `% (values)` f ) ) ) } } {}
        : String st ? == x ( __nil ) ( string_from rest ) ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest )
        ^ ( __host_args m t f hk r off n 0 ( string_data st ) fpre )
    } {}
    ? | == n ( __host_num f ) & ( __eq f `canvas_open` ) == n 2 {
        // (AGORA-1187) a host call: the reads of its numbers, in order, then
        // a number the model does not track; canvas_open's a fresh Vec of
        // numbers (A2.NewEls: any), after a panic it may make first (the
        // window not opened: nothing changed yet)
        : b op ( __eq f `canvas_open` )
        ? op { = x ( __xf t x ) } {}
        : ( Vec String ) ys ( vec_new [String] )
        : ( Vec String ) es ( vec_new [String] )
        : ~ i j 0
        ~ < j n {
            : s o ( __opw m t r off 3 n j )
            ? ! ( __isc o ) {
                : i y ( __fresh t )
                : String e \ ( __operand0 m t o )
                ( vec_push [String] ys ( __ns y ) )
                ( vec_push [String] es e )
            } {}
            = j + j 1
        }
        : ~ String st ( string_new )
        ? op {
            = st ( __f2 `(.seq (.ite .any .skip .panic) (.letv % (.new .int) %))` ( string_data ( __ns x ) ) rest )
        } {
            = st ? == x ( __nil ) ( string_from rest ) ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest )
        }
        : ~ i k - ( vec_len [String] ys ) 1
        ~ >= k 0 {
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( vec_at [String] ys k ) ) ( string_data ( vec_at [String] es k ) ) ( string_data st ) )
            = k - k 1
        }
        ^ ( __ok st )
    } {}
    ? ( __ffi_text_leaf . m ir f n ) {
        // (AGORA-1310) a foreign function of a text and numbers alone
        // (`__ffi_text_ar`): as `nurl_str_to_int`, its text read, checked
        // live, then a number the model does not track; bound to other
        // than a number, it is no such call
        // (what it answers has no value in the model of what a program computes)
        ? g_tl_vals { ^ @ !String String { F ( __u m p ( string_data ( __f1 `% (values)` f ) ) ) } } {}
        ? == off 2 {
            ? ! ( __int_ty ( __vtyd m p ( __pint ( __rw m t r 0 1 ) ) `` ) ) {
                ^ @ !String String { F ( __u m p ( string_data ( __f1 `a foreign function of a text (%) bound to other than a number` f ) ) ) }
            } {}
        } {}
        : ~ String st ? == x ( __nil ) ( string_from rest ) ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest )
        : ~ i j 0
        ~ < j n {
            : s op ( __rw m t r off + 3 j )
            ? ! ( __eq op `c` ) {
                : i tt ( __fresh t )
                : String e \ ( __read m t f op fpre )
                = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
            } {}
            = j + j 1
        }
        ^ ( __ok st )
    } {}
    ? | & ( __ffi_of . m ir f ) == n ( __ffi_num_ar f ) & ( __scalar_prim . m ir f ) | == n ( __scalar_prim_ar f ) ( __vec_prim f ) {
        // (AGORA-1307) a foreign function of numbers alone (`__ffi_num_ar`),
        // or (AGORA-1644) a scalar instruction of the compiler's:
        // as a host call, the reads of its numbers, in order, then a
        // number the model does not track. Handed anything but numbers (a
        // literal, or a variable of a number type), or bound to other than
        // a number, it is no such call.
        // (what it answers has no value in the model of what a program computes)
        ? g_tl_vals { ^ @ !String String { F ( __u m p ( string_data ( __f1 `% (values)` f ) ) ) } } {}
        : ~ i j 0
        ~ < j n {
            : s o ( __opw m t r off 3 n j )
            ? ! | ( __isc o ) ( __is_cnum o ) {
                ? | ! ( __vref o ) ! ( __int_ty ( __vtyd m p ( __pint_from o 1 ) `` ) ) {
                    ^ @ !String String { F ( __u m p ( string_data ( __f1 `a foreign function of numbers (%) handed other than numbers` f ) ) ) }
                } {}
            } {}
            = j + j 1
        }
        ? == off 2 {
            ? ! ( __int_ty ( __vtyd m p ( __pint ( __rw m t r 0 1 ) ) `` ) ) {
                ^ @ !String String { F ( __u m p ( string_data ( __f1 `a foreign function of numbers (%) bound to other than a number` f ) ) ) }
            } {}
        } {}
        : ( Vec String ) ys ( vec_new [String] )
        : ( Vec String ) es ( vec_new [String] )
        = j 0
        ~ < j n {
            : s o ( __opw m t r off 3 n j )
            ? ! ( __isc o ) {
                : i y ( __fresh t )
                : String e \ ( __operand0 m t o )
                ( vec_push [String] ys ( __ns y ) )
                ( vec_push [String] es e )
            } {}
            = j + j 1
        }
        : ~ String st ? == x ( __nil ) ( string_from rest ) ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest )
        : ~ i k - ( vec_len [String] ys ) 1
        ~ >= k 0 {
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( vec_at [String] ys k ) ) ( string_data ( vec_at [String] es k ) ) ( string_data st ) )
            = k - k 1
        }
        ^ ( __ok st )
    } {}
    ? & | | ( __eq f `nurl_str_int` ) ( __eq f `nurl_str_float` ) ( __eq f `nurl_argv_get` ) == n 1 {
        // a number's digits: a fresh string, the number read first
        // (AGORA-1187: a double's too, `nurl_str_float`, whose text the
        // values mode does not carry: refused there)
        ? & g_tl_vals ( __eq f `nurl_str_float` ) { ^ @ !String String { F ( __u m p `the text of a double (values)` ) } } {}
        // (and an argument's text, `nurl_argv_get`, the index read first;
        // the process's arguments the values mode does not carry)
        ? & g_tl_vals ( __eq f `nurl_argv_get` ) { ^ @ !String String { F ( __u m p `the process's arguments (values)` ) } } {}
        = x ( __xf t x )
        ? & g_tl_vals ( __isc ( __opw m t r off 3 n 0 ) ) { ^ @ !String String { F ( __u m p `the digits of a constant (values)` ) } } {}
        ? ( __isc ( __opw m t r off 3 n 0 ) ) { ^ ( __ok ( __new_s m t x `.new .int` rest ) ) } {}
        : i y ( __fresh t )
        : String st ( __new_s m t x ? g_tl_vals ( string_data ( __f1 `.text [.num %]` ( string_data ( __ns y ) ) ) ) `.new .int` rest )
        // (AGORA-1187: a number field read through the pairs into a
        // temporary of `fpre` first)
        : String o \ ( __operand m t ( __opw m t r off 3 n 0 ) T fpre )
        ^ ( __ok ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns y ) ) ( string_data o ) ( string_data st ) ) )
    } {}
    ? & & ( __eq f `nurl_str_len` ) == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        = x ( __xf t x )
        : String e \ ( __read m t f ( __opw m t r off 3 n 0 ) fpre )
        ^ ( __ok ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns x ) ) ( string_data e ) rest ) )
    } {}
    ? & & ( __eq f `nurl_strdup` ) == n 1 ( __vref ( __opw m t r off 3 n 0 ) ) {
        // (AGORA-1187) nurlc's value clone of a struct, or of a `Vec` of
        // other than numbers: a deep copy (__deep_copy). (AGORA-2246: and of
        // a handle, or an enum with no payload, a number)
        : s sop ( __opw m t r off 3 n 0 )
        : String sty \ ( __vlean m t ( __pint_from sop 1 ) )
        ? | | | | ( __sw ( string_data sty ) `(.prod ` ) ( __sw ( string_data sty ) `(.sum ` ) ( __eq ( string_data sty ) `.int` ) ( __lib_share ( string_data sty ) ) & ( __sw ( string_data sty ) `(.vec ` ) ! ( __eq ( string_data sty ) `(.vec .int)` ) {
            = x ( __xf t x )
            : i y \ ( __pvar m t sop )
            ^ ( __deep_copy m t x y ( string_data sty ) rest )
        } {}
    } {}
    ? & | ( __eq f `string_to_lower` ) ( __eq f `string_to_upper` ) == n 1 {
        // (AGORA-1187) a string's bytes mapped into a fresh one: as
        // string_from's, the string read, checked live, then a fresh buffer
        // (B.string_to_lower_refines, B.string_to_upper_refines; C.Elab's
        // intrStringP); not translated in the values mode yet
        ? g_tl_vals { ^ @ !String String { F ( __u m p ( string_data ( __f1 `% (values)` f ) ) ) } } {}
        = x ( __xf t x )
        : ~ String st ( __new_s m t x `.new .int` rest )
        : s op ( __opw m t r off 3 n 0 )
        ? ! ( __isc op ) {
            : i tt ( __fresh t )
            : String e \ ( __read m t f op fpre )
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
        } {}
        ^ ( __ok st )
    } {}
    ? & ( __eq f `string_from_slice` ) == n 3 {
        // (AGORA-1312) a window of a view copied into a fresh string: its
        // two numbers' operands read first (a field's projection, checked
        // live), then a fresh buffer bound as string_from binds one, the
        // view read before it, checked live (B.string_from_slice_refines;
        // C.Elab's intrStringP); not translated in the values mode yet
        ? g_tl_vals { ^ @ !String String { F ( __u m p `string_from_slice (values)` ) } } {}
        = x ( __xf t x )
        : Pre pre ( __pre_new )
        : String _o1 \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre )
        : String _o2 \ ( __operand m t ( __opw m t r off 3 n 2 ) T pre )
        : ~ String st ( __new_s m t x `.new .int` rest )
        : s op ( __opw m t r off 3 n 0 )
        ? ! ( __eq op `c` ) {
            : i tt ( __fresh t )
            : String e \ ( __read m t f op fpre )
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
        } {}
        ^ ( __ok ( __wrap pre ( string_data st ) ) )
    } {}
    ? & ( __eq f `string_substr` ) == n 3 {
        // (AGORA-1187) a window of a string copied into a fresh one: its two
        // numbers' operands read first (a field's projection, checked live),
        // then a fresh buffer bound as string_from binds one, the string
        // read before it, checked live (B.string_substr_refines; C.Elab's
        // intrStringP); not translated in the values mode yet
        ? g_tl_vals { ^ @ !String String { F ( __u m p `string_substr (values)` ) } } {}
        = x ( __xf t x )
        : Pre pre ( __pre_new )
        : String _o1 \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre )
        : String _o2 \ ( __operand m t ( __opw m t r off 3 n 2 ) T pre )
        : ~ String st ( __new_s m t x `.new .int` rest )
        : s op ( __opw m t r off 3 n 0 )
        ? ! ( __isc op ) {
            : i tt ( __fresh t )
            : String e \ ( __read m t f op fpre )
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
        } {}
        ^ ( __ok ( __wrap pre ( string_data st ) ) )
    } {}
    ? & | ( __eq f `string_from` ) ( __eq f `nurl_strdup` ) == n 1 {
        // a fresh owned String (or raw text) copied from the text it reads
        = x ( __xf t x )
        : ~ String st ( __new_s m t x `.new .int` rest )
        ? g_tl_vals {
            : String parts \ ( __vtext_parts m t r off n )
            = st ( __new_s m t x ( string_data ( __f1 `.text [%]` ( string_data parts ) ) ) rest )
        } {}
        ? ! ( __isc ( __opw m t r off 3 n 0 ) ) {
            : i tt ( __fresh t )
            : String e \ ( __read m t f ( __opw m t r off 3 n 0 ) fpre )
            = st ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data st ) )
        } {}
        ^ ( __ok st )
    } {}
    ? & & ( __eq f `string_data` ) == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        = x ( __xf t x )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        ^ ( __ok ( __f3 `(.letv % (.view %) %)` ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) )
    } {}
    ? & ( __eq f `slice_of_str` ) == n 1 {
        // (AGORA-1187) the text's view, measured: a copy of a view argument;
        // owned text is handed to it as a view first, as to any parameter
        // that only reads it, and a literal is its static text (`Rhs.slit`,
        // AGORA-1243), its bytes where the IR has them
        // (B.slice_of_str_refines; C.Elab's intrSliceP)
        = x ( __xf t x )
        : s sop ( __opw m t r off 3 n 0 )
        ? ( __isc sop ) {
            : String lbs ( __vbytes_at m p ? < r 0 - -1 r r 0 )
            ? & g_tl_vals == 0 ( string_len lbs ) { ^ @ !String String { F ( __u m p `a literal whose bytes the values IR does not carry` ) } } {}
            : i lv ( __fresh t )
            ^ ( __ok ( __f5 `(.letv % (.slit %) (.letv % (.var %) %))` ( string_data ( __ns lv ) ) ? == 0 ( string_len lbs ) `[]` ( string_data lbs ) ( string_data ( __ns x ) ) ( string_data ( __ns lv ) ) rest ) )
        } {}
        : i y \ ( __rd m t sop fpre )
        : String ty \ ( __rd_ty m t sop )
        ? ( __eq ( string_data ty ) `(.slice .int)` ) {
            ^ ( __ok ( __f3 `(.letv % (.var %) %)` ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) )
        } {}
        ? ! ( __eq ( string_data ty ) `(.vec .int)` ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `slice_of_str of a %` ( string_data ty ) ) ) ) } } {}
        : i tv ( __fresh t )
        ^ ( __ok ( __f5 `(.letv % (.view %) (.letv % (.var %) %))` ( string_data ( __ns tv ) ) ( string_data ( __ns y ) ) ( string_data ( __ns x ) ) ( string_data ( __ns tv ) ) rest ) )
    } {}
    ? & & ( __eq f `string_len` ) == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        = x ( __xf t x )
        : s sop ( __opw m t r off 3 n 0 )
        : i y \ ( __rd m t sop fpre )
        // (AGORA-1054: a String held as a view, a lending capture: `slen`)
        : b sl & & . t closure ( __vref sop ) ( __lend_var m t ( __pint_from sop 1 ) )
        ^ ( __ok ( __f4 `(.letv % (.expr (% %)) %)` ( string_data ( __ns x ) ) ? sl `.slen` `.len` ( string_data ( __ns y ) ) rest ) )
    } {}
    ? & ( __sw f `vec_new__` ) == n 0 {
        = x ( __xf t x )
        : String el \ ( __vec_elem m t f `vec_new__` )
        ^ ( __ok ( __new_s m t x ( string_data ( __f1 `.new %` ( string_data el ) ) ) rest ) )
    } {}
    ? & & ( __sw f `vec_with_cap__` ) ( __int_ty ( string_data ( __from f 14 ) ) ) == n 1 {
        // (AGORA-1187) of numbers (B.vec_with_cap_refines): the capacity
        // read (a literal: nothing), then the size check's panic, or a fresh
        // Vec bound as __new_s binds one (at `x`, or at its immediate move
        // binding), grown at once through a borrow of it: vec_reserve's
        // regrow, a push of the number `c` holds and a cut back to the
        // length `k` read, through a borrow of a binding `.new` just made,
        // so fresh (`edit false`). (C.Elab's withCapS.) Of another element
        // it is a library function, assumed by a stub (C.Elab's vwcOtherB).
        // (the values mode has no borrow and no change through one: not
        // translated there)
        ? g_tl_vals { ^ @ !String String { F ( __u m p `vec_with_cap (values)` ) } } {}
        : String el \ ( __vec_elem m t f `vec_with_cap__` )
        ? ! ( __eq ( string_data el ) `.int` ) { ^ @ !String String { F ( __u m p `vec_with_cap of a non-scalar element` ) } } {}
        = x ( __xf t x )
        : Pre pre ( __pre_new )
        : String _o \ ( __operand m t ( __opw m t r off 3 n 0 ) T pre )
        : i b ( __fresh t )
        : i c ( __lit_temp t )
        : i k ( __fresh t )
        : ~ i y x
        : ~ String sr ( string_from rest )
        ( __ft_build m t )
        : b hit ( __moved_through t x )
        ? & hit ( __sw rest `(.letv ` ) {
            // (__new_s's fold: `rest` is `(.letv K (.var x) S)`)
            : ( Slice u ) rr ( slice_of_str rest )
            : i rn ( slice_len [u] rr )
            : ~ i kk 7
            : ~ b go T
            ~ go { ? < kk rn { : i ch ( slice_byte rr kk ) ? & >= ch 48 <= ch 57 { = kk + kk 1 } { = go F } } { = go F } }
            : String mid ( __f1 ` (.var %) ` ( string_data ( __ns x ) ) )
            : ( Slice u ) ms ( slice_of_str ( string_data mid ) )
            : i mn ( slice_len [u] ms )
            ? & > kk 7 <= + + kk mn 1 rn {
                : ~ b same T
                : ~ i q 0
                ~ & same < q mn { ? != ( slice_byte rr + kk q ) ( slice_byte ms q ) { = same F } {} = q + q 1 }
                ? same {
                    = y ( __pidx ( string_data ( __sl rest 7 kk ) ) )
                    = sr ( __sl rest + kk mn - rn 1 )
                } {}
            } {}
        } {}
        : String body ( string_from `(.letv ` )
        ( string_push_int body b ) ( string_push_str body ` (.borrow ` ) ( string_push_int body y ) ( string_push_str body `) (.letv ` )
        ( string_push_int body k ) ( string_push_str body ` (.expr (.len ` ) ( string_push_int body b ) ( string_push_str body `)) (.seq (.edit false ` )
        ( string_push_int body b ) ( string_push_str body ` (.push ` ) ( string_push_int body c ) ( string_push_str body `)) (.edit false ` )
        ( string_push_int body b ) ( string_push_str body ` (.trunc (.var ` ) ( string_push_int body k ) ( string_push_str body `))))))` )
        : String st ( __f3 `(.ite .any (.letv % (.new %) %) .panic)` ( string_data ( __ns y ) ) ( string_data el ) ( string_data ( __seq ( string_data body ) ( string_data sr ) ) ) )
        ^ ( __ok ( __wrap pre ( string_data st ) ) )
    } {}
    ? & & ( __sw f `box_new__` ) == n 1 ( __std_box m ( string_data ( __pct ( string_data ( __f1 `Box__%` ( string_data ( __from f 9 ) ) ) ) ) ) ) {
        // (AGORA-1299) `box_new x`: vec_new's node with the value pushed
        // (B.box_new_refines; C.Elab's intrBoxP). Raw text in a box is
        // refused (a view a Box would keep), and so is a literal of
        // anything but a number.
        : String el \ ( __vec_elem m t f `box_new__` )
        ? ( __sw ( string_data el ) `(.slice` ) { ^ @ !String String { F ( __u m p `raw text in a Box` ) } } {}
        : s yop ( __opw m t r off 3 n 0 )
        ? & ( __eq yop `c` ) ! ( __eq ( string_data el ) `.int` ) { ^ @ !String String { F ( __u m p `a literal boxed` ) } } {}
        = x ( __xf t x )
        : ~ i y 0
        ? ( __vref yop ) { = y \ ( __mv_operand m t yop ? < r 0 - -1 r r ) } { = y \ ( __argvar m t yop ) }
        ^ ( __ok ( __f4 `(.letv % (.new %) %)` ( string_data ( __ns x ) ) ( string_data el ) ( string_data ( __seq ( string_data ( __f2 `(.push % %)` ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) ) ) rest ) ) `` ) )
    } {}
    ? & & & ( __sw f `box_get__` ) == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) ( __std_box m ( string_data ( __pct ( string_data ( __f1 `Box__%` ( string_data ( __from f 9 ) ) ) ) ) ) ) {
        // (AGORA-1299) `box_get b`: element 0 lent (B.box_get_refines)
        = x ( __xf t x )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        ^ ( __ok ( __f3 `(.letv % (.at % (.lit 0)) %)` ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) )
    } {}
    ? & & ( __sw f `vec_push__` ) == n 2 == x ( __nil ) {
        // (AGORA-1677) the Vec a field of a struct holds: the field read
        // through the pairs, then the push through a borrow of it, as
        // string_push_str's is (`Stmt.edit`; the value layer has none)
        : s vop ( __opw m t r off 3 n 0 )
        : b fld ( __has vop `/` )
        ? & fld g_tl_vals { ^ @ !String String { F ( __u m p `a push into a field (values)` ) } } {}
        : i v ? fld \ ( __field_temp m t vop fpre ) \ ( __argvar m t vop )
        : s yop ( __opw m t r off 3 n 1 )
        // (AGORA-1009: a cursor over a local owner pushed by value: what
        // nurlc pushes, __mv_operand)
        : ~ i y 0
        // (AGORA-1677: a number a field holds is read out through the pairs)
        : b numf & & ( __has yop `/` ) ! g_tl_vals ( __int_ty ( string_data ( __from f 10 ) ) )
        ? numf { = y \ ( __num_field m t yop fpre ) } {
            ? ( __vref yop ) { = y \ ( __mv_operand m t yop ? < r 0 - -1 r r ) } { = y \ ( __argvar m t yop ) }
            // (AGORA-1644: a struct of numbers alone that a name is given:
            // copied, whoever lends it, and the name keeps its own)
            : ~ i yk -1
            ? ( __vref yop ) { = yk ( __pint_from yop 1 ) } {}
            ? & >= yk 0 ( __nums_field m t yk ) {
                : String nty \ ( __vlean m t yk )
                ( __pre_add fpre ( __fresh t ) ( string_data ( __f1 `.fst %` ( string_data ( __ns y ) ) ) ) )
                = y \ ( __any_nums m t ( string_data nty ) fpre )
            } {}
        }
        // (AGORA-2259) the element of a loop: the Vec it lies in keeps its own,
        // and the one it is pushed into is given a copy
        : b each & ( __vref yop ) ( __loop_elem m t ( __pint_from yop 1 ) )
        : i src y
        ? each { = y ( __fresh t ) } {}
        ? & fld ! each { ^ ( __push_field m t f ( __root_id vop ) v y yop rest ) } {}
        ? fld {
            : String cty \ ( __vlean m t ( __pint_from yop 1 ) )
            : String ps \ ( __push_field m t f ( __root_id vop ) v y yop rest )
            ^ ( __deep_copy m t y src ( string_data cty ) ( string_data ps ) )
        } {}
        : String vs ( __ns v )
        // (AGORA-1351: through the borrow it is, if it is one; the value
        // layer has no change through a borrow)
        : b thru ( __bound_lent m t ( __opw m t r off 3 n 0 ) )
        ? & thru g_tl_vals { ^ @ !String String { F ( __u m p `a push through a borrow (values)` ) } } {}
        : s pfm ? thru `(.edit true % (.push %))` `(.push % %)`
        : ~ String st ( __seq ( string_data ( __f2 pfm ( string_data vs ) ( string_data ( __ns y ) ) ) ) rest )
        ? each {
            : String cty \ ( __vlean m t ( __pint_from yop 1 ) )
            ^ ( __deep_copy m t y src ( string_data cty ) ( string_data st ) )
        } {}
        : String el \ ( __vec_elem m t f `vec_push__` )
        // (AGORA-1187) a library handle's share a match lends (its payload
        // read `.getr`, not taken), kept by the Vec: a share of its own, as
        // nurlc's copy hook makes one where it does not move it
        // (__nurl_cloneif_T); where it moves it, the enum's drop releases
        // the one A2 left there, the same count (C.Elab's vec_push rule)
        ? & & ( __lib_share ( string_data el ) ) ( __vref yop ) ( __payload_lent m p ( __pint_from yop 1 ) ) {
            : i cv ( __fresh t )
            : String cs ( __ns cv )
            : String inner ( __seq ( string_data ( __f2 pfm ( string_data vs ) ( string_data cs ) ) ) rest )
            : s cfm ( __share_clone ( string_data el ) )
            ^ ( __ok ( __f3 cfm ( string_data cs ) ( string_data ( __ns y ) ) ( string_data inner ) ) )
        } {}
        ? ( __eq ( string_data el ) `(.slice .int)` ) {
            // a raw string pushed where it is held in a value: the Vec keeps
            // a view of it (MEMORY.md §2.13)
            ? ( __eq ( __opw m t r off 3 n 1 ) `c` ) { ^ @ !String String { F ( __u m p `a literal string held in a Vec (no static strings in A2)` ) } } {}
            : String vl \ ( __vlean m t ( __pint_from ( __opw m t r off 3 n 1 ) 1 ) )
            ? ( __eq ( string_data vl ) `(.vec .int)` ) {
                // (AGORA-1076: a fresh one, which the Vec keeps and nothing
                // releases, is no view of anything: nurlc refuses it)
                : b fresh \ ( __fresh_text m t yop )
                ? fresh { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a fresh raw string kept by %: nothing releases it` f ) ) ) } } {}
                : i tt ( __fresh t )
                : String ts ( __ns tt )
                : String inner ( __seq ( string_data ( __f2 pfm ( string_data vs ) ( string_data ts ) ) ) rest )
                = st ( __f3 `(.letv % (.view %) %)` ( string_data ts ) ( string_data ( __ns y ) ) ( string_data inner ) )
            } {}
        } {}
        ^ ( __ok st )
    } {}
    ? & & | | ( __sw f `arc_new__` ) ( __sw f `arc_clone__` ) ( __sw f `arc_get__` ) == n 1 | ( __sw f `arc_new__` ) ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // (AGORA-1738) A3.1's `Arc`: the value moves into a fresh block
        // (`arcNew`), a new share (`arcClone`), the payload lent (`arcGet`),
        // read only where nurlc reads it in place (`__lent_taken`, as an
        // element of a Vec). Of a payload the term cannot show: refused, but
        // for a new share of a library handle the term has as a share whose
        // state it does not show (AGORA-2235, `__lib_opaque_ty`): one count
        // more of the same block, whatever that holds.
        : String at \ ( __lean_ty m t ( string_data ( __f1 `%%` ( string_data ( __f1 `Arc__%` ( string_data ( __from f ? ( __sw f `arc_clone__` ) 11 9 ) ) ) ) ) ) )
        : b hid & ( __sw f `arc_clone__` ) ( __eq ( string_data at ) `(.lk .int)` )
        ? & ! hid ! ( __sw ( string_data at ) `(.arc ` ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `% of a payload the term cannot show` f ) ) ) } } {}
        ? ( __sw f `arc_new__` ) {
            = x ( __xf t x )
            : i y \ ( __argvar m t ( __opw m t r off 3 n 0 ) )
            ^ ( __ok ( __new_s m t x ( string_data ( __f2 `.arcNew % %` ( string_data ( __sl ( string_data at ) 6 -1 ) ) ( string_data ( __ns y ) ) ) ) rest ) )
        } {}
        ? & ( __sw f `arc_get__` ) ! ( __eq ( string_data at ) `(.arc .int)` ) {
            : i cx ? == off 2 ( __pint ( __rw m t r 0 1 ) ) -1
            : String why ( __lent_taken m t r off f cx T )
            ? > ( string_len why ) 0 { ^ @ !String String { F ( __u m p ( string_data why ) ) } } {}
        } {}
        = x ( __xf t x )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        : s fm ? ( __sw f `arc_get__` ) `(.letv % (.arcGet %) %)` ( __share_clone ( string_data at ) )
        ^ ( __ok ( __f3 fm ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) )
    } {}
    ? & ( __sw f `chan_new__` ) == n 0 {
        // `lockNew` of a fresh queue and a 0 flag (A3.4)
        = x ( __xf t x )
        : i q ( __fresh t )
        : i k ( __fresh t )
        : i pp ( __fresh t )
        : String el \ ( __chan_elem m t ( string_data ( __from f 10 ) ) )
        : String qs ( __ns q )
        : String ks ( __ns k )
        : String ps ( __ns pp )
        : String a ( __f6 `(.letv % (.new %) (.letv % (.expr (.lit 0)) (.letv % (.pair % %) ` ( string_data qs ) ( string_data el ) ( string_data ks ) ( string_data ps ) ( string_data qs ) ( string_data ks ) )
        : String lr ( __f2 `.lockNew (.prod (.vec %) .int) %` ( string_data el ) ( string_data ps ) )
        : String body ( __new_s m t x ( string_data lr ) rest )
        : String res ( __f2 `%%)))` ( string_data a ) ( string_data body ) )
        ^ ( __ok res )
    } {}
    ? & & ( __sw f `Channel_share__` ) == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        = x ( __xf t x )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        ^ ( __ok ( __f3 `(.letv % (.lockClone %) %)` ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) )
    } {}
    ? & & ( __sw f `chan_send__` ) == n 2 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // the value moves to the back of the queue, as `vec_push` takes it
        : String _el \ ( __chan_elem m t ( string_data ( __from f 11 ) ) )
        : i y \ ( __argvar m t ( __opw m t r off 3 n 1 ) )
        = x ( __xf t x )
        : i ch \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        ^ ( __ok ( __f4 `(.letv % (.chanSend % %) %)` ( string_data ( __ns x ) ) ( string_data ( __ns ch ) ) ( string_data ( __ns y ) ) rest ) )
    } {}
    ? & & | ( __sw f `chan_recv__` ) ( __sw f `chan_try_recv__` ) == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // the head moves out as `some`, or `none`: an owned `sum int A`
        : s w ? ( __sw f `chan_recv__` ) `true` `false`
        = x ( __xf t x )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        ^ ( __ok ( __f4 `(.letv % (.chanRecv % %) %)` ( string_data ( __ns x ) ) w ( string_data ( __ns y ) ) rest ) )
    } {}
    ? & & ( __sw f `chan_close__` ) == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        = x ( __xf t x )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        ^ ( __ok ( __f3 `(.letv % (.chanClose %) %)` ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) )
    } {}
    ? & & ( __sw f `vec_len__` ) == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        = x ( __xf t x )
        : s vop ( __opw m t r off 3 n 0 )
        : i y \ ( __rd m t vop fpre )
        // (AGORA-1054: a Vec held as a view, a lending capture: `slen`)
        : b vsl & & . t closure ( __vref vop ) ( __lend_var m t ( __pint_from vop 1 ) )
        ^ ( __ok ( __f4 `(.letv % (.expr (% %)) %)` ( string_data ( __ns x ) ) ? vsl `.slen` `.len` ( string_data ( __ns y ) ) rest ) )
    } {}
    ? ( __sw f `slice_from_vec__` ) {
        : String el \ ( __vec_elem m t f `slice_from_vec__` )
        ? ( __has ( string_data el ) `(.slice` ) { ^ @ !String String { F ( __u m p `a slice of a Vec of views` ) } } {}
        ? & == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
            = x ( __xf t x )
            : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
            ^ ( __ok ( __f3 `(.letv % (.view %) %)` ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) )
        } {}
    } {}
    ? & & | ( __sw f `vec_set__` ) ( __sw f `vec_put__` ) == n 3 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // (AGORA-1102) a number stored at an index through the borrow the
        // callee is handed, the element it replaces dropped (A2's `edit`,
        // `set`, B.vec_set_refines); `vec_put`'s length check panics first,
        // before anything changes (B.vec_put_refines), and gives no value
        : b put ( __sw f `vec_put__` )
        : String el \ ( __vec_elem m t f ? put `vec_put__` `vec_set__` )
        : s eop ( __opw m t r off 3 n 2 )
        // (AGORA-2244) an element that owns something moves in as `vec_push`'s
        // does, and the one it replaces is dropped; out of range `vec_set`
        // drops the one it was handed (A2's `editSetOOB`). Left out: one with
        // a destructor, which A2 takes out and drops by itself; a raw text,
        // which the Vec keeps a view of; a literal; a cursor, which an
        // earlier or a later store may move its owner through (__mv_sites);
        // and a payload a match lends, which nurlc copies, but a share, whose
        // copy is one of its own, as `vec_push`'s rule has it.
        : b num ( __eq ( string_data el ) `.int` )
        : b lent & & ! num ( __vref eop ) ( __payload_lent m p ( __pint_from eop 1 ) )
        : ~ b left & put != x ( __nil )
        ? ! num {
            = left | | | left ( __has ( string_data el ) `.dtor` ) ( __sw ( string_data el ) `(.slice ` ) ( __eq eop `c` )
            = left | left & lent ! ( __lib_share ( string_data el ) )
            ? ( __vref eop ) { = left | left ( __store_cursor m t ( __pint_from eop 1 ) ) } {}
        } {}
        ? left {
            ^ @ !String String { F ( __u m p ( string_data ( __f2 `% of an element (%) the term has no store of` ? put `vec_put` `vec_set` ( string_data el ) ) ) ) }
        } {}
        : Pre pre ( __pre_new )
        : String i \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre )
        : i e \ ( __argvar m t eop )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        // (AGORA-2151: into a parameter only so changed, `m.nsp`, a read of
        // it: the buffer is live. AGORA-2258: or a number into a field of one)
        : s vw ( __opw m t r off 3 n 0 )
        : b only & & ( __eq ( string_data el ) `.int` ) >= ( __root_id vw ) 0 >= ( __mget . m nsp ( string_data ( __kio_key p ( __root_id vw ) ) ) ) 0
        : ~ String st ? only ( __f2 `(.letv % (.at % .any) .skip)` ( string_data ( __ns ( __fresh t ) ) ) ( string_data ( __ns y ) ) ) ( __edit_at m t vw y ( string_data ( __f2 `(.set % %)` ( string_data i ) ( string_data ( __ns e ) ) ) ) )
        ? lent {
            : i cv ( __fresh t )
            = st ( __edit_at m t vw y ( string_data ( __f2 `(.set % %)` ( string_data i ) ( string_data ( __ns cv ) ) ) ) )
            = st ( __f3 ( __share_clone ( string_data el ) ) ( string_data ( __ns cv ) ) ( string_data ( __ns e ) ) ( string_data st ) )
        } {}
        ? put { = st ( __f1 `(.ite .any % .panic)` ( string_data st ) ) } {}
        : ~ String rs ( string_from rest )
        ? != x ( __nil ) { = rs ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest ) } {}
        ^ ( __ok ( __wrap pre ( string_data ( __seq ( string_data st ) ( string_data rs ) ) ) ) )
    } {}
    ? & | & ( __sw f `vec_clear__` ) == n 1 & ( __sw f `vec_truncate__` ) == n 2 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // the callee changes the Vec through the borrow it is handed: its
        // elements past the new length dropped (A2's `edit`, `trunc`)
        : Pre pre ( __pre_new )
        : ~ String i ( string_from `(.lit 0)` )
        ? != n 1 { = i \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre ) } {}
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        : String st ( __edit_at m t ( __opw m t r off 3 n 0 ) y ( string_data ( __f1 `(.trunc %)` ( string_data i ) ) ) )
        : ~ String rs ( string_from rest )
        ? != x ( __nil ) { = rs ( __f2 `(.letv % (.expr .any) %)` ( string_data ( __ns x ) ) rest ) } {}
        ^ ( __ok ( __wrap pre ( string_data ( __seq ( string_data st ) ( string_data rs ) ) ) ) )
    } {}
    ? & & | & ( __sw f `vec_reserve__` ) == n 2 & ( __sw f `vec_shrink_to_fit__` ) == n 1 == x ( __nil ) ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // the buffer may move, its length unchanged: a push (which may
        // move it) and a cut back to the length it had, through the borrow
        : s pfx ? ( __sw f `vec_reserve__` ) `vec_reserve__` `vec_shrink_to_fit__`
        : String el \ ( __vec_elem m t f pfx )
        ? ! ( __eq ( string_data el ) `.int` ) {
            ^ @ !String String { F ( __u m p ( string_data ( __f1 `% of a non-scalar element` ( string_data ( __sl pfx 0 -2 ) ) ) ) ) }
        } {}
        : Pre pre ( __pre_new )
        ? == n 2 { : String _o \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre ) } {}
        : b self ( __edit_self m t ( __opw m t r off 3 n 0 ) )
        : ~ i b ( __fresh t )
        : i c ( __lit_temp t )
        : i k ( __fresh t )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        ? self { = b y } {}
        : String bs ( __ns b )
        : String ks ( __ns k )
        // (AGORA-1298: through a fresh borrow of the frame's own, `edit false`)
        : s eb ? ( __own_place m p ( __opw m t r off 3 n 0 ) ) `false` `true`
        : String a ( __f4 `(.letv % (.expr (.len %)) (.seq (.edit % % ` ( string_data ks ) ( string_data bs ) eb ( string_data bs ) )
        : ~ String st ( __f5 `%(.push %)) (.edit % % (.trunc (.var %)))))` ( string_data a ) ( string_data ( __ns c ) ) eb ( string_data bs ) ( string_data ks ) )
        ? ! self { = st ( __f3 `(.letv % (.borrow %) %)` ( string_data bs ) ( string_data ( __ns y ) ) ( string_data st ) ) } {}
        // a reserve's size checks may panic, before anything changes
        // (B.vec_reserve_refines): which one runs is a number A2 does not track
        ? ( __sw f `vec_reserve__` ) { = st ( __f1 `(.ite .any % .panic)` ( string_data st ) ) } {}
        ^ ( __ok ( __wrap pre ( string_data ( __seq ( string_data st ) rest ) ) ) )
    } {}
    ? & & & ( __eq f `string_push_str` ) == n 2 == x ( __nil ) ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // the String it is handed grows through the borrow, and only then
        // are the bytes of the text copied in
        : i c ( __lit_temp t )
        : i y0 \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        : ~ String st ( __edit_at m t ( __opw m t r off 3 n 0 ) y0 ( string_data ( __f1 `(.push %)` ( string_data ( __ns c ) ) ) ) )
        ? ! ( __eq ( __opw m t r off 3 n 1 ) `c` ) {
            : i y \ ( __rd m t ( __opw m t r off 3 n 1 ) fpre )
            : String ty \ ( __rd_ty m t ( __opw m t r off 3 n 1 ) )
            : String ys ( __ns y )
            : ~ String e ( string_new )
            ? ( __sw ( string_data ty ) `(.slice` ) { = e ( __f1 `(.slen %)` ( string_data ys ) ) } {
                ? ( __sw ( string_data ty ) `(.vec` ) { = e ( __f1 `(.len %)` ( string_data ys ) ) } {}
            }
            ? == 0 ( string_len e ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `string_push_str of a %` ( string_data ty ) ) ) ) } } {}
            : i tt ( __fresh t )
            = st ( __f3 `(.seq % (.letv % (.expr %) .skip))` ( string_data st ) ( string_data ( __ns tt ) ) ( string_data e ) )
        } {}
        ^ ( __ok ( __seq ( string_data st ) rest ) )
    } {}
    ? & & & | ( __eq f `string_push_char` ) ( __eq f `string_push_int` ) == n 2 == x ( __nil ) ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // (AGORA-1015) the String grows by one byte through the borrow; the
        // byte is a number the model does not track (B.string_push_char_refines),
        // its operand read first (a field's projection, checked live).
        // (AGORA-1306) A number's decimal text appended is the same push
        // (B.string_push_int_refines): A2 does not hold the bytes. The
        // values mode has no borrow and no change through one, and does not
        // carry the digits: not translated there
        ? & g_tl_vals ( __eq f `string_push_int` ) { ^ @ !String String { F ( __u m p `string_push_int (values)` ) } } {}
        : Pre pre ( __pre_new )
        : String _o \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre )
        : i c ( __lit_temp t )
        : i y0 \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        : String st ( __edit_at m t ( __opw m t r off 3 n 0 ) y0 ( string_data ( __f1 `(.push %)` ( string_data ( __ns c ) ) ) ) )
        ^ ( __ok ( __wrap pre ( string_data ( __seq ( string_data st ) rest ) ) ) )
    } {}
    ? & & & | ( __sw f `vec_free__` ) ( __eq f `string_free` ) == n 1 == x ( __nil ) ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // a sink that releases what it is handed (A2's `free`); in a
        // returned closure's code, of a copy of an owned capture
        // (AGORA-1054, __envown_copy)
        : s fop ( __opw m t r off 3 n 0 )
        : ~ i y \ ( __pvar m t fop )
        ? ( __vref fop ) { = y \ ( __envown_copy m t y ( __pint_from fop 1 ) ) } {}
        ^ ( __ok ( __seq ( string_data ( __f1 `(.free %)` ( string_data ( __ns y ) ) ) ) rest ) )
    } {}
    ? & & & ( __sw f `vec_get__` ) == n 2 ! ( __isc ( __opw m t r off 3 n 0 ) ) ( __int_ty ( string_data ( __from f 9 ) ) ) {
        // (AGORA-1329) `vec_get` of numbers: the index bound, `None` made,
        // and, in bounds, the element read (A2's `at`, never out of bounds
        // there) into `Some` (B.vec_get_refines). C.Elab's `vec_get__`
        // rule, its fresh variables in the same order.
        = x ( __xf t x )
        : Pre pre ( __pre_new )
        : String i \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        : i k ( __fresh t )
        : i z ( __fresh t )
        : i e ( __fresh t )
        : String kS ( __ns k )
        : String yS ( __ns y )
        : String xS ( __ns x )
        : String eS ( __ns e )
        : String zS ( __ns z )
        : s ks ( string_data kS )
        : s ys ( string_data yS )
        : s xs ( string_data xS )
        : s es ( string_data eS )
        : s zs ( string_data zS )
        : String it ( __f4 `(.ite (.lt (.var %) (.len %)) (.letv % (.at % ` ks ys es ys )
        : String it2 ( __f3 `(.var %)) (.assign % (.inr .int %))) .skip)` ks xs es )
        ( string_push_str it ( string_data it2 ) )
        : String tl ( __seq ( string_data it ) rest )
        : String body ( __f4 `(.letv % (.expr %) (.letv % (.expr (.lit 0)) (.letv % ` ks ( string_data i ) zs xs )
        : String b2 ( __f2 `(.inl % .int) %)))` zs ( string_data tl ) )
        ( string_push_str body ( string_data b2 ) )
        ^ ( __ok ( __wrap pre ( string_data body ) ) )
    } {}
    ? & & ( __sw f `vec_at__` ) == n 2 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        // a bounds-checked element read (A2's `at`, which lends the element
        // in place). A number or a view is read out as it is. Any other
        // element is lent (its summary's `lkind`: the Vec, in part), and
        // read so only where nurlc reads it in place (AGORA-1301, with
        // AGORA-1105's whitelist, `__lent_taken`): bound (a `:` binding of
        // it is linked to no owner, CORE_VF_UNLINKED, and codegen copies
        // nothing into it nor releases it), read by a callee that neither
        // takes nor changes it, or dropped. Stored, captured, handed to a
        // `sink` or changed, nurlc copies it or changes the Vec's element,
        // and handed back it is a lend of the element, which a function's
        // lent result does not state yet: left out. A Vec given a new value in the function is left out
        // too, since nothing hands an unlinked binding the old one.
        : String el \ ( __vec_elem m t f `vec_at__` )
        ? ! | ( __eq ( string_data el ) `.int` ) ( __eq ( string_data el ) `(.slice .int)` ) {
            : i cx ? == off 2 ( __pint ( __rw m t r 0 1 ) ) -1
            : String why ( __lent_taken m t r off f cx T )
            ? > ( string_len why ) 0 { ^ @ !String String { F ( __u m p ( string_data why ) ) } } {}
        } {}
        // (AGORA-1644: a lending capture is a view, __lend_caps: its element
        // is read as a slice's, `.sat`)
        : s vop ( __opw m t r off 3 n 0 )
        : s at ? & & . t closure ( __vref vop ) ( __lend_var m t ( __pint_from vop 1 ) ) `.sat` `.at`
        : Pre pre ( __pre_new )
        : String i \ ( __operand m t ( __opw m t r off 3 n 1 ) T pre )
        ? == x ( __nil ) {
            : i tt ( __fresh t )
            : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
            : String a ( __f4 `(.letv % (% % %) .skip)` ( string_data ( __ns tt ) ) at ( string_data ( __ns y ) ) ( string_data i ) )
            ^ ( __ok ( __wrap pre ( string_data ( __seq ( string_data a ) rest ) ) ) )
        } {}
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        ^ ( __ok ( __wrap pre ( string_data ( __f5 `(.letv % (% % %) %)` ( string_data ( __ns x ) ) at ( string_data ( __ns y ) ) ( string_data i ) rest ) ) ) )
    } {}
    ? & & ( __sw f `slice_len__` ) == n 1 ! ( __isc ( __opw m t r off 3 n 0 ) ) {
        = x ( __xf t x )
        : i y \ ( __rd m t ( __opw m t r off 3 n 0 ) fpre )
        ^ ( __ok ( __f3 `(.letv % (.expr (.slen %)) %)` ( string_data ( __ns x ) ) ( string_data ( __ns y ) ) rest ) )
    } {}
    ^ @ !String String { T ( string_new ) }
}

// call: `call f n op…` into `x` (a fresh temporary if `__nil`), then `rest`.
// AGORA-1054: in the code of a closure returned where it is made, a
// capture its environment owns (CORE_VF_ENVOWN, 2048) handed to a declared
// `sink` is handed a copy: the environment keeps it for the closure's next
// call (RULES.md §7.5's returned-closure row). `a` is the capture's A2
// variable, `ya` its core id: the copy's variable (bound around the
// statement, t.cpv), or `a` where the rule does not apply.
@ __envown_copy TlMod m inout TlSt t i a i ya → !i String {
    : i p . t p
    ? ! & & . t closure == ( __vkind m p ya ) 3 != 0 & ( __vflags m p ya ) 2048 { ^ @ !i String { T a } } {}
    : s yty ( __vtyd m p ya `` )
    ? ! | ( __sw yty `%Vec__` ) ( __eq yty `%String` ) { ^ @ !i String { F ( __u m p ( string_data ( __f1 `a capture of type % handed to a sink, copied` yty ) ) ) } } {}
    : String cty \ ( __lean_ty m t yty )
    ? ! ( __sw ( string_data cty ) `(.vec ` ) { ^ @ !i String { F ( __u m p ( string_data ( __f1 `a capture of type % handed to a sink, copied` yty ) ) ) } } {}
    : String cel ( __sl ( string_data cty ) 6 -1 )
    : i cc ( __fresh t )
    : String clp \ ( __copy_loop m t cc a ( string_data cel ) )
    ( __cp_add t cc ( __f1 `.new %` ( string_data cel ) ) clp )
    ^ @ !i String { T cc }
}

// (AGORA-1840) In a closure's code, a capture it does not take over
// (CORE_VF_TAKEN) handed to a function that takes its parameter over with no
// word `sink`, which nurlc knows only at the module's end: handed a copy, and
// the environment keeps its own (`__nurl_cloneif_T(i1 true, …)`). Of a handle
// a copy is a new share. The copy's variable, or `a` where the rule does not
// apply.
@ __handed_copy TlMod m inout TlSt t i a i ya Pre pre → !i String {
    : i p . t p
    ? | | ! . t closure != ( __vkind m p ya ) 3 != 0 & ( __vflags m p ya ) 64 { ^ @ !i String { T a } } {}
    : s yty ( __vtyd m p ya `` )
    : String cty \ ( __lean_ty m t yty )
    : s ct ( string_data cty )
    // (a number is handed as it is, and owns nothing)
    ? ( __eq ct `.int` ) { ^ @ !i String { T a } } {}
    : s op ? ( __sw ct `(.cell ` ) `.cellClone %` ? ( __sw ct `(.lk ` ) `.lockClone %` ? ( __sw ct `(.arc ` ) `.arcClone %` ``
    ? != 0 ( nurl_str_len op ) {
        : i dv ( __fresh t )
        ( __pre_add pre dv ( string_data ( __f1 op ( string_data ( __ns a ) ) ) ) )
        ^ @ !i String { T dv }
    } {}
    ? ! | ( __sw yty `%Vec__` ) ( __eq yty `%String` ) {
        ^ @ !i String { F ( __u m p ( string_data ( __f1 `a capture of type % handed to a function that takes it over, copied` yty ) ) ) }
    } {}
    ? ! ( __sw ct `(.vec ` ) { ^ @ !i String { F ( __u m p ( string_data ( __f1 `a capture of type % handed to a function that takes it over, copied` yty ) ) ) } } {}
    : String cel ( __sl ct 6 -1 )
    : i cc ( __fresh t )
    : String clp \ ( __copy_loop m t cc a ( string_data cel ) )
    ( __cp_add t cc ( __f1 `.new %` ( string_data cel ) ) clp )
    ^ @ !i String { T cc }
}

// view_param: is parameter `j` of program function `q` raw text the function
// borrows: `i8*`, neither `sink` nor `inout` (flags 4, 2), not changed
// through its handle (its summary's drops / reallocs / mutates), not kept,
// stored or let escape (its summary's keeps / stores / escapes), in no
// closure's code? MEMORY.md §2.13: raw text held without ownership is a
// view of a buffer someone else owns, so the parameter is a view
// (`(.slice .int)`), and a caller hands it a view: its own, or one of the
// owned text or the literal it passes (AGORA-1074).
@ __view_param TlMod m i q i j → b { ^ ( __view_param_at m q j j ) }

// view_param_at: `__view_param` of the parameter with core id `j` at
// argument position `pos` (the two differ in a closure's code, whose
// captures are numbered before its parameters: AGORA-1260). The variable's
// type and flags are read by its id, the summary by its position.
@ __view_param_at TlMod m i q i j i pos → b {
    : s nm ( __name m q )
    : b clo ( __sw nm `__closure_` )
    ? & ! clo >= j ( __np m q ) { ^ F } {}
    ? & clo != ( __vkind m q j ) 0 { ^ F } {}
    // (AGORA-1187: or a slice parameter of numbers it only reads,
    // __slice_param_ok)
    ? ! | ( __eq ( __vtyd m q j `` ) `i8*` ) & ! clo ( __slice_param_ok m q j ) { ^ F } {}
    ^ ( __view_param_kept m q j pos )
}

// …the rest of it, whatever the parameter's type: neither taken over nor
// changed, kept, stored or let escape.
@ __view_param_kept TlMod m i q i j i pos → b {
    : s nm ( __name m q )
    : b clo ( __sw nm `__closure_` )
    ? != 0 & ( __vflags m q j ) 6 { ^ F } {}
    // (AGORA-1187: not raw text, which no code of the program changes
    // through: a change the summary names there is of what holds the view,
    // __mode)
    ? & ( __changed_by m nm pos ) ! ( __eq ( __vtyd m q j `` ) `i8*` ) { ^ F } {}
    // (one the callee keeps, stores or lets escape is no borrow: what holds
    // it outlives the call)
    // (AGORA-1187: unless kept only in the value it hands back, a view the
    // result holds: __svr_keep)
    ? ( __sum_has_word m nm `escapes` pos ) { ^ F } {}
    ? & | ( __sum_has_word m nm `keeps` pos ) ( __sum_has_word m nm `stores` pos ) ! ( __svr_keep_m m nm pos ) { ^ F } {}
    // (AGORA-1260) a closure code's parameter is a view only where its
    // type's argument is (one of the interface's); the type's interface
    // takes it lent, `.inp`
    ? clo {
        ? >= q ( vec_len [i] . m code_cu ) { ^ F } {}
        : i ci ( vec_at [i] . m code_cu q )
        ? < ci 0 { ^ F } {}
        : ( Vec String ) sig ( vec_new [String] )
        : b ok ?? ( __clo_sig ( string_data ( vec_at [String] . m cu_ty ci ) ) sig ) { T v → v F _e → F }
        ^ & ok < + pos 1 ( vec_len [String] sig )
    } {}
    ^ T
}

// fresh_text: is operand `op` of function `p` a fresh raw string the
// function owns: a temporary (kind 2) of raw text that a call made
// (`let <t> call …`, not a `use` copy of a binding) and that the translation
// holds as a buffer of its own (the call hands it over), not a view? Handed to a
// callee that keeps it, nothing ever releases it: nurlc refuses the program
// (resolve_owned_strings_kept: "bind it first"), and the translation, which
// would release it with the function's temporaries (or have the callee take
// it over), says something else than the code would do (AGORA-1076).
@ __fresh_text TlMod m inout TlSt t s op → !b String {
    ? ! ( __vref op ) { ^ @ !b String { T F } } {}
    : i p . t p
    : i id ( __pint_from op 1 )
    ? | != ( __vkind m p id ) 2 ! ( __eq ( __vtyd m p id `` ) `i8*` ) { ^ @ !b String { T F } } {}
    : String vl \ ( __vlean m t id )
    ? ! ( __eq ( string_data vl ) `(.vec .int)` ) { ^ @ !b String { T F } } {}
    : String w ( __ns id )
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p id 0 )
    ~ < l nl {
        ? & & >= ( __nw m p l ) 3 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 1 ) ( string_data w ) ) ( __eq ( __wd m p l 2 ) `call` ) { ^ @ !b String { T T } } {}
        = l ( __next_line m p id + l 1 )
    }
    ^ @ !b String { T F }
}

// lit_text: is operand `op` a variable bound from a string literal (`let x
// use c`): static text the program never frees, of which a view stays good
// (AGORA-1101)?
// (AGORA-1187) A slice literal of numbers, `[i | 3 4 5 ]`: nurlc
// allocates its buffer (gen_slice_literal's nurl_malloc), and its binding
// owns it, released where the binding's scope ends, on every way out of it
// (`__owned_slices__`). That is A2's owned buffer of numbers, `.vec .int`,
// made by `.new` and a push of each element, and a read of an element
// `.at`, bounds-checked as nurlc checks it (`nurl_panic_index`). Taken
// here only where nothing else reaches the buffer: the literal's
// temporary (`let a agg - n …` of type `{ T*, i64 }`, T a number) moved
// into one binding (`let b use va`) and dropped; the binding bound once
// and only read an element at a time (`let x use vb/*`, x a number). The
// temporaries and bindings so taken, two by two; any other use of either
// leaves the type untranslated (`type %{ T*, i64 }`). (C.Elab's sliceLits.)
@ __num_slice_ty TlMod m s ty → b {
    ? ! & ( __sw ty `{ ` ) ( __ew ty `*, i64 }` ) { ^ F } {}
    : String el ( __sl ty 2 -8 )
    ^ ( __num_el m ( string_data el ) )
}

// (AGORA-1343) An element a slice of numbers may have: a number type, or
// an enum whose variants carry only numbers (`__scalar_enum`) and that
// has no destructor, which A2 takes for a number, its tag (`__lean_ty`).
// C.Elab's numElB.
@ __num_el TlMod m s ty → b {
    ? ( __int_ty ty ) { ^ T } {}
    ^ & & ( __sw ty `%` ) ( __scalar_enum m ty ) ! ( __dtor_has m ty )
}

// (AGORA-1187) The element type of a slice literal's type `{ T*, i64 }`,
// as A2's: a number (`.int`), or a struct of numbers only (its fields
// nested in pairs, `.prod` of `.int`s); "" for any other (C.Elab's
// sliceElTy).
@ __lit_slice_el TlMod m inout TlSt t s ty → String {
    ? ! & ( __sw ty `{ ` ) ( __ew ty `*, i64 }` ) { ^ ( string_new ) } {}
    : String el ( __sl ty 2 -8 )
    ? ( __num_el m ( string_data el ) ) { ^ ( string_from `.int` ) } {}
    ? | ! ( __sw ( string_data el ) `%` ) < ( __sfields m ( string_data el ) ) 0 { ^ ( string_new ) } {}
    ?? ( __lean_ty m t ( string_data el ) ) {
        T lt → {
            : ( Slice u ) b ( slice_of_str ( string_data lt ) )
            : i n ( slice_len [u] b )
            : ~ i j 0
            ~ < j n {
                ? & ( __sw ( string_data ( __from ( string_data lt ) j ) ) `.prod` ) T { = j + j 5 } {
                    ? ( __sw ( string_data ( __from ( string_data lt ) j ) ) `.int` ) { = j + j 4 } {
                        : i c ( slice_byte b j )
                        ? ! | | == c 40 == c 41 == c 32 { ^ ( string_new ) } {}
                        = j + j 1
                    }
                }
            }
            ^ lt
        }
        F _e → { ^ ( string_new ) }
    }
}

// (AGORA-1187) A slice parameter of numbers (`[i src`, `{ T*, i64 }`)
// that function `q` takes lent (no `sink`, no `inout`) and only reads: its
// length or an element (__slice_num_read), bounds-checked as nurlc checks
// it, or a loop over it. A view, A2's `.slice .int`. (AGORA-1625: or hands on
// to one that only reads it too, itself or another, `d` functions deep.)
@ __slice_param_ok TlMod m i q i j → b { ^ ( __slice_param_d m q j 4 ) }

@ __slice_param_d TlMod m i q i j i d → b {
    // (each hand-over asks of its callee: asked once for each depth)
    : i key + * + * q 256 j 8 d
    : i known ?? ( map_get [i i] . m slpd key \ i x → i { ^ x } \ i a i b → b { ^ == a b } ) { T v → v F → -1 }
    ? & >= known 0 < j 256 { ^ == known 1 } {}
    : b ok ( __slice_param_d_ m q j d )
    ? < j 256 { : ?i _o ( map_set [i i] . m slpd key ? ok 1 0 \ i x → i { ^ x } \ i a i b → b { ^ == a b } ) } {}
    ^ ok
}

@ __slice_param_d_ TlMod m i q i j i d → b {
    ? | >= j ( __np m q ) ! ( __vhas m q j ) { ^ F } {}
    ? | != ( __vkind m q j ) 0 ! ( __num_slice_ty m ( __vty m q j ) ) { ^ F } {}
    ? != 0 & ( __vflags m q j ) 6 { ^ F } {}
    : i nl ( __nl m q )
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m q l )
        : ~ i k 0
        ~ < k nw {
            : s w ( __wd m q l k )
            ? | ( __is_var w j ) ( __is_place_under w j ) {
                // (AGORA-1573: a loop over it, `foreach x vj`)
                // (AGORA-1625: handed back, by a function that lends its
                // result on every call)
                : b back & & & == nw 2 ( __is_var w j ) | ( __eq ( __wd m q l 0 ) `ret` ) ( __eq ( __wd m q l 0 ) `retnx` ) ( __slice_view_fn m ( __name m q ) )
                ? ! | back & & == nw 3 == k 2 & ( __eq ( __wd m q l 0 ) `foreach` ) ( __is_var w j ) {
                    ? ! | | ( __slice_num_read m q l k j ) ( __slice_lent_copy m q l k j ) ( __slice_handed_on m q l k j d ) { ^ F } {}
                } {}
            } {}
            = k + k 1
        }
        = l + l 1
    }
    ^ T
}

// (AGORA-1625) …of a slice the function was lent: copied only into a literal
// of its own (CORE's flag 1024, a literal handed back as it is, holds the
// lender's slice itself: nurlc copies nothing there). (C.Elab's sliceLentCopy.)
@ __slice_lent_copy TlMod m i p i l i j i b → b {
    ? ! ( __slice_agg_copy m p l j b ) { ^ F } {}
    ^ == 0 & ( __vflags_raw m p ( __nid ( __wd m p l 1 ) ) ) 1024
}

// (AGORA-1625) Is word `k` of line `l` of function `q`, its slice parameter
// `j` whole, an argument of a function of the program's that takes it as a
// view and only reads it: of `q` itself at the same place, or of one that
// __slice_param_d takes with `d` less? (C.Elab's sliceHandedOn.)
@ __slice_handed_on TlMod m i q i l i k i j i d → b {
    ? ! ( __is_var ( __wd m q l k ) j ) { ^ F } {}
    : i nw ( __nw m q l )
    : ~ i c0 -1
    : ~ i g -1
    ? & > nw 3 & ( __eq ( __wd m q l 0 ) `eval` ) ( __eq ( __wd m q l 1 ) `call` ) { = c0 4 = g ( __mget . m names ( __wd m q l 2 ) ) } {}
    ? & > nw 4 & ( __eq ( __wd m q l 0 ) `let` ) ( __eq ( __wd m q l 2 ) `call` ) { = c0 5 = g ( __mget . m names ( __wd m q l 3 ) ) } {}
    ? | | < c0 0 < g 0 < k c0 { ^ F } {}
    : i a - k c0
    ? & == g q == a j { ^ T } {}
    // (a call of itself is no deeper)
    ? <= d 0 { ^ F } {}
    ^ & & ! ( __sw ( __file m g ) `stdlib/` ) ( __slice_param_d m g a - d 1 ) ( __view_param_kept m g a a )
}

// (AGORA-1625) Is the term's variable `v` one of the views of slices of
// numbers (`t.slp`, core ids: a parameter's is its own, a local's is not)?
@ __slp_var TlSt t i v → b {
    : ~ i q 0
    ~ < q ( vec_len [i] . t slp ) {
        ? == ( __var t ( vec_at [i] . t slp q ) ) v { ^ T } {}
        = q + q 1
    }
    ^ F
}

@ __slice_params TlMod m i p → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i np ( __np m p )
    : ~ i j 0
    ~ < j np {
        ? ( __slice_param_ok m p j ) { ( vec_push [i] out j ) } {}
        = j + j 1
    }
    ^ out
}

@ __slice_lits TlMod m inout TlSt t i p → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m p l )
        ? & & > nw 4 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 2 ) `agg` ) ( __eq ( __wd m p l 3 ) `-` ) {
            : s w1 ( __wd m p l 1 )
            : i a ? ( __isdig w1 ) ( __pint w1 ) -1
            ? & & >= a 0 ( __is_id w1 a ) ( __vhas m p a ) {
                : String el ( __lit_slice_el m t ( __vty m p a ) )
                : b num ( __eq ( string_data el ) `.int` )
                // (a struct's elements are variables, each a literal's)
                : ~ b opsok > ( string_len el ) 0
                ? & opsok ! num {
                    : i n ( __pcount ( __wd m p l 4 ) )
                    : ~ i q 0
                    ~ < q n {
                        ? ! ( __vref ( __wd m p l + 5 q ) ) { = opsok F } {}
                        = q + q 1
                    }
                } {}
                ? opsok {
                    : i b ( __slice_lit_bind m p a num )
                    ? >= b 0 {
                        ( vec_push [i] out a )
                        ( vec_push [i] out b )
                    } {}
                } {}
            } {}
        } {}
        = l + l 1
    }
    ^ out
}

// (AGORA-1573) Is `w` an element of the slice variable `b`: `v<b>/*`, or at
// a literal index, `v<b>/#k`? (C.Elab's slicePlaceB, but for the length.)
@ __slice_elt s w i b → b {
    ? ! ( __is_place_under w b ) { ^ F } {}
    : String f ( __from w + 1 ( nurl_str_find w `/` ) )
    ^ ( __slice_elt_part ( string_data f ) )
}

@ __slice_elt_part s f → b { ^ | ( __eq f `*` ) & ( __sw f `#` ) ( __isdig ( string_data ( __from f 1 ) ) ) }

// (AGORA-1625) Is the last part `f` of a place a number of the slice it lies
// under: its length or an element? (C.Elab's sliceNumPart.)
@ __slice_num_part s f → b { ^ | ( __eq f `length` ) ( __slice_elt_part f ) }

// (AGORA-1573) Is `w`, what an `assign` stores into, a number of the
// function's: a variable of a number type, or an element of a slice of
// numbers? (C.Elab's numDstB.)
@ __num_dst TlMod m i p s w → b {
    : i x ( __var_id w )
    ? >= x 0 { ^ & ( __vhas m p x ) ( __num_el m ( __vty m p x ) ) } {}
    : i y ( __place_id w )
    ^ & & >= y 0 ( __slice_elt w y ) ( __num_slice_ty m ( __vtyd m p y `` ) )
}

// (AGORA-1573) Is word `j` of line `l` a number of the slice of numbers
// `b`: its length `v<b>/length` or an element, read where a number goes
// (bound or given to one, computed with, handed to a call, or handed back),
// or an element given one? (C.Elab's sliceNumLine.)
@ __slice_num_read TlMod m i p i l i j i b → b {
    : s w ( __wd m p l j )
    ? ! ( __is_place_under w b ) { ^ F } {}
    : b elt ( __slice_elt w b )
    ? ! | elt ( __ew w `/length` ) { ^ F } {}
    : i nw ( __nw m p l )
    : s w0 ( __wd m p l 0 )
    : s w1 ( __wd m p l 1 )
    ? & == nw 2 | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) { ^ T } {}
    ? < nw 4 { ^ F } {}
    : s w2 ( __wd m p l 2 )
    ? & & ( __eq w0 `eval` ) ( __eq w1 `scalar` ) >= j 3 { ^ T } {}
    ? & & ( __eq w0 `eval` ) ( __eq w1 `call` ) >= j 4 { ^ T } {}
    ? & & ( __eq w0 `let` ) ( __eq w2 `call` ) >= j 5 { ^ T } {}
    : b asg ( __eq w0 `assign` )
    ? ! | asg ( __eq w0 `let` ) { ^ F } {}
    ? & asg ! ( __num_dst m p w1 ) { ^ F } {}
    : b sca & ( __eq w2 `scalar` ) >= nw 5
    ? ! | sca & ( __eq w2 `use` ) == nw 4 { ^ F } {}
    ? == j 1 { ^ & asg elt } {}
    ? sca { ^ >= j 4 } {}
    ? asg { ^ T } {}
    : i x ? ( __isdig w1 ) ( __pint w1 ) -1
    ^ & & >= x 0 ( __vhas m p x ) ( __num_el m ( __vty m p x ) )
}

// (AGORA-1187) Is word `j` of line `l` the slice `b` given to a struct literal
// of the program's own as a field of a slice of numbers, which nurlc copies it
// into (`let x agg - n … vb …`, __field_var)? (Of C.Elab's sliceReadLine.)
@ __slice_agg_copy TlMod m i p i l i j i b → b {
    ? ! & & ( __is_var ( __wd m p l j ) b ) > ( __nw m p l ) 4 & & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `agg` ) ( __eq ( __wd m p l 3 ) `-` ) { ^ F } {}
    : s dw ( __wd m p l 1 )
    : i dx ? ( __isdig dw ) ( __pint dw ) -1
    : i dfs ? & >= dx 0 ( __vhas m p dx ) ( __sfields m ( __vty m p dx ) ) -1
    : i fj - j 5
    ? ! & & & >= dfs 0 >= ( __nf m dfs ) 2 & >= fj 0 < fj ( __nf m dfs ) ! ( __lib_ty m ( __vty m p dx ) ) { ^ F } {}
    ^ ( __num_slice_ty m ( __fty m dfs fj ) )
}

// (AGORA-1187, AGORA-1573) Is word `j` of line `l`, the variable `b` or a
// place under it, a use of an owned slice that leaves it where it is: a loop
// over it, a view of it handed to a function that only reads it, a copy of
// it made for a struct's field, or, of numbers (`num`), its length or an
// element read into a number? (C.Elab's sliceReadLine.)
@ __slice_read_ok TlMod m i p i l i j i b b num → b {
    : i nw ( __nw m p l )
    : s w ( __wd m p l j )
    // (a loop over it: `foreach x vb`)
    : ~ b each & & == nw 3 == j 2 & ( __eq ( __wd m p l 0 ) `foreach` ) ( __is_var w b )
    // (AGORA-1187: handed whole to a slice parameter of numbers of
    // a function of the program's own that only reads it, a view
    // of it: `__view_param`, __slice_param_ok)
    // (AGORA-1187: given to a struct literal of the program's own
    // as a field of a slice of numbers, which nurlc copies it into:
    // `let x agg - n … vb …`, __field_var)
    ? & ! each ( __slice_agg_copy m p l j b ) { = each T } {}
    ? & ! each ( __is_var w b ) {
        : ~ i c0 -1
        : ~ i fq -1
        ? & > nw 3 & ( __eq ( __wd m p l 0 ) `eval` ) ( __eq ( __wd m p l 1 ) `call` ) { = c0 4 = fq ( __mget . m names ( __wd m p l 2 ) ) } {}
        ? & > nw 4 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `call` ) { = c0 5 = fq ( __mget . m names ( __wd m p l 3 ) ) } {}
        ? & & >= c0 0 >= fq 0 >= j c0 {
            ? & ! ( __sw ( __file m fq ) `stdlib/` ) & ( __num_slice_ty m ( __vtyd m fq - j c0 `` ) ) ( __view_param m fq - j c0 ) { = each T } {}
        } {}
    } {}
    // (its length or an element, a number)
    ^ | each & num ( __slice_num_read m p l j b )
}

// (AGORA-1573) Does a call of `f` hand back a slice of numbers of its own: a
// function of the program's, its result such a slice, which nurlc marks
// owned (`ret_owned`; a lent one names what it views)? (C.Elab's
// ownSliceCall.)
@ __own_slice_call TlMod m s f → b {
    : i fq ( __mget . m names f )
    ? < fq 0 { ^ F } {}
    ^ & & & ( __num_slice_ty m ( __ret m fq ) ) ( __shas m f `ret_owned` ) ! ( __borrowed m f ) ! ( __sw ( __file m fq ) `stdlib/` )
}

// (AGORA-1573) Is parameter `j` of function `q` a slice of numbers it takes
// over: declared `sink`, in no closure's code? (C.Elab's sinkSliceP.)
@ __sink_slice TlMod m i q i j → b {
    ^ & & & < j ( __np m q ) == & ( __vflags m q j ) 6 4 ( __num_slice_ty m ( __vtyd m q j `` ) ) ! ( __sw ( __name m q ) `__closure_` )
}

// (AGORA-1625) Does a call of `f`, a function of the program's, hand back a
// slice of numbers that it lends on every call: nurlc marks it a borrow
// (`ret_borrow=1`) of the parameters `lkind` names, and neither owned on some
// calls (`retdyn`) nor its own (`ret_owned`)? (C.Elab's sliceLendCall.)
@ __slice_lend_fn TlMod m s f → b {
    : i fq ( __mget . m names f )
    ? < fq 0 { ^ F } {}
    ? ! ( __num_slice_ty m ( __ret m fq ) ) { ^ F } {}
    ? | ( __sw f `__closure_` ) ( __sw ( __file m fq ) `stdlib/` ) { ^ F } {}
    ^ & & & ( __eq ( __sval m f `ret_borrow` `` ) `1` ) ( __shas m f `lkind` ) ! ( __eq ( __sval m f `retdyn` `` ) `1` ) ! ( __shas m f `ret_owned` )
}

// (AGORA-1625) The locals of function `p` that hold a slice of numbers a call
// lent (__slice_lend_fn): the call's temporary and the binding it moves into,
// each bound once and only read (__slice_read_ok) or handed back by a function
// that lends its result too. Views, `.slice .int`: the binary releases nothing
// of them. (C.Elab's sliceLent.)
@ __slice_lent TlMod m i p → ( Vec i ) {
    : ~ ( Vec i ) c ( vec_new [i] )
    ? ( __sw ( __name m p ) `__closure_` ) { ^ c } {}
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        ? & & > ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 2 ) `call` ) ( __slice_view_fn m ( __wd m p l 3 ) ) {
            : i a ( __nid ( __wd m p l 1 ) )
            ? & ( __vhas m p a ) == ( __vkind m p a ) 2 { ( vec_push [i] c a ) } {}
        } {}
        ? & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) {
            : i b ( __nid ( __wd m p l 1 ) )
            ? & & ( __in c ( __var_id ( __wd m p l 3 ) ) ) ( __vhas m p b ) == ( __vkind m p b ) 1 { ( vec_push [i] c b ) } {}
        } {}
        = l + l 1
    }
    : ~ b again > ( vec_len [i] c ) 0
    ~ again {
        = again F
        : ( Vec i ) d ( vec_new [i] )
        : ~ i q 0
        ~ < q ( vec_len [i] c ) {
            ? ( __slice_lent_ok m p ( vec_at [i] c q ) c ) { ( vec_push [i] d ( vec_at [i] c q ) ) } { = again T }
            = q + q 1
        }
        = c d
    }
    ^ c
}

// (AGORA-1625) Is local `k` bound once, by a call that lends or from one of
// `c`, and each other use of it a read, the move into its binding, or a `ret`
// of a function that lends its result? (C.Elab's sliceLentOk.)
@ __slice_lent_ok TlMod m i p i k ( Vec i ) c → b {
    : i nl ( __nl m p )
    : ~ i nlet 0
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        : s w0 ( __wd m p l 0 )
        : b islet & > nw 3 ( __eq w0 `let` )
        ? & & > nw 1 ( __eq w0 `let` ) ( __is_id ( __wd m p l 1 ) k ) {
            = nlet + nlet 1
            ? ! islet { ^ F } {}
            : s w2 ( __wd m p l 2 )
            ? ! | & ( __eq w2 `call` ) ( __slice_view_fn m ( __wd m p l 3 ) ) & & == nw 4 ( __eq w2 `use` ) ( __in c ( __var_id ( __wd m p l 3 ) ) ) { ^ F } {}
        } {}
        : ~ i j 1
        ~ < j nw {
            : s w ( __wd m p l j )
            ? | ( __is_var w k ) ( __is_place_under w k ) {
                : ~ b ok & ( __slice_read_ok m p l j k T ) | ! ( __slice_agg_copy m p l j k ) ( __slice_lent_copy m p l j k )
                ? & ! ok ( __is_var w k ) {
                    ? & & & islet == nw 4 == j 3 ( __eq ( __wd m p l 2 ) `use` ) {
                        = ok & == ( __vkind m p k ) 2 ( __in c ( __pint ( __wd m p l 1 ) ) )
                    } {}
                    ? & & == nw 2 | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) | ( __slice_lend_fn m ( __name m p ) ) ( __dc_passed m p k ) { = ok T } {}
                } {}
                ? ! ok { ^ F } {}
            } {}
            = j + j 1
        }
        = l ( __next_line m p k + l 1 )
    }
    ^ == nlet 1
}

// (AGORA-1573) The slices of numbers function `p` owns beyond the literals
// __slice_lits takes: each a local bound once, by a literal, by a call that
// hands back its own (__own_slice_call) or from a temporary of those, or a
// `sink` parameter, whose every use is one the term has: a read
// (__slice_read_ok), a move into the binding, into a `sink` parameter
// (__sink_slice) or into the result, or a new value given to it. One use of
// another kind leaves the variable, and all it is bound from, untranslated.
// (C.Elab's sliceOwned.)
@ __slice_owned TlMod m i p ( Vec i ) lits → ( Vec i ) {
    : ~ ( Vec i ) c ( vec_new [i] )
    ? ( __sw ( __name m p ) `__closure_` ) { ^ c } {}
    : ( Vec i ) ids ( __ids_sorted m p )
    : i n ( vec_len [i] ids )
    : ~ i q 0
    ~ < q n {
        : i k ( vec_at [i] ids q )
        ? & & & ( __num_slice_ty m ( __vty m p k ) ) ! ( __in lits k ) != ( __vkind m p k ) 3 | != ( __vkind m p k ) 0 ( __sink_slice m p k ) {
            ( vec_push [i] c k )
        } {}
        = q + q 1
    }
    : ~ b again > ( vec_len [i] c ) 0
    ~ again {
        = again F
        : ( Vec i ) d ( vec_new [i] )
        = q 0
        ~ < q ( vec_len [i] c ) {
            ? ( __slice_owned_ok m p ( vec_at [i] c q ) c ) { ( vec_push [i] d ( vec_at [i] c q ) ) } { = again T }
            = q + q 1
        }
        = c d
    }
    ^ c
}

// (AGORA-1573) Is the named slice `k`, given to a join's temporary at line
// `l`, named by no later line but another arm's of the same join? The join
// takes it over then; one named again is lent to it, which the term does
// not say. (In C.Elab's sliceOwnedLines.)
@ __slice_last TlMod m i p i l i k → b {
    : i nl ( __nl m p )
    : ~ i q ( __next_line m p k + l 1 )
    ~ < q nl {
        : i nw ( __nw m p q )
        : b arm & & == nw 4 ( __eq ( __wd m p q 0 ) `assign` ) & ( __is_var ( __wd m p q 3 ) k ) ( __eq ( __wd m p q 1 ) ( __wd m p l 1 ) )
        ? ! arm {
            : ~ i j 1
            ~ < j nw {
                : s w ( __wd m p q j )
                ? | ( __is_var w k ) ( __is_place_under w k ) { ^ F } {}
                = j + j 1
            }
        } {}
        = q ( __next_line m p k + q 1 )
    }
    ^ T
}

// (AGORA-1625) Is `v<o>` an option or a result of the function `p` whose
// payload `f` of the arm `arm` is a slice of numbers? (C.Elab's slicePayOf.)
@ __slice_payload_of TlMod m i p s w s arm s f → b {
    : i o ( __var_id w )
    ? | | < o 0 ! ( __vhas m p o ) ! ( __eq f `0` ) { ^ F } {}
    : s ty ( __vty m p o )
    ? ! & ( __sw ty `{ i1, ` ) ( __ew ty ` }` ) { ^ F } {}
    : String inner ( __sl ty 6 -2 )
    : i cm ( __result_split ( string_data inner ) )
    ? < cm 0 { ^ & ( __eq arm `T` ) ( __num_slice_ty m ( string_data inner ) ) } {}
    : String part ? ( __eq arm `T` ) ( __sl ( string_data inner ) 0 cm ) ( __from ( string_data inner ) + cm 2 )
    ^ & | ( __eq arm `T` ) ( __eq arm `F` ) ( __num_slice_ty m ( string_data part ) )
}

// (AGORA-1625) Is word `j` of line `l` the slice `k` moved into an option or a
// result that a literal makes, `let x agg T 1 v<k>`: the temporary of a slice
// of the function's own, or a name that no later line reads (nurlc ends a name
// that it moves)? (C.Elab's sliceIntoOpt.)
@ __slice_into_opt TlMod m i p i l i j i k → b {
    ? ! & & >= ( __nw m p l ) 6 == j 5 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `agg` ) { ^ F } {}
    ? | ! ( __is_var ( __wd m p l j ) k ) ! ( __eq ( __wd m p l 4 ) `1` ) { ^ F } {}
    : i x ( __nid ( __wd m p l 1 ) )
    ? ! ( __vhas m p x ) { ^ F } {}
    : String xw ( __f1 `v%` ( string_data ( __ns x ) ) )
    ^ & == ( __vkind m p k ) 2 ( __slice_payload_of m p ( string_data xw ) ( __wd m p l 3 ) `0` )
}

// (AGORA-1573) Does the term have each use of the slice `k`, `c` the slices
// taken so far (__slice_owned): where it comes from, its reads, and the one
// move that ends it? (C.Elab's sliceOwnedLines.)
@ __slice_owned_ok TlMod m i p i k ( Vec i ) c → b {
    : b par == ( __vkind m p k ) 0
    : i nl ( __nl m p )
    : ~ i nlet 0
    : ~ b pay F
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        : s w0 ( __wd m p l 0 )
        : b islet & > nw 3 ( __eq w0 `let` )
        ? & & > nw 1 ( __eq w0 `let` ) ( __is_id ( __wd m p l 1 ) k ) {
            // where it comes from
            = nlet + nlet 1
            : b join & & == nw 3 ( __eq ( __wd m p l 2 ) `none` ) == ( __vkind m p k ) 2
            ? & ! join < nw 4 { ^ F } {}
            : s w2 ( __wd m p l 2 )
            // (the temporary a value join gives each arm's value)
            : s w3 ? join `` ( __wd m p l 3 )
            // (AGORA-1625: or lent by a `match`, a payload its enum owns)
            = pay & & & ( __eq w2 `payload` ) == nw 6 == ( __vkind m p k ) 1 ( __slice_payload_of m p w3 ( __wd m p l 4 ) ( __wd m p l 5 ) )
            ? ! | | | pay & ( __eq w2 `agg` ) ( __eq w3 `-` ) & ( __eq w2 `call` ) ( __own_slice_call m w3 )
            | join & & ( __eq w2 `use` ) ( __in c ( __var_id w3 ) ) == ( __vkind m p ( __var_id w3 ) ) 2 { ^ F } {}
        } {}
        : ~ i j 1
        ~ < j nw {
            : s w ( __wd m p l j )
            ? | ( __is_var w k ) ( __is_place_under w k ) {
                : ~ b ok ( __slice_read_ok m p l j k T )
                ? & & ! ok ! pay ( __is_var w k ) {
                    // (AGORA-1625) moved: into an option or a result
                    ? & islet ( __slice_into_opt m p l j k ) { = ok T } {}
                    // moved: into the binding, the result, or a parameter
                    // taken over; or given a new value
                    ? & & & islet == nw 4 == j 3 ( __eq ( __wd m p l 2 ) `use` ) {
                        = ok & == ( __vkind m p k ) 2 ( __in c ( __pint ( __wd m p l 1 ) ) )
                    } {}
                    ? & & == nw 2 | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) | ( __own_slice_call m ( __name m p ) ) & ( __slice_view_fn m ( __name m p ) ) ( __dc_fresh m p ( __np m p ) k ) { = ok T } {}
                    ? & & & == nw 4 == j 1 ( __eq w0 `assign` ) ( __eq ( __wd m p l 2 ) `use` ) {
                        : i y ( __var_id ( __wd m p l 3 ) )
                        = ok & & ! par ( __in c y ) | == ( __vkind m p y ) 2 == ( __vkind m p k ) 2
                    } {}
                    ? & & & == nw 4 == j 3 ( __eq w0 `assign` ) ( __eq ( __wd m p l 2 ) `use` ) {
                        : i x ( __var_id ( __wd m p l 1 ) )
                        = ok & ( __in c x ) | == ( __vkind m p k ) 2 & == ( __vkind m p x ) 2 ( __slice_last m p l k )
                    } {}
                    : ~ i c0 -1
                    : ~ i fq -1
                    ? & > nw 3 & ( __eq w0 `eval` ) ( __eq ( __wd m p l 1 ) `call` ) { = c0 4 = fq ( __mget . m names ( __wd m p l 2 ) ) } {}
                    ? & > nw 4 & islet ( __eq ( __wd m p l 2 ) `call` ) { = c0 5 = fq ( __mget . m names ( __wd m p l 3 ) ) } {}
                    ? & & >= c0 0 >= fq 0 >= j c0 { = ok ( __sink_slice m fq - j c0 ) } {}
                } {}
                ? ! ok { ^ F } {}
            } {}
            = j + j 1
        }
        = l ( __next_line m p k + l 1 )
    }
    ^ == nlet ? par 0 1
}

// The binding the slice literal's temporary `a` moves into, where it is
// the only use of either but the binding's reads (above): a `foreach` over
// it, and, of numbers (`num`), an element read into a number; -1 else.
@ __slice_lit_bind TlMod m i p i a b num → i {
    : i nl ( __nl m p )
    : ~ i b -1
    : ~ i nagg 0
    : ~ i l ( __next_line m p a 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? & & > nw 2 ( __eq ( __wd m p l 0 ) `let` ) ( __is_id ( __wd m p l 1 ) a ) {
            = nagg + nagg 1
            ? ! ( __eq ( __wd m p l 2 ) `agg` ) { ^ -1 } {}
        } {}
        : ~ i j 0
        ~ < j nw {
            : s w ( __wd m p l j )
            ? | ( __is_var w a ) ( __is_place_under w a ) {
                ? ! & & == nw 4 == j 3 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `use` ) { ^ -1 } {}
                ? | >= b 0 ! ( __is_var w a ) { ^ -1 } {}
                : s bw ( __wd m p l 1 )
                ? ! ( __isdig bw ) { ^ -1 } {}
                = b ( __pint bw )
                ? ! ( __is_id bw b ) { ^ -1 } {}
            } {}
            = j + j 1
        }
        = l ( __next_line m p a + l 1 )
    }
    ? | != nagg 1 < b 0 { ^ -1 } {}
    ? | ! ( __vhas m p b ) != ( __vkind m p b ) 1 { ^ -1 } {}
    ? ! ( __eq ( __vty m p b ) ( __vty m p a ) ) { ^ -1 } {}
    : ~ i nlet 0
    = l ( __next_line m p b 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? & & > nw 1 ( __eq ( __wd m p l 0 ) `let` ) ( __is_id ( __wd m p l 1 ) b ) { = nlet + nlet 1 } {}
        : ~ i j 0
        ~ < j nw {
            : s w ( __wd m p l j )
            ? | ( __is_var w b ) ( __is_place_under w b ) {
                ? ! ( __slice_read_ok m p l j b num ) { ^ -1 } {}
            } {}
            = j + j 1
        }
        = l ( __next_line m p b + l 1 )
    }
    ? != nlet 1 { ^ -1 } {}
    ^ b
}

@ __lit_text TlMod m TlSt t s op → b {
    ? ! ( __vref op ) { ^ F } {}
    : i p . t p
    : String w ( __ns ( __pint_from op 1 ) )
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        ? & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) & & ( __eq ( __wd m p l 1 ) ( string_data w ) ) ( __eq ( __wd m p l 2 ) `use` ) ( __eq ( __wd m p l 3 ) `c` ) { ^ T } {}
        = l + l 1
    }
    ^ F
}

// kept: does `f` keep its parameter `j` or let it escape, not taking it over
// as a `sink` (inferred, or declared: flag 4 of the program's function)?
@ __kept TlMod m s f i fi i j → b {
    ? ! | ( __sum_has_word m f `keeps` j ) ( __sum_has_word m f `escapes` j ) { ^ F } {}
    ? ( __sum_has_word m f `sink` j ) { ^ F } {}
    ? & >= fi 0 != 0 & ( __vflags_raw m fi j ) 4 { ^ F } {}
    ^ T
}

// AGORA-1060: the call at line r hands an element `withElem` holds
// (t.we) to what releases it or takes it over (__elem_sunk). nurlc
// empties the element's slot, and the container holds a zero handle there:
// an empty buffer to every read, and to the container's drop nothing to
// release. A2's element must be live where it is given back, so `rest`
// gives it a fresh empty buffer first. Only the container's drop can meet
// it: a loop that moves its element out takes its container over, and
// nothing reads or changes the container after (AGORA-1073).
@ __we_refill TlMod m inout TlSt t i r i off s rest → !String String {
    : i p . t p
    : s f ( __rw m t r off 1 )
    : i n ( __pcount ( __rw m t r off 2 ) )
    : i fi ( __mget . m names f )
    : ~ String out ( string_from rest )
    : i nw ( __lnw m p r )
    : ~ i j 0
    ~ & < j n < + + off 3 j nw {
        : s op ( __rw m t r off + 3 j )
        ? ( __vref op ) {
            : i id ( __pint_from op 1 )
            ? & ( __in . t we id ) ( __elem_sunk m fi f j ) {
                : String lt \ ( __lean_ty m t ( __vty m p id ) )
                ? ! ( __sw ( string_data lt ) `(.vec ` ) { ^ @ !String String { F ( __u m p `a loop element released, of no buffer type` ) } } {}
                : String el ( __sl ( string_data lt ) 6 -1 )
                = out ( __f3 `(.seq (.assign % (.new %)) %)` ( string_data ( __ns ( __var t id ) ) ) ( string_data el ) ( string_data out ) )
            } {}
        } {}
        = j + j 1
    }
    ^ @ !String String { T out }
}

// (AGORA-1105) Does variable `z` of function p hold a value it does not own:
// a parameter it only borrows, or a binding whose `let` takes such a value
// on by `use`, or binds the result of a call that lends an argument whole
// (__lends_whole)? Followed through at most `d` `use`s; a longer chain is
// undecided and answered yes, so the guard refuses rather than guesses. A
// binding that takes an owner's value by `use` (a move) owns it: no.
@ __holds_unowned TlMod m i p i z i d → b {
    // (a parameter reached through a `use`: the binding owns its value only
    // if the parameter is a `sink`; an `inout` one is not moved out of, it is
    // still the caller's, so the binding holds a borrow of it)
    ? == 0 ( __vkind m p z ) { ^ == 0 & ( __vflags m p z ) 4 } {}
    // (a chain longer than `d`: undecided, so not taken for an owner)
    ? <= d 0 { ^ T } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p z 0 )
    ~ < l nl {
        ? & & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 1 ) ( string_data ( __ns z ) ) ) {
            : s h2 ( __wd m p l 2 )
            ? & ( __eq h2 `use` ) ( __vref ( __wd m p l 3 ) ) {
                ^ ( __holds_unowned m p ( __pint_from ( __wd m p l 3 ) 1 ) - d 1 )
            } {}
            // (AGORA-2252: a name for a field)
            ? & ( __eq h2 `use` ) ( __has ( __wd m p l 3 ) `/` ) { ^ & == 1 ( __vkind m p z ) == 0 & ( __vflags_raw m p z ) 4096 } {}
            ? ( __eq h2 `call` ) { ^ ( __lends_whole m ( __wd m p l 3 ) ) } {}
            ^ F
        } {}
        = l ( __next_line m p z + l 1 )
    }
    ^ F
}

// (AGORA-1284) Does `f`'s summary record a way its result may come from a
// parameter (C.Elab's `staticDepKeys` but `retdyn`)?
@ __lends_any TlMod m s f → b {
    ? ( __shas m f `ret_alias` ) { ^ T } {}
    ? ( __shas m f `lsrc` ) { ^ T } {}
    ? ( __shas m f `lkind` ) { ^ T } {}
    ? ( __shas m f `retlend` ) { ^ T } {}
    ? ( __shas m f `retpart` ) { ^ T } {}
    ? ( __shas m f `retptr` ) { ^ T } {}
    ? ( __shas m f `retpass` ) { ^ T } {}
    ? ( __shas m f `retread` ) { ^ T } {}
    ? ( __shas m f `retclo` ) { ^ T } {}
    ? ( __shas m f `retcap` ) { ^ T } {}
    ? ( __shas m f `retcloeff` ) { ^ T } {}
    ? ( __shas m f `ret_borrow` ) { ^ T } {}
    ^ ( __shas m f `vcopies` )
}

// (AGORA-1187) Are `f`'s ways to its result from a parameter (__lends_any)
// only a parameter it takes over (`sink`): `ret_alias` or `retlend` present,
// each one present naming one parameter of program function `p` taken
// `sink` (its flag 4), and no other key? Handing back what it took over is
// a move, not a lend: the answer is owned on every call, also where nurlc
// calls it owned or lent per call (`retdyn`: truncate_for_model's `^ src`
// beside a fresh String). A per-call answer naming neither key is not this:
// its lend may come from elsewhere. (C.Elab, stricter, takes no such
// function: it answers no term.)
@ __lends_sink_only TlMod m i p s f → b {
    : b ha ( __shas m f `ret_alias` )
    : b hl ( __shas m f `retlend` )
    ? ! | ha hl { ^ F } {}
    ? ( __shas m f `lsrc` ) { ^ F } {}
    ? ( __shas m f `lkind` ) { ^ F } {}
    ? ( __shas m f `retpart` ) { ^ F } {}
    ? ( __shas m f `retptr` ) { ^ F } {}
    ? ( __shas m f `retpass` ) { ^ F } {}
    ? ( __shas m f `retread` ) { ^ F } {}
    ? ( __shas m f `retclo` ) { ^ F } {}
    ? ( __shas m f `retcap` ) { ^ F } {}
    ? ( __shas m f `retcloeff` ) { ^ F } {}
    ? ( __shas m f `ret_borrow` ) { ^ F } {}
    ? ( __shas m f `vcopies` ) { ^ F } {}
    ? ha { ? ! ( __sink_param m p ( __sval m f `ret_alias` `` ) ) { ^ F } {} } {}
    ? hl { ? ! ( __sink_param m p ( __sval m f `retlend` `` ) ) { ^ F } {} } {}
    ^ T
}

// (AGORA-1187) Is the summary value `v` one parameter of program function
// `p`, a digit, taken `sink` (its flag 4)? (__lends_sink_only)
@ __sink_param TlMod m i p s v → b {
    ? ! & == ( nurl_str_len v ) 1 ( __isdig v ) { ^ F } {}
    : i j ( __pint v )
    ^ & < j ( __np m p ) != 0 & ( __vflags m p j ) 4
}

// (AGORA-1105) lends_whole: does `f` hand back, on every call, a parameter
// or a part of one, as a value of its own owning type (`ret_alias`, or,
// AGORA-1664, `ret_borrow=1`, with `lkind`, no `retdyn`)? Such a result is a
// borrow in A2 (__fn_sig_init).
@ __lends_whole TlMod m s f → b {
    ? ! | ( __shas m f `ret_alias` ) ( __eq ( __sval m f `ret_borrow` `` ) `1` ) { ^ F } {}
    ? ( __borrowed m f ) { ^ F } {}
    ? ( __eq ( __sval m f `retdyn` `` ) `1` ) { ^ F } {}
    // (`retlend`: the result lends; a raw string handed through, `retpass`,
    // is not lent)
    ? ! | ( __shas m f `retlend` ) ( __eq ( __sval m f `ret_borrow` `` ) `1` ) { ^ F } {}
    ^ > ( nurl_str_len ( __sval m f `lkind` `` ) ) 0
}

// (AGORA-2267) Is `x`, the result of a call of `f`, raw text that is out of an
// argument on some calls (`retdyn`, with `lkind`), whoever owns it on the
// others? It views what `lkind` names, as where `f` lends on every call
// (__lends_whole): text takes nothing over, so a release of one of them before
// it is read is too early on the calls that lend. (A `String`, a `Vec`, … does:
// nurlc releases a temporary only on the calls that answered with a value of
// their own, `__dropifv_…`, and what is bound takes it over on the others. So
// its `drop` may stand before the read.) (C.Elab's lendsDynB.)
@ __lends_dyn TlMod m i p i x s f → b {
    ^ & & & ( __eq ( __vtyd m p x `` ) `i8*` ) ( __eq ( __sval m f `retdyn` `` ) `1` ) ! ( __borrowed m f ) > ( nurl_str_len ( __sval m f `lkind` `` ) ) 0
}

// (AGORA-1716) Is place `a` (`v3`, `v3/items/0`) the place `b` or a part of
// it? (C.Elab's withinB.)
@ __within s a s b → b {
    : i nb ( nurl_str_len b )
    ^ | ( __eq a b ) & & ( __sw a b ) > ( nurl_str_len a ) nb == ( nurl_str_get a nb ) 47
}

// (AGORA-1716) Is temporary `k` of function `p` an element that `vec_at`
// lends, or (AGORA-1738) an `Arc`'s payload? (C.Elab's elemTempB.)
@ __elem_temp TlMod m i p i k → b {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & > ( __nw m p l ) 3 ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) k {
            ^ & ( __eq ( __wd m p l 2 ) `call` ) | ( __sw ( __wd m p l 3 ) `vec_at__` ) ( __sw ( __wd m p l 3 ) `arc_get__` )
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ F
}

// (AGORA-1644) Is what holds the result `x` of a call a binding that codegen
// linked to no owner (CORE_VF_UNLINKED), `x` itself or the one that takes it
// on by `use`? (C.Elab's unlinkedB.)
@ __unlinked TlMod m i p i x → b {
    ? < x 0 { ^ F } {}
    ? != 0 & ( __vflags_raw m p x ) 4096 { ^ T } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p x 0 )
    ~ < l nl {
        ? & & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) {
            ? == ( __pint_from ( __wd m p l 3 ) 1 ) x { ^ != 0 & ( __vflags_raw m p ( __nid ( __wd m p l 1 ) ) ) 4096 } {}
        } {}
        = l ( __next_line m p x + l 1 )
    }
    ^ F
}

// (AGORA-1105) A call of a function whose result lends an argument whole
// (__lends_whole), at line r, binding core variable `x` (-1: none): is it
// one where A2's reading, a view of the arguments held as long as the
// result, may not be nurlc's? The reason, or empty. Only what is read the
// same way by both is translated (a whitelist, never a guess):
// - each argument the result lends is a variable of the function's own (with
//   `unl`, AGORA-1716, or a field of one, or of an element lent so),
//   not a temporary (handed back whole, nurlc moves it into the result; in
//   part, it copies the result and drops it: compiler/tests/
//   lend_back_temps.nu), not a capture, and never given a new value in the
//   function (nurlc then hands its old value over to a binding of the
//   result, mem_udrop_hand_over, which A2 has no step for);
// - the result, and every binding that takes it on by `use`, is only bound
//   so (as a view: no owning flag), read by a callee that neither takes nor
//   changes it, dropped, or handed back where the function's own result is
//   lent. Bound as owned, assigned, stored, captured or handed to a `sink`,
//   nurlc copies it or hands it over. With `unl` (`vec_at`'s element,
//   AGORA-1301) a binding codegen linked to no owner is a view, not owned,
//   and the element is not handed back.
// - (AGORA-1644) so is the result of a function that lends on every call
//   (`ret_borrow=1`, no `ret_alias`, no `retdyn`: a literal of lent parts,
//   a part of an argument), whatever its binding's flag: that says only that
//   a store replacing the owner hands the binding nothing; the binding asks at run time whether the value is its own,
//   and the callee answers no. A field of it is read where the callee reads
//   it, and what a `match` binds of it as it is.
// - (AGORA-2244) a `match` takes an element apart where it lies: what it binds
//   of it, but a number, is lent as the element is, under the same rules. An
//   element of a parameter that the result is lent from inside of is handed
//   back (__lent_inside).
@ __lent_taken TlMod m inout TlSt t i r i off s f i x b unl → String {
    : i p . t p
    : b lit & & ! unl ( __eq ( __sval m f `ret_borrow` `` ) `1` ) & ! ( __shas m f `ret_alias` ) ! ( __eq ( __sval m f `retdyn` `` ) `1` )
    // (what binds it is linked to no owner: a store replacing one hands it
    // nothing, and ends the borrow, as A2's `assign` does)
    : b loose & lit ( __unlinked m p x )
    : ( Slice u ) lk ( slice_of_str ( __sval m f `lkind` `` ) )
    : i n ( __pcount ( __rw m t r off 2 ) )
    : i nw ( __lnw m p r )
    : ~ i j 0
    ~ & < j n < + + off 3 j nw {
        ? & < j ( slice_len [u] lk ) != 48 ( slice_byte lk j ) {
            : s op ( __rw m t r off + 3 j )
            // (AGORA-1716) a place: the variable, or a field of it. An element
            // lent by `vec_at` is no value of the function's own either way,
            // so a field of one, or it whole, is read in place too
            : i src ( __path_root op )
            ? | < src 0 & == 2 ( __vkind m p src ) ! & unl ( __elem_temp m p src ) {
                ^ ( __f1 `a temporary lent back by %, which the result takes over` f )
            } {}
            ? == 3 ( __vkind m p src ) { ^ ( __f1 `a part of a capture lent back by %` f ) } {}
            ? & ! unl ! ( __vref op ) { ^ ( __f2 `a field of a struct (%) lent back by %` op f ) } {}
            ? & ! loose ( __ever_assigned m p src ) {
                : i nl ( __nl m p )
                : ~ i l ( __next_line m p src 0 )
                ~ < l nl {
                    ? & & >= ( __nw m p l ) 2 ( __eq ( __wd m p l 0 ) `assign` ) ( __within op ( __wd m p l 1 ) ) {
                        ^ ( __f1 `an argument lent by % given a new value, which hands its old one over` f )
                    } {}
                    = l ( __next_line m p src + l 1 )
                }
            } {}
        } {}
        = j + j 1
    }
    ? < x 0 { ^ ( string_new ) } {}
    // (…bound as a view: a destination with the owning flag takes the result
    // as its own, which nurlc copies or hands over - AGORA-1116. With `unl`,
    // a binding codegen linked to no owner, CORE_VF_UNLINKED, is a view:
    // `vec_at`'s element, which codegen neither copies into it nor releases
    // through it; a store replacing the Vec, which would hand such a binding
    // nothing, is refused above)
    ? & & ! unl ! lit != 0 & ( __vflags_raw m p x ) 4096 { ^ ( __f1 `a result lent by % taken as owned` f ) } {}
    // the variables holding the result: `x`, and what binds it by `use`
    : ( Vec i ) hold ( __vec1 x )
    : ~ i h 0
    ~ < h ( vec_len [i] hold ) {
        : i nl ( __nl m p )
        : ~ i l ( __next_line m p ( vec_at [i] hold h ) 0 )
        ~ < l nl {
            ? & & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `use` ) {
                : s op ( __wd m p l 3 )
                ? & ( __vref op ) ( __in hold ( __pint_from op 1 ) ) {
                    : i y ( __pint ( __wd m p l 1 ) )
                    ? & & ! unl ! lit != 0 & ( __vflags_raw m p y ) 4096 { ^ ( __f1 `a result lent by % taken as owned` f ) } {}
                    ? ! ( __in hold y ) { ( vec_push [i] hold y ) } {}
                } {
                    // (AGORA-2252: a field of it under a name, __field_name's)
                    ? & | unl lit ( __in hold ( __place_id op ) ) {
                        : i y ( __pint ( __wd m p l 1 ) )
                        ? & & == 1 ( __vkind m p y ) == 0 & ( __vflags_raw m p y ) 4096 & ! ( __int_ty ( __vtyd m p y `` ) ) ! ( __in hold y ) { ( vec_push [i] hold y ) } {}
                    } {}
                }
            } {}
            // (what a `match` binds of a literal of lent parts, or of an
            // element, but a number)
            ? & & | unl lit >= ( __nw m p l ) 4 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `payload` ) {
                : s op ( __wd m p l 3 )
                : i y ( __nid ( __wd m p l 1 ) )
                ? & & ( __vref op ) ( __in hold ( __pint_from op 1 ) ) & ! ( __in hold y ) ! ( __int_ty ( __vtyd m p y `` ) ) {
                    ( vec_push [i] hold y )
                } {}
            } {}
            = l ( __next_line m p ( vec_at [i] hold h ) + l 1 )
        }
        = h + h 1
    }
    // every other word naming one of them, line by line
    : ( Vec i ) held ( __lines_any m p hold )
    ~ l held {
        : i lw ( __nw m p l )
        : s w0 ( __wd m p l 0 )
        : ~ i k 1
        ~ < k lw {
            : s wk ( __wd m p l k )
            : i sl ( nurl_str_find wk `/` )
            : String base ? < sl 0 ( string_from wk ) ( __sl wk 0 sl )
            ? & ( __vref ( string_data base ) ) ( __in hold ( __pint_from ( string_data base ) 1 ) ) {
                : ~ b ok F
                // (the `let` that binds it, its view's `use`, its drop)
                ? & == k 1 ( __eq w0 `let` ) { = ok T } {}
                // (AGORA-1625: a slice of numbers, read where it lies)
                : i hk ( __pint_from ( string_data base ) 1 )
                ? & ( __num_slice_ty m ( __vtyd m p hk `` ) ) ( __slice_read_ok m p l k hk T ) { = ok T } {}
                // (AGORA-1716: a field of an element, bound: a number only)
                ? & & == k 3 ( __eq w0 `let` ) & >= lw 4 ( __eq ( __wd m p l 2 ) `use` ) {
                    = ok | | | ! unl < sl 0 ( __int_ty ( __vtyd m p ( __nid ( __wd m p l 1 ) ) `` ) ) ( __in hold ( __nid ( __wd m p l 1 ) ) )
                } {}
                // (…or taken apart by a `match`, or read by an operator)
                ? & & | unl lit < sl 0 | & == k 1 ( __eq w0 `match` ) & & == k 3 ( __eq w0 `let` ) ( __eq ( __wd m p l 2 ) `payload` ) { = ok T } {}
                ? & & | unl lit >= sl 0 | & ( __eq w0 `eval` ) ( __eq ( __wd m p l 1 ) `scalar` ) & ( __eq w0 `let` ) & >= lw 4 ( __eq ( __wd m p l 2 ) `scalar` ) { = ok T } {}
                ? & == k 1 ( __eq w0 `drop` ) { = ok T } {}
                // (`vec_at`'s element handed back, `unl`: the function's
                // result lends its parameter's handle and buffer, `.view` and
                // `.self` (__fn_sig_init), which an element's lend, through
                // the buffer it lies in, is not; left out - AGORA-1301. But
                // one of a parameter that the result is lent from inside of,
                // `.inner`, by its type: __elem_lent, AGORA-2244)
                ? & & & unl < sl 0 == k 1 ( __eq w0 `ret` ) { = ok ( __lent_inside m t ( __rw m t r off 3 ) ) } {}
                // (a number field of it, handed back, is a number: AGORA-1738)
                ? & & & unl >= sl 0 == k 1 & ( __eq w0 `ret` ) ( __num_place m t wk ) { = ok T } {}
                // (AGORA-1644: a struct of numbers alone is copied where it is
                // handed back or given to another)
                ? & & < sl 0 ! g_tl_pair | & & == k 1 ( __eq w0 `ret` ) . t res_own & & == k 3 ( __eq w0 `assign` ) ( __eq ( __wd m p l 2 ) `use` ) {
                    ?? ( __vlean m t ( __pint_from ( string_data base ) 1 ) ) {
                        T bty → { ? ( __nums_prod ( string_data bty ) ) { = ok T } {} }
                        F _ → {}
                    }
                } {}
                ? & & & unl ! ok == k 1 ( __eq w0 `ret` ) { ^ ( __f1 `an element lent by % handed back` f ) } {}
                ? & & == k 1 ( __eq w0 `ret` ) ! . t res_own { = ok T } {}
                // (an argument of a call that only reads it)
                : ~ i ci -1
                ? & ( __eq w0 `let` ) & >= lw 4 ( __eq ( __wd m p l 2 ) `call` ) { = ci 3 } {}
                ? & ( __eq w0 `eval` ) & >= lw 3 ( __eq ( __wd m p l 1 ) `call` ) { = ci 2 } {}
                ? & >= ci 0 & | | unl lit < sl 0 >= k + ci 2 {
                    : s cf ( __wd m p l ci )
                    : i aj - k + ci 2
                    : i cfi ( __mget . m names cf )
                    : ~ b reads T
                    ? >= cfi 0 { ? != 0 & ( __vflags m cfi aj ) 6 { = reads F } {} } {}
                    ? | ( __sum_has_word m cf `sink` aj ) ( __sum_has_word m cf `keeps` aj ) { = reads F } {}
                    // (…nor stores it where it outlives the call, AGORA-1116)
                    ? ( __sum_has_word m cf `stores` aj ) { = reads F } {}
                    ? | ( __sum_has_word m cf `escapes` aj ) ( __changed_by m cf aj ) { = reads F } {}
                    = ok reads
                } {}
                ? ! ok { ^ ( __f1 `a result lent by % used where nurlc copies it or hands it over` f ) } {}
            } {}
            = k + k 1
        }
    }
    ^ ( string_new )
}

// (AGORA-1250) Note the copy `a` nurlc hands argument `j` of the call on IR
// row `r` (`__nurl_sinkstr`): the call's source line (the last `line` row
// above it), `j` and `a`.
@ __sink_copy_note TlMod m inout TlSt t i r i j i a → v {
    : i p . t p
    : ~ i q r
    : ~ i ln -1
    ~ & >= q 0 < ln 0 {
        ? & >= ( __nw m p q ) 2 ( __eq ( __wd m p q 0 ) `line` ) { = ln ( __pint ( __wd m p q 1 ) ) } {}
        = q - q 1
    }
    ( vec_push [i] . t scopy ln )
    ( vec_push [i] . t scopy j )
    ( vec_push [i] . t scopy a )
}

@ __call TlMod m inout TlSt t i r i off s rest i x0 → !String String {
    : i p . t p
    : s f ( __rw m t r off 1 )
    : i n ( __pcount ( __rw m t r off 2 ) )
    : String got \ ( __intrinsic m t r off rest ( __nil ) )
    ? > ( string_len got ) 0 { ^ @ !String String { T got } } {}
    : i fi ( __mget . m names f )
    // (AGORA-1299: a null or zeroed Box, no stub: __box_unvalued)
    ? & < fi 0 ( __box_unvalued f ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a null or zeroed Box (%)` f ) ) ) } } {}
    ? < fi 0 {
        // (a library function left out names why: its stub's refusal,
        // `exclwhy`)
        : ~ i wk 0
        ~ < + wk 1 ( vec_len [String] . m exclwhy ) {
            ? ( __eq ( string_data ( vec_at [String] . m exclwhy wk ) ) f ) {
                // (the refusal names the function first, `__u`: once here)
                : s ew ( string_data ( vec_at [String] . m exclwhy + wk 1 ) )
                : String pfx ( __f1 `%: ` f )
                : String ew2 ? ( __sw ew ( string_data pfx ) ) ( __from ew ( string_len pfx ) ) ( string_from ew )
                ^ @ !String String { F ( __u m p ( string_data ( __f2 `call of %, left out of the program: %` f ( string_data ew2 ) ) ) ) }
            } {}
            = wk + wk 2
        }
        ^ @ !String String { F ( __u m p ( string_data ( __f1 `call of %, not in the program` f ) ) ) }
    } {}
    // (AGORA-1716: a number handed back lends nothing, whatever it was read
    // out of)
    // (AGORA-1644: nor does a struct of numbers alone, the caller's own)
    : s fret ( string_data . ( vec_at [CoreFn] . . m ir fns ( __cf m fi ) ) ret )
    : b fnums ?? ( __lean_ty m t fret ) { T rty → & ! g_tl_pair ( __nums_prod ( string_data rty ) ) F _ → F }
    ? & ( __lends_whole m f ) ! | ( __int_ty fret ) fnums {
        : i cx ? == off 2 ( __pint ( __rw m t r 0 1 ) ) -1
        : String why ( __lent_taken m t r off f cx F )
        ? > ( string_len why ) 0 { ^ @ !String String { F ( __u m p ( string_data why ) ) } } {}
    } {}
    // (AGORA-1187) a number read out of a field and handed on: the field's
    // projection, bound around the call (`__field_temp`)
    : Pre fpre ( __pre_new )
    : String args ( string_new )
    : ( Vec i ) texts ( vec_new [i] )
    : ( Vec i ) slits ( vec_new [i] )
    // (each one's bytes, `[]` from a plain core IR)
    : ( Vec String ) slitb ( vec_new [String] )
    : ( Vec i ) rsrc ( vec_new [i] )
    : ( Vec i ) rdst ( vec_new [i] )
    : ( Vec i ) tcsrc ( vec_new [i] )
    : ( Vec i ) tcdst ( vec_new [i] )
    // (AGORA-1285: a literal's own copy, in the values mode its bytes:
    // `texts` entries made from a literal, and those bytes)
    : ( Vec i ) tldst ( vec_new [i] )
    : ( Vec String ) tlb ( vec_new [String] )
    : ( Vec i ) vsrc ( vec_new [i] )
    : ( Vec i ) vdst ( vec_new [i] )
    // (AGORA-1319) closures of class `lent` handed to a parameter the
    // callee's result keeps: the copy each call hands over (`Rhs.dup`)
    : ( Vec i ) dsrc ( vec_new [i] )
    : ( Vec i ) ddst ( vec_new [i] )
    : i nw ( __lnw m p r )
    : ~ i j 0
    ~ & < j n < + + off 3 j nw {
        : s op ( __rw m t r off + 3 j )
        ? ( __vref op ) {
            : b fresh \ ( __fresh_text m t op )
            ? & fresh ( __kept m f fi j ) {
                ^ @ !String String { F ( __u m p ( string_data ( __f2 `a fresh raw string handed to % (argument %), which keeps it: nothing releases it` f ( string_data ( __ns + j 1 ) ) ) ) ) }
            } {}
            : b clo \ ( __is_clo ( __vtyd m p ( __pint_from op 1 ) `` ) )
            // (AGORA-1293: a temporary closure literal handed to a `sink`
            // parameter moves in, as nurlc hands it over: gen_call's
            // `__clo_sink`, no copy, and the temporary's `drop` after the
            // call is one of a moved owner)
            : b tmove & & == 4 & ( __vflags m fi j ) 6 ( __clo_temp_lit m p ( __pint_from op 1 ) ) ( __vref op )
            ? & & clo != 0 & ( __vflags m fi j ) 6 ! tmove {
                // nurlc copies a closure it hands to a `sink` / `inout`
                // parameter (`nurl_closure_clone`), which the IR does not show
                ^ @ !String String { F ( __u m p ( string_data ( __f1 `a closure handed to a sink or inout parameter of %` f ) ) ) }
            } {}
        } {}
        : ~ i a -1
        : b vp ( __view_param m fi j )
        ? & ( __eq op `c` ) ( __eq ( __vtyd m fi j `` ) `i8*` ) {
            // AGORA-994: a literal handed to a raw-string parameter is text,
            // a buffer of its own, here the call's (AGORA-1074: and a view of
            // it where the parameter is one); AGORA-1243: handed to a view
            // parameter, nurlc hands the constant, the literal's static text
            // (`Rhs.slit`), and copies it only for a `sink` (`__nurl_sinkstr`)
            = a ( __fresh t )
            : String lbs ( __vbytes_at m p r j )
            // (AGORA-1285: and its own copy, in the values mode, carries them)
            ? & g_tl_vals == 0 ( string_len lbs ) { ^ @ !String String { F ( __u m p `a literal whose bytes the values IR does not carry` ) } } {}
            ? & vp g_tl_static {
                ( vec_push [i] slits a )
                ( vec_push [String] slitb ? == 0 ( string_len lbs ) ( string_from `[]` ) lbs )
            } {
                ( vec_push [i] texts a )
                ( vec_push [i] tldst a )
                ( vec_push [String] tlb ( string_clone lbs ) )
                // (a `sink` parameter's: nurlc's `__nurl_sinkstr` copy, AGORA-1250)
                ? != 0 & ( __vflags m fi j ) 4 { ( __sink_copy_note m t r j a ) } {}
                ? vp {
                    : i tv ( __fresh t )
                    ( vec_push [i] vsrc a )
                    ( vec_push [i] vdst tv )
                    = a tv
                } {}
            }
        } {
            // (AGORA-1639) a global set at start: a share of its own
            : String ggr ( __glob_rhs m t op )
            ? | ( __eq op `c` ) > ( string_len ggr ) 0 { = a ? ( __eq op `c` ) ( __lit_temp t ) ( __glob_temp t ggr ) } {
                // (AGORA-1187) a field that holds a number: its projection,
                // read where it is handed on; any other field is not
                // translated (a part of a value handed on whole)
                : ~ b numf F
                // (AGORA-1573: or a number read out of a slice)
                : b snum & ! g_tl_vals > ( string_len ( __slice_num_rhs t op ) ) 0
                ? snum { = a \ ( __rd m t op fpre ) } {}
                ? & ! snum ( __has op `/` ) {
                    : String fty \ ( __vty_place m t op )
                    : b fnum | ( __int_ty ( string_data fty ) ) & ( __scalar_enum m ( string_data fty ) ) ! ( __dtor_has m ( string_data fty ) )
                    // (AGORA-1187) any other field handed to a parameter the
                    // callee only reads (no `sink`, no `inout`, no change its
                    // summary names: `__mode`'s `.inp`): lent through the
                    // pairs, as a read of it is; to a raw-text parameter, an
                    // owned one viewed (below). A field the callee takes over
                    // or changes stays left out (a part of a value moved out
                    // or changed alone, which A2 does by `unpair`)
                    // (a field of a payload a match lends, `let k payload`, is
                    // such a field too: what the verified checker asks of the
                    // call, `CallThruOK` where the callee changes elements
                    // through a borrow, is its own to decide; AGORA-1298)
                    : b fread & == 0 & ( __vflags m fi j ) 6 == 0 ( string_len ( __summary_change m ( __name m fi ) j ) )
                    ? ! | fnum fread { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a field as an argument (%)` op ) ) ) } } {}
                    = numf T
                    ? & ! fnum vp {
                        : String fl \ ( __flean m t op )
                        ? ( __eq ( string_data fl ) `(.vec .int)` ) {
                            = a \ ( __field_temp m t op fpre )
                            : i ftv ( __fresh t )
                            ( vec_push [i] vsrc a )
                            ( vec_push [i] vdst ftv )
                            = numf F
                            = a ftv
                        } {}
                    } {}
                } {}
                ? ( __has op `/` ) {
                    ? numf { = a \ ( __field_temp m t op fpre ) } {}
                } { = a \ ( __pvar m t op ) }
                // (a field read out and handed on: none of the binding's rules below)
                ? ! ( __has op `/` ) {
                    // (AGORA-1009) a `: ~` cursor over a local owner shares the
                    // owner's handle: handed to a parameter the callee does not
                    // declare `inout` (which could put another value in the
                    // cursor's own slot), it is the owner handed on (__mv_root)
                    // (the facts on its own `v` line first: a mutable binding
                    // of a `Vec` or a `String`; only then the function's tables)
                    : i ya ( __pint_from op 1 )
                    : s yty ( __vtyd m p ya `` )
                    // (AGORA-1840) a run-once closure's value: its interface
                    // hands its environment over, which a closure parameter's
                    // does not
                    ? ( __in ( vec_at [( Vec i )] . m takev p ) ya ) {
                        ^ @ !String String { F ( __u m p `a run-once closure handed to a function` ) }
                    } {}
                    // (AGORA-1319) a closure of class `lent` the callee's
                    // result keeps (`retclo`, taken `sink`): handed a copy,
                    // as nurlc's `nurl_closure_clone` makes; the caller's
                    // binding stays its own
                    ? ( __lent_param m fi j ) {
                        : i dv ( __fresh t )
                        ( vec_push [i] dsrc a )
                        ( vec_push [i] ddst dv )
                        = a dv
                    } {}
                    // (AGORA-2016) a second name of a value its owner releases,
                    // handed to a function that takes it over: nurlc refuses it,
                    // and the IR's line does not say so
                    ? & & != 0 & ( __vflags m fi j ) 4 ! ( __is_num_or_clo m t ya yty ) ( __second_name m p ya 64 ) {
                        ^ @ !String String { F ( __u m p `a second name of a value handed to a function that takes it over` ) }
                    } {}
                    // AGORA-1054: in the code of a closure returned where it is
                    // made, a capture its environment owns (CORE_VF_ENVOWN, 2048)
                    // handed to a declared `sink` is handed a copy: the
                    // environment keeps it for the closure's next call (RULES.md
                    // §7.5's returned-closure row)
                    : i oh ? != 0 & ( __vflags m fi j ) 4 ( __own_hand m t ya ) -1
                    ? >= oh 0 { = a \ ( __own_hand_var m t ya oh ) } {
                        ? != 0 & ( __vflags_raw m fi j ) 4 { = a \ ( __envown_copy m t a ya ) } {
                            ? != 0 & ( __vflags m fi j ) 4 { = a \ ( __handed_copy m t a ya fpre ) } {}
                        }
                    }
                    ? & & & == 0 & ( __vflags m fi j ) 2 == ( __vkind m p ya ) 1 != 0 & ( __vflags m p ya ) 1 | ( __sw yty `%Vec__` ) ( __eq yty `%String` ) {
                        : i root ( __mv_root m t ya )
                        ? >= root 0 { = a ( __var t root ) } {}
                    } {}
                    // (AGORA-1074) owned text handed to a view parameter: a view of it
                    ? vp {
                        : String avl \ ( __vlean m t ya )
                        ? ( __eq ( string_data avl ) `(.vec .int)` ) {
                            : i tv ( __fresh t )
                            ( vec_push [i] vsrc a )
                            ( vec_push [i] vdst tv )
                            = a tv
                        } {}
                    } {}
                    // AGORA-1243: raw text the caller holds as a view (a
                    // literal's static text, a `string_data` view) handed to a
                    // `sink` parameter: nurlc hands the callee a copy of it
                    // (`__nurl_sinkstr` with no owner: `nurl_strdup`), read
                    // from the view at the call: a fresh buffer of the call's
                    // own, after a read of the view
                    ? & & ( __in . t views ya ) ( __eq ( __vtyd m fi j `` ) `i8*` ) != 0 & ( __vflags m fi j ) 4 {
                        : i rd ( __fresh t )
                        ( vec_push [i] rsrc a )
                        ( vec_push [i] rdst rd )
                        // (the values mode: a fresh string of the view's bytes,
                        // which erases to the same buffer, `F.VRhs.text`)
                        ? g_tl_vals { ( vec_push [i] tcsrc a ) } { ( vec_push [i] tcsrc -1 ) }
                        = a ( __fresh t )
                        ( vec_push [i] tcdst a )
                        ( vec_push [i] texts a )
                        ( __sink_copy_note m t r j a )
                    } {
                        // (AGORA-1644) a view handed to a raw-text parameter
                        // that is neither a view nor a `sink`: one the callee
                        // keeps or lets escape. Its type is an owner's, which
                        // a view is not: not translated
                        ? & & & ! vp ( __in . t views ya ) ( __eq ( __vtyd m fi j `` ) `i8*` ) ! g_tl_vals {
                            ^ @ !String String { F ( __u m p `a view handed to a raw-text parameter the callee lets escape` ) }
                        } {}
                    }
                } {}
            }
        }
        ? > j 0 { ( string_push_str args `, ` ) } {}
        ( string_push_int args a )
        = j + j 1
    }
    // (AGORA-1286) a callee answering per call through an owner cell: the
    // call hands it a cell of its own, `none` (`.inl`), bound around the
    // call and what follows it; the result is a borrow of the cell's
    // payload or of an argument, and the cell's scope end is nurlc's
    // release under the bit. A caller that moves the result (hands it
    // back, binds or gives it to another, hands it to a `sink` or `inout`
    // parameter) is left untranslated: a borrow does not move.
    : b dcc ( __dyncell_fn m fi f )
    : ~ i dcz -1
    : ~ i dcv -1
    : ~ b dcp F
    : ~ String dct ( string_new )
    ? dcc {
        : i cx ? == off 2 ( __pint ( __rw m t r 0 1 ) ) -1
        // (AGORA-1625: handed on to `p`'s own caller, in `p`'s own cell)
        = dcp & & >= cx 0 . t dcell ( __dc_passed m p cx )
        ? & & >= cx 0 ! dcp ( __dc_moved m p cx ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a result of % owned or lent per call, moved by its caller` f ) ) ) } } {}
        = dct ? ( __dc_slice m fi f ) ( string_from `(.vec .int)` ) \ ( __lean_ty m t ( __ret m fi ) )
        ? dcp {} { = dcz ( __fresh t ) }
        = dcv ? dcp . t np ( __fresh t )
        ? > ( string_len args ) 0 { ( string_push_str args `, ` ) } {}
        ( string_push_int args dcv )
    } {}
    : i x ( __xf t x0 )
    // (AGORA-1674: the numbers the callee takes `inout`, before what follows)
    : ~ String rest1 ( string_from rest )
    : ( Vec String ) afs ( vec_new [String] )
    = j 0
    ~ & < j n < + + off 3 j nw {
        : String af \ ( __nums_after m t fi j ( __rw m t r off + 3 j ) )
        ? > ( string_len af ) 0 { ( vec_push [String] afs af ) } {}
        = j + j 1
    }
    : ~ i qa - ( vec_len [String] afs ) 1
    ~ >= qa 0 { = rest1 ( __seq ( string_data ( vec_at [String] afs qa ) ) ( string_data rest1 ) ) = qa - qa 1 }
    : ~ String st ( __f4 `(.letcall % % [%] %)` ( string_data ( __ns x ) ) ( string_data ( __ns fi ) ) ( string_data args ) ( string_data rest1 ) )
    : ~ i qv - ( vec_len [i] vdst ) 1
    ~ >= qv 0 {
        = st ( __f3 `(.letv % (.view %) %)` ( string_data ( __ns ( vec_at [i] vdst qv ) ) ) ( string_data ( __ns ( vec_at [i] vsrc qv ) ) ) ( string_data st ) )
        = qv - qv 1
    }
    : ~ i qd - ( vec_len [i] ddst ) 1
    ~ >= qd 0 {
        = st ( __f3 `(.letv % (.dup %) %)` ( string_data ( __ns ( vec_at [i] ddst qd ) ) ) ( string_data ( __ns ( vec_at [i] dsrc qd ) ) ) ( string_data st ) )
        = qd - qd 1
    }
    : ~ i qs - ( vec_len [i] slits ) 1
    ~ >= qs 0 {
        = st ( __f3 `(.letv % (.slit %) %)` ( string_data ( __ns ( vec_at [i] slits qs ) ) ) ( string_data ( vec_at [String] slitb qs ) ) ( string_data st ) )
        = qs - qs 1
    }
    : ~ i qr - ( vec_len [i] rdst ) 1
    ~ >= qr 0 {
        = st ( __f3 `(.letv % (.expr (.slen %)) %)` ( string_data ( __ns ( vec_at [i] rdst qr ) ) ) ( string_data ( __ns ( vec_at [i] rsrc qr ) ) ) ( string_data st ) )
        = qr - qr 1
    }
    : ~ i q - ( vec_len [i] texts ) 1
    ~ >= q 0 {
        : i tq ( vec_at [i] texts q )
        : ~ i tsrc -1
        : ~ i tk 0
        ~ < tk ( vec_len [i] tcdst ) { ? == ( vec_at [i] tcdst tk ) tq { = tsrc ( vec_at [i] tcsrc tk ) } {} = tk + tk 1 }
        // (AGORA-1285) a literal's copy: in the values mode a fresh string
        // of its bytes (`F.VRhs.text`, which erases to the same buffer),
        // the text nurlc's copy (`__nurl_sinkstr`) holds
        : ~ i tl -1
        = tk 0
        ~ < tk ( vec_len [i] tldst ) { ? == ( vec_at [i] tldst tk ) tq { = tl tk } {} = tk + tk 1 }
        ? >= tsrc 0 {
            = st ( __f3 `(.letv % (.text [.str %]) %)` ( string_data ( __ns tq ) ) ( string_data ( __ns tsrc ) ) ( string_data st ) )
        } {
            ? & & g_tl_vals >= tl 0 > ( string_len ( vec_at [String] tlb tl ) ) 0 {
                = st ( __f3 `(.letv % (.text [.lit %]) %)` ( string_data ( __ns tq ) ) ( string_data ( vec_at [String] tlb tl ) ) ( string_data st ) )
            } {
                = st ( __f2 `(.letv % (.new .int) %)` ( string_data ( __ns tq ) ) ( string_data st ) )
            }
        }
        = q - q 1
    }
    = st ( __wrap fpre ( string_data st ) )
    ? & dcc ! dcp {
        = st ( __f5 `(.letv % (.expr (.lit 0)) (.letv % (.inl % %) %))` ( string_data ( __ns dcz ) ) ( string_data ( __ns dcv ) ) ( string_data ( __ns dcz ) ) ( string_data dct ) ( string_data st ) )
    } {}
    ^ @ !String String { T st }
}

// (AGORA-2038) The bindings the literal on line `l` captures by name, as
// `, v…`: what a call of its code `q` takes after the arguments.
@ __direct_caps TlMod m inout TlSt t i l i q → !String String {
    : i p . t p
    : String out ( string_new )
    : ( Vec i ) ids ( __ids_sorted m q )
    : ~ i j 0
    : ~ i x 0
    ~ < x ( vec_len [i] ids ) {
        : i k ( vec_at [i] ids x )
        ? == ( __vkind m q k ) 3 {
            : b nm \ ( __named_cap m t q k )
            ? & nm ! ( __is_moved m q j ) {
                : i v \ ( __pvar m t ( __wd m p l + 5 j ) )
                ( string_push_str out `, ` )
                ( string_push_int out v )
            } {}
            = j + j 1
        } {}
        = x + x 1
    }
    ^ @ !String String { T out }
}

// callind: `callind n c args…`: method 0 of the package `c`, of its
// type's interface (A2's `callc`).
@ __callind TlMod m inout TlSt t i r i off s rest i x0 → !String String {
    : i p . t p
    : i n ( __pcount ( __rw m t r off 1 ) )
    : s c0 ( __opw m t r off 2 n 0 )
    ? | ( __eq c0 `c` ) ( __has c0 `/` ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a call through %` c0 ) ) ) } } {}
    : i c \ ( __pvar m t c0 )
    : String vl \ ( __vlean m t ( __pint_from c0 1 ) )
    : i sigma \ ( __fn_sigma ( string_data vl ) )
    : String zs ( string_new )
    : i nw ( __lnw m p r )
    // (AGORA-1260) the closure type's arguments: a raw string one is lent
    // text, handed as a direct call hands a view parameter its argument
    : ( Vec String ) csig ( vec_new [String] )
    : b _cs \ ( __clo_sig ( __vtyd m p ( __pint_from c0 1 ) `` ) csig )
    : ( Vec String ) pre ( vec_new [String] )
    : ~ i j 1
    ~ & < j n < + + off 2 j nw {
        : s op ( __rw m t r off + 2 j )
        : ~ i a -1
        : b rawa & < j ( vec_len [String] csig ) ( __eq ( string_data ( vec_at [String] csig j ) ) `i8*` )
        ? & rawa ( __eq op `c` ) {
            // a literal: its static text (AGORA-1243), or in the values mode
            // a buffer of the call's own and a view of it (as `__call`)
            = a ( __fresh t )
            : String lbs ( __vbytes_at m p r j )
            ? & g_tl_vals == 0 ( string_len lbs ) { ^ @ !String String { F ( __u m p `a literal whose bytes the values IR does not carry` ) } } {}
            ? g_tl_static {
                ( vec_push [String] pre ( __f2 `(.letv % (.slit %)` ( string_data ( __ns a ) ) ? == 0 ( string_len lbs ) `[]` ( string_data lbs ) ) )
            } {
                : i tv ( __fresh t )
                ( vec_push [String] pre ( __f1 `(.letv % (.new .int)` ( string_data ( __ns a ) ) ) )
                ( vec_push [String] pre ( __f2 `(.letv % (.view %)` ( string_data ( __ns tv ) ) ( string_data ( __ns a ) ) ) )
                = a tv
            }
        } {
            ? ( __eq op `c` ) { = a ( __lit_temp t ) } {
                ? ( __has op `/` ) { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a field as an argument (%)` op ) ) ) } } {}
                = a \ ( __pvar m t op )
                // (a raw string a binding owns: a view of it)
                ? & rawa ! ( __in . t views ( __pint_from op 1 ) ) {
                    : i tv ( __fresh t )
                    ( vec_push [String] pre ( __f2 `(.letv % (.view %)` ( string_data ( __ns tv ) ) ( string_data ( __ns a ) ) ) )
                    = a tv
                } {}
            }
        }
        ? > j 1 { ( string_push_str zs `, ` ) } {}
        ( string_push_int zs a )
        = j + j 1
    }
    : i x ( __xf t x0 )
    // AGORA-1054: a run-once closure's environment is handed over to its
    // code (`callcE`), which takes the capture out of it
    : ~ String st ( string_new )
    // (AGORA-1187) raw text handed back is a view (its interface's): nurlc
    // copies it, `__nurl_ownstr` (its code marks it not owned): the copy
    // reads it, then is text of its own
    : b rawr & > ( vec_len [String] csig ) 0 ( __eq ( string_data ( vec_at [String] csig 0 ) ) `i8*` )
    : ~ i xr x
    : ~ String body ( string_from rest )
    ? rawr {
        = xr ( __fresh t )
        : i rd ( __fresh t )
        = body ( __f4 `(.letv % (.expr (.slen %)) (.letv % (.new .int) %))` ( string_data ( __ns rd ) ) ( string_data ( __ns xr ) ) ( string_data ( __ns x ) ) rest )
    } {}
    ? ( __in ( vec_at [( Vec i )] . m takev p ) ( __pint_from c0 1 ) ) {
        = st ( __f4 `(.callcE % % 0 [%] %)` ( string_data ( __ns xr ) ) ( string_data ( __ns c ) ) ( string_data zs ) ( string_data body ) )
    } {
        : i dl ( __direct_line m p ( __pint_from c0 1 ) )
        ? >= dl 0 {
            // (AGORA-2038) the code itself, on the environment, the arguments
            // and the bindings the literal captures by name
            : i dq ( __mget . m names ( __wd m p dl 3 ) )
            : String az ( __ns c )
            ? > ( string_len zs ) 0 { ( string_push_str az `, ` ) ( string_push_str az ( string_data zs ) ) } {}
            : String dz \ ( __direct_caps m t dl dq )
            ( string_push_str az ( string_data dz ) )
            = st ( __f4 `(.letcall % % [%] %)` ( string_data ( __ns xr ) ) ( string_data ( __ns dq ) ) ( string_data az ) ( string_data body ) )
        } { = st ( __f5 `(.callc % % 0 % [%] %)` ( string_data ( __ns xr ) ) ( string_data ( __ns c ) ) ( string_data ( __ns sigma ) ) ( string_data zs ) ( string_data body ) ) }
    }
    // (the arguments' bindings around the call, the first outermost)
    : ~ i q - ( vec_len [String] pre ) 1
    ~ >= q 0 {
        = st ( __f2 `% %)` ( string_data ( vec_at [String] pre q ) ) ( string_data st ) )
        = q - q 1
    }
    ^ @ !String String { T st }
}

// closure_lit: `closure __closure_N n caps…`: its environment, the
// captured numbers (and the buffers it owns) copied into one value
// (`env_ty`), packed with the code and its type's interface (A2's
// `pack`), the other captures by name. The bindings it needs go to `pre`.
@ __closure_lit TlMod m inout TlSt t i r i off i xv Pre pre → !String String {
    : i p . t p
    : s f ( __rw m t r off 1 )
    : i n ( __pcount ( __rw m t r off 2 ) )
    : i q ( __mget . m names f )
    ? < q 0 { ^ @ !String String { F ( __u m p ( string_data ( __f1 `closure %, not in the program` f ) ) ) } } {}
    : ( Vec String ) caps0 ( vec_new [String] )
    : i nw ( __lnw m p r )
    : ~ i j 0
    ~ & < j n < + + off 3 j nw {
        ( vec_push [String] caps0 ( string_from ( __rw m t r off + 3 j ) ) )
        = j + j 1
    }
    : i nc0 ( vec_len [String] caps0 )
    = j 0
    ~ < j nc0 {
        : s c ( string_data ( vec_at [String] caps0 j ) )
        ? | | ( __eq c `c` ) ( __has c `/` ) ! ( __vref c ) { ^ @ !String String { F ( __u m p `a capture that is not a variable` ) } } {}
        = j + j 1
    }
    // (the literal's captures in the code's order: numbers, and buffers
    // the environment owns (AGORA-978) or every literal moves in by value
    // (AGORA-994), by value into the environment, the other buffers by name)
    : ( Vec i ) ids ( __ids_sorted m q )
    : ( Vec i ) ck_all ( vec_new [i] )
    : i ni ( vec_len [i] ids )
    = j 0
    ~ < j ni {
        ? == ( __vkind m q ( vec_at [i] ids j ) ) 3 { ( vec_push [i] ck_all ( vec_at [i] ids j ) ) } {}
        = j + j 1
    }
    : i nck ( vec_len [i] ck_all )
    ? != nck nc0 { ^ @ !String String { F ( __u m p ( string_data ( __f1 `closure %'s captures` f ) ) ) } } {}
    : ( Vec String ) named ( vec_new [String] )
    : ( Vec i ) ck ( vec_new [i] )
    : ( Vec String ) caps ( vec_new [String] )
    : ( Vec i ) ckv ( vec_new [i] )
    = j 0
    ~ < j nck {
        : i k ( vec_at [i] ck_all j )
        : ~ b keep \ ( __named_cap m t q k )
        ? keep { = keep ! ( __is_moved m q j ) } {}
        ? keep {
            ( vec_push [String] named ( string_clone ( vec_at [String] caps0 j ) ) )
            ( vec_push [i] ck k )
        } {
            ( vec_push [String] caps ( string_clone ( vec_at [String] caps0 j ) ) )
            ( vec_push [i] ckv k )
        }
        = j + j 1
    }
    ? & & . m threaded ( __in . m spawned q ) > ( vec_len [String] named ) 0 {
        ^ @ !String String { F ( __u m p ( string_data ( __f1 `a spawned closure capturing % by name` ( string_data ( vec_at [String] named 0 ) ) ) ) ) }
    } {}
    : i nc ( vec_len [String] caps )
    : ( Vec String ) tys ( vec_new [String] )
    = j 0
    ~ < j nc {
        : i csid ( __pint_from ( string_data ( vec_at [String] caps j ) ) 1 )
        : i cki ( vec_at [i] ckv j )
        : ~ String ct \ ( __cap_ty m t q ( __vty m p csid ) )
        // (AGORA-1644) an option or a result the environment owns a copy of
        // (2048 on no handle, gen_env_allocation: the binding keeps its
        // own): the copy is not translated
        ? & != 0 & ( __vflags m q cki ) 2048 ( __sw ( __vty m p csid ) `{ i1, ` ) {
            ^ @ !String String { F ( __u m p `a copy of an option or a result captured by a returned closure` ) }
        } {}
        // (AGORA-1187) a capture its environment owns by the core IR's flag
        // (2048) taken from a parameter the function does not take as
        // `sink`: nurlc lends it (`__capture_lends`, no copy, no release);
        // only a String's or a Vec of numbers' lend is translated
        // (`__lend_caps`), and a static capture's (`__stat_caps`)
        ? & & & & & != 0 & ( __vflags m q cki ) 2048 == ( __vkind m p csid ) 0 == 0 & ( __vflags m p csid ) 4 ! ( __eq ( string_data ct ) `.int` ) ! ( __lends_cap m q cki ) ! ( __stat_cap m q cki ) {
            ^ @ !String String { F ( __u m p ( string_data ( __f1 `a lending capture of type %` ( __vty m p csid ) ) ) ) }
        } {}
        // (AGORA-1054: a lending capture, a view the environment holds)
        // (AGORA-1187: or a static capture, a view of static text)
        ? | ( __lends_cap m q ( vec_at [i] ckv j ) ) ( __stat_cap m q ( vec_at [i] ckv j ) ) { = ct ( string_from `(.slice .int)` ) } {}
        ( vec_push [String] tys ct )
        = j + j 1
    }
    : String cs ( string_new )
    : i nn ( vec_len [String] named )
    = j 0
    ~ < j nn {
        : s c ( string_data ( vec_at [String] named j ) )
        : i v \ ( __pvar m t c )
        : String md \ ( __cap_mode m t q ( vec_at [i] ck j ) )
        // (AGORA-1644) A2 captures by name a binding that owns its slot,
        // which a parameter the function borrows does not
        // (A2.CapsOK, `ownSlot`): one of a type no view of it is
        // translated of (__lend_caps) is not translated
        ? ( __borrowed_param m p ( __pint_from c 1 ) ) {
            ^ @ !String String { F ( __u m p ( string_data ( __f1 `a borrowed parameter of type % captured by name` ( __vty m p ( __pint_from c 1 ) ) ) ) ) }
        } {}
        : String vl \ ( __vlean m t ( __pint_from c 1 ) )
        ? > j 0 { ( string_push_str cs `, ` ) } {}
        ( string_push_str cs ( string_data ( __f3 `(%, %, %)` ( string_data ( __ns v ) ) ( string_data md ) ( string_data vl ) ) ) )
        = j + j 1
    }
    : String xl \ ( __vlean m t xv )
    : i sigma \ ( __fn_sigma ( string_data xl ) )
    : ( Vec i ) vals ( vec_new [i] )
    = j 0
    ~ < j nc {
        : ~ i v \ ( __pvar m t ( string_data ( vec_at [String] caps j ) ) )
        // (AGORA-1054: a lending capture: a view of the parameter is packed)
        ? ( __lends_cap m q ( vec_at [i] ckv j ) ) {
            : i x ( __fresh t )
            ( __pre_add pre x ( string_data ( __f1 `.view %` ( string_data ( __ns v ) ) ) ) )
            = v x
        } {}
        // (AGORA-1319: a closure of class `lent`: its copy is packed, as
        // nurlc's `nurl_closure_clone` copies it; the closure stays its owner's)
        ? & ( __sw ( string_data ( vec_at [String] tys j ) ) `(.fn [` ) ( __ew ( string_data ( vec_at [String] tys j ) ) `] .lent)` ) {
            : i x ( __fresh t )
            ( __pre_add pre x ( string_data ( __f1 `.dup %` ( string_data ( __ns v ) ) ) ) )
            = v x
        } {}
        ( vec_push [i] vals v )
        = j + j 1
    }
    // AGORA-1054: in a run-once closure's environment a capture its code takes
    // over is `some` of it
    ? ( vec_at [b] . m takec q ) {
        // (A2's call that hands the environment over, `callcE`, takes no
        // capture by name)
        ? > nn 0 { ^ @ !String String { F ( __u m p ( string_data ( __f1 `a run-once closure capturing % by name` ( string_data ( vec_at [String] named 0 ) ) ) ) ) } } {}
        = j 0
        ~ < j nc {
            ? ( __cap_taken m q ( vec_at [i] ckv j ) ) {
                : i yo ( __fresh t )
                ( __pre_add pre yo ( string_data ( __f1 `.inr .int %` ( string_data ( __ns ( vec_at [i] vals j ) ) ) ) ) )
                : b _v ( vec_set [i] vals j yo )
                : b _t ( vec_set [String] tys j ( __f1 `(.sum .int %)` ( string_data ( vec_at [String] tys j ) ) ) )
            } {}
            = j + j 1
        }
    } {}
    : ~ i y 0
    ? == nc 0 {
        = y ( __fresh t )
        ( __pre_add pre y `.expr (.lit 0)` )
    } {
        ? == nc 1 { = y ( vec_at [i] vals 0 ) } {
            : ~ i acc ( vec_at [i] vals - nc 1 )
            : ~ i k - nc 2
            ~ >= k 0 {
                : i tt ( __fresh t )
                ( __pre_add pre tt ( string_data ( __f2 `.pair % %` ( string_data ( __ns ( vec_at [i] vals k ) ) ) ( string_data ( __ns acc ) ) ) ) )
                = acc tt
                = k - k 1
            }
            = y acc
        }
    }
    : String env ( __env_ty tys )
    // (AGORA-2038) one the function only calls: its environment alone
    ? >= ( __direct_line m p xv ) 0 { ^ @ !String String { T ( __f1 `.var %` ( string_data ( __ns y ) ) ) } } {}
    ^ @ !String String { T ( __f5 `.pack [%] % [%] % [%]` ( string_data ( __ns q ) ) ( string_data env ) ( string_data ( __ns sigma ) )
        ( string_data ( __ns y ) ) ( string_data cs ) ) }
}

// block_of: the statements from ls[i0] to the matching `end` / `else` /
// `arm` at depth 0: the index of that closing statement (or b).
@ __block_of TlMod m i p ( Vec i ) ls i i0 i b → i {
    // (a list of statements is a run of the function's lines, one after the other, but for a
    // last one that stands for a `retnx`: where the arm that starts here ends is known)
    ? > i0 0 {
        : i l ( vec_at [i] ls - i0 1 )
        ? >= l 0 {
            : i z ( vec_at [i] . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) stop l )
            : i at + - i0 1 - z l
            ? & < at b >= at i0 { ? == ( vec_at [i] ls at ) z { ^ at } {} } {}
        } {}
    } {}
    : ~ i depth 0
    : ~ i i i0
    ~ < i b {
        : s w ( __lw m p ( vec_at [i] ls i ) 0 )
        ? & == depth 0 | | ( __eq w `end` ) ( __eq w `else` ) ( __eq w `arm` ) { ^ i } {}
        ? ( __opener w ) { = depth + depth 1 } { ? ( __eq w `end` ) { = depth - depth 1 } {} }
        = i + i 1
    }
    ^ i
}

// (AGORA-1339) A guarded match arm, its lines ls[a, b): nurlc's `scope`
// around the lines computing the guard and its `if` last (no else-arm, or
// an empty one), the lines before it only reading: a `line`, a number
// computed (`eval scalar`), a variant's payload bound where it is a number
// (`let k payload …`), its condition no field. The position of that `if`, which the arm's walk
// takes as a `scope` (the guard true; false, those lines changed nothing,
// and the arms after it decide); -1 otherwise. C.Elab's guardBody.
@ __guard_if TlMod m i p ( Vec i ) ls i a i b → i {
    ? | >= a b ! ( __eq ( __lw m p ( vec_at [i] ls a ) 0 ) `scope` ) { ^ -1 } {}
    : i e ( __block_of m p ls + a 1 b )
    ? | != + e 1 b ! ( __eq ( __lw m p ( vec_at [i] ls e ) 0 ) `end` ) { ^ -1 } {}
    : ~ i l + a 1
    ~ < l e {
        : i r ( vec_at [i] ls l )
        : s w ( __lw m p r 0 )
        ? ( __eq w `if` ) {
            // (its condition a computed number or a binding, not a field,
            // whose read, checked live, the arm would leave out: C.Elab's
            // guardBody)
            ? ( __has ( __lw m p r 1 ) `/` ) { ^ -1 } {}
            : i t ( __block_of m p ls + l 1 e )
            : ~ i te t
            ? ( __eq ( __lw m p ( vec_at [i] ls t ) 0 ) `else` ) { = te ( __block_of m p ls + t 1 e ) ? != te + t 1 { ^ -1 } {} } {}
            ? | != + te 1 e ! ( __eq ( __lw m p ( vec_at [i] ls te ) 0 ) `end` ) { ^ -1 } {}
            ^ l
        } {}
        : i nw ( __lnw m p r )
        : ~ b pure ( __eq w `line` )
        ? >= nw 3 {
            ? & ( __eq w `eval` ) ( __eq ( __lw m p r 1 ) `scalar` ) { = pure T } {}
            ? & ( __eq w `let` ) ( __eq ( __lw m p r 2 ) `payload` ) {
                : i y ( __pint ( __lw m p r 1 ) )
                ? & ( __vhas m p y ) ( __int_ty ( __vtyd m p y `` ) ) { = pure T } {}
            } {}
        } {}
        ? ! pure { ^ -1 } {}
        = l + l 1
    }
    ^ -1
}

@ __ls_word TlMod m i p ( Vec i ) ls i k i lim i j → s {
    ? >= k lim { ( panic `internal: a block the core IR does not close` ) } {}
    ^ ( __lw m p ( vec_at [i] ls k ) j )
}

// stmts: the statements ls[a, b) as one A2 statement, ending in `tail`:
// each binding scoped over what follows it. AGORA-1030: the temporaries
// that hold the untracked numbers the statement at `a` consumes
// (`__lit_temp`: a call's `c` argument, a literal's `c` field, …) are
// bound around that statement's term, `(.letv q (.expr .any) …)`, so each
// time the statement runs (each round of a loop around it) they are any
// number again. (The term of `a` holds the rest of the list, whose own
// temporaries its own walk binds, inside: the temporaries left at the end
// of t.lits past where it stood on entry are exactly those of `a`.)
//
// AGORA-1049: the walk keeps its own stack. A statement's term holds the
// rest of its list and a block's its body, so walked by recursion the
// native stack grew with the length of a body and with how deep its
// blocks nest, and a long function (thousands of statements, an `if` …
// `else` chain hundreds deep) overflowed it. Here each walk of a list
// (list `li`, statements [a, b), tail `ti`: TlRun) is a step of one loop,
// and what a statement still does once a part of it is translated is a
// frame (__st_step makes it, __st_resume takes it back): the steps run in
// the recursion's order, so every number the translation draws (__fresh,
// __lit_temp) and every term is the one it made. Memory is the frames
// (a few integers each) and the terms not yet used, on the heap.
@ __stmts TlMod m inout TlSt t ( Vec i ) ls i a i b s tail → !String String {
    : ~ TlRun r @ TlRun { ( vec_new [( Vec i )] ) ( vec_new [String] ) ( vec_new [String] ) ( vec_new [i] ) T 0 a b 0 ( vec_new [String] ) }
    ( vec_push [( Vec i )] . r lists ( vec_clone [i] ls ) )
    ( vec_push [String] . r tails ( string_from tail ) )
    ( vec_push [String] . r tails ( string_from `.skip` ) )
    ~ T {
        ? . r calling {
            // a walk begins: what t.lits holds past this length when its
            // term is made are its first statement's temporaries, and what
            // t.cpv holds past its length the copies it reads (WRAP)
            ( vec_push [i] . r fr ( vec_len [i] . t lits ) )
            ( vec_push [i] . r fr ( vec_len [i] . t cpv ) )
            ( vec_push [i] . r fr 1 )
            : b _s \ ( __st_step m t r )
        } {
            : i nf ( vec_len [i] . r fr )
            ? == nf 0 { break } {}
            : ~ b bare F
            ? == ( vec_at [i] . r fr - nf 1 ) 1 {
                // (a WRAP with no temporaries or copies to bind leaves the
                // term as it is)
                = bare & <= ( vec_len [i] . t lits ) ( vec_at [i] . r fr - nf 3 ) <= ( vec_len [i] . t cpv ) ( vec_at [i] . r fr - nf 2 )
            } {}
            ? bare { : b _w ( vec_truncate [i] . r fr - nf 3 ) } { : b _r \ ( __st_resume m t r ) }
        }
    }
    ^ @ !String String { T ( __whole r ( __rpop r ) ) }
}

// The walk of __stmts (AGORA-1049). `lists`: the lists of statements
// (0 the function's; a list ending in `ret` adds its copy with the exit
// last, for as long as it is walked). `tails`: what a list ends in (0 the
// function's tail, 1 `.skip`, then each loop's body while its condition's
// statements are walked). `sv`: the terms made and not yet used, a stack
// (a frame finds its own on top). `fr`: the frames, each its fields then
// its kind (__fr_n). The walk being begun: list `li`, statements [a, b),
// tail `ti`; `calling` is F once its term is made (on top of `sv`).
: TlRun {
    ( Vec ( Vec i ) ) lists
    ( Vec String ) tails
    ( Vec String ) sv
    ( Vec i ) fr
    b calling
    i li
    i a
    i b
    i ti
    // the middles of long terms, put aside (__aside)
    ( Vec String ) parts
}

// The frames' kinds and fields (`sv`: the terms each has on top of it):
//   1 WRAP n0 c0         bind the copies past c0 (t.cpv), then the
//                        temporaries past n0, around the term
//   2 SEQ                the statement's term, then the rest (sv: it)
//   3 RETX               a list ending in `ret`: its exit after it
//   4 SCOPE li j b ti    a block's term made: the rest from j + 1
//   5 LOOP1 li a j k b ti  a loop's body made: its condition's statements
//   6 LOOP2 li k b ti    the condition's made: the rest from k + 1
//   7 FE li k b ti x ix wv v  a foreach's body made
//  17 FEW li k b ti x ix wv v the same, its element handed over by
//                        `withElem` (__we_ok; t.we holds x meanwhile)
//   8 IF1 li ba bb k b ti  then-arm made, the else-arm next (sv: condition)
//   9 IF2 li k b ti      both arms made (sv: condition, then-arm)
//  10 M1 li j b ti mv aT bT  a match's None arm made, its other next
//  11 M2 li j b ti mv    both arms made (sv: the None arm)
//  12 CLO r0 x y         the rest made: the closure literal bound over it
//  13 CALLIND r0 x       the rest made: the call through a closure
//  14 LET r0 x y call    the rest made: the `let` bound over it
//  15 EVAL r0 h          the rest made: the `eval` before it (h: 0 a call,
//                        1 a call through a closure, 2 another value)
//  16 SPLIT x2           the rest made: a cursor's own value bound over it
//                        (__split_ok; t.ren_* maps the cursor to x2 there)
//  18 MN li j b ti ei k nv mv  (AGORA-1187) arm k of a data enum's match
//                        made (t.mch[ei] holds its walk order)
@ __fr_n i k → i {
    ? | == k 2 == k 3 { ^ 0 } {}
    ? == k 16 { ^ 1 } {}
    ? | | == k 1 == k 13 == k 15 { ^ 2 } {}
    ? == k 12 { ^ 3 } {}
    ? | | | == k 4 == k 6 == k 9 == k 14 { ^ 4 } {}
    ? == k 11 { ^ 5 } {}
    ? | == k 5 == k 8 { ^ 6 } {}
    ? == k 10 { ^ 7 } {}
    ? == k 18 { ^ 8 } {}
    ^ 8
}

// Field k of the frame whose fields start at fr[base].
@ __frf TlRun r i base i k → i { ^ ( vec_at [i] . r fr + base k ) }

// Begin the walk of list li's statements [a, b), ending in tail ti.
@ __rcall inout TlRun r i li i a i b i ti → v {
    = . r calling T
    = . r li li
    = . r a a
    = . r b b
    = . r ti ti
}

// A term made: the walk's, or a part a frame waits for.
@ __rval inout TlRun r String x → v {
    ( vec_push [String] . r sv x )
    = . r calling F
}

@ __rpop inout TlRun r → String {
    ?? ( vec_pop [String] . r sv ) {
        T x → { ^ ( __aside r x ) }
        F → {}
    }
    ( panic `internal: a frame with no term of its own` )
    ^ ( string_new )
}

// A binding is put around the term of all that follows it, and so was each one after it: a
// term that is copied into each of the n around it is n² bytes. So of a long one the frame
// that takes it gets its head and its end, and between them, for the middle, `1 k 2` (the
// bytes 1 and 2, which no term has): middle k is in r.parts, and __whole puts them back. A
// frame only writes around a term, but for `.skip` (__seq) and the first few words of a
// `.letv` with its last `)` (__new_s, vec_with_cap), which are all there.
@ __aside inout TlRun r String x → String {
    : i n ( string_len x )
    ? < n 1024 { ^ x } {}
    : ( Slice u ) t ( string_bytes x )
    : i a ( __mark_free t 256 )
    : i z ( __mark_free t - n 16 )
    : String mid ( string_with_cap - z a )
    ( string_push_window mid t a - z a )
    : String o ( string_with_cap + a 48 )
    ( string_push_window o t 0 a )
    ( string_push_char o 1 )
    ( string_push_int o ( vec_len [String] . r parts ) )
    ( string_push_char o 2 )
    ( string_push_window o t z - n z )
    ( vec_push [String] . r parts mid )
    ^ o
}

// Place `at` of a term, or before the mark it is in.
@ __mark_free ( Slice u ) t i at → i {
    : ~ i k at
    ~ & > k 0 > k - at 24 {
        = k - k 1
        : i c ( slice_byte t k )
        ? == c 1 { ^ k } {}
        ? == c 2 { ^ at } {}
    }
    ^ at
}

// Term `x` with the middles in their places.
@ __whole TlRun r String x → String {
    ? == 0 ( vec_len [String] . r parts ) { ^ x } {}
    : String o ( string_new )
    // The texts being written, the innermost last: which (-1: `x`), and up to where.
    : ( Vec i ) in ( __vec1 -1 )
    : ( Vec i ) at ( __vec1 0 )
    ~ > ( vec_len [i] in ) 0 {
        : i d - ( vec_len [i] in ) 1
        : i k ( vec_at [i] in d )
        : ( Slice u ) t ? < k 0 ( string_bytes x ) ( string_bytes ( vec_at [String] . r parts k ) )
        : i n ( slice_len [u] t )
        : i a ( vec_at [i] at d )
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 1 { = z + z 1 }
        ( string_push_window o t a - z a )
        ? >= z n {
            : b _i ( vec_truncate [i] in d )
            : b _a ( vec_truncate [i] at d )
        } {
            : ~ i part 0
            = z + z 1
            ~ != ( slice_byte t z ) 2 { = part + * part 10 - ( slice_byte t z ) 48 = z + z 1 }
            ( vec_put [i] at d + z 1 )
            ( vec_push [i] in part )
            ( vec_push [i] at 0 )
        }
    }
    ^ o
}

// Statement k of list li, and its word j (__ls_word: past lim stops the run).
@ __rl TlRun r i li i k → i { ^ ( vec_at [i] ( vec_at [( Vec i )] . r lists li ) k ) }

@ __rlw TlMod m i p TlRun r i li i k i lim i j → s {
    ? >= k lim { ( panic `internal: a block the core IR does not close` ) } {}
    ^ ( __lw m p ( __rl r li k ) j )
}

// Has function `p` a line `drop <num>`, `num` the text of variable `k`'s number?
@ __dropped TlMod m i p i k s num → b {
    : ( Slice i ) ls ( __lines m p k )
    : ~ i q 0
    ~ < q ( slice_len [i] ls ) {
        : i l ( slice_at [i] ls q )
        ? & & >= ( __nw m p l ) 2 ( __eq ( __wd m p l 0 ) `drop` ) ( __eq ( __wd m p l 1 ) num ) { ^ T } {}
        = q + q 1
    }
    ^ F
}

// (AGORA-2252) Is variable `k` a name of the program's own, bound by `let y use
// vZ/f`, that owns nothing (no owning flag), for a field of type `ty` that owns:
// no number, no raw text, no slice, no closure, nothing with a destructor?
// (C.Elab's fieldNameB.)
@ __field_name TlMod m TlSt t i k s ty → b {
    : i p . t p
    ? | g_tl_vals == k ( __nil ) { ^ F } {}
    ? | != 1 ( __vkind m p k ) != 0 & ( __vflags_raw m p k ) 4096 { ^ F } {}
    ? | | ( __in . t views k ) ( __in . t slo k ) ( __in . t slp k ) { ^ F } {}
    ? | | ! ( __sw ty `%` ) ( __sw ty `%Slice__` ) ( __is_dtor m ty ) { ^ F } {}
    // (of a type with something to release: numbers are copied, __rhs)
    : i ti ( core_ty_index . m ir ty )
    ? < ti 0 { ^ F } {}
    ? ! ( __sw ( string_data . ( vec_at [CoreTy] . . m ir tys ti ) drops ) `1` ) { ^ F } {}
    ^ & & ( __eq ( __vtyd m p k `` ) ty ) ( __read_in_place m t k ) ( __undisturbed m p k )
}

// (AGORA-2252) The place `w` with each name in front of it, a borrow bound by
// `let r use …`, put back as what it names: `v3/b`, v3 a name for `v0/a`, is
// `v0/a/b`; and a payload, `let r payload v0 T 0`, as a place of what was
// matched, `v0/?T.0`. (C.Elab's canonP.)
@ __canon TlMod m i p s w → String {
    : ~ String c ( string_from w )
    : i nl ( __nl m p )
    : ~ i d 0
    ~ < d 16 {
        : i r ( __root_id ( string_data c ) )
        ? | < r 0 ! ( __vhas m p r ) { ^ c } {}
        ? | | != 1 ( __vkind m p r ) != 0 & ( __vflags_raw m p r ) 4096 ( __int_ty ( __vtyd m p r `` ) ) { ^ c } {}
        : ~ i at -1
        : ~ b pay F
        : ~ i l ( __next_line m p r 0 )
        ~ & < at 0 < l nl {
            : i lw ( __nw m p l )
            ? & & | == lw 4 == lw 6 ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) r {
                = pay & == lw 6 ( __eq ( __wd m p l 2 ) `payload` )
                ? & | pay & == lw 4 ( __eq ( __wd m p l 2 ) `use` ) >= ( __root_id ( __wd m p l 3 ) ) 0 { = at l } {}
            } {}
            = l ( __next_line m p r + l 1 )
        }
        ? < at 0 { ^ c } {}
        : i sl ( nurl_str_find ( string_data c ) `/` )
        : ~ String n ( string_from ( __wd m p at 3 ) )
        ? pay { = n ( __f3 `%/?%.%` ( string_data n ) ( __wd m p at 4 ) ( __wd m p at 5 ) ) } {}
        ? >= sl 0 { ( string_push_str n ( string_data ( __from ( string_data c ) sl ) ) ) } {}
        = c n
        = d + d 1
    }
    ^ c
}

// (AGORA-2256) The place that the term lends `w` from: `w` itself where it is
// read straight out of an owner (its whole path in one step, __path_read), and
// what the first name on the way is for where it is read through one: a name for
// `v0/a` lends `v0/a`, whatever is read through it. A name bound to a literal's
// temporary whole has taken it over, and is its owner. (C.Elab's loanP.)
@ __loan TlMod m i p s w → String {
    : ~ String c ( string_from w )
    : i nl ( __nl m p )
    : ~ i d 0
    ~ < d 16 {
        : i r ( __root_id ( string_data c ) )
        ? | < r 0 ! ( __vhas m p r ) { ^ c } {}
        ? | | != 1 ( __vkind m p r ) != 0 & ( __vflags_raw m p r ) 4096 ( __int_ty ( __vtyd m p r `` ) ) { ^ c } {}
        : ~ i at -1
        : ~ i l ( __next_line m p r 0 )
        ~ & < at 0 < l nl {
            : i lw ( __nw m p l )
            ? & & | == lw 4 == lw 6 ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) r {
                : b pay & == lw 6 ( __eq ( __wd m p l 2 ) `payload` )
                ? & | pay & == lw 4 ( __eq ( __wd m p l 2 ) `use` ) >= ( __root_id ( __wd m p l 3 ) ) 0 { = at l } {}
            } {}
            = l ( __next_line m p r + l 1 )
        }
        ? < at 0 { ^ c } {}
        : s op ( __wd m p at 3 )
        : i sl ( nurl_str_find ( string_data c ) `/` )
        : ~ String n ( string_from op )
        ? & & ( __vref op ) >= sl 0 == 2 ( __vkind m p ( __pint_from op 1 ) ) { ( string_push_str n ( string_data ( __from ( string_data c ) sl ) ) ) } {}
        = c n
        = d + d 1
    }
    ^ c
}

// Is variable `k` the temporary of a literal (`let k agg …`)?
@ __literal TlMod m i p i k → b {
    ? != 2 ( __vkind m p k ) { ^ F } {}
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & & ( __eq ( __wd m p l 0 ) `let` ) >= ( __nw m p l ) 3 ( __eq ( __wd m p l 2 ) `agg` ) == ( __nid ( __wd m p l 1 ) ) k { ^ T } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ F
}

// Is place `a` neither `b`, nor a part of it, nor one that holds it? (C.Elab's
// undisturbedB, sep.)
@ __sep s a s b → b { ^ & ! ( __above a b ) ! ( __above b a ) }

// Is place `a` the place `b`, or one that holds it? (C.Elab's aboveB.)
@ __above s a s b → b { ^ | ( __eq a b ) ( __sw b ( string_data ( __f1 `%/` a ) ) ) }

// (AGORA-2252) The places that `kr` is an element of: what the call that hands
// it back is given (`let kr call vec_at__T 2 v0/blocks v2`), or what a loop goes
// over; and the places those are elements of. (C.Elab's holdersB.)
@ __holders TlMod m i p i kr → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Vec i ) todo ( __vec1 kr )
    : i nl ( __nl m p )
    : ~ i h 0
    ~ & < h ( vec_len [i] todo ) < h 16 {
        : i r ( vec_at [i] todo h )
        : ~ i l ? ( __vhas m p r ) ( __next_line m p r 0 ) nl
        ~ < l nl {
            : i lw ( __nw m p l )
            : ~ i q lw
            ? & > lw 2 == ( __nid ( __wd m p l 1 ) ) r {
                ? & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `call` ) {
                    ? & == 1 ( __vkind m p r ) != 0 & ( __vflags_raw m p r ) 4096 {} { = q 5 }
                } {}
                ? & == lw 3 ( __eq ( __wd m p l 0 ) `foreach` ) { = q 2 } {}
            } {}
            ~ < q lw {
                ? >= ( __root_id ( __wd m p l q ) ) 0 {
                    : String c ( __canon m p ( __wd m p l q ) )
                    : i cr ( __root_id ( string_data c ) )
                    ? ! ( __in todo cr ) { ( vec_push [i] todo cr ) } {}
                    ( vec_push [String] out c )
                } {}
                = q + q 1
            }
            = l ( __next_line m p r + l 1 )
        }
        = h + h 1
    }
    ^ out
}

// Is place `c` one of `hs`, or under one; with `up`, or above one? (C.Elab's
// underB, meetsB.)
@ __meets ( Vec String ) hs s c b up → b {
    ~ h hs { ? | ( __above ( string_data h ) c ) & up ( __above c ( string_data h ) ) { ^ T } {} }
    ^ F
}

// (AGORA-2252) Is variable `k` a parameter that the model holds frozen: of a type
// with a destructor, or one that the function neither takes over nor says it
// changes (`.inp`, __mode: the summary's `thru` alone, or numbers stored through a
// name, are no change to it)? (C.Elab's frozenB.)
@ __frozen TlMod m i p i k → b {
    ? != ( __vkind m p k ) 0 { ^ F } {}
    ? ( __is_dtor m ( __vtyd m p k `` ) ) { ^ T } {}
    ^ & == 0 & ( __vflags m p k ) 6 == 0 ( string_len ( __summary_change m ( __name m p ) ( __param_pos m p k ) ) )
}

// (AGORA-2282) Does line `l` hand the variable that is its `q`-th word, a name for
// a place in another, to a function of the program that changes what it is handed?
// That one is marked (marks.nu) and changes it through a borrow, which A2 takes for
// a change of the name's whole root. (C.Elab's handsName.)
@ __hands_name TlMod m i p i l i q → b {
    : i nw ( __nw m p l )
    ? < nw 3 { ^ F } {}
    : s w0 ( __wd m p l 0 )
    : i ci ? & ( __eq w0 `let` ) ( __eq ( __wd m p l 2 ) `call` ) 3 ? & ( __eq w0 `eval` ) ( __eq ( __wd m p l 1 ) `call` ) 2 0
    ? | == ci 0 < q + ci 2 { ^ F } {}
    : s wk ( __wd m p l q )
    ? ! ( __vref wk ) { ^ F } {}
    : s cf ( __wd m p l ci )
    : i cfi ( __mget . m names cf )
    ? < cfi 0 { ^ F } {}
    : i aj - q + ci 2
    ? ! | ( __changed_by m cf aj ) != 0 & ( __vflags_raw m cfi aj ) 2 { ^ F } {}
    ^ ( __has ( string_data ( __canon m p wk ) ) `/` )
}

// (AGORA-2282) Is the name `k` for a field, or one for a place in it, handed so
// inside a loop or a branch begun after it was bound? After the call A2 knows the
// name's loan less well, in the struct and no longer in which field, and where the
// ways meet again it has to be what it was: such a name is read step by step
// (`__stepwise`), its loan of the whole struct from the start. (C.Elab's
// handedDeepB.)
@ __handed_deep TlMod m i p i k → b {
    : String kp ( __canon m p ( string_data ( __f1 `v%` ( string_data ( __ns k ) ) ) ) )
    : i nl ( __nl m p )
    : ~ b after F
    : ~ i d 0
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m p l )
        : s w0 ( __wd m p l 0 )
        ? ! after {
            ? & & & >= nw 3 ( __eq w0 `let` ) ( __eq ( __wd m p l 2 ) `use` ) == ( __nid ( __wd m p l 1 ) ) k { = after T } {}
        } {
            ? | | | | | ( __eq w0 `scope` ) ( __eq w0 `if` ) ( __eq w0 `loop` ) ( __eq w0 `match` ) ( __eq w0 `foreach` ) ( __eq w0 `defer` ) { = d + d 1 } {
                ? ( __eq w0 `end` ) { = d ? > d 0 - d 1 0 } {
                    ? > d 0 {
                        : ~ i q 1
                        ~ < q nw {
                            ? ( __hands_name m p l q ) { ? ( __above ( string_data kp ) ( string_data ( __canon m p ( __wd m p l q ) ) ) ) { ^ T } {} } {}
                            = q + q 1
                        }
                    } {}
                }
            }
        }
        = l + l 1
    }
    ^ F
}

// (AGORA-2282) The field that `__field_temp` has read last, `.field [..] y` in
// `pre`, read instead by `.fst` and `.snd`, a fresh variable a step but the first;
// the variable that holds it. (C.Elab's stepwise.)
@ __stepwise inout TlSt t Pre pre i x → i {
    ? != ( vec_len [i] . pre t ) 1 { ^ x } {}
    : String rv ( string_clone ( vec_at [String] . pre r 0 ) )
    : s r ( string_data rv )
    ? ! ( __sw r `.field [` ) { ^ x } {}
    : i z ( nurl_str_find r `] ` )
    : ~ String y ( __from r + z 2 )
    : ~ i cur x
    : ~ i k 8
    : ~ b first T
    ~ < k z {
        : b snd == ( nurl_str_get r k ) 116
        : String step ( __f1 ? snd `.snd %` `.fst %` ( string_data y ) )
        ? first { ( vec_set [String] . pre r 0 step ) = first F } {
            = cur ( __fresh t )
            ( __pre_add pre cur ( string_data step ) )
        }
        = y ( __ns cur )
        // (past `true, ` or `false, `)
        = k + k ? snd 6 7
    }
    ^ cur
}

// (AGORA-2252) After the name `k` for a field is bound, does nothing but what
// it names change in the struct that holds the field? Where the struct is the
// function's own, a loan in the term is of the field (__loan, AGORA-2256), and a
// change of a field apart from it ends nothing. Of anything else it is of the
// whole struct: a change of a sibling field would end the name, and a change
// through the name what views a sibling; and so it is where a function is handed
// the struct and changes it. nurlc follows the path and accepts such a program,
// so the function is assumed, not refused. A value given to the
// struct whole, or to the field itself, does end the name. Where the struct is an
// element, the same is asked of what holds it (`__holders`): a change of the Vec
// it is in ends the name, one of a field beside that Vec does in the term only.
// (C.Elab's undisturbedB.)
@ __undisturbed TlMod m i p i k → b {
    : i nl ( __nl m p )
    : String kp ( __canon m p ( string_data ( __f1 `v%` ( string_data ( __ns k ) ) ) ) )
    : i kr ( __root_id ( string_data kp ) )
    : ~ b after F
    : ~ b each F
    // (the places that change, and every place of the struct that is lent, each
    // with what the term lends it from)
    : ( Vec String ) changed ( vec_new [String] )
    : ( Vec String ) lent ( vec_new [String] )
    : ( Vec String ) changedl ( vec_new [String] )
    : ( Vec String ) lentl ( vec_new [String] )
    : ( Vec String ) hs ( __holders m p kr )
    : ( Vec i ) hr ( vec_new [i] )
    ~ h hs { ( vec_push [i] hr ( __root_id ( string_data h ) ) ) }
    // (is the struct a local that owns it, a literal's, or a parameter that is
    // changed or taken over: one whose fields the term lends one by one)
    : b has & >= kr 0 ( __vhas m p kr )
    : b owner & & & has == 0 ( vec_len [String] hs ) ! ( __frozen m p kr ) | | == 0 ( __vkind m p kr ) != 0 & ( __vflags_raw m p kr ) 4096 ( __literal m p kr )
    : String whole ( __f1 `v%` ( string_data ( __ns ? >= kr 0 kr 0 ) ) )
    : String kl ? ( __handed_deep m p k ) ( string_clone whole ) ( __loan m p ( string_data ( __f1 `v%` ( string_data ( __ns k ) ) ) ) )
    : ~ b apart F
    : ~ i l 0
    ~ < l nl {
        : i lw ( __nw m p l )
        : s w0 ( __wd m p l 0 )
        : b let ( __eq w0 `let` )
        ? & & == lw 3 ( __eq w0 `foreach` ) == ( __nid ( __wd m p l 1 ) ) kr { = each T } {}
        : b lends & let ! ( __nums_copy m ( __vtyd m p ( __nid ( __wd m p l 1 ) ) `` ) 8 )
        ? | after lends {
            : i ci ? & let & >= lw 4 ( __eq ( __wd m p l 2 ) `call` ) 3 ? & & ( __eq w0 `eval` ) >= lw 3 ( __eq ( __wd m p l 1 ) `call` ) 2 -1
            : b ind | & let & >= lw 4 ( __eq ( __wd m p l 2 ) `callind` ) & & ( __eq w0 `eval` ) >= lw 3 ( __eq ( __wd m p l 1 ) `callind` )
            : ~ i q ? let 2 1
            ~ < q lw {
                : s wk ( __wd m p l q )
                ? >= ( __root_id wk ) 0 {
                    : String c ( __canon m p wk )
                    : i cr ( __root_id ( string_data c ) )
                    : b own == cr kr
                    : String cl ? & own owner ( __loan m p wk ) ( string_new )
                    ? | own ( __in hr cr ) {
                        ? lends {
                            ? own { ( vec_push [String] lent ( string_clone c ) ) ( vec_push [String] lentl ( string_clone cl ) ) } { ? ! ( __meets hs ( string_data c ) T ) { = apart T } {} }
                        } {}
                        : ~ b chg & after ind
                        ? & & after >= ci 0 >= q + ci 2 {
                            : s cf ( __wd m p l ci )
                            : i aj - q + ci 2
                            : i cfi ( __mget . m names cf )
                            ? ( __changed_by m cf aj ) { = chg T } {}
                            ? >= cfi 0 { ? != 0 & ( __vflags m cfi aj ) 2 { = chg T } {} } {}
                        } {}
                        ? & after ! own {
                            ? & chg ! ( __meets hs ( string_data c ) F ) { ^ F } {}
                            ? & & == q 1 ( __eq w0 `assign` ) ! ( __meets hs ( string_data c ) T ) { ^ F } {}
                        } {}
                        ? & after own {
                            : b up ( __above ( string_data c ) ( string_data kp ) )
                            : b same ( __above ( string_data kp ) ( string_data c ) )
                            // (a name handed on: a change of the whole struct, in the term)
                            : String chl ? & chg ( __hands_name m p l q ) ( string_clone whole ) ( string_clone cl )
                            ? chg { ? | same & owner ( __sep ( string_data chl ) ( string_data kl ) ) { ( vec_push [String] changed ( string_clone c ) ) ( vec_push [String] changedl ( string_clone chl ) ) } { ^ F } } {}
                            ? & & & == q 1 ( __eq w0 `assign` ) ! up ! same { ^ F } {}
                        } {}
                    } {}
                } {}
                = q + q 1
            }
        } {}
        ? & & & == lw 4 let ( __eq ( __wd m p l 2 ) `use` ) == ( __nid ( __wd m p l 1 ) ) k { = after T } {}
        = l + l 1
    }
    ? > ( vec_len [String] changed ) 0 {
        // (a parameter the model holds frozen; and a change through the name
        // would end what is lent beside what holds it)
        ? | | apart each ( __frozen m p kr ) { ^ F } {}
    } {}
    : ~ i x 0
    ~ < x ( vec_len [String] changed ) {
        : s cx ( string_data ( vec_at [String] changed x ) )
        : ~ i y 0
        ~ < y ( vec_len [String] lent ) {
            : s ly ( string_data ( vec_at [String] lent y ) )
            ? & & ! ( __above cx ly ) ! ( __above ly cx )
            ! & owner ( __sep ( string_data ( vec_at [String] changedl x ) ) ( string_data ( vec_at [String] lentl y ) ) ) { ^ F } {}
            = y + y 1
        }
        = x + x 1
    }
    ^ T
}

// (AGORA-2252) Is every use of the borrow `k`, and of what binds it on or is
// matched out of it, a read or a change in place: taken apart, looped over, read
// by an operator, or an argument of a call that neither takes, keeps, stores nor
// replaces it? nurlc copies one that is handed back, put into a literal or given
// to an owner, and its core IR does not say so. (C.Elab's readInPlaceB.)
@ __read_in_place TlMod m TlSt t i k → b {
    : i p . t p
    : ( Vec i ) hold ( __vec1 k )
    : ~ i h 0
    ~ < h ( vec_len [i] hold ) {
        : i b ( vec_at [i] hold h )
        : String vb ( __f1 `v%` ( string_data ( __ns b ) ) )
        : String pb ( __f1 `v%/` ( string_data ( __ns b ) ) )
        : i nl ( __nl m p )
        : ~ i l ( __next_line m p b 0 )
        ~ < l nl {
            : i lw ( __nw m p l )
            : s w0 ( __wd m p l 0 )
            : s w2 ? > lw 2 ( __wd m p l 2 ) ``
            : ~ i q 1
            ~ < q lw {
                : s wk ( __wd m p l q )
                : b whole ( __eq wk ( string_data vb ) )
                ? | whole ( __sw wk ( string_data pb ) ) {
                    : ~ b ok F
                    ? & & == q 3 ( __eq w0 `let` ) | ( __eq w2 `use` ) ( __eq w2 `payload` ) {
                        : i y ( __nid ( __wd m p l 1 ) )
                        ? ( __nums_copy m ( __vtyd m p y `` ) 8 ) { = ok T } {
                            = ok == 0 & ( __vflags_raw m p y ) 4096
                            ? & & ok whole ! ( __in hold y ) { ( vec_push [i] hold y ) } {}
                        }
                    } {}
                    ? & & == q 1 whole ( __eq w0 `match` ) { = ok T } {}
                    ? & == q 2 ( __eq w0 `foreach` ) { = ok T } {}
                    ? & ! whole | & ( __eq w0 `eval` ) ( __eq ( __wd m p l 1 ) `scalar` ) & ( __eq w0 `let` ) ( __eq w2 `scalar` ) { = ok T } {}
                    ? & & ! whole == q 1 & ( __eq w0 `ret` ) ( __num_place m t wk ) { = ok T } {}
                    : i ci ? & & ( __eq w0 `let` ) >= lw 4 ( __eq w2 `call` ) 3 ? & & ( __eq w0 `eval` ) >= lw 3 ( __eq ( __wd m p l 1 ) `call` ) 2 -1
                    ? & >= ci 0 >= q + ci 2 {
                        : s cf ( __wd m p l ci )
                        : i aj - q + ci 2
                        : i cfi ( __mget . m names cf )
                        = ok ! | | | ( __sum_has_word m cf `sink` aj ) ( __sum_has_word m cf `keeps` aj ) ( __sum_has_word m cf `stores` aj ) ( __sum_has_word m cf `escapes` aj )
                        ? >= cfi 0 { ? != 0 & ( __vflags m cfi aj ) 6 { = ok F } {} } {}
                    } {}
                    ? ! ok { ^ F } {}
                } {}
                = q + q 1
            }
            = l ( __next_line m p b + l 1 )
        }
        = h + h 1
    }
    ^ T
}

// (AGORA-2250) Does temporary `k` hold what a call lends on every call: raw text
// (`string_data`'s, a `__borrowed` function's), or a value lent whole
// (`vec_at`'s element, __lends_whole)? Its drop releases nothing: what it views
// is held to its owner by the borrow. (C.Elab's lentTempB.)
@ __lent_temp TlMod m i p i k → b {
    : b text & ( __vhas m p k ) ( __eq ( __vtyd m p k `` ) `i8*` )
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & >= ( __nw m p l ) 3 ( __eq ( __wd m p l 0 ) `let` ) ( __is_id ( __wd m p l 1 ) k ) {
            ? ! & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 2 ) `call` ) { ^ F } {}
            : s f ( __wd m p l 3 )
            ^ | & text ( __borrowed m f ) ( __lends_whole m f )
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ F
}

// Does a line of function `p` behind line `r` have `name`, the text of a word that names
// variable `d`, for a word, or for a part of one between slashes? (By its text, as C.Elab's
// movedAt asks: `v02` is no `v2` here.)
@ __read_after TlMod m i p i r i d s name → b {
    : ( Slice i ) ls ( __lines m p d )
    : ~ i q ( slice_len [i] ls )
    ~ & > q 0 > ( slice_at [i] ls - q 1 ) r {
        = q - q 1
        : i l ( slice_at [i] ls q )
        : ~ i j 0
        ~ < j ( __nw m p l ) {
            ? ( __has_part ( __wd m p l j ) name ) { ^ T } {}
            = j + j 1
        }
    }
    ^ F
}

// Is `part` a part of word `w` between slashes?
@ __has_part s w s part → b {
    : ( Slice u ) t ( slice_of_str w )
    : ( Slice u ) a ( slice_of_str part )
    : i n ( slice_len [u] t )
    : i na ( slice_len [u] a )
    : ~ i x 0
    ~ <= x n {
        : ~ i z x
        ~ & < z n != ( slice_byte t z ) 47 { = z + z 1 }
        ? & & > na 0 == - z x na == 0 ( slice_bytes_cmp ( slice_window [u] t x na ) a ) { ^ T } {}
        = x + z 1
    }
    ^ F
}

// st_step: the walk r begins (list li, statements [a, b), tail ti): its
// term made, or its first statement's frame pushed and the part it waits
// for begun.
@ __st_step TlMod m inout TlSt t inout TlRun r → !b String {
    : i li . r li
    : i a . r a
    : i b . r b
    : i ti . r ti
    : ( Vec i ) ls ( vec_at [( Vec i )] . r lists li )
    ? >= a b {
        : String x ( string_clone ( vec_at [String] . r tails ti ) )
        ( __rval r x )
        ^ @ !b String { T T }
    } {}
    : i p . t p
    // the last statement that is not a `line` or a `drop`
    : ~ i e - b 1
    ~ >= e a {
        : s w0 ( __ls_word m p ls e b 0 )
        ? & ! ( __eq w0 `line` ) ! ( __eq w0 `drop` ) { break } {}
        = e - e 1
    }
    ? & >= e a ( __eq ( __ls_word m p ls e b 0 ) `ret` ) {
        // A list ending in `ret` leaves the function from inside every
        // binding made before it. The exit is put after them: ending their
        // scopes and then leaving is what leaving from inside them does,
        // and an exit at the end of a sequence is one a branch around it
        // may end elsewhere (`checkX`'s tail).
        : ( Vec i ) body ( vec_new [i] )
        : ~ i k a
        ~ < k e { ( vec_push [i] body ( vec_at [i] ls k ) ) = k + k 1 }
        ( vec_push [i] body - -1 ( vec_at [i] ls e ) )
        : i nb ( vec_len [i] body )
        ( vec_push [( Vec i )] . r lists body )
        ( vec_push [i] . r fr 3 )
        ( __rcall r - ( vec_len [( Vec i )] . r lists ) 1 0 nb 1 )
        ^ @ !b String { T T }
    } {}
    : i r0 ( vec_at [i] ls a )
    : s w ( __lw m p r0 0 )
    : s h1 ( __lws m p r0 1 )
    : s h2 ( __lws m p r0 2 )
    ? ( __eq w `drop` ) {
        // a temporary's statement ended: it is released here, which the
        // translation leaves to the end of its scope. That is the same only
        // if nothing reads it, or a view of it, afterwards (everything
        // after the drop in the function, not only the rest of its own
        // list: github#2242's review)
        ( __need m p r0 2 )
        : i k ( __pint h1 )
        : ~ String lt ( string_new )
        ? | ( __in . t slo k ) ( __in . t slp k ) { = lt \ ( __vlean m t k ) } { = lt \ ( __lean_ty m t ( __vtyd m p k `i64` ) ) }
        ? & ! ( __lent_temp m p k ) | ! ( __eq ( string_data lt ) `.int` ) & ( __vhas m p k ) ( __eq ( __vtyd m p k `` ) `i8*` ) {
            : ( Vec i ) dead ( __views_of m t k )
            ? < r0 0 { ^ @ !b String { F ( __u m p `a drop whose place in the body is unknown` ) } } {}
            ~ d dead { ? ( __read_after m p r0 d ( string_data ( __f1 `v%` ( string_data ( __ns d ) ) ) ) ) { ^ @ !b String { F ( __u m p `a temporary, or a view of it, read after its drop` ) } } {} }
        } {}
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    ? ( __eq w `line` ) {
        // (its WRAP, on top, binds nothing: a `line` draws no temporary,
        // and the walk after it binds every one that walk draws)
        : b _w ( vec_truncate [i] . r fr - ( vec_len [i] . r fr ) 3 )
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    ? ( __eq w `scope` ) {
        : i j ( __block_of m p ls + a 1 b )
        ( vec_push [i] . r fr li ) ( vec_push [i] . r fr j ) ( vec_push [i] . r fr b ) ( vec_push [i] . r fr ti ) ( vec_push [i] . r fr 4 )
        ( __rcall r li + a 1 j 1 )
        ^ @ !b String { T T }
    } {}
    ? ( __eq w `loop` ) {
        // `loop <condition> loopcond op <body> end`: a block around A2's
        // `loop`, whose body runs the condition and leaves the block
        // (`exit 0`) when it is false; `break` leaves it too, and a `ret`
        // leaves it and every block around it.
        : ~ i depth 0
        : ~ i j + a 1
        ~ < j b {
            : s ww ( __ls_word m p ls j b 0 )
            ? & == depth 0 ( __eq ww `loopcond` ) { break } {}
            ? ( __opener ww ) { = depth + depth 1 } { ? ( __eq ww `end` ) { = depth - depth 1 } {} }
            = j + j 1
        }
        // (its operand, read again once the body is made: the run stops
        // here if the loop has none)
        : s _c ( __ls_word m p ls j b 1 )
        : i k ( __block_of m p ls + j 1 b )
        // (the body is a block of its own: `continue` leaves it, `exit 0`,
        // and `break` leaves it and the loop's, `exit 1`, past the blocks
        // open inside the body, `lds`)
        = . t depth + . t depth 2
        ( vec_push [i] . t lds . t depth )
        ( vec_push [b] . t lbr F )
        ( vec_push [i] . r fr li ) ( vec_push [i] . r fr a ) ( vec_push [i] . r fr j ) ( vec_push [i] . r fr k ) ( vec_push [i] . r fr b ) ( vec_push [i] . r fr ti ) ( vec_push [i] . r fr 5 )
        ( __rcall r li + j 1 k 1 )
        ^ @ !b String { T T }
    } {}
    ? ( __eq w `foreach` ) {
        // `foreach x v … end` over a Vec: the loop holds a borrow of the
        // container for its whole run (a view of it), and lends each
        // element through it (`sat`); an index counts up, stepped before
        // the body so `continue` keeps it; the blocks as `loop`'s (the
        // value layer has no read of a view's element, so no such loop)
        ? g_tl_vals { ^ @ !b String { F ( __u m p `foreach (values)` ) } } {}
        : i k ( __block_of m p ls + a 1 b )
        ( __need m p r0 3 )
        : s xs h2
        : i xid ? ( __isdig_from xs 1 ) ( __pint_from xs 1 ) -1
        // (AGORA-1187: or a slice literal's buffer, __slice_lits)
        : b slit & >= xid 0 ( __in . t slo xid )
        ? & & ! slit ! & >= xid 0 ( __in . t slp xid ) ! ( __sw ( __vtyd m p xid `` ) `%Vec__` ) { ^ @ !b String { F ( __u m p ( string_data ( __f1 `foreach over %` xs ) ) ) } } {}
        : ~ String lt ( string_new )
        : b spar & >= xid 0 ( __in . t slp xid )
        ? | slit spar { = lt \ ( __vlean m t xid ) } { = lt \ ( __lean_ty m t ( __vty m p xid ) ) }
        ? & ! spar ( __has ( string_data lt ) `(.slice` ) { ^ @ !b String { F ( __u m p `foreach over a Vec of views` ) } } {}
        : i v \ ( __pvar m t xs )
        : i x ( __var t ( __pint h1 ) )
        : i ix ( __fresh t )
        : i wv ( __fresh t )
        = . t depth + . t depth 2
        ( vec_push [i] . t lds . t depth )
        ( vec_push [b] . t lbr F )
        // (AGORA-1009) a loop that changes its element: each one handed
        // over by `withElem` (FEW, __we_ok), an owner of the body's, not an
        // element read through the loop's view (t.elems)
        : b we ( __we_ok m t ls a k xid ( __pint h1 ) )
        ? we { ( vec_push [i] . t we ( __pint h1 ) ) } { ( vec_push [i] . t elems x ) }
        // (AGORA-2136: a number of a buffer that something writes through a
        // slice, which the term does not show: any number)
        ? & & ! we | ( __eq ( string_data lt ) `(.vec .int)` ) ( __eq ( string_data lt ) `(.slice .int)` ) . m nwr { ( vec_push [i] . t anyx x ) } {}
        // (AGORA-1060: FEW's `wv` is the container's id where the body
        // consumes its element, -1 else: the loop takes the container over)
        : ~ i cw wv
        ? we { ? ( __elem_consumed m t ls a k ( __pint h1 ) 16 ) { = cw xid } { = cw -1 } } {}
        ( vec_push [i] . r fr li ) ( vec_push [i] . r fr k ) ( vec_push [i] . r fr b ) ( vec_push [i] . r fr ti ) ( vec_push [i] . r fr x ) ( vec_push [i] . r fr ix ) ( vec_push [i] . r fr cw ) ( vec_push [i] . r fr v ) ( vec_push [i] . r fr ? we 17 7 )
        ( __rcall r li + a 1 k 1 )
        ^ @ !b String { T T }
    } {}
    ? | ( __eq w `break` ) ( __eq w `continue` ) {
        // (the blocks open inside the innermost loop's body, then the
        // body's own, and for `break` the loop's)
        : i nl ( vec_len [i] . t lds )
        ? == nl 0 { ^ @ !b String { F ( __u m p `a break or continue outside a loop` ) } } {}
        : i ld ( vec_at [i] . t lds - nl 1 )
        ? < . t depth ld { ^ @ !b String { F ( __u m p `a break or continue outside its loop's body` ) } } {}
        ? ( __eq w `break` ) { ( vec_put [b] . t lbr - nl 1 T ) } {}
        : String ex ( __f1 `(.exit %)` ( string_data ( __ns + - . t depth ld ? ( __eq w `break` ) 1 0 ) ) )
        ( vec_push [String] . r sv ex )
        ( vec_push [i] . r fr 2 )
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    ? ( __eq w `match` ) {
        // an option's match: `isl` is 1 for its first variant, None (`F`)
        // (each arm's first pattern, its lines from arm_a to arm_b)
        : ( Vec String ) arms ( vec_new [String] )
        : ( Vec i ) arm_a ( vec_new [i] )
        : ( Vec i ) arm_b ( vec_new [i] )
        // (AGORA-1339) each arm's line (`arm_l`), its patterns, `arm_n` of
        // them from its word 1 (an or-pattern's several), and nurlc's mark
        // after them: 0 none, 1 ` =` (a literal in the payload decides the
        // arm too), 2 ` ?` (a guard does). C.Elab's armPats
        : ( Vec i ) arm_l ( vec_new [i] )
        : ( Vec i ) arm_n ( vec_new [i] )
        : ( Vec i ) arm_m ( vec_new [i] )
        // (every arm one pattern, unmarked: C.Elab's simpleArms)
        : ~ b simple T
        : ~ i j + a 1
        ~ & < j b ( __eq ( __ls_word m p ls j b 0 ) `arm` ) {
            : i k ( __block_of m p ls + j 1 b )
            : i lw ( __lnw m p ( vec_at [i] ls j ) )
            : s lst ( __ls_word m p ls j b - lw 1 )
            : i mk ? & > lw 1 ( __eq lst `?` ) 2 ? & > lw 1 ( __eq lst `=` ) 1 0
            : i np - - lw 1 ? > mk 0 1 0
            ? < np 1 { ^ @ !b String { F ( __u m p `a match arm with no pattern` ) } } {}
            ? | > np 1 > mk 0 { = simple F } {}
            ( vec_push [i] arm_l j )
            ( vec_push [i] arm_n np )
            ( vec_push [i] arm_m mk )
            ( vec_push [String] arms ( string_from ( __ls_word m p ls j b 1 ) ) )
            ( vec_push [i] arm_a + j 1 )
            ( vec_push [i] arm_b k )
            = j k
        }
        : i na ( vec_len [String] arms )
        // (AGORA-1187) a match whose one arm is `_`: that arm's block,
        // whatever the value, which no test reads (C.Elab's goMat)
        ? & & == na 1 simple ( __eq ( string_data ( vec_at [String] arms 0 ) ) `_` ) {
            ( vec_push [i] . r fr li ) ( vec_push [i] . r fr j ) ( vec_push [i] . r fr b ) ( vec_push [i] . r fr ti ) ( vec_push [i] . r fr 4 )
            ( __rcall r li ( vec_at [i] arm_a 0 ) ( vec_at [i] arm_b 0 ) 1 )
            ^ @ !b String { T T }
        } {}
        // (AGORA-1187) a data enum's match: a test of the tag down the chain
        // of its sums (`__dmatch`, frame 18)
        : i mcv ? ( __vref h1 ) ( __pint_from h1 1 ) -1
        : i mdk0 ? >= mcv 0 ( __denum m ( __vtyd m p mcv `` ) ) -1
        // (AGORA-1187) or an enum of variants that carry nothing, a number
        // (its tag, `__scalar_enum`): its arms nest in a chain of choices
        // the translation does not tell apart (`.ite .any`), marked by a
        // negative `mv` in the frame
        : i msk ? & < mdk0 0 >= mcv 0 ( __plain_enum m ( __vtyd m p mcv `` ) ) -1
        : i mdk ? >= mdk0 0 mdk0 msk
        // (a number's or an option's arms are one pattern each, nothing
        // more deciding them)
        ? & < mdk 0 ! simple { ^ @ !b String { F ( __u m p `a match arm with a guard, a literal pattern or more than one pattern, on a value not an enum's` ) } } {}
        // (AGORA-1187) or a number, a variable's or one computed (`c`),
        // matched against integer literals, each arm's distinct, then `_`:
        // its arms nest in the same chain of choices, each literal's in
        // order, the default the last (C.Elab's goImatch)
        : b inum | ( __eq h1 `c` ) & >= mcv 0 ( __int_ty ( __vtyd m p mcv `` ) )
        : b imat & & & < mdk 0 inum ( __nodup arms ) ( __int_arms arms )
        : b scal | >= msk 0 imat
        ? | >= mdk 0 imat {
            : i nv ? imat na ( __dv_n m mdk )
            : ~ i q 0
            : ~ i da -1
            // (each arm's patterns as variants, from `pv_o`: -1 for `_`)
            : ( Vec i ) pv ( vec_new [i] )
            : ( Vec i ) pv_o ( vec_new [i] )
            ? ! imat {
                // (AGORA-1339) `_` alone, unmarked, and only in the last
                // arm; every other pattern a variant's name (C.Elab's
                // armsOK, dfltOf)
                = q 0
                ~ < q na {
                    : i al ( vec_at [i] arm_l q )
                    : i np ( vec_at [i] arm_n q )
                    ( vec_push [i] pv_o ( vec_len [i] pv ) )
                    : ~ b und F
                    : ~ i z 0
                    ~ < z np {
                        : s an ( __ls_word m p ls al b + z 1 )
                        ? ( __eq an `_` ) { = und T ( vec_push [i] pv -1 ) } {
                            : i vx ( __dv_ix m mdk an )
                            ? < vx 0 { ^ @ !b String { F ( __u m p ( string_data ( __f1 `a match arm % of no variant` an ) ) ) } } {}
                            ( vec_push [i] pv vx )
                        }
                        = z + z 1
                    }
                    ? & und | | != q - na 1 != np 1 > ( vec_at [i] arm_m q ) 0 { ^ @ !b String { F ( __u m p `a match arm after its _ arm` ) } } {}
                    ? und { = da q } {}
                    // (a data enum's or-pattern body is walked for each
                    // variant it names, under that variant's test: one
                    // holding a match would walk the arms inside it as many
                    // times over, level by level. C.Elab's goDmatch)
                    ? & >= mdk0 0 > np 1 {
                        : ~ i zl ( vec_at [i] arm_a q )
                        ~ < zl ( vec_at [i] arm_b q ) { ? ( __eq ( __ls_word m p ls zl b 0 ) `match` ) { ^ @ !b String { F ( __u m p `a match arm of several variants holding a match` ) } } {} = zl + zl 1 }
                    } {}
                    = q + q 1
                }
            } {}
            // each variant's arms in order (C.Elab's candsOf): an arm a
            // pattern of which names it, up to the first nothing more
            // decides; its arm's index, and whether more decides it (a
            // guarded arm's: 2 + the core line of its guard's `if`, which
            // the walk takes as a `scope`, `__guard_if`)
            : ~ ( Vec i ) cv ( vec_new [i] )
            : ~ ( Vec i ) cx ( vec_new [i] )
            : ~ ( Vec i ) cm ( vec_new [i] )
            : ~ b missing F
            : ~ i places 0
            // (each arm's first variant that may run it, -1 for none, and
            // its mark)
            : ( Vec i ) rx ( vec_new [i] )
            : ( Vec i ) gmx ( vec_new [i] )
            = q 0
            ~ < q na { ( vec_push [i] rx -1 ) ( vec_push [i] gmx 0 ) = q + q 1 }
            = q 0
            ~ < q nv {
                : ~ b closed F
                : ~ i x 0
                ~ & < x na ! closed {
                    : ~ b names F
                    ? imat { = names == x q } {
                        : i o ( vec_at [i] pv_o x )
                        : ~ i z 0
                        ~ < z ( vec_at [i] arm_n x ) {
                            ? == ( vec_at [i] pv + o z ) q { = names T } {}
                            = z + z 1
                        }
                    }
                    ? names {
                        : i mk ( vec_at [i] arm_m x )
                        : ~ i gm 1
                        ? == mk 2 {
                            : i gi ( __guard_if m p ls ( vec_at [i] arm_a x ) ( vec_at [i] arm_b x ) )
                            ? < gi 0 { ^ @ !b String { F ( __u m p `a match arm whose guard does more than read` ) } } {}
                            // (its core line: a list the walk copies, a
                            // list ending in `ret`, numbers its statements
                            // again from 0, and keeps their lines)
                            = gm + 2 ( vec_at [i] ls gi )
                        } {}
                        ( vec_push [i] cv q ) ( vec_push [i] cx x ) ( vec_push [i] cm ? == mk 0 0 gm )
                        ? < ( vec_at [i] rx x ) 0 { ( vec_put [i] rx x q ) ( vec_put [i] gmx x ? == mk 0 0 gm ) } {}
                        ? == mk 0 { = closed T } {}
                    } {}
                    = x + x 1
                }
                // (where they may all fail, the default runs there: walked
                // again at each such place, its variant -2 - q, whose
                // payload it reads none of)
                ? ! closed {
                    = missing T
                    = places + places 1
                    ( vec_push [i] cv - -2 q ) ( vec_push [i] cx da ) ( vec_push [i] cm 0 )
                } {}
                = q + q 1
            }
            ? & missing < da 0 { ^ @ !b String { F ( __u m p `a match with no arm for a variant` ) } } {}
            // (…where it runs in one place, or holds no match of its own:
            // a default holding one, walked at each of several places,
            // would walk the defaults inside it as many times over, level
            // by level. There it runs once, after the chain, which each
            // variant whose arms may all fail leaves to it (AGORA-1346):
            // C.Elab's dfltInPlace)
            : ~ b inpl T
            // (AGORA-1339) an enum of numbers: the model does not track the
            // tag, so the match is a choice among the arms some variant may
            // run, each walked once in arm order, then the default, once,
            // where a variant's arms may all fail (C.Elab's goPmatch,
            // reachArms)
            : b punion & >= msk 0 ! imat
            ? punion {
                : ( Vec i ) cv2 ( vec_new [i] )
                : ( Vec i ) cx2 ( vec_new [i] )
                : ( Vec i ) cm2 ( vec_new [i] )
                = q 0
                ~ < q na {
                    ? >= ( vec_at [i] rx q ) 0 { ( vec_push [i] cv2 ( vec_at [i] rx q ) ) ( vec_push [i] cx2 q ) ( vec_push [i] cm2 ( vec_at [i] gmx q ) ) } {}
                    = q + q 1
                }
                ? missing { ( vec_push [i] cv2 -1 ) ( vec_push [i] cx2 da ) ( vec_push [i] cm2 0 ) } {}
                = cv cv2 = cx cx2 = cm cm2
            } {}
            ? & & ! punion > places 1 >= da 0 {
                : ~ i z ( vec_at [i] arm_a da )
                ~ < z ( vec_at [i] arm_b da ) { ? ( __eq ( __ls_word m p ls z b 0 ) `match` ) { = inpl F } {} = z + z 1 }
            } {}
            ? ! inpl {
                : ( Vec i ) cv2 ( vec_new [i] )
                : ( Vec i ) cx2 ( vec_new [i] )
                : ( Vec i ) cm2 ( vec_new [i] )
                = q 0
                ~ < q ( vec_len [i] cv ) {
                    ? >= ( vec_at [i] cv q ) 0 { ( vec_push [i] cv2 ( vec_at [i] cv q ) ) ( vec_push [i] cx2 ( vec_at [i] cx q ) ) ( vec_push [i] cm2 ( vec_at [i] cm q ) ) } {}
                    = q + q 1
                }
                ( vec_push [i] cv2 -1 ) ( vec_push [i] cx2 da ) ( vec_push [i] cm2 0 )
                = cv cv2 = cx cx2 = cm cm2
            } {}
            ( __need m p r0 2 )
            // (a computed number names no variable: the chain reads none)
            : ~ i mv 0
            ? ! ( __eq h1 `c` ) { = mv \ ( __pvar m t h1 ) } {}
            // the chain's variables v1 … v(n-2), -2 where the default runs
            // after the chain (-1 for none), the count of arms walked, then
            // each (variant, its arm's lines)
            : ( Vec i ) ent ( vec_new [i] )
            ( vec_push [i] ent mcv )
            = q 1
            ~ < q - nv 1 { ( vec_push [i] ent ( __fresh t ) ) = q + q 1 }
            ( vec_push [i] ent ? & missing ! inpl -2 -1 )
            ( vec_push [i] ent 0 )
            : i no ( vec_len [i] cv )
            = q 0
            ~ < q no {
                : i ai ( vec_at [i] cx q )
                ( vec_push [i] ent ( vec_at [i] cv q ) ) ( vec_push [i] ent ( vec_at [i] arm_a ai ) ) ( vec_push [i] ent ( vec_at [i] arm_b ai ) )
                = q + q 1
            }
            ( vec_put [i] ent nv no )
            // (past the arms: the variant whose arm is being walked, the
            // first's here, -1 for the default; a payload is read only in
            // its own variant's arm)
            ( vec_push [i] ent ? > no 0 ( vec_at [i] ent + nv 1 ) -1 )
            // (AGORA-1339) then each walked arm's mark (`cm`; the default's
            // 0), and last the core line of the guard's `if` of the arm
            // being walked, -1 for none
            = q 0
            ~ < q no { ( vec_push [i] ent ( vec_at [i] cm q ) ) = q + q 1 }
            ( vec_push [i] ent ? & > no 0 >= ( vec_at [i] cm 0 ) 2 - ( vec_at [i] cm 0 ) 2 -1 )
            : i ea ( vec_at [i] ent + nv 2 )
            : i eb ( vec_at [i] ent + nv 3 )
            ( vec_push [( Vec i )] . t mch ent )
            : i ei - ( vec_len [( Vec i )] . t mch ) 1
            ( vec_push [i] . r fr li ) ( vec_push [i] . r fr j ) ( vec_push [i] . r fr b ) ( vec_push [i] . r fr ti )
            ( vec_push [i] . r fr ei ) ( vec_push [i] . r fr 0 ) ( vec_push [i] . r fr nv ) ( vec_push [i] . r fr ? scal - -1 mv mv ) ( vec_push [i] . r fr 18 )
            // (AGORA-1346) a default run after the chain: the chain in a
            // block, in a block around it and the default, so the arms are
            // two blocks in, the default one (the first walked, where no
            // variant has an arm of its own)
            // Each arm that ends leaves both (its tail `exit 1`, on top of
            // the tails while the arms are walked; one ending in `ret` has
            // none), the default the inner one only.
            : ~ i ti0 1
            ? & missing ! inpl {
                = . t depth + . t depth ? == no 1 1 2
                ( vec_push [String] . r tails ( string_from `(.exit 1)` ) )
                ? > no 1 { = ti0 - ( vec_len [String] . r tails ) 1 } {}
            } {}
            ( __rcall r li ea eb ti0 )
            ^ @ !b String { T T }
        } {}
        // (AGORA-1187) an option's or a result's match whose second arm is
        // `_`: the arm of the variant the first does not name, which binds
        // no payload (C.Elab's goOmatch)
        ? & & == na 2 simple ( __eq ( string_data ( vec_at [String] arms 1 ) ) `_` ) {
            : s a0 ( string_data ( vec_at [String] arms 0 ) )
            ? ( __eq a0 `T` ) { ( vec_put [String] arms 1 ( string_from `F` ) ) } {
                ? ( __eq a0 `F` ) { ( vec_put [String] arms 1 ( string_from `T` ) ) } {}
            }
        } {}
        ? | != na 2 | ! ( __sin arms `T` ) ! ( __sin arms `F` ) {
            // `sorted(arms)`, as Python prints a list of strings
            : ( Vec String ) srt ( vec_new [String] )
            : ~ i q 0
            ~ < q na {
                : s an ( string_data ( vec_at [String] arms q ) )
                : ~ i z ( vec_len [String] srt )
                ( vec_push [String] srt ( string_from an ) )
                ~ & > z 0 > ( nurl_str_cmp ( string_data ( vec_at [String] srt - z 1 ) ) an ) 0 {
                    ( vec_put [String] srt z ( string_clone ( vec_at [String] srt - z 1 ) ) )
                    = z - z 1
                }
                ( vec_put [String] srt z ( string_from an ) )
                = q + q 1
            }
            : String lst ( string_from `[` )
            = q 0
            ~ < q na {
                ? > q 0 { ( string_push_str lst `, ` ) } {}
                ( string_push_str lst `'` )
                ( string_push_str lst ( string_data ( vec_at [String] srt q ) ) )
                ( string_push_str lst `'` )
                = q + q 1
            }
            ( string_push_str lst `]` )
            ^ @ !b String { F ( __u m p ( string_data ( __f1 `match arms %` ( string_data lst ) ) ) ) }
        } {}
        : ~ i iT 0
        ? ! ( __eq ( string_data ( vec_at [String] arms 0 ) ) `T` ) { = iT 1 } {}
        : i iF - 1 iT
        ( __need m p r0 2 )
        : i mv \ ( __pvar m t h1 )
        ( vec_push [i] . r fr li ) ( vec_push [i] . r fr j ) ( vec_push [i] . r fr b ) ( vec_push [i] . r fr ti ) ( vec_push [i] . r fr mv )
        ( vec_push [i] . r fr ( vec_at [i] arm_a iT ) ) ( vec_push [i] . r fr ( vec_at [i] arm_b iT ) ) ( vec_push [i] . r fr 10 )
        ( __rcall r li ( vec_at [i] arm_a iF ) ( vec_at [i] arm_b iF ) 1 )
        ^ @ !b String { T T }
    } {}
    ? ( __eq w `if` ) {
        : i j ( __block_of m p ls + a 1 b )
        // (AGORA-1339) the guard's `if` of the arm being walked of the
        // innermost match (`__guard_if`), by its core line: its arm a block
        // of its own, as a `scope` is (C.Elab's guardBody)
        : i nmc ( vec_len [( Vec i )] . t mch )
        ? > nmc 0 {
            : ( Vec i ) gch ( vec_at [( Vec i )] . t mch - nmc 1 )
            ? == ( vec_at [i] gch - ( vec_len [i] gch ) 1 ) ( vec_at [i] ls a ) {
                : ~ i je j
                ? ( __eq ( __ls_word m p ls j b 0 ) `else` ) { = je ( __block_of m p ls + j 1 b ) } {}
                ( vec_push [i] . r fr li ) ( vec_push [i] . r fr je ) ( vec_push [i] . r fr b ) ( vec_push [i] . r fr ti ) ( vec_push [i] . r fr 4 )
                ( __rcall r li + a 1 j 1 )
                ^ @ !b String { T T }
            } {}
        } {}
        : ~ i k j
        : ~ i bb j
        : ~ i ba j
        ? ( __eq ( __ls_word m p ls j b 0 ) `else` ) {
            = ba + j 1
            = k ( __block_of m p ls + j 1 b )
            = bb k
        } {}
        ( __need m p r0 2 )
        // (a literal condition, `if T` / `if F`: the code branches on it
        // alone, and so does A2 on `.lit`, AGORA-1196; C.Elab reads it so)
        : ~ String c ( string_new )
        // (AGORA-1187: a number field, read through the pairs into a
        // temporary bound around the `if`, its bindings opened before it
        // and closed after it: C.Elab's goIte, operandP)
        : Pre ipre ( __pre_new )
        ? ( __eq h1 `T` ) { = c ( string_from `(.lit 1)` ) } {
            ? ( __eq h1 `F` ) { = c ( string_from `(.lit 0)` ) } { = c \ ( __operand m t h1 T ipre ) }
        }
        : String opn ( string_new )
        : String cls ( string_new )
        : ~ i pk 0
        ~ < pk ( vec_len [i] . ipre t ) {
            ( string_push_str opn ( string_data ( __f2 `(.letv % (%) ` ( string_data ( __ns ( vec_at [i] . ipre t pk ) ) ) ( string_data ( vec_at [String] . ipre r pk ) ) ) ) )
            ( string_push_char cls 41 )
            = pk + pk 1
        }
        ( vec_push [String] . r sv opn )
        ( vec_push [String] . r sv cls )
        ( vec_push [String] . r sv c )
        ( vec_push [i] . r fr li ) ( vec_push [i] . r fr ba ) ( vec_push [i] . r fr bb ) ( vec_push [i] . r fr k ) ( vec_push [i] . r fr b ) ( vec_push [i] . r fr ti ) ( vec_push [i] . r fr 8 )
        ( __rcall r li + a 1 j 1 )
        ^ @ !b String { T T }
    } {}
    ? | ( __eq w `ret` ) ( __eq w `retnx` ) {
        // (`retnx`: the result set, its exit placed after the list, above)
        ( __need m p r0 2 )
        : String rs ( __ns . t rslot )
        : ~ String asg ( string_new )
        : ~ b int_ F
        // (AGORA-1573: a number read out of a slice)
        : ~ String nr ? g_tl_vals ( string_new ) ( __slice_num_rhs t h1 )
        // (AGORA-1639: or a share of a global set at start)
        ? == ( string_len nr ) 0 { = nr ( __glob_rhs m t h1 ) } {}
        ? & & ! ( __eq h1 `c` ) ! ( __eq h1 `-` ) == 0 ( string_len nr ) { = int_ \ ( __is_int m t h1 ) } {}
        ? > ( string_len nr ) 0 { = asg ( __f2 `(.assign % (%))` ( string_data rs ) ( string_data nr ) ) } {
            ? & ( __eq h1 `c` ) ( __eq ( string_data . t res_ty ) `(.slice .int)` ) {
                // AGORA-980: a literal handed back as a view is a static
                // block's text (`Rhs.slit`); AGORA-1117: its bytes, which a
                // values IR carries (`[]` when it has none)
                : String lb ( __vbytes m p ? < r0 0 - -1 r0 r0 F )
                = asg ( __f2 `(.assign % (.slit %))` ( string_data rs ) ? == 0 ( string_len lb ) `[]` ( string_data lb ) )
            } {
                : ~ b cp F
                ? & ( __eq h1 `c` ) ( __ret_text m t ) {
                    // (AGORA-2170) a literal, where the other answers are the
                    // function's own: text that no one releases, a fresh buffer
                    // to the caller, who would release it
                    ? g_tl_vals { ^ @ !b String { F ( __u m p `a text copied where it is handed back (values)` ) } } {}
                    : i x ( __fresh t )
                    = asg ( __new_s m t x `.new .int` ( string_data ( __f2 `(.assign % (.var %))` ( string_data rs ) ( string_data ( __ns x ) ) ) ) )
                    = cp T
                } {}
                : i oh ? ( __vref h1 ) ( __own_hand m t ( __pint_from h1 1 ) ) -1
                ? >= oh 0 {
                    = asg \ ( __own_hand_st m t ( __pint_from h1 1 ) oh . t rslot )
                    = cp T
                } {}
                ? & & ! cp ( __vref h1 ) ( __ret_copied m t ( __pint_from h1 1 ) ) {
                    // (AGORA-1669) a view of text, where the function hands
                    // back text of its own: nurlc's copy, a fresh buffer
                    : i hk ( __pint_from h1 1 )
                    : String nty ( __nums_copied m t hk )
                    ? > ( string_len nty ) 0 {
                        // (AGORA-1644) …and a struct of numbers: numbers of its
                        // own, after a read of the value
                        : Pre npre ( __pre_new )
                        ( __pre_add npre ( __fresh t ) ( string_data ( __f1 `.fst %` ( string_data ( __ns ( __var t hk ) ) ) ) ) )
                        : i nx \ ( __any_nums m t ( string_data nty ) npre )
                        = asg ( __wrap npre ( string_data ( __f2 `(.assign % (.var %))` ( string_data rs ) ( string_data ( __ns nx ) ) ) ) )
                        = cp T
                    } {
                        ? g_tl_vals { ^ @ !b String { F ( __u m p `a text copied where it is handed back (values)` ) } } {}
                        : i x ( __fresh t )
                        : i tt ( __fresh t )
                        : Pre cpre ( __pre_new )
                        : String e \ ( __read m t `ret` h1 cpre )
                        = asg ( __new_s m t x `.new .int` ( string_data ( __f2 `(.assign % (.var %))` ( string_data rs ) ( string_data ( __ns x ) ) ) ) )
                        = asg ( __wrap cpre ( string_data ( __f3 `(.letv % (.expr %) %)` ( string_data ( __ns tt ) ) ( string_data e ) ( string_data asg ) ) ) )
                        = cp T
                    }
                } {}
                // (AGORA-2244) a part of what a call lent, as the function's own:
                // nurlc copied it, and its core IR does not say so
                ? & & & ! cp ! int_ . t res_own & ( __vref h1 ) ( __part_lent m t ( __pint_from h1 1 ) ) {
                    ^ @ !b String { F ( __u m p `a payload of an option a call lent, handed on as the function's own` ) }
                } {}
                ? cp {} { ? & & ! ( __eq h1 `-` ) ! ( __eq h1 `c` ) ! int_ {
                        : i v \ ( __pvar m t h1 )
                        = asg ( __f2 `(.assign % (.var %))` ( string_data rs ) ( string_data ( __ns v ) ) )
                        // (AGORA-1286) a fresh answer goes into the owner cell, and
                        // the result lends its payload; a parameter's is lent as it is
                        ? & & . t dcell ! ( __dc_lent m p . t np ( __pint_from h1 1 ) ) ! ( __dc_pass_var m p ( __pint_from h1 1 ) ) {
                            ? ! ( __dc_fresh m p . t np ( __pint_from h1 1 ) ) {
                                ^ @ !b String { F ( __u m p `an answer per call neither fresh nor a parameter's` ) }
                            } {}
                            : String cs ( __ns . t np )
                            // (AGORA-1625: a slice's, through a view of the buffer)
                            ? ( __dc_slice m p ( __name m p ) ) {
                                : String gs ( __ns ( __fresh t ) )
                                = asg ( __f4 `(.letv % (.getr %) (.assign % (.view %)))` ( string_data gs ) ( string_data cs ) ( string_data rs ) ( string_data gs ) )
                                = asg ( __f3 `(.seq (.assign % (.inr .int %)) %)` ( string_data cs ) ( string_data ( __ns v ) ) ( string_data asg ) )
                            } {
                                = asg ( __f5 `(.seq (.assign % (.inr .int %)) (.assign % (.getr %)))` ( string_data cs ) ( string_data ( __ns v ) ) ( string_data rs ) ( string_data cs ) `` )
                            }
                        } {}
                    } {
                        // (AGORA-1187) a closure code's constant answer where its
                        // result is a nested type (`{ i1, T, E }`): nurlc's zeroed
                        // value, no number; not translated (C.Elab takes no such
                        // closure type, `nestedOrPtrB`)
                        ? & & . t closure ( __eq h1 `c` ) ( __sw ( __ret m p ) `{` ) {
                            // (AGORA-1319) …but an option of a number's zeroed value
                            // is `none` (its tag 0): `.inl 0`
                            ? ! ( __eq ( string_data . t res_ty ) `(.sum .int .int)` ) {
                                ^ @ !b String { F ( __u m p ( string_data ( __f1 `a constant handed back as a value of type %` ( __ret m p ) ) ) ) }
                            } {}
                            : i z0 ( __fresh t )
                            : i o0 ( __fresh t )
                            = asg ( __f5 `(.letv % (.expr (.lit 0)) (.letv % (.inl % .int) (.assign % (.var %))))` ( string_data ( __ns z0 ) ) ( string_data ( __ns o0 ) ) ( string_data ( __ns z0 ) ) ( string_data rs ) ( string_data ( __ns o0 ) ) )
                        } {
                            : ~ String v ( string_from `(.lit 0)` )
                            // (AGORA-1677: a number a struct's field holds, read
                            // out through the pairs)
                            : Pre rpre ( __pre_new )
                            ? ( __num_place m t h1 ) {
                                : i nx \ ( __num_field m t h1 rpre )
                                = v ( __f1 `(.var %)` ( string_data ( __ns nx ) ) )
                            } {
                                ? ! ( __eq h1 `-` ) { = v \ ( __operand0 m t h1 ) } {}
                            }
                            = asg ( __wrap rpre ( string_data ( __f2 `(.assign % (.expr %))` ( string_data rs ) ( string_data v ) ) ) )
                        }
                    } }
            }
        }
        : ~ String ex ( string_new )
        ? ( __eq w `retnx` ) { = ex asg } {
            = ex ( __f2 `(.seq % (.exit %))` ( string_data asg ) ( string_data ( __ns . t depth ) ) )
        }
        ( vec_push [String] . r sv ex )
        ( vec_push [i] . r fr 2 )
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    ? ( __eq w `let` ) { ( __need m p r0 3 ) } {}
    ? & ( __eq w `let` ) ! | | ( __eq h2 `call` ) ( __eq h2 `closure` ) ( __eq h2 `callind` ) {
        // `let x r` whose value is returned at once: the result takes `r`
        : ~ i q + a 1
        ~ & < q b | ( __eq ( __ls_word m p ls q b 0 ) `line` ) ( __eq ( __ls_word m p ls q b 0 ) `drop` ) { = q + q 1 }
        ? < q b {
            : i rq ( vec_at [i] ls q )
            : String want ( __f1 `v%` h1 )
            ? & & & & == ( __lnw m p rq ) 2 ( __eq ( __lw m p rq 0 ) `ret` ) & ( __eq ( __lw m p rq 1 ) ( string_data want ) ) ! ( __is_dtor m ( __vtyd m p ( __pint h1 ) `` ) ) ! . t dcell | ( __eq h2 `agg` ) ! ( __ret_copied m t ( __pint h1 ) ) {
                : Pre pre ( __pre_new )
                : String rv \ ( __rhs m t r0 2 ( __pint h1 ) T pre F )
                : String inner ( __f2 `(.seq % (.exit %))` ( string_data ( __guarded ( string_data ( __f2 `(.assign % (%))` ( string_data ( __ns . t rslot ) ) ( string_data rv ) ) ) ) ) ( string_data ( __ns . t depth ) ) )
                : String ex ( __wrap pre ( string_data inner ) )
                ( vec_push [String] . r sv ex )
                ( vec_push [i] . r fr 2 )
                ( __rcall r li + q 1 b ti )
                ^ @ !b String { T T }
            } {}
        } {}
    } {}
    ? & ( __eq w `let` ) ( __eq h2 `closure` ) {
        : i x ( __var t ( __pint h1 ) )
        ( vec_push [i] . r fr r0 ) ( vec_push [i] . r fr x ) ( vec_push [i] . r fr ( __pint h1 ) ) ( vec_push [i] . r fr 12 )
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    ? & & | ( __eq w `let` ) ( __eq w `assign` ) > ( __lnw m p r0 ) 3 & ( __eq h2 `use` ) ( __vref ( __lw m p r0 3 ) ) {
        : i y ( __pint_from ( __lw m p r0 3 ) 1 )
        : b clo \ ( __is_clo ( __vtyd m p y `` ) )
        ? & clo | ( __eq w `assign` ) != ( __vkind m p y ) 2 {
            // a closure moves only from the temporary its literal made into
            // its binding; given another binding, nurlc copies it, unseen here
            ^ @ !b String { F ( __u m p `a closure bound from another binding` ) }
        } {}
    } {}
    ? & ( __eq w `let` ) ( __eq h2 `callind` ) {
        : i x ( __var t ( __pint h1 ) )
        ( vec_push [i] . r fr r0 ) ( vec_push [i] . r fr x ) ( vec_push [i] . r fr 13 )
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    ? ( __eq w `let` ) {
        : i x ( __var t ( __pint h1 ) )
        ( vec_push [i] . r fr r0 ) ( vec_push [i] . r fr x ) ( vec_push [i] . r fr ( __pint h1 ) ) ( vec_push [i] . r fr ? ( __eq h2 `call` ) 1 0 ) ( vec_push [i] . r fr 14 )
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    ? ( __eq w `eval` ) {
        ( vec_push [i] . r fr r0 ) ( vec_push [i] . r fr ? ( __eq h1 `call` ) 0 ? ( __eq h1 `callind` ) 1 2 ) ( vec_push [i] . r fr 15 )
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    ? & ( __eq w `assign` ) ( __eq h1 `c` ) {
        // (AGORA-1102) a store to a scalar global (`assign c rhs`): an int,
        // float or bool module global, a relaxed atomic (MEMORY.md) that A2
        // never tracks: a read of one is a `c` operand, any value (CLAIM.md
        // A3.6). The store keeps only the right-hand side's own effects:
        // evaluated and dropped, as `eval` does, from word 2 (h + 3)
        ( __need m p r0 3 )
        ( vec_push [i] . r fr r0 ) ( vec_push [i] . r fr ? ( __eq h2 `call` ) 3 ? ( __eq h2 `callind` ) 4 5 ) ( vec_push [i] . r fr 15 )
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    // (AGORA-1323) a number stored into a field of a struct binding the
    // function owns or takes `inout` (`assign vY/f rhs`, __fstore_field):
    // the right-hand side evaluated first, in a scope of its own (its field
    // reads end there), then the struct taken apart down to the field, the
    // field given a number the model does not track (`.any`), and the pairs
    // made again and assigned to the binding: A2's `unpair`, a field replaced
    // in place (C.Elab's goAssign). Not in the values mode, whose term
    // carries the numbers.
    ? & & & & ( __eq w `assign` ) ( __has h1 `/` ) > ( __lnw m p r0 ) 2 ! g_tl_vals | ( __eq h2 `scalar` ) ( __eq h2 `use` ) {
        : i fk ( __fstore_field m t h1 )
        ? >= fk 0 {
            : i y ( __root_id h1 )
            : i nfs ( __nf m ( __sfields m ( __vty m p y ) ) )
            : i xe ( __fresh t )
            : Pre pre ( __pre_new )
            : String rv \ ( __rhs m t r0 2 ( __nil ) T pre F )
            : String ev ( __wrap pre ( string_data ( __guarded ( string_data ( __f2 `(.letv % (%) .skip)` ( string_data ( __ns xe ) ) ( string_data rv ) ) ) ) ) )
            : String ch \ ( __fstore m t h1 y fk nfs )
            ( vec_push [String] . r sv ( __f2 `(.seq % %)` ( string_data ev ) ( string_data ch ) ) )
            ( vec_push [i] . r fr 2 )
            ( __rcall r li + a 1 b ti )
            ^ @ !b String { T T }
        } {}
    } {}
    // (AGORA-1573) a number stored into an element of a slice (`assign vS/*
    // rhs`): the right-hand side evaluated, then the element reached as a
    // read of it is, live and in bounds. A2 tracks no number a buffer
    // holds, so the store is no more than that; the values mode does.
    ? & & & ( __eq w `assign` ) ( __has h1 `/` ) > ( __lnw m p r0 ) 3 & ! g_tl_vals | ( __eq h2 `scalar` ) ( __eq h2 `use` ) {
        : String at ? ( __ew h1 `/length` ) ( string_new ) ( __slice_num_rhs t h1 )
        ? > ( string_len at ) 0 {
            : i xe ( __fresh t )
            : Pre pre ( __pre_new )
            : String rv \ ( __rhs m t r0 2 ( __nil ) T pre F )
            : String ev ( __wrap pre ( string_data ( __guarded ( string_data ( __f2 `(.letv % (%) .skip)` ( string_data ( __ns xe ) ) ( string_data rv ) ) ) ) ) )
            ( vec_push [String] . r sv ( __f3 `(.seq % (.letv % (%) .skip))` ( string_data ev ) ( string_data ( __ns ( __fresh t ) ) ) ( string_data at ) ) )
            ( vec_push [i] . r fr 2 )
            ( __rcall r li + a 1 b ti )
            ^ @ !b String { T T }
        } {}
    } {}
    ? ( __eq w `assign` ) {
        ( __need m p r0 2 )
        ? ! ( __vref h1 ) { ^ @ !b String { F ( __u m p ( string_data ( __f1 `store to %` h1 ) ) ) } } {}
        : i y ( __pint_from h1 1 )
        ? & ( __vhas m p y ) ( __eq ( __vtyd m p y `` ) `void` ) {
            // a join's value that no one takes (a `void` holder): nothing moves
            ( __rcall r li + a 1 b ti )
            ^ @ !b String { T T }
        } {}
        ? ( __is_dtor m ( __vtyd m p y `` ) ) {
            // a destructor binding is given no other value (A2's `letd`)
            ^ @ !b String { F ( __u m p `a destructor binding assigned` ) }
        } {}
        : i ow ( __own_var t y )
        ? >= ow 0 {
            // (AGORA-2201) a name with an owner beside it: a borrow of what
            // it is given, which is the owner's first where it is a value of
            // the function's own (__own_names)
            : i z ( __pint_from ( __lw m p r0 3 ) 1 )
            : String zs ( __ns ( __var t z ) )
            : String ys ( __ns ( __var t y ) )
            : String os ( __ns ow )
            ( vec_push [String] . r sv ? ( __own_lent m t z )
            ( __f2 `(.assign % (.borrow %))` ( string_data ys ) ( string_data zs ) )
            ( __f4 `(.seq (.assign % (.var %)) (.assign % (.borrow %)))` ( string_data os ) ( string_data zs ) ( string_data ys ) ( string_data os ) ) )
            ( vec_push [i] . r fr 2 )
            ( __rcall r li + a 1 b ti )
            ^ @ !b String { T T }
        } {}
        : i sp ( __split_ok m t r0 )
        ? >= sp 0 {
            // a cursor given a value of its own: the rest of the list
            // reads a fresh variable bound to it (SPLIT)
            : String rv ( __f1 `.var %` ( string_data ( __ns ( __var t sp ) ) ) )
            : i x2 ( __fresh t )
            ( vec_push [i] . t ren_k y )
            ( vec_push [i] . t ren_v x2 )
            ( vec_push [String] . r sv rv )
            ( vec_push [i] . r fr x2 ) ( vec_push [i] . r fr 16 )
            ( __rcall r li + a 1 b ti )
            ^ @ !b String { T T }
        } {}
        // (AGORA-2102) a cursor given an owner in a block of its own: a borrow
        // on some runs and an owner on others, which one binding of A2's is not
        ? ( __borrow_given_owner m t r0 y ) { ^ @ !b String { F ( __u m p `a borrow given a value of its own on some paths` ) } } {}
        // (AGORA-1105) an owner given a String's or a Vec's value that a
        // binding holds without owning it (a view, a borrowed parameter):
        // nurlc copies it there, a step A2's `assign` of the borrow is not
        ? & & > ( __lnw m p r0 ) 3 ( __eq h2 `use` ) ( __vref ( __lw m p r0 3 ) ) {
            : i z ( __pint_from ( __lw m p r0 3 ) 1 )
            : s zt ( __vtyd m p z `` )
            : b own_dst | != 0 & ( __vflags_raw m p y ) 4096 & == 0 ( __vkind m p y ) != 0 & ( __vflags m p y ) 2
            // (a borrowed parameter itself is copied by the right-hand side,
            // `__rhs`; a binding that took one on is not)
            // (a cursor given a value of its own, SPLIT: the rest of the list
            // reads a fresh variable that owns it, `ren_k`)
            : b view_src & & != 0 ( __vkind m p z ) ! ( __in . t ren_k z ) ( __holds_unowned m p z 8 )
            ? & & own_dst view_src | ( __eq zt `%String` ) ( __sw zt `%Vec__` ) {
                ^ @ !b String { F ( __u m p `an owner given a value a binding holds without owning it, which nurlc copies` ) }
            } {}
        } {}
        : Pre pre ( __pre_new )
        : String rv \ ( __rhs m t r0 2 y T pre T )
        : i x \ ( __pvar m t h1 )
        : String a1 ( __wrap pre ( string_data ( __guarded ( string_data ( __f2 `(.assign % (%))` ( string_data ( __ns x ) ) ( string_data rv ) ) ) ) ) )
        ( vec_push [String] . r sv a1 )
        ( vec_push [i] . r fr 2 )
        ( __rcall r li + a 1 b ti )
        ^ @ !b String { T T }
    } {}
    ^ @ !b String { F ( __u m p ( string_data ( __f1 `statement %` w ) ) ) }
}

// st_resume: the frame on top of r.fr, the term it waited for on top of
// r.sv: what its statement does with it, which makes its term or begins
// the next part it waits for. (Its fields are read first, then it leaves.)
@ __st_resume TlMod m inout TlSt t inout TlRun r → !b String {
    : i nf ( vec_len [i] . r fr )
    : i kind ( vec_at [i] . r fr - nf 1 )
    : i base - - nf 1 ( __fr_n kind )
    : ~ i f0 0
    ? > kind 3 { = f0 ( __frf r base 0 ) } {}
    : i p . t p
    ? == kind 1 {
        // WRAP n0 c0: the temporaries the statement at the walk's start
        // consumes, and the copies it reads its operands from (__field_var),
        // inside them: each `(.letv c (.new el) (.seq loop …))`, the first
        // made outermost
        : i n0 ( __frf r base 0 )
        : i c0 ( __frf r base 1 )
        : b _t ( vec_truncate [i] . r fr base )
        : ~ String st ( __rpop r )
        : ~ i cq - ( vec_len [i] . t cpv ) 1
        ~ >= cq c0 {
            : ~ String w ( string_new )
            ? == ( string_len ( vec_at [String] . t cps cq ) ) 0 {
                = w ( __f3 `(.letv % (%) %)` ( string_data ( __ns ( vec_at [i] . t cpv cq ) ) ) ( string_data ( vec_at [String] . t cpr cq ) ) ( string_data st ) )
            } {
                = w ( __f4 `(.letv % (%) (.seq % %))` ( string_data ( __ns ( vec_at [i] . t cpv cq ) ) ) ( string_data ( vec_at [String] . t cpr cq ) ) ( string_data ( vec_at [String] . t cps cq ) ) ( string_data st ) )
            }
            = st w
            : ?i _c ( vec_pop [i] . t cpv )
            : ?String _r ( vec_pop [String] . t cpr )
            : ?String _s ( vec_pop [String] . t cps )
            = cq - cq 1
        }
        : ~ i q - ( vec_len [i] . t lits ) 1
        ~ >= q n0 {
            : i lv ( vec_at [i] . t lits q )
            : String lq ( __ns lv )
            : ~ b pad F
            // (its padding record, if any, taken with it: the list holds the
            // literals not yet bound, not every one so far)
            : ~ i pq 0
            ~ & g_tl_vals < pq ( vec_len [i] . t pads ) {
                ? == ( vec_at [i] . t pads pq ) lv {
                    = pad T
                    : ?i _pr ( vec_remove [i] . t pads pq )
                    break
                } {}
                = pq + pq 1
            }
            // (AGORA-1639) or a global's read
            : ~ i gq - ( vec_len [i] . t glv ) 1
            ~ & >= gq 0 != ( vec_at [i] . t glv gq ) lv { = gq - gq 1 }
            ? >= gq 0 {
                = st ( __f3 `(.letv % (%) %)` ( string_data lq ) ( string_data ( vec_at [String] . t glr gq ) ) ( string_data st ) )
            } {
                = st ( __f2 ? pad `(.letv % (.expr (.k ⟨64, true⟩ 0)) %)` `(.letv % (.expr .any) %)` ( string_data lq ) ( string_data st ) )
            }
            : ?i _o ( vec_pop [i] . t lits )
            = q - q 1
        }
        ( __rval r st )
        ^ @ !b String { T T }
    } {}
    ? == kind 16 {
        // SPLIT x2: the rest made, the cursor's own value bound over it;
        // the cursor reads what it did before again (its entry leaves)
        : i x2 ( __frf r base 0 )
        : b _t ( vec_truncate [i] . r fr base )
        : String rest ( __rpop r )
        : String rv ( __rpop r )
        : ?i _k ( vec_pop [i] . t ren_k )
        : ?i _v ( vec_pop [i] . t ren_v )
        ( __rval r ( __f3 `(.letv % (%) %)` ( string_data ( __ns x2 ) ) ( string_data rv ) ( string_data rest ) ) )
        ^ @ !b String { T T }
    } {}
    ? == kind 2 {
        : b _t ( vec_truncate [i] . r fr base )
        : String rest ( __rpop r )
        : String s1 ( __rpop r )
        ( __rval r ( __seq ( string_data s1 ) ( string_data rest ) ) )
        ^ @ !b String { T T }
    } {}
    ? == kind 3 {
        : b _t ( vec_truncate [i] . r fr base )
        : String inner ( __rpop r )
        : ?( Vec i ) _l ( vec_pop [( Vec i )] . r lists )
        : String ex ( __f1 `(.exit %)` ( string_data ( __ns . t depth ) ) )
        ( __rval r ( __seq ( string_data inner ) ( string_data ex ) ) )
        ^ @ !b String { T T }
    } {}
    // (every other kind has a field 0: a list, or a statement)
    : i f1 ( __frf r base 1 )
    ? == kind 4 {
        // SCOPE li j b ti: the block's term stays on top for SEQ
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : b _t ( vec_truncate [i] . r fr base )
        ( vec_push [i] . r fr 2 )
        ( __rcall r f0 + f1 1 f2 f3 )
        ^ @ !b String { T T }
    } {}
    ? == kind 5 {
        // LOOP1 li a j k b ti
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : i f4 ( __frf r base 4 )
        : i f5 ( __frf r base 5 )
        : b _t ( vec_truncate [i] . r fr base )
        : ?i _ld ( vec_pop [i] . t lds )
        : b broke ?? ( vec_pop [b] . t lbr ) { T x → x F → T }
        = . t depth - . t depth 1
        : String inner_body ( __rpop r )
        : s c ( __rlw m p r f0 f2 f4 1 )
        : i nl0 ( vec_len [i] . t lds )
        = . t lend F
        : ~ String inner ( string_new )
        ? | ( __eq c `T` ) ( __eq c `1` ) {
            // `~ T { … }`: no condition, the body block alone
            = inner ( __f1 `(.block %)` ( string_data inner_body ) )
            = . t lend & ! broke == nl0 0
        } {
            : String o \ ( __operand0 m t c )
            = inner ( __f2 `(.ite % (.block %) (.exit 0))` ( string_data o ) ( string_data inner_body ) )
        }
        ( vec_push [String] . r tails inner )
        ( vec_push [i] . r fr f0 ) ( vec_push [i] . r fr f3 ) ( vec_push [i] . r fr f4 ) ( vec_push [i] . r fr f5 ) ( vec_push [i] . r fr 6 )
        ( __rcall r f0 + f1 1 f2 - ( vec_len [String] . r tails ) 1 )
        ^ @ !b String { T T }
    } {}
    ? == kind 6 {
        // LOOP2 li k b ti
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : b _t ( vec_truncate [i] . r fr base )
        : String loop_body ( __rpop r )
        : ?String _l ( vec_pop [String] . r tails )
        = . t depth - . t depth 1
        // (…marked with a second blank until the function's end, __dead_end)
        ( vec_push [String] . r sv ( __f1 ? . t lend `(.block (.loop  %))` `(.block (.loop %))` ( string_data loop_body ) ) )
        ? . t lend { = . t lend F = . t lnd T } {}
        ( vec_push [i] . r fr 2 )
        ( __rcall r f0 + f1 1 f2 f3 )
        ^ @ !b String { T T }
    } {}
    ? == kind 7 {
        // FE li k b ti x ix wv v
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : i f4 ( __frf r base 4 )
        : i f5 ( __frf r base 5 )
        : i f6 ( __frf r base 6 )
        : i f7 ( __frf r base 7 )
        : b _t ( vec_truncate [i] . r fr base )
        : String inner ( __rpop r )
        : ?i _ld ( vec_pop [i] . t lds )
        : ?b _br ( vec_pop [b] . t lbr )
        = . t depth - . t depth 2
        : String is ( __ns f5 )
        : String ws ( __ns f6 )
        : String step ( __f2 `(.assign % (.expr (.add (.var %) (.lit 1))))` ( string_data is ) ( string_data is ) )
        : String step1 ? ( __in . t anyx f4 ) ( __f2 `(.seq (.assign % (.expr .any)) %)` ( string_data ( __ns f4 ) ) ( string_data step ) ) step
        : String each ( __f5 `(.letv % (.sat % (.var %)) (.seq % %))` ( string_data ( __ns f4 ) ) ( string_data ws ) ( string_data is ) ( string_data step1 ) ( string_data inner ) )
        : String lp ( __f4 `(.loop (.ite (.lt (.var %) (.slen %)) (.block %) (.exit 0)))` ( string_data is ) ( string_data ws ) ( string_data each ) `` )
        // (AGORA-1573: a slice parameter's is the view it is)
        : String blk ( __f5 ? ( __slp_var t f7 ) `(.block (.letv % (.expr (.lit 0)) (.letv % (.var %) %)))` `(.block (.letv % (.expr (.lit 0)) (.letv % (.view %) %)))` ( string_data is ) ( string_data ws ) ( string_data ( __ns f7 ) ) ( string_data lp ) `` )
        ( vec_push [String] . r sv blk )
        ( vec_push [i] . r fr 2 )
        ( __rcall r f0 + f1 1 f2 f3 )
        ^ @ !b String { T T }
    } {}
    ? == kind 17 {
        // FEW li k b ti x ix wv v: the element handed over by `withElem`
        // for the body (stepping the index first), given back after it
        // (wv: the container's id where the body consumes its element)
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : i f4 ( __frf r base 4 )
        : i f5 ( __frf r base 5 )
        : i f6 ( __frf r base 6 )
        : i f7 ( __frf r base 7 )
        : b _t ( vec_truncate [i] . r fr base )
        : String inner ( __rpop r )
        : ?i _w ( vec_pop [i] . t we )
        : ?i _ld ( vec_pop [i] . t lds )
        : ?b _br ( vec_pop [b] . t lbr )
        = . t depth - . t depth 2
        : String is ( __ns f5 )
        : String vs ( __ns f7 )
        : String step ( __f2 `(.assign % (.expr (.add (.var %) (.lit 1))))` ( string_data is ) ( string_data is ) )
        : String each ( __f5 `(.withElem % (.var %) % (.seq % %))` ( string_data vs ) ( string_data is ) ( string_data ( __ns f4 ) ) ( string_data step ) ( string_data inner ) )
        : String lp ( __f4 `(.loop (.ite (.lt (.var %) (.len %)) (.block %) (.exit 0)))` ( string_data is ) ( string_data vs ) ( string_data each ) `` )
        : ~ String blk ( __f3 `(.block (.letv % (.expr (.lit 0)) %))` ( string_data is ) ( string_data lp ) `` )
        ? >= f6 0 {
            // (AGORA-1060) a loop that consumes its element takes its
            // container over (AGORA-1073): the container's slots hold zero
            // handles there, so A2 ends it after the loop, and nothing may
            // use it again. Where it is itself an element handed over by an
            // outer loop, that element is consumed in its turn (released,
            // given an empty buffer, __we_refill's rule).
            ? ( __in . t we f6 ) {
                : String clt \ ( __lean_ty m t ( __vty m p f6 ) )
                ? ! ( __sw ( string_data clt ) `(.vec ` ) { ^ @ !b String { F ( __u m p `a loop element released, of no buffer type` ) } } {}
                : String cel ( __sl ( string_data clt ) 6 -1 )
                = blk ( __f4 `(.seq % (.seq (.free %) (.assign % (.new %))))` ( string_data blk ) ( string_data vs ) ( string_data vs ) ( string_data cel ) )
            } {
                = blk ( __f2 `(.seq % (.free %))` ( string_data blk ) ( string_data vs ) )
            }
        } {}
        ( vec_push [String] . r sv blk )
        ( vec_push [i] . r fr 2 )
        ( __rcall r f0 + f1 1 f2 f3 )
        ^ @ !b String { T T }
    } {}
    ? == kind 8 {
        // IF1 li ba bb k b ti: the then-arm stays on top for IF2
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : i f4 ( __frf r base 4 )
        : i f5 ( __frf r base 5 )
        : b _t ( vec_truncate [i] . r fr base )
        ( vec_push [i] . r fr f0 ) ( vec_push [i] . r fr f3 ) ( vec_push [i] . r fr f4 ) ( vec_push [i] . r fr f5 ) ( vec_push [i] . r fr 9 )
        ( __rcall r f0 f1 f2 1 )
        ^ @ !b String { T T }
    } {}
    ? == kind 9 {
        // IF2 li k b ti
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : b _t ( vec_truncate [i] . r fr base )
        : String sb ( __rpop r )
        : String sa ( __rpop r )
        : String c ( __rpop r )
        : String cls ( __rpop r )
        : String opn ( __rpop r )
        : String ite ( __f3 `(.ite % % %)` ( string_data c ) ( string_data sa ) ( string_data sb ) )
        ( vec_push [String] . r sv ( __f3 `%%%` ( string_data opn ) ( string_data ite ) ( string_data cls ) ) )
        ( vec_push [i] . r fr 2 )
        ( __rcall r f0 + f1 1 f2 f3 )
        ^ @ !b String { T T }
    } {}
    ? == kind 10 {
        // M1 li j b ti mv aT bT: the None arm stays on top for M2
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : i f4 ( __frf r base 4 )
        : i f5 ( __frf r base 5 )
        : i f6 ( __frf r base 6 )
        : b _t ( vec_truncate [i] . r fr base )
        ( vec_push [i] . r fr f0 ) ( vec_push [i] . r fr f1 ) ( vec_push [i] . r fr f2 ) ( vec_push [i] . r fr f3 ) ( vec_push [i] . r fr f4 ) ( vec_push [i] . r fr 11 )
        ( __rcall r f0 f5 f6 1 )
        ^ @ !b String { T T }
    } {}
    ? == kind 18 {
        // (AGORA-1187) MN li j b ti ei k nv mv: arm k of a data enum's
        // match walked (each variant's arms in variant order, the default
        // after them where they may all fail, or once at the end, run after
        // the chain, `inpl`: AGORA-1346, the chain in a block, the default
        // after it in a block around both). The last made, the arms
        // nest in the chain of its sums: variant q's arms where the tag of
        // v_q says it (`isl`), v(q+1) = getr v_q lent past it; v0 = mv, the
        // last variant the chain's end.
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : i ei ( __frf r base 4 )
        : i k ( __frf r base 5 )
        : i nv ( __frf r base 6 )
        : i mv ( __frf r base 7 )
        : b _t ( vec_truncate [i] . r fr base )
        : ( Vec i ) ent ( vec_at [( Vec i )] . t mch ei )
        : i no ( vec_at [i] ent nv )
        ? < + k 1 no {
            : i o + + nv 1 * 3 + k 1
            : i oa ( vec_at [i] ent + o 1 )
            : i ob ( vec_at [i] ent + o 2 )
            // (the next arm's variant is the one being walked)
            : ( Vec i ) e2 ( vec_clone [i] ent )
            ( vec_put [i] e2 + + nv 1 * 3 no ( vec_at [i] ent o ) )
            // (AGORA-1339: and the core line of its guard's `if`, -1 for
            // none)
            : i gm ( vec_at [i] ent + + + nv 2 * 3 no + k 1 )
            ( vec_put [i] e2 - ( vec_len [i] e2 ) 1 ? >= gm 2 - gm 2 -1 )
            // (the default run after the chain is the last walked, one
            // block in, its tail `.skip`; an arm before it ends in the exit
            // on top of the tails)
            : b shd == ( vec_at [i] ent - nv 1 ) -2
            : b lastd & shd == + k 1 - no 1
            ? lastd { = . t depth - . t depth 1 } {}
            : i tik ? & shd ! lastd - ( vec_len [String] . r tails ) 1 1
            : b _u ( vec_set [( Vec i )] . t mch ei e2 )
            ( vec_push [i] . r fr f0 ) ( vec_push [i] . r fr f1 ) ( vec_push [i] . r fr f2 ) ( vec_push [i] . r fr f3 )
            ( vec_push [i] . r fr ei ) ( vec_push [i] . r fr + k 1 ) ( vec_push [i] . r fr nv ) ( vec_push [i] . r fr mv ) ( vec_push [i] . r fr 18 )
            ( __rcall r f0 oa ob tik )
            ^ @ !b String { T T }
        } {}
        : ( Vec String ) got ( vec_new [String] )
        : ~ i q 0
        ~ < q no { ( vec_push [String] got ( string_new ) ) = q + q 1 }
        = q - no 1
        ~ >= q 0 { ( vec_put [String] got q ( __rpop r ) ) = q - q 1 }
        // (AGORA-1339) each variant's arms as one (C.Elab's candChain):
        // where more decides an arm, a choice between it and the arms after
        // it, the last the arm nothing more decides, or, where every arm may
        // fail, the default's, or, where the default runs after the chain,
        // the exit to it (AGORA-1346: out of the chain's block, `exit 0`;
        // each arm that ends has left both blocks, its tail `exit 1`)
        : i fl ( vec_at [i] ent - nv 1 )
        ? == fl -2 {
            = . t depth - . t depth 1
            : ?String _te ( vec_pop [String] . r tails )
        } {}
        : ( Vec String ) lv ( vec_new [String] )
        = q 0
        ~ < q nv {
            : ~ String acc ( string_from `.skip` )
            ? == fl -2 { = acc ( string_from `(.exit 0)` ) } {}
            : ~ i e - no 1
            ~ >= e 0 {
                : i eq ( vec_at [i] ent + + nv 1 * 3 e )
                ? | == eq q == eq - -2 q {
                    ? == ( vec_at [i] ent + + + nv 2 * 3 no e ) 0 { = acc ( string_clone ( vec_at [String] got e ) ) } {
                        = acc ( __f2 `(.ite .any % %)` ( string_data ( vec_at [String] got e ) ) ( string_data acc ) )
                    }
                } {}
                = e - e 1
            }
            ( vec_push [String] lv acc )
            = q + q 1
        }
        : ~ String tm ( string_new )
        ? < mv 0 {
            // (an enum of variants that carry nothing, or numbers alone, or
            // a number: each arm walked one of the choices, in the order
            // walked, AGORA-1339; C.Elab's goPmatch, goImatch)
            = tm ( string_clone ( vec_at [String] got - no 1 ) )
            = q - no 2
            ~ >= q 0 {
                = tm ( __f2 `(.ite .any % %)` ( string_data ( vec_at [String] got q ) ) ( string_data tm ) )
                = q - q 1
            }
        } {
            = tm ( __f3 `(.ite (.isl %) % %)` ( string_data ( __ns ? == nv 2 mv ( vec_at [i] ent - nv 2 ) ) ) ( string_data ( vec_at [String] lv - nv 2 ) ) ( string_data ( vec_at [String] lv - nv 1 ) ) )
            = q - nv 3
            ~ >= q 0 {
                : i vq ? == q 0 mv ( vec_at [i] ent q )
                : String inner ( __f3 `(.letv % (.getr %) %)` ( string_data ( __ns ( vec_at [i] ent + q 1 ) ) ) ( string_data ( __ns vq ) ) ( string_data tm ) )
                = tm ( __f3 `(.ite (.isl %) % %)` ( string_data ( __ns vq ) ) ( string_data ( vec_at [String] lv q ) ) ( string_data inner ) )
                = q - q 1
            }
        }
        ? == fl -2 {
            = tm ( __f2 `(.block (.seq (.block %) %))` ( string_data tm ) ( string_data ( vec_at [String] got - no 1 ) ) )
        } {}
        : ?( Vec i ) _pm ( vec_pop [( Vec i )] . t mch )
        ( vec_push [String] . r sv tm )
        ( vec_push [i] . r fr 2 )
        ( __rcall r f0 + f1 1 f2 f3 )
        ^ @ !b String { T T }
    } {}
    ? == kind 11 {
        // M2 li j b ti mv
        : i f2 ( __frf r base 2 )
        : i f3 ( __frf r base 3 )
        : i f4 ( __frf r base 4 )
        : b _t ( vec_truncate [i] . r fr base )
        : String st ( __rpop r )
        : String sf ( __rpop r )
        ( vec_push [String] . r sv ( __f3 `(.ite (.isl %) % %)` ( string_data ( __ns f4 ) ) ( string_data sf ) ( string_data st ) ) )
        ( vec_push [i] . r fr 2 )
        ( __rcall r f0 + f1 1 f2 f3 )
        ^ @ !b String { T T }
    } {}
    // (the rest of the list made: the statement's term around it)
    : i r0 f0
    : i x f1
    : ~ i f2 0
    : ~ i f3 0
    ? >= ( __fr_n kind ) 3 { = f2 ( __frf r base 2 ) } {}
    ? == kind 14 { = f3 ( __frf r base 3 ) } {}
    : b _t ( vec_truncate [i] . r fr base )
    : String rest ( __rpop r )
    ? == kind 12 {
        // CLO r0 x y
        : Pre pre ( __pre_new )
        : String rv \ ( __closure_lit m t r0 2 f2 pre )
        ( __rval r ( __wrap pre ( string_data ( __f3 `(.letv % (%) %)` ( string_data ( __ns x ) ) ( string_data rv ) ( string_data rest ) ) ) ) )
        ^ @ !b String { T T }
    } {}
    ? == kind 13 {
        // CALLIND r0 x
        : String got \ ( __callind m t r0 2 ( string_data rest ) x )
        ( __rval r got )
        ^ @ !b String { T T }
    } {}
    ? == kind 14 {
        // LET r0 x y call
        : i y f2
        : b d ( __is_dtor m ( __vtyd m p y `` ) )
        ? == f3 1 {
            ? d {
                // a call's owned destructor value goes to its `letd` first
                // thing in A2 (A2-drop.3a), not translated yet
                ^ @ !b String { F ( __u m p `a destructor value a call hands back` ) }
            } {}
            : String rest2 \ ( __we_refill m t r0 2 ( string_data rest ) )
            // (AGORA-2030: one that outlives the arm it is made in, declared at
            // the join, `__arm_temps`: its value goes there)
            ? ( __arm_temp m p y ) {
                : i xa ( __fresh t )
                : String gv ( __f3 `(.seq (.assign % (.var %)) %)` ( string_data ( __ns x ) ) ( string_data ( __ns xa ) ) ( string_data rest2 ) )
                : String gi \ ( __intrinsic m t r0 2 ( string_data gv ) xa )
                ( __rval r ? > ( string_len gi ) 0 gi \ ( __call m t r0 2 ( string_data gv ) xa ) )
                ^ @ !b String { T T }
            } {}
            : String got \ ( __intrinsic m t r0 2 ( string_data rest2 ) x )
            ? > ( string_len got ) 0 {
                ( __rval r got )
                ^ @ !b String { T T }
            } {}
            : String cl \ ( __call m t r0 2 ( string_data rest2 ) x )
            ( __rval r cl )
            ^ @ !b String { T T }
        } {}
        : Pre pre ( __pre_new )
        : String rv \ ( __rhs m t r0 2 y T pre F )
        ? d {
            // a value of a destructor type: a `letd` binding, whose scope's
            // end runs the destructor on it (the IR's `drop` lines are that end)
            : String _u \ ( __dtor_of m t ( __vty m p y ) )
            : i f ( __dtor_f m ( __vty m p y ) )
            ( __rval r ( __wrap pre ( string_data ( __f4 `(.letd % % (%) %)` ( string_data ( __ns x ) ) ( string_data ( __ns f ) ) ( string_data rv ) ( string_data rest ) ) ) ) )
            ^ @ !b String { T T }
        } {}
        : i ow ( __own_var t y )
        ? >= ow 0 {
            // (AGORA-2201) the owner beside the name, fresh, bound around it;
            // the name of a join borrows it from the start (AGORA-2233: a join
            // that shares the owner of the name it is given to, no more)
            : String oty \ ( __lean_ty m t ( __vtyd m p y `` ) )
            : String ob ? == ( __nw m p r0 ) 3 ( __f1 `.borrow %` ( string_data ( __ns ow ) ) ) rv
            : String nl_ ( __f3 `(.letv % (%) %)` ( string_data ( __ns x ) ) ( string_data ob ) ( string_data rest ) )
            ( __rval r ? ( __own_shared t y ) nl_ ( __made_let ow ( string_data nl_ ) ( string_data oty ) ) )
            ^ @ !b String { T T }
        } {}
        : ~ String lv ( __wrap pre ( string_data ( __guarded ( string_data ( __f3 `(.letv % (%) %)` ( string_data ( __ns x ) ) ( string_data rv ) ( string_data rest ) ) ) ) ) )
        // (AGORA-2030) the owners made in an arm of this join that the join's
        // value may view
        ? == ( __nw m p r0 ) 3 {
            : ( Vec i ) ats ( __arm_temps m p r0 y )
            : ~ i q - ( vec_len [i] ats ) 1
            ~ >= q 0 {
                : i ak ( vec_at [i] ats q )
                : String aty \ ( __lean_ty m t ( __vtyd m p ak `` ) )
                = lv ( __f3 `(.letv % (.undef %) %)` ( string_data ( __ns ( __var t ak ) ) ) ( string_data aty ) ( string_data lv ) )
                = q - q 1
            }
        } {}
        ( __rval r lv )
        ^ @ !b String { T T }
    } {}
    // EVAL r0 h: h 0..2 an `eval`, its value from word 1; h 3..5 a store to
    // a scalar global (`assign c`), its value from word 2
    : i eo ? >= f1 3 2 1
    : i eh % f1 3
    ( __need m p r0 + eo 1 )
    ? == eh 0 {
        : String rest2 \ ( __we_refill m t r0 eo ( string_data rest ) )
        : String cl \ ( __call m t r0 eo ( string_data rest2 ) ( __nil ) )
        ( __rval r cl )
        ^ @ !b String { T T }
    } {}
    ? == eh 1 {
        : String cl \ ( __callind m t r0 eo ( string_data rest ) ( __nil ) )
        ( __rval r cl )
        ^ @ !b String { T T }
    } {}
    : i xe ( __fresh t )
    : Pre pre ( __pre_new )
    : String rv \ ( __rhs m t r0 eo ( __nil ) T pre F )
    ( __rval r ( __wrap pre ( string_data ( __guarded ( string_data ( __f3 `(.letv % (%) %)` ( string_data ( __ns xe ) ) ( string_data rv ) ( string_data rest ) ) ) ) ) ) )
    ^ @ !b String { T T }
}

// read_caps: a closure's captures read out of its environment (variable
// 0, lent) at the top of its body: one is the environment, more are its
// pairs' fields. A number is copied; a buffer is lent from it.
@ __take TlMod m inout TlSt t i c i src → !String String {
    : String ct \ ( __cap_ty m t . t p ( __vty m . t p c ) )
    ? ( __eq ( string_data ct ) `.int` ) { ^ ( __ok ( __f1 `.expr (.var %)` ( string_data ( __ns src ) ) ) ) } {}
    ^ ( __ok ( __f1 `.var %` ( string_data ( __ns src ) ) ) )
}

@ __read_caps TlMod m inout TlSt t s inner → !String String {
    : ( Vec i ) caps ( vec_clone [i] . t caps )
    : i n ( vec_len [i] caps )
    ? == n 0 { ^ @ !String String { T ( string_from inner ) } } {}
    // (the environment is lent, `Implements`'s `inp`: a code that changes a
    // capture it holds in place, or gives it a new value, changes what it
    // takes lent, which the checker refuses, so it is not translated. A
    // capture a run-once closure takes over comes out of an environment
    // handed over, and is its own. AGORA-1840: nor is one that gives none away in
    // its first statement.)
    : b once ( vec_at [b] . m takec . t p )
    {
        : ~ i j 0
        ~ < j n {
            : i k ( vec_at [i] caps j )
            : b taken ( __cap_taken m . t p k )
            : b gives & & ! once taken ! ( __eq ( string_data \ ( __cap_ty m t . t p ( __vty m . t p k ) ) ) `.int` )
            ? | gives & ! & once taken | ( __changes m . t p k ) ( __replaces m . t p k ) {
                : i k0 ( __vix m . t p k )
                : s cn ( string_data . ( vec_at [CoreVar] . ( vec_at [CoreFn] . . m ir fns ( __cf m . t p ) ) vars k0 ) name )
                ^ @ !String String { F ( __u m . t p ( string_data ( __f1 ? gives `a closure that gives away % (a capture its environment holds), none in its first statement` `a closure that changes % (a capture its environment holds)` cn ) ) ) }
            } {}
            = j + j 1
        }
    }
    // AGORA-1054: a run-once closure's capture is taken out of its
    // environment (`take`, which panics where it was taken already)
    ? & > n 1 once { ^ ( __read_caps_once m t caps inner ) } {}
    ? & == n 1 once {
        ^ ( __ok ( __f2 `(.letv % (.take 0) %)` ( string_data ( __ns ( __var t ( vec_at [i] caps 0 ) ) ) ) inner ) )
    } {}
    ? == n 1 {
        : String tk \ ( __take m t ( vec_at [i] caps 0 ) 0 )
        ^ ( __ok ( __f3 `(.letv % (%) %)` ( string_data ( __ns ( __var t ( vec_at [i] caps 0 ) ) ) ) ( string_data tk ) inner ) )
    } {}
    : Pre binds ( __pre_new )
    : ~ i cur 0
    : ~ i k 0
    ~ < k n {
        : i c ( vec_at [i] caps k )
        ? < k - n 1 {
            ( __pre_add binds ( __var t c ) ( string_data ( __f1 `.fst %` ( string_data ( __ns cur ) ) ) ) )
            : i x ( __fresh t )
            ( __pre_add binds x ( string_data ( __f1 `.snd %` ( string_data ( __ns cur ) ) ) ) )
            = cur x
        } {
            : String tk \ ( __take m t c cur )
            ( __pre_add binds ( __var t c ) ( string_data tk ) )
        }
        = k + k 1
    }
    ^ ( __ok ( __wrap binds inner ) )
}

// (AGORA-1840) A run-once closure's captures, more than one: the environment
// is taken apart (`unpair`), each capture the code takes over comes out of its
// option (`take`), and the environment is put together again; then the
// captures that stay in it are read out of it as of any closure's. A capture
// taken over is declared before that (`.undef`), so the parts' scopes end
// before the body, which may leave through an exit.
@ __read_caps_once TlMod m inout TlSt t ( Vec i ) caps s inner → !String String {
    : i n ( vec_len [i] caps )
    : i p . t p
    // (the parts: part j, and the rest after it)
    : ( Vec i ) parts ( vec_new [i] )
    : ( Vec i ) rests ( vec_new [i] )
    : ~ i k 0
    ~ < k - n 1 {
        ( vec_push [i] parts ( __fresh t ) )
        ( vec_push [i] rests ( __fresh t ) )
        = k + k 1
    }
    ( vec_push [i] parts ( vec_at [i] rests - n 2 ) )
    // (the captures that stay, read out of the environment)
    : Pre binds ( __pre_new )
    : ~ i last -1
    = k 0
    ~ < k n { ? ! ( __cap_taken m p ( vec_at [i] caps k ) ) { = last k } {} = k + k 1 }
    : ~ i cur 0
    = k 0
    ~ <= k last {
        : i c ( vec_at [i] caps k )
        : b stays ! ( __cap_taken m p c )
        ? == k - n 1 {
            : String tk \ ( __take m t c cur )
            ( __pre_add binds ( __var t c ) ( string_data tk ) )
        } {
            ? stays { ( __pre_add binds ( __var t c ) ( string_data ( __f1 `.fst %` ( string_data ( __ns cur ) ) ) ) ) } {}
            ? < k last {
                : i x ( __fresh t )
                ( __pre_add binds x ( string_data ( __f1 `.snd %` ( string_data ( __ns cur ) ) ) ) )
                = cur x
            } {}
        }
        = k + k 1
    }
    // (the environment put together again, the last pair first)
    : ~ i acc ( vec_at [i] parts - n 1 )
    : Pre back ( __pre_new )
    = k - n 2
    ~ > k 0 {
        : i q ( __fresh t )
        ( __pre_add back q ( string_data ( __f2 `.pair % %` ( string_data ( __ns ( vec_at [i] parts k ) ) ) ( string_data ( __ns acc ) ) ) ) )
        = acc q
        = k - k 1
    }
    : ~ String out ( __wrap back ( string_data ( __f2 `(.assign 0 (.pair % %))` ( string_data ( __ns ( vec_at [i] parts 0 ) ) ) ( string_data ( __ns acc ) ) ) ) )
    = k - n 1
    ~ >= k 0 {
        : i c ( vec_at [i] caps k )
        ? ( __cap_taken m p c ) {
            = out ( __f3 `(.seq (.assign % (.take %)) %)` ( string_data ( __ns ( __var t c ) ) ) ( string_data ( __ns ( vec_at [i] parts k ) ) ) ( string_data out ) )
        } {}
        = k - k 1
    }
    = k - n 2
    ~ >= k 0 {
        : i y ? == k 0 0 ( vec_at [i] rests - k 1 )
        = out ( __f4 `(.unpair % % % %)` ( string_data ( __ns y ) ) ( string_data ( __ns ( vec_at [i] parts k ) ) ) ( string_data ( __ns ( vec_at [i] rests k ) ) ) ( string_data out ) )
        = k - k 1
    }
    = out ( __f2 `(.seq % %)` ( string_data out ) ( string_data ( __wrap binds inner ) ) )
    = k - n 1
    ~ >= k 0 {
        : i c ( vec_at [i] caps k )
        ? ( __cap_taken m p c ) {
            : String ct \ ( __cap_ty m t p ( __vty m p c ) )
            = out ( __f3 `(.letv % (.undef %) %)` ( string_data ( __ns ( __var t c ) ) ) ( string_data ct ) ( string_data out ) )
        } {}
        = k - k 1
    }
    ^ ( __ok out )
}

// Where statement l's rvalue starts (`let v r`, `assign p r`: 2; `eval
// r`: 1), or -1 for a statement with none.
@ __wf_rv TlMod m i p i l → i {
    : s w ( __wd m p l 0 )
    ? | ( __eq w `let` ) ( __eq w `assign` ) { ^ 2 } {}
    ? ( __eq w `eval` ) { ^ 1 } {}
    ^ -1
}

@ __wf_bad TlMod m i p s kind i l s what → !v String {
    = g_tl_unread T
    : String o ( string_from `internal: malformed ` )
    ( string_push_str o kind )
    ( string_push_str o `: ` )
    ( string_push_str o ( __name m p ) )
    ( string_push_str o `, statement ` )
    ( string_push_int o + l 1 )
    ( string_push_str o `: ` )
    ( string_push_str o what )
    ^ @ !v String { F o }
}

// The function's body is well formed where the prototype does not check it
// (the deviations above): every block closed by its `end`, each closer in
// its block, and no operand count past the operand words there are.
@ __wellformed TlMod m i p → !v String {
    : i nl ( __nl m p )
    : ( Vec String ) open ( vec_new [String] )
    : ~ i l 0
    ~ < l nl {
        : s w ( __wd m p l 0 )
        : i depth ( vec_len [String] open )
        : String top ? > depth 0 ( string_clone ( vec_at [String] open - depth 1 ) ) ( string_new )
        : s tp ( string_data top )
        ? ( __opener w ) { ( vec_push [String] open ( string_from w ) ) } {
            ? ( __eq w `end` ) {
                ? == depth 0 { ^ ( __wf_bad m p `block` l `an end with no block open` ) } {}
                : ?String _o ( vec_pop [String] open )
            } {
                ? ( __eq w `else` ) {
                    ? ! ( __eq tp `if` ) { ^ ( __wf_bad m p `block` l `an else not in an if` ) } {}
                    ( vec_put [String] open - depth 1 ( string_from `else` ) )
                } {}
                ? ( __eq w `arm` ) {
                    ? ! | ( __eq tp `match` ) ( __eq tp `arm` ) { ^ ( __wf_bad m p `block` l `an arm not in a match` ) } {}
                    ( vec_put [String] open - depth 1 ( string_from `arm` ) )
                } {}
                ? ( __eq w `loopcond` ) {
                    ? ! ( __eq tp `loop` ) { ^ ( __wf_bad m p `block` l `a loopcond not in a loop` ) } {}
                    ( vec_put [String] open - depth 1 ( string_from `loopcond` ) )
                } {}
            }
        }
        : i off ( __wf_rv m p l )
        : i nw ( __nw m p l )
        ? & >= off 0 < off nw {
            : s h ( __wd m p l off )
            : ~ i cp -1
            ? | ( __eq h `call` ) ( __eq h `closure` ) { = cp + off 2 } {}
            ? | ( __eq h `callind` ) ( __eq h `scalar` ) { = cp + off 1 } {}
            ? ( __eq h `agg` ) { = cp + off 2 } {}
            ? >= cp 0 {
                ? >= cp nw { ^ ( __wf_bad m p `operands` l ( string_data ( __f1 `a % without its operand count` h ) ) ) } {}
                ? ! ( __int_syntax ( __wd m p l cp ) ) {
                    ^ ( __wf_bad m p `operands` l ( string_data ( __f2 `a % whose operand count is not a number: %` h ( __wd m p l cp ) ) ) )
                } {}
                : i n ( __pcount ( __wd m p l cp ) )
                ? < n 0 { ^ ( __wf_bad m p `operands` l ( string_data ( __f2 `a % that counts % operands` h ( __wd m p l cp ) ) ) ) } {}
                ? > n - nw + cp 1 {
                    ^ ( __wf_bad m p `operands` l ( string_data ( __f3 `a % that counts % operands and has %` h ( __wd m p l cp ) ( string_data ( __ns - nw + cp 1 ) ) ) ) )
                } {}
                // (exactly: only a literal, `agg`, has words after its
                // operands, its type)
                ? & ! ( __eq h `agg` ) < n - nw + cp 1 {
                    ^ ( __wf_bad m p `operands` l ( string_data ( __f3 `a % that counts % operands and has %` h ( __wd m p l cp ) ( string_data ( __ns - nw + cp 1 ) ) ) ) )
                } {}
            } {}
        } {}
        = l + l 1
    }
    : i depth ( vec_len [String] open )
    ? > depth 0 {
        : String o ( string_from `a block (` )
        ( string_push_str o ( string_data ( vec_at [String] open - depth 1 ) ) )
        ( string_push_str o `) with no end before the function's end` )
        ^ ( __wf_bad m p `block` - nl 1 ( string_data o ) )
    } {}
    ^ @ !v String { T }
}

// (AGORA-1644) Does each field that the place `op` of variable `id` names
// (`v3/a/b`) stand in the struct it is read of? (T where the type's fields
// are not known, and of a slice, whose parts are no fields of the program's.)
@ __path_there TlMod m i p i id s op → b {
    : ~ String ty ( string_from ( __vtyd m p id `` ) )
    : ( Slice u ) t ( slice_of_str op )
    : i n ( slice_len [u] t )
    : ~ i a 0
    ~ & < a n != ( slice_byte t a ) 47 { = a + a 1 }
    ~ < a n {
        : ~ i z + a 1
        ~ & < z n != ( slice_byte t z ) 47 { = z + z 1 }
        : String f ( string_new )
        ( string_push_window f t + a 1 - z + a 1 )
        : i fs ( __sfields m ( string_data ty ) )
        ? | < fs 0 ( string_starts_with ty `%Slice__` ) { ^ T } {}
        : i nf ( __nf m fs )
        : ~ i k 0
        ~ & < k nf ! ( __eq ( __fnm m fs k ) ( string_data f ) ) { = k + k 1 }
        ? == k nf { ^ ( nc_is f `(padding)` ) } {}
        = ty ( string_from ( __fty m fs k ) )
        = a z
    }
    ^ T
}

// (AGORA-1644) The words a statement `w` has at least (what the translation of each reads
// without asking, `__need`).
@ __least_words s w → i {
    ? | ( __eq w `assign` ) ( __eq w `let` ) { ^ 3 } {}
    ? ( __eq w `foreach` ) { ^ 3 } {}
    ? | | | ( __eq w `ret` ) ( __eq w `drop` ) ( __eq w `eval` ) | | ( __eq w `if` ) ( __eq w `match` ) ( __eq w `loopcond` ) { ^ 2 } {}
    ^ 1
}

// (AGORA-1644) Can the body of `p` be read whole, where nothing translated it
// and nothing will: well formed (`__wellformed`), each statement with the
// words it needs, and naming no variable but the function's own?
@ __readable TlMod m i p → !v String {
    \ ( __wellformed m p )
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m p l )
        : s w ( __wd m p l 0 )
        ? < nw ( __least_words w ) { ^ ( __wf_bad m p `statement` l ( string_data ( __f1 `a % without its operand` w ) ) ) } {}
        // (`use <op>`, `payload <op> <variant> <n>`)
        : i off ( __wf_rv m p l )
        : s h ? & >= off 0 < off nw ( __wd m p l off ) ``
        ? | & ( __eq h `use` ) < nw + off 2 & ( __eq h `payload` ) < nw + off 4 { ^ ( __wf_bad m p `statement` l ( string_data ( __f1 `a % without its operand` h ) ) ) } {}
        ? | | ( __eq w `let` ) ( __eq w `drop` ) ( __eq w `foreach` ) {
            : s id ? > nw 1 ( __wd m p l 1 ) ``
            ? | ! ( __isdig id ) ! ( __vhas m p ( __pidx id ) ) { ^ ( __wf_bad m p `statement` l ( string_data ( __f2 `a % of no variable of the function: %` w id ) ) ) } {}
        } {}
        // (operands alone: a function may be called v77 too)
        : ( Vec i ) ops ( __operand_words m p l )
        : ~ i k 0
        ~ < k ( vec_len [i] ops ) {
            : s o ? < ( vec_at [i] ops k ) nw ( __wd m p l ( vec_at [i] ops k ) ) ``
            : i r ( __root_id o )
            ? & >= r 0 ! ( __vhas m p r ) { ^ ( __wf_bad m p `statement` l ( string_data ( __f1 `a variable the function does not have: %` o ) ) ) } {}
            ? & >= r 0 ! ( __path_there m p r o ) { ^ ( __wf_bad m p `statement` l ( string_data ( __f1 `a field its struct does not have: %` o ) ) ) } {}
            = k + k 1
        }
        = l + l 1
    }
    ^ @ !v String { T }
}

// (AGORA-1187) Does every `ret` of the closure code being translated hand
// back a literal (static text), a static capture of it (`__stat_caps`) or a
// raw string argument it only reads (a view parameter, `t.views`)? (C.Elab's
// rawResOk.)
@ __raw_res_ok TlMod m inout TlSt t → b {
    : i p . t p
    : ( Vec i ) sck ? < p ( vec_len [( Vec i )] . m statcap ) ( vec_clone [i] ( vec_at [( Vec i )] . m statcap p ) ) ( vec_new [i] )
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        : s w0 ( __wd m p l 0 )
        ? | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) {
            ? < ( __nw m p l ) 2 { ^ F } {}
            : s w1 ( __wd m p l 1 )
            ? ! ( __eq w1 `c` ) {
                ? ! ( __vref w1 ) { ^ F } {}
                : i v ( __pint_from w1 1 )
                : b prm & & == ( __vkind m p v ) 0 ( __in . t views v ) ( __eq ( __vtyd m p v `` ) `i8*` )
                ? ! | ( __in sck v ) prm { ^ F } {}
            } {}
        } {}
        = l + l 1
    }
    ^ T
}

// (AGORA-1187) Does `f`'s summary say its result views parameters
// (`rviews`, after its `:`, each a parameter's own buffer: digits alone,
// comma-separated, one at least, each below `np`) that its closure holds
// (`retclo` names each)? (C.Elab's cloRetViewsB.)
@ __clo_ret_views TlMod m s f i np → b {
    : String rv ( string_from ( __sval m f `rviews` `` ) )
    : ( Slice u ) t ( slice_of_str ( string_data rv ) )
    : i n ( slice_len [u] t )
    : ~ i a 0
    ~ & < a n == ( slice_byte t a ) 58 { = a + a 1 }
    ? >= a n { ^ F } {}
    : ~ b more T
    ~ more {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 44 { = z + z 1 }
        ? == z a { ^ F } {}
        : ~ i v 0
        : ~ i x a
        ~ < x z {
            : i c ( slice_byte t x )
            ? | < c 48 > c 57 { ^ F } {}
            = v + * v 10 - c 48
            = x + x 1
        }
        ? | >= v np ! ( __sum_has_word m f `retclo` v ) { ^ F } {}
        ? < z n { = a + z 1 } { = more F }
    }
    ^ T
}

// (AGORA-1319) Does function `p`'s summary say its result views (`rviews`,
// after its `:`, space-separated `%j`, one at least) only parameters that
// are closures of class `lent` it keeps (`__lent_param`)? (C.Elab's
// cloRetLentB.)
@ __clo_ret_lent TlMod m i p → b {
    : String rv ( string_from ( __sval m ( __name m p ) `rviews` `` ) )
    : ( Slice u ) t ( slice_of_str ( string_data rv ) )
    : i n ( slice_len [u] t )
    : ~ i a 0
    ~ & < a n == ( slice_byte t a ) 58 { = a + a 1 }
    ? >= a n { ^ F } {}
    ~ < a n {
        ? != ( slice_byte t a ) 37 { ^ F } {}
        : ~ i z + a 1
        : ~ i v 0
        ~ & < z n != ( slice_byte t z ) 32 {
            : i c ( slice_byte t z )
            ? | < c 48 > c 57 { ^ F } {}
            = v + * v 10 - c 48
            = z + z 1
        }
        ? == z + a 1 { ^ F } {}
        ? ! ( __lent_param m p v ) { ^ F } {}
        = a z
        ~ & < a n == ( slice_byte t a ) 32 { = a + a 1 }
    }
    ^ T
}

// (AGORA-1187) The parameters raw text handed back copies the view of
// (`vcopy`): a function that is no closure's code, of raw text, whose
// summary says the result aliases parameters on every call (`ret_alias`,
// no `retdyn`) and names them (`lkind`, a digit 1-9 each), every one a view
// parameter (`t.views`, raw text it only reads). None otherwise. (C.Elab's
// vcopyLends.)
// (AGORA-1187) The parameters a stub's raw text points into: a library
// function handing back raw text (`i8*`) that nurlc marks pointing into
// parameters (`retptr`, each a parameter's index, one at least, none past
// them: json_str_data's view of a payload's String), aliasing none on every
// call (no `ret_alias`, no `retdyn`), each of a type holding no share, lock,
// cell, closure, destructor value or guard (`__lean_ty`'s text: no `(.cell`,
// `(.lk`, `(.arc`, `(.fn`, `(.dtor`, `(.rguard`), whose payload another
// handle could change behind the view. None otherwise. (C.Elab's
// rptrLends.)
@ __rptr_lends TlMod m inout TlSt t i p s name i np b body → ( Vec i ) {
    : ( Vec i ) none ( vec_new [i] )
    ? ! ( __eq ( __ret m p ) `i8*` ) { ^ none } {}
    ? | | ( __shas m name `ret_alias` ) ( __eq ( __sval m name `retdyn` `` ) `1` ) ! ( __shas m name `retptr` ) { ^ none } {}
    ? ! ( __sum_words_below m name `retptr` np ) { ^ none } {}
    : ( Vec i ) js ( vec_new [i] )
    : ~ i j 0
    ~ < j np {
        ? ( __sum_has_word m name `retptr` j ) {
            ? ! ( __ptr_lend_ty m t p j body ) { ^ none } {}
            ( vec_push [i] js j )
        } {}
        = j + j 1
    }
    ^ js
}

// (AGORA-1644) Raw text handed back that copies the view parameters `vcl`
// (__vcopy_lends) may, call by call, point into others too: those `retptr`
// names, numbered below `np` and of a type A2 has. None where one is neither.
// (A checked body's alone: the checker holds it against what this says, so no
// type is left out, AGORA-2258. A stub of such a function there is none.)
// (C.Elab's vcopyPtrs.)
@ __vcopy_ptrs TlMod m inout TlSt t i p s name i np ( Vec i ) vcl → ( Vec i ) {
    : ( Vec i ) none ( vec_new [i] )
    ? | ! ( __shas m name `retptr` ) ! ( __sum_words_below m name `retptr` np ) { ^ none } {}
    : ( Vec i ) js ( vec_new [i] )
    : ~ i j 0
    ~ < j np {
        ? & ( __sum_has_word m name `retptr` j ) ! ( __in vcl j ) {
            ? ! ( __ptr_lend_ty m t p j T ) { ^ none } {}
            ( vec_push [i] js j )
        } {}
        = j + j 1
    }
    ^ js
}

// May a view that parameter `j` lends point into it: a type A2 has, with no
// share, closure or destructor in it? A `body`, which the checker reads, may
// lend out of any (a stub, which says nothing of how, may not). (C.Elab's
// ptrLendTyB.)
@ __ptr_lend_ty TlMod m inout TlSt t i p i j b body → b {
    ^ ?? ( __lean_ty m t ( __vtyd m p j `` ) ) {
        T ty → {
            : s tx ( string_data ty )
            | body ! | | | | | ( __has tx `(.cell` ) ( __has tx `(.lk` ) ( __has tx `(.arc` ) ( __has tx `(.fn` ) ( __has tx `(.dtor` ) ( __has tx `(.rguard` )
        }
        F _e → F
    }
}

@ __vcopy_lends TlMod m inout TlSt t s name → ( Vec i ) {
    : ( Vec i ) none ( vec_new [i] )
    : ( Vec i ) out ( vec_new [i] )
    : i p . t p
    ? | | . t closure ! ( __eq ( __ret m p ) `i8*` ) ! ( __shas m name `ret_alias` ) { ^ none } {}
    ? ( __eq ( __sval m name `retdyn` `` ) `1` ) { ^ none } {}
    : s lk ( __sval m name `lkind` `` )
    : ( Slice u ) lt ( slice_of_str lk )
    : i nlk ( slice_len [u] lt )
    : i np . t np
    : ~ i j 0
    ~ < j nlk {
        : i c ( slice_byte lt j )
        ? & >= c 49 <= c 57 {
            ? | >= j np | ! ( __in . t views j ) ! ( __eq ( __vtyd m p j `` ) `i8*` ) { ^ none } {}
            ( vec_push [i] out j )
        } {}
        = j + j 1
    }
    ^ out
}

// Fn.__init__ (signature part): the function's parameters, A2's numbering
// of them, its result and what it lends. With `check_locals` F, skips
// checking local variables' types so stubs can reuse the exact same
// signature mapping; with T, runs in the exact order of the prototype.
@ __fn_sig_init TlMod m inout TlSt t i p b check_locals → !v String {
    \ ( __wellformed m p )
    ? & . m threaded > ( string_len ( vec_at [String] . m serr p ) ) 0 { ^ @ !v String { F ( string_clone ( vec_at [String] . m serr p ) ) } } {}
    : s name ( __name m p )
    : i np ( __np m p )
    = . t p p
    = . t np np
    = . t has_vmap F
    = . t dcell F
    // (AGORA-1293) a value holding closures, where the function copies none
    // (a stub's signature: its body, not read, is the premise's)
    = g_tl_cloval | ! check_locals ! ( __clo_copy_site m p )
    = g_tl_rptr F
    = . t vmap_ids ( __ids_sorted m p )
    = . t vmap ( vec_new [i] )
    = . t caps ( vec_new [i] )
    = . t named ( vec_new [i] )
    = . t prms ( vec_new [i] )
    = . t lits ( vec_new [i] )
    = . t glv ( vec_new [i] )
    = . t glr ( vec_new [String] )
    = . t pads ( vec_new [i] )
    = . t slo ( __slice_lits m t p )
    ( vec_append [i] . t slo ( __slice_owned m p . t slo ) )
    = . t slp ( __slice_params m p )
    ( vec_append [i] . t slp ( __slice_lent m p ) )
    // (a split's mapping a failed translation left behind is no next
    // function's)
    = . t ren_k ( vec_new [i] )
    = . t ren_v ( vec_new [i] )
    = . t we ( vec_new [i] )
    = . t cpv ( vec_new [i] )
    = . t cpr ( vec_new [String] )
    = . t cps ( vec_new [String] )
    = . t elems ( vec_new [i] )
    = . t anyx ( vec_new [i] )
    = . t ow_k ( vec_new [i] )
    = . t ow_v ( vec_new [i] )
    = . t views ( vec_new [i] )
    = . t lh ( __lent_holds m p )
    = . t lends ( vec_new [String] )
    // (no match entry of an earlier function's, one a failed translation
    // left open, is read as this one's)
    = . t mch ( vec_new [( Vec i )] )
    = . t depth 0
    = . t lds ( vec_new [i] )
    = . t lbr ( vec_new [b] )
    = . t lend F
    = . t lnd F
    : ( Vec i ) ids ( __ids_sorted m p )
    : i nids ( vec_len [i] ids )
    : ~ i top -1
    ? > - np 1 top { = top - np 1 } {}
    ? > nids 0 { ? > ( vec_at [i] ids - nids 1 ) top { = top ( vec_at [i] ids - nids 1 ) } {} } {}
    // past every core variable and the result slot
    = . t next + top 2
    = . t rslot np
    // (AGORA-1286) an answer per call, owned or lent: the owner cell is
    // parameter np, the result slot after it
    = . t dcell ( __dyncell_fn m p name )
    ? . t dcell {
        = . t rslot + np 1
        = . t next + . t next 1
    } {}
    = . t closure ( __sw name `__closure_` )
    ? . t closure {
        // (a closure's code: its environment first, then its parameters,
        // then the result slot; its captures are read out of the
        // environment at the top of the body: A2/Invariant.lean, `Implements`)
        : ( Vec i ) caps ( vec_new [i] )
        : ( Vec i ) prms ( vec_new [i] )
        : ~ i j 0
        ~ < j nids {
            : i k ( vec_at [i] ids j )
            ? == ( __vkind m p k ) 3 { ( vec_push [i] caps k ) } {}
            ? == ( __vkind m p k ) 0 { ( vec_push [i] prms k ) } {}
            = j + j 1
        }
        ? != ( vec_len [i] prms ) np { ^ @ !v String { F ( __u m p `closure parameters` ) } } {}
        : i nc ( vec_len [i] caps )
        = j 0
        ~ < j nc {
            : String _c \ ( __cap_ty m t p ( __vty m p ( vec_at [i] caps j ) ) )
            : String _m \ ( __cap_mode m t p ( vec_at [i] caps j ) )
            = j + j 1
        }
        // (AGORA-1319: …an `inout` one but where its type passes it by its
        // address, a function's `inout` parameter, __code_modes)
        : ( Vec b ) cadr ( __code_addrs m p )
        = j 0
        ~ < j np {
            : i pf ( __vflags m p ( vec_at [i] prms j ) )
            : b byad & < + j 1 ( vec_len [b] cadr ) ( vec_at [b] cadr + j 1 )
            ? | != 0 & pf 4 & != 0 & pf 2 ! byad { ^ @ !v String { F ( __u m p `a closure parameter taken sink or inout` ) } } {}
            = j + j 1
        }
        ? ( __borrowed m name ) { ^ @ !v String { F ( __u m p `a closure whose result is lent` ) } } {}
        = j 0
        ~ < j nids { ( vec_push [i] . t vmap -1 ) = j + j 1 }
        = j 0
        ~ < j np { ( vec_put [i] . t vmap ( core_bsearch ids ( vec_at [i] prms j ) ) + 1 j ) = j + j 1 }
        // (captures by name: the code's parameters after the interface's)
        : ( Vec i ) named ( vec_new [i] )
        = j 0
        ~ < j nc {
            : i k ( vec_at [i] caps j )
            : ~ b nm \ ( __named_cap m t p k )
            ? nm { = nm ! ( __is_moved m p j ) } {}
            ? nm { ( vec_push [i] named k ) } {}
            = j + j 1
        }
        : i nn ( vec_len [i] named )
        ? & & . m threaded ( __in . m spawned p ) > nn 0 {
            // A3: a spawned closure (class `send`) holds nothing by name
            : i k0 ( __vix m p ( vec_at [i] named 0 ) )
            : s cn ( string_data . ( vec_at [CoreVar] . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) vars k0 ) name )
            ^ @ !v String { F ( __u m p ( string_data ( __f1 `a spawned closure capturing % by name` cn ) ) ) }
        } {}
        = j 0
        ~ < j nn { ( vec_put [i] . t vmap ( core_bsearch ids ( vec_at [i] named j ) ) + + 1 np j ) = j + j 1 }
        : ( Vec i ) caps2 ( vec_new [i] )
        = j 0
        ~ < j nc {
            ? ! ( __in named ( vec_at [i] caps j ) ) { ( vec_push [i] caps2 ( vec_at [i] caps j ) ) } {}
            = j + j 1
        }
        = . t rslot + + np 1 nn
        : ~ i nxt + . t rslot 1
        = j 0
        ~ < j nids {
            ? < ( vec_at [i] . t vmap j ) 0 {
                ( vec_put [i] . t vmap j nxt )
                = nxt + nxt 1
            } {}
            = j + j 1
        }
        = . t has_vmap T
        = . t caps caps2
        = . t named named
        = . t prms prms
        = . t next + nxt 1
    } {}
    // (a parameter with no `v` line has type "": only when "" names a
    // destructor type must every index below np be asked; else the ones
    // with a type)
    : ~ i j 0
    ? check_locals {
        : ( Vec i ) order ( __ids_order m p )
        : i no ( vec_len [i] order )
        = j 0
        ~ < j no {
            : i oj ( vec_at [i] order j )
            // (AGORA-1299: an option's `None` payload of no type, a number:
            // __none_pay)
            ? | ( __in . t slo oj ) ( __in . t slp oj ) { : String _s \ ( __vlean m t oj ) } { ? ! ( __none_pay m p oj ) { : String _l \ ( __lean_ty m t ( __vty m p oj ) ) } {} }
            = j + j 1
        }
    } {}
    : b dt0 ( __is_dtor m `` )
    : ( Vec i ) pl ( vec_new [i] )
    ? dt0 { = j 0 ~ < j np { ( vec_push [i] pl j ) = j + j 1 } } {
        = j 0
        ~ < j nids {
            : i k ( vec_at [i] ids j )
            ? & >= k 0 < k np { ( vec_push [i] pl k ) } {}
            = j + j 1
        }
    }
    : i npl ( vec_len [i] pl )
    = j 0
    ~ < j npl {
        ? & ( __is_dtor m ( __vtyd m p ( vec_at [i] pl j ) `` ) ) != 0 & ( __vflags m p ( vec_at [i] pl j ) ) 6 {
            // a `sink` / `inout` destructor parameter: moved to a `letd`
            // first thing, or never assigned (dtorParamsB), not yet
            ^ @ !v String { F ( __u m p `a destructor value as a sink or inout parameter` ) }
        } {}
        = j + j 1
    }
    ? ( __is_dtor m ( __ret m p ) ) { ^ @ !v String { F ( __u m p `a destructor value handed back` ) } } {}
    // (AGORA-1573: a slice of numbers of its own: the owned buffer)
    // (AGORA-1625: or one lent on every call: a view)
    : String rt ? ( __own_slice_call m name ) ( string_from `(.vec .int)` ) ? ( __slice_view_fn m name ) ( string_from `(.slice .int)` ) \ ( __lean_ty m t ( __ret m p ) )
    = . t res_own ! ( __eq ( string_data rt ) `.int` )
    = . t res_ty rt
    // (AGORA-1074: a borrowed raw-text parameter is a view; a closure
    // code's parameters are its `kind 0` variables, after its captures)
    ? . t closure {
        : ( Vec i ) vps ( vec_clone [i] . t prms )
        = j 0
        ~ < j ( vec_len [i] vps ) {
            : i vk ( vec_at [i] vps j )
            ? & ( __view_param_at m p vk j ) ! ( __in . t views vk ) { ( vec_push [i] . t views vk ) } {}
            = j + j 1
        }
        // (AGORA-1187) a static capture: a view of static text
        : ( Vec i ) sck ? < p ( vec_len [( Vec i )] . m statcap ) ( vec_clone [i] ( vec_at [( Vec i )] . m statcap p ) ) ( vec_new [i] )
        = j 0
        ~ < j ( vec_len [i] sck ) {
            ? ! ( __in . t views ( vec_at [i] sck j ) ) { ( vec_push [i] . t views ( vec_at [i] sck j ) ) } {}
            = j + j 1
        }
    } {
        = j 0
        ~ < j np {
            ? & ( __view_param m p j ) ! ( __in . t views j ) { ( vec_push [i] . t views j ) } {}
            = j + j 1
        }
    }
    ( __view_vars m t )
    // (AGORA-1187) a closure's code handing back raw text: its interface's
    // view (`__raw_res_lends`: of what its environment and its raw string
    // arguments view), where nurlc marks no answer owned (no `ret_owned`:
    // it sets the answer's flag to 0, and its caller copies the text,
    // `__nurl_ownstr`) and every `ret` hands back static text, a static
    // capture or a raw string argument (`__raw_res_ok`). (C.Elab's
    // rawResOk.)
    ? & . t closure ( __eq ( __ret m p ) `i8*` ) {
        ? | ( __shas m name `ret_owned` ) ! ( __raw_res_ok m t ) {
            ^ @ !v String { F ( __u m p `a closure handing back raw text other than static text or a view it was handed` ) }
        } {}
        = . t res_ty ( string_from `(.slice .int)` )
        = . t res_own F
        ( vec_push [String] . t lends ( string_from `(0, .view)` ) )
        : ( Vec i ) rps ( vec_clone [i] . t prms )
        = j 0
        ~ < j ( vec_len [i] rps ) {
            ? ( __eq ( __vtyd m p ( vec_at [i] rps j ) `` ) `i8*` ) {
                ( vec_push [String] . t lends ( __f1 `(%, .view)` ( string_data ( __ns + j 1 ) ) ) )
            } {}
            = j + j 1
        }
        ^ @ !v String { T }
    } {}
    // (AGORA-1197) a result answered per call (`retdyn`): owned on some
    // calls, lent on others. Where an owned answer may hand over storage
    // (`retost`), A2's results are one or the other: not translated. Where
    // none can, each owned answer holds nothing (vec_get's `None`): dropping
    // it frees nothing, and it is a value a lend may hold, so the result is
    // the lend it is on the other calls (`lkind`, below). C.Elab's
    // `lentSig` is the same rule.
    // (AGORA-1284) Where an owned answer may hand over storage (`retost`)
    // and no summary answer ties the result to a parameter (no lend key,
    // no view of one: `__lends_any`, not `__borrowed`), each answer nurlc
    // does not hand over holds nothing: dropping it frees nothing, and the
    // result is the owned one it is on the other calls (read_file_bytes'
    // error literals beside its fresh `Vec`). One that may both hand over
    // storage and lend stays refused. C.Elab's `dynOwnedB` is the same rule.
    : b rdyn0 ( __eq ( __sval m name `retdyn` `` ) `1` )
    : b rost & rdyn0 ( __shas m name `retost` )
    : ~ b bor ( __borrowed m name )
    // (AGORA-1187) a closure handed back holding views of parameters it was
    // handed: each parameter its result views (`rviews`, its own buffer) is
    // one the closure holds (`retclo`): an owned closure whose result holds
    // those views (`__rholds`), not a borrowed result
    ? & & bor ( __sw ( string_data . t res_ty ) `(.fn ` ) ( __clo_ret_views m name np ) { = bor F } {}
    // (AGORA-1319) …or holding copies of closures of class `lent` it was
    // handed (`retclo`, each `%j` its result views): taken `sink`, each a
    // copy its caller hands over, so an owned closure that holds what they
    // hold (`heldOfArgs`), not a borrowed result
    ? & & bor ( __sw ( string_data . t res_ty ) `(.fn ` ) ( __clo_ret_lent m p ) { = bor F } {}
    // (AGORA-1187) a struct handed back holding views of raw-text
    // parameters it keeps only there (__svr_ks): an owned result that holds
    // those views (__rholds), not a borrowed result
    = g_tl_svr F
    ? & bor > ( vec_len [i] ( __svr_ks m p ) ) 0 { = bor F = g_tl_svr T } {}
    // (AGORA-1758) a slice of numbers that views only parameters it is also
    // marked lent from or pointing into: the lent slice below
    ? & bor ( __lent_slice_fn m p ) { = bor F = g_tl_svr T } {}
    // (AGORA-1286) …unless it is read through an owner cell its caller
    // hands it (A2/DynCell.lean): the fresh answer goes into the cell, and
    // the result lends the cell's payload or the parameters `lkind` names
    // (AGORA-1187: a parameter taken over handed back is moved, not lent)
    : b sinko ( __lends_sink_only m p name )
    ? & & rost | bor & ( __lends_any m name ) ! sinko ! . t dcell {
        ^ @ !v String { F ( __u m p `a result owned or lent per call` ) }
    } {}
    // (the lend of stage 2a: per call, no answer handing over storage;
    // AGORA-1286: or one an owner cell holds)
    : b rdyn & rdyn0 | ! rost . t dcell
    // (AGORA-1193) a slice handed back that nurlc marks lent (`retlend`,
    // `lkind`: slice_of_str's view of its text) or pointing into
    // parameters (`retptr`, each a parameter's index: string_bytes's view
    // of its String's buffer): a borrow of all of them, as a result
    // aliasing one (`ret_alias`). A `retptr` word that names no parameter
    // is refused; a slice handed back marked neither way stays owned, which
    // no checked body has (FnOK: an owned result is a Vec's). C.Elab's
    // `lentSig` is the same rule.
    : b sres ( __sw ( string_data . t res_ty ) `(.slice` )
    : ~ b rp F
    ? sres {
        = j 0
        ~ < j np {
            ? ( __sum_has_word m name `retptr` j ) { = rp T } {}
            = j + j 1
        }
    } {}
    // (every `retptr` word of a slice handed back names a parameter: one
    // past them is refused, whatever the other words name)
    ? & & sres ( __shas m name `retptr` ) ! ( __sum_words_below m name `retptr` np ) {
        ^ @ !v String { F ( __u m p `a slice handed back pointing into no parameter` ) }
    } {}
    : b lslice & sres ( __shas m name `retlend` )
    // (AGORA-1187: …nor here, __lends_sink_only)
    // (AGORA-1664: `ret_borrow=1`, a borrow on every call, whatever else the
    // summary names: rc_get's and arc_get's, a part of what a handle holds)
    // (…of a parameter, that is: `lkind` says which. One of a global's value
    // (a lock's share in a struct) has none: its body's check says whose it
    // is, and no stub says it)
    : b rbor & ( __eq ( __sval m name `ret_borrow` `` ) `1` ) ( __shas m name `lkind` )
    : b vialk & ! sinko | | | ( __shas m name `ret_alias` ) lslice rdyn rbor
    // (AGORA-1644: a struct of numbers alone is no storage either: a value of
    // the caller's own, whatever nurlc says it was read from)
    : b nres & & ! g_tl_pair ! . t closure ( __nums_prod ( string_data . t res_ty ) )
    ? & & & | vialk rp ! bor . t res_own ! nres {
        // (AGORA-1105) a result that hands back a parameter, or a part of
        // one, on every call (`lkind`, a digit per parameter: 0 never, 1
        // the argument itself, 2 possibly a part of it; a `retdyn` one with
        // no `retost` lends the same way, above): a borrow of the parameters
        // it names, of the result's own type, as nurlc's callers bind it (a
        // view, never dropped)
        : s lk ( __sval m name `lkind` `` )
        // (closure code: its interface's result is owned, and `lkind` counts
        // the code's parameters, environment included or not: not translated)
        ? | . t closure & vialk | == 0 ( nurl_str_len lk ) ! | | ( __shas m name `retlend` ) rdyn rbor {
            ? | lslice rp { ^ @ !v String { F ( __u m p `a lent slice handed back` ) } } {}
            ^ @ !v String { F ( __u m p ( string_data ( __f1 `a result aliasing parameter %` ( __sval m name `ret_alias` `` ) ) ) ) }
        } {}
        = . t res_own F
        // (AGORA-1644) raw text lent on every call (`ret_borrow=1`): a view
        // (its callers' `__view_vars`, `__raw_lent`)
        ? ( __raw_lent m name ) { = . t res_ty ( string_from `(.slice .int)` ) } {}
        : ( Slice u ) lt ( slice_of_str lk )
        : i nlk ( slice_len [u] lt )
        = j 0
        ~ < j np {
            : ~ b lent F
            ? & vialk < j nlk {
                : i c ( slice_byte lt j )
                ? & >= c 49 <= c 57 { = lent T } {}
            } {}
            ? & sres ( __sum_has_word m name `retptr` j ) { = lent T } {}
            // (AGORA-1676: a number is no storage: nothing is lent from it,
            // whatever digit nurlc gives a window's length)
            ? & lent ( __int_ty ( __vtyd m p j `` ) ) { = lent F } {}
            // (AGORA-2101: of the type of an element of it: inside them)
            : b elem && lent && ! | ( __raw_lent m name ) ( __text_cell m name ) ( __elem_lent m t j )
            ? elem { ( vec_push [String] . t lends ( __f1 `(%, .inner)` ( string_data ( __ns j ) ) ) ) } {}
            ? & lent ! elem {
                ( vec_push [String] . t lends ( __f1 `(%, .view)` ( string_data ( __ns j ) ) ) )
                ( vec_push [String] . t lends ( __f1 `(%, .self)` ( string_data ( __ns j ) ) ) )
                // (AGORA-1644) raw text may point as deep in it as its type
                // goes: a String of a Vec behind an `Arc` it holds
                // (AGORA-2267: as what it answers on some calls may)
                ? | ( __raw_lent m name ) ( __text_cell m name ) {
                    ( vec_push [String] . t lends ( __f1 `(%, .inner)` ( string_data ( __ns j ) ) ) )
                    ( vec_push [String] . t lends ( __f1 `(%, .share)` ( string_data ( __ns j ) ) ) )
                    ( vec_push [String] . t lends ( __f1 `(%, .own)` ( string_data ( __ns j ) ) ) )
                } {
                    // (AGORA-2030: a part of it, answered per call: of an
                    // element, maybe)
                    : b part & < j nlk == ( slice_byte lt j ) 50
                    ? & . t dcell part { ( vec_push [String] . t lends ( __f1 `(%, .inner)` ( string_data ( __ns j ) ) ) ) } {}
                }
            } {}
            = j + j 1
        }
        // (AGORA-1286) and the payload of the owner cell
        ? . t dcell { ( vec_push [String] . t lends ( __f1 `(%, .inner)` ( string_data ( __ns np ) ) ) ) } {}
    } {}
    ? & . t dcell . t res_own { ^ @ !v String { F ( __u m p `a result owned or lent per call, lent from no parameter` ) } } {}
    : ~ b any_ret F
    : ~ b lit_only T
    : i nl ( __nl m p )
    = j 0
    ~ < j nl {
        : s w0 ( __wd m p j 0 )
        ? | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) {
            = any_ret T
            // (AGORA-1187: or a join of literals, or an immutable binding
            // a `let … use` chain gives one's value)
            ? & lit_only ! & > ( __nw m p j ) 1 | ( __eq ( __wd m p j 1 ) `c` ) ( __static_join_ref m p ( __wd m p j 1 ) ) { = lit_only F } {}
        } {}
        = j + j 1
    }
    = lit_only & any_ret lit_only
    : s rv ( __sval m name `rviews` `:` )
    // (AGORA-1270) a stub's signature (`check_locals` F) of a function
    // whose summary says its text views nothing it was handed (static or
    // global text): its body is not read, the summary is the stub's
    : b stat_stub & ! check_locals ( __static_view m name )
    // (AGORA-1187) lent from no parameter's storage, raw text handed back
    // that is a copy of a view the function was handed (`ret_alias`, the
    // view parameters `lkind` names, on every call: no `retdyn`): a view of
    // what each of them views, `(j, .view)` (A2's copy of a view argument;
    // __vcopy_lends, C.Elab's vcopyLends)
    : ( Vec i ) vcl ? & & & bor | ( __eq rv `:` ) ( __eq rv `` ) ! lit_only ! stat_stub ( __vcopy_lends m t name ) ( vec_new [i] )
    : b vcopy > ( vec_len [i] vcl ) 0
    // (AGORA-1187) a stub's raw text pointing into parameters nurlc names
    // (`retptr`): a view of each one, its handle, buffer and insides alike
    // (__rptr_lends, C.Elab's rptrLends)
    : ( Vec i ) rpl ? & & & & bor | ( __eq rv `:` ) ( __eq rv `` ) ! lit_only ! stat_stub ! vcopy ( __rptr_lends m t p name np check_locals ) ( vec_new [i] )
    ? > ( vec_len [i] rpl ) 0 {
        = g_tl_rptr T
        = . t res_ty ( string_from `(.slice .int)` )
        = . t res_own F
        = j 0
        ~ < j ( vec_len [i] rpl ) {
            : String js ( __ns ( vec_at [i] rpl j ) )
            ( vec_push [String] . t lends ( __f1 `(%, .view)` ( string_data js ) ) )
            ( vec_push [String] . t lends ( __f1 `(%, .self)` ( string_data js ) ) )
            ( vec_push [String] . t lends ( __f1 `(%, .inner)` ( string_data js ) ) )
            ? check_locals {
                ( vec_push [String] . t lends ( __f1 `(%, .share)` ( string_data js ) ) )
                ( vec_push [String] . t lends ( __f1 `(%, .own)` ( string_data js ) ) )
            } {}
            = j + j 1
        }
        ^ @ !v String { T }
    } {}
    ? & & & & bor | ( __eq rv `:` ) ( __eq rv `` ) ! lit_only ! stat_stub ! vcopy {
        // lent, but from no parameter's storage, and no copy of a view
        // parameter: not translated. (AGORA-980: one that hands back only
        // literals lends nothing, `Rhs.slit`.)
        ^ @ !v String { F ( __u m p `a result copying a view an argument holds` ) }
    } {}
    ? vcopy {
        = . t res_ty ( string_from `(.slice .int)` )
        = . t res_own F
        = j 0
        ~ < j ( vec_len [i] vcl ) {
            ( vec_push [String] . t lends ( __f1 `(%, .view)` ( string_data ( __ns ( vec_at [i] vcl j ) ) ) ) )
            = j + j 1
        }
        // (AGORA-1644) …and, on the calls that hand back no copy, a view of
        // the parameters `retptr` names besides (C.Elab's vcopyPtrs)
        : ( Vec i ) vpl ( __vcopy_ptrs m t p name np vcl )
        = j 0
        ~ < j ( vec_len [i] vpl ) {
            : String js ( __ns ( vec_at [i] vpl j ) )
            ( vec_push [String] . t lends ( __f1 `(%, .view)` ( string_data js ) ) )
            ( vec_push [String] . t lends ( __f1 `(%, .self)` ( string_data js ) ) )
            ( vec_push [String] . t lends ( __f1 `(%, .inner)` ( string_data js ) ) )
            // (of a type with a share in it, a view of what that shares, too)
            ? ! ( __ptr_lend_ty m t p ( vec_at [i] vpl j ) F ) {
                ( vec_push [String] . t lends ( __f1 `(%, .share)` ( string_data js ) ) )
                ( vec_push [String] . t lends ( __f1 `(%, .own)` ( string_data js ) ) )
            } {}
            = j + j 1
        }
        ^ @ !v String { T }
    } {}
    ? bor {
        // a result that views what it was handed: a `slice` of it, not
        // owned, depending on the parameters it names
        ? ! ( __eq ( __ret m p ) `i8*` ) { ^ @ !v String { F ( __u m p ( string_data ( __f1 `a borrowed result of type %` ( __ret m p ) ) ) ) } } {}
        = . t res_ty ( string_from `(.slice .int)` )
        = . t res_own F
        : ( Vec i ) ks ( vec_new [i] )
        : ( Vec String ) kinds ( vec_new [String] )
        \ ( __view_deps m name ks kinds )
        : i nk ( vec_len [i] ks )
        = j 0
        ~ < j nk {
            : i k ( vec_at [i] ks j )
            ? < k np {
                ( vec_push [String] . t lends ( __f2 `(%, %)` ( string_data ( __ns k ) ) ( string_data ( vec_at [String] kinds j ) ) ) )
            } {}
            = j + j 1
        }
    } {}
    ^ @ !v String { T }
}

// What `at` holds for number `y`, -1 for nothing.
@ __at_id ( HashMap i i ) at i y → i { ^ ?? ( map_get [i i] at y \ i x → i { ^ x } \ i a i b → b { ^ == a b } ) { T v → v F → -1 } }

// (AGORA-1187) Is every payload read (`let k payload vY …`) one its arm
// has named `vY` nowhere before, in a statement other than a payload read,
// and no loop of the arm holds? nurlc binds an arm's payloads first, then
// runs its body; a statement between the tag test and the read that writes
// the matched value (an `assign`, an `inout` argument, a `drop`) would leave
// the projection reading another variant, as one a loop runs again after a
// write. A read so placed is refused (C.Elab's `payloadFresh`). The blocks
// open, innermost last: the matched variable of a `match`, -2 for a loop, -1
// for another block; and the line where the arm being walked begins.
@ __payload_fresh TlMod m i p → !v String {
    : i nl ( __nl m p )
    : ( Vec i ) kind ( vec_new [i] )
    : ( Vec i ) since ( vec_new [i] )
    // The matched variables' numbers met so far, each with the last line that named it.
    : ( HashMap i i ) named ( map_new [i i] )
    : ~ i open 0
    : ~ i l 0
    ~ < l nl {
        : s w ( __wd m p l 0 )
        : i nw ( __nw m p l )
        ? ( __opener w ) {
            : ~ i y -1
            ? | ( __eq w `loop` ) ( __eq w `foreach` ) { = y -2 } {}
            ? & & ( __eq w `match` ) > nw 1 ( __vref ( __wd m p l 1 ) ) { = y ( __pint_from ( __wd m p l 1 ) 1 ) } {}
            ( vec_push [i] kind y )
            ( vec_push [i] since l )
            ? >= y 0 { = open + open 1 } {}
        } {
            ? ( __eq w `end` ) {
                ? >= ?? ( vec_pop [i] kind ) { T y → y F → -1 } 0 { = open - open 1 } {}
                : ?i _b ( vec_pop [i] since )
            } {
                ? ( __eq w `arm` ) {
                    : i d ( vec_len [i] kind )
                    ? > d 0 { ( vec_put [i] since - d 1 l ) } {}
                } {
                    ? | | | | ( __eq w `let` ) ( __eq w `assign` ) ( __eq w `eval` ) ( __eq w `drop` ) ( __eq w `ret` ) {
                        : b pay & & ( __eq w `let` ) > nw 3 & ( __eq ( __wd m p l 2 ) `payload` ) ( __vref ( __wd m p l 3 ) )
                        ? pay {
                            : i y ( __pint_from ( __wd m p l 3 ) 1 )
                            : ~ i q - ( vec_len [i] kind ) 1
                            : ~ b loop F
                            ~ & >= q 0 != ( vec_at [i] kind q ) y {
                                ? == ( vec_at [i] kind q ) -2 { = loop T } {}
                                = q - q 1
                            }
                            ? & >= q 0 | loop > ( __at_id named y ) ( vec_at [i] since q ) {
                                ^ @ !v String { F ( __u m p `a payload read after its arm named the matched value, or in a loop of the arm` ) }
                            } {}
                        } {
                            : ~ i j 1
                            ~ & > open 0 < j nw {
                                // (named by its number, as __vref and
                                // __pint_from read it: `v00` is `v0`)
                                : i y ( __root_id ( __wd m p l j ) )
                                ? >= y 0 { : ?i _t ( map_set [i i] named y l \ i x → i { ^ x } \ i a i b → b { ^ == a b } ) } {}
                                = j + j 1
                            }
                        }
                    } {}
                }
            }
        }
        = l + l 1
    }
    ^ @ !v String { T }
}

// Fn.__init__: the function's variables, A2's numbering of them, its
// result and what it lends.
@ __fn_init TlMod m inout TlSt t i p → !v String {
    \ ( __fn_sig_init m t p T )
    ( __clo_meet_vals m t p )
    ( __own_names m t )
    ^ ( __payload_fresh m p )
}

// (AGORA-1644) Is function `p`'s parameter `j` a slice that the walk saw it
// keep, in a struct of its own say, and nothing says it takes over? (C.Elab's
// keptViewB.)
@ __kept_view TlMod m i p i j → b {
    : s f ( __name m p )
    ? ! ( __sw ( __vtyd m p j `` ) `%Slice__` ) { ^ F } {}
    ^ & & ( __sum_has_word m f `keeps` j ) ! ( __sum_has_word m f `sink` j ) == 0 & ( __vflags_raw m p j ) 4
}

// mode: parameter `i`'s A2 mode: `sink`, `inout`, a handle the function
// changes through as its summary says (AGORA-994), or read only.
@ __mode TlMod m inout TlSt t i i → !String String {
    : i fl ( __vflags m . t p i )
    // (AGORA-1319) a closure of class `lent` the result keeps (`retclo`):
    // taken over, `sink`; the caller hands over its copy (`Rhs.dup`), as
    // nurlc copies it (`nurl_closure_clone`)
    ? ( __lent_param m . t p i ) { ^ ( __ok ( string_from `.sink` ) ) } {}
    ? != 0 & fl 4 {
        // (AGORA-1293: a number taken over is a copy, read: a `sink` of a
        // type that owns nothing is no FnOK parameter, `Ty.owning`, and a
        // call's argument at one no owner it moves; C.Elab's modeOf)
        : String vs \ ( __vlean m t i )
        ? ( __eq ( string_data vs ) `.int` ) { ^ ( __ok ( string_from `.inp` ) ) } {}
        // (AGORA-1644: nor does a struct of numbers alone own anything)
        ? & ! g_tl_pair ( __nums_prod ( string_data vs ) ) { ^ ( __ok ( string_from `.inp` ) ) } {}
        // (AGORA-1644) a slice kept (__kept_view): a view, which nothing moves
        ? & ( __sw ( string_data vs ) `(.slice ` ) ( __kept_view m . t p i ) { ^ ( __ok ( string_from `.inp` ) ) } {}
        ^ ( __ok ( string_from `.sink` ) )
    } {}
    ? != 0 & fl 2 {
        // (AGORA-1674) a value of numbers alone taken `inout` owns nothing
        // A2 has a place for (`FnOK` asks an `inout` parameter's type to own
        // something): it is read, the body changes a copy of its own
        // (__nums_entry), and the caller's is any number after the call
        // (__nums_after). (C.Elab's modeOf.)
        : String vn \ ( __vlean m t i )
        ? ( __nums_only ( string_data vn ) ) { ^ ( __ok ( string_from `.inp` ) ) } {}
        // (AGORA-1676) a struct in which only numbers change, none of them
        // tracked: nothing A2 sees changes, so it is read. The checker proves
        // that of a body; what the summary leaves out, a value given whole
        // (`= m …` at the end of a value block) and the parameter handed on to
        // what changes it so, is read off the lines (`__keeps_inout`,
        // AGORA-1644), an assumed function's too
        ? & & . m nst ( __nums_changed m ( __name m . t p ) i ) < ( __mget . m kio ( string_data ( __kio_key . t p i ) ) ) 0 { ^ ( __ok ( string_from `.inp` ) ) } {}
        // (AGORA-2282: the fields it changes, and no more)
        : String cf ( __fc_mode m . t p i )
        ? > ( string_len cf ) 0 { ^ ( __ok cf ) } {}
        ^ ( __ok ( string_from `(.inout .replace)` ) )
    } {}
    : ~ String ch ( __summary_change m ( __name m . t p ) i )
    // (AGORA-1644) `ireallocs` alone, by a body that changes the parameter
    // through another name of it (`: ~ body tbs`): the buffer that moves is
    // the parameter's own
    ? & ( __eq ( string_data ch ) `.dropIn` ) ( __cursor_of m t i ) { = ch ( string_from `.drop` ) } {}
    // (AGORA-2151) numbers written over numbers: nothing A2 sees changes
    ? >= ( __mget . m nsp ( string_data ( __kio_key . t p i ) ) ) 0 { ^ ( __ok ( string_from `.inp` ) ) } {}
    // (AGORA-1187) raw text (`i8*`) is a view of a buffer someone else owns,
    // which no code of the program changes through it (MEMORY.md §2.13): a
    // change the summary names there is of something that holds the view
    // (regex_compile's parser, whose own Vecs grow), not of the text. Read
    // only, as the caller hands it (C.Elab's modeOf).
    ? & > ( string_len ch ) 0 ! ( __eq ( __vtyd m . t p i `` ) `i8*` ) {
        : String vl \ ( __vlean m t i )
        ? ( __sw ( string_data vl ) `(.vec` ) { ^ ( __ok ( __f1 `(.inout %)` ( string_data ch ) ) ) } {}
        // (AGORA-1187) a recursive value changed in place (a `Json` that
        // json_arr_push pushes into): the caller's owner, taken `inout`, as
        // a `Vec` is (C.Elab, stricter, takes no recursive type)
        ? | ( __sw ( string_data vl ) `(.mus ` ) ( __sw ( string_data vl ) `(.mup ` ) { ^ ( __ok ( __f1 `(.inout %)` ( string_data ch ) ) ) } {}
        // (AGORA-1434) a struct or an enum changed in place (smtp_ehlo's
        // `SmtpClient`, whose `rxbuf` it pushes into): the caller's owner,
        // taken `inout`, as a `Vec` is. A2 freezes an `.inp` parameter, so
        // no well-typed body changes one, and a library function's stub
        // summarised `.inp` would stand for code that is not the real one
        // (C.Elab's modeOf)
        // (AGORA-2282: of some fields, the change is of those)
        : String cf ( __fc_mode m . t p i )
        ? > ( string_len cf ) 0 { ^ ( __ok cf ) } {}
        ? | ( __sw ( string_data vl ) `(.prod ` ) ( __sw ( string_data vl ) `(.sum ` ) { ^ ( __ok ( __f1 `(.inout %)` ( string_data ch ) ) ) } {}
    } {}
    ^ ( __ok ( string_from `.inp` ) )
}

// The `params` list of a function (normal or closure), after `__fn_sig_init`.
@ __fn_params TlMod m inout TlSt t → !String String {
    : i p . t p
    : String params ( string_new )
    : ~ i j 0
    ? . t closure {
        // the environment (lent, `inp`), then the interface's parameters
        : ( Vec String ) ets ( vec_new [String] )
        : ( Vec i ) caps ( vec_clone [i] . t caps )
        : i nc ( vec_len [i] caps )
        = j 0
        ~ < j nc {
            : ~ String ct \ ( __cap_ty m t p ( __vty m p ( vec_at [i] caps j ) ) )
            ? | ( __lends_cap m p ( vec_at [i] caps j ) ) ( __stat_cap m p ( vec_at [i] caps j ) ) { = ct ( string_from `(.slice .int)` ) } {}
            // (AGORA-1054: in a run-once closure's environment, handed over
            // `inout .replace`, a capture it takes over is an option)
            ? & ( vec_at [b] . m takec p ) ( __cap_taken m p ( vec_at [i] caps j ) ) { = ct ( __f1 `(.sum .int %)` ( string_data ct ) ) } {}
            ( vec_push [String] ets ct )
            = j + j 1
        }
        ? ( vec_at [b] . m takec p ) {
            ( string_push_str params ( string_data ( __f1 `((.inout .replace), %)` ( string_data ( __env_ty ets ) ) ) ) )
        } {
            ( string_push_str params ( string_data ( __f1 `(.inp, %)` ( string_data ( __env_ty ets ) ) ) ) )
        }
        : ( Vec i ) prms ( vec_clone [i] . t prms )
        : i npr ( vec_len [i] prms )
        // (AGORA-1054: each parameter's mode its type's codes' union says)
        : ( Vec String ) cms \ ( __code_modes m t )
        = j 0
        ~ < j npr {
            : String vl \ ( __vlean m t ( vec_at [i] prms j ) )
            ( string_push_str params ( string_data ( __f2 `, (%, %)` ( string_data ( vec_at [String] cms j ) ) ( string_data vl ) ) ) )
            = j + j 1
        }
        : ( Vec i ) named ( vec_clone [i] . t named )
        : i nn ( vec_len [i] named )
        = j 0
        ~ < j nn {
            : String md \ ( __cap_mode m t p ( vec_at [i] named j ) )
            : String vl \ ( __vlean m t ( vec_at [i] named j ) )
            ( string_push_str params ( string_data ( __f2 `, (%, %)` ( string_data md ) ( string_data vl ) ) ) )
            = j + j 1
        }
    } {
        : i np . t np
        = j 0
        ~ < j np {
            : String md \ ( __mode m t j )
            : String vl \ ( __vlean m t j )
            ? > j 0 { ( string_push_str params `, ` ) } {}
            ( string_push_str params ( string_data ( __f2 `(%, %)` ( string_data md ) ( string_data vl ) ) ) )
            = j + j 1
        }
        // (AGORA-1286) the owner cell: an option of the result's type, the
        // callee's to fill (`inout .replace`)
        ? . t dcell {
            ? > np 0 { ( string_push_str params `, ` ) } {}
            ( string_push_str params ( string_data ( __f1 `((.inout .replace), (.sum .int %))` ? ( __dc_slice m p ( __name m p ) ) `(.vec .int)` ( string_data . t res_ty ) ) ) )
        } {}
    }
    ^ ( __ok params )
}

// A space between words, as C.Elab's isWs reads one (a space, a tab or
// another control byte of that range).
@ __ws_byte i c → b { ^ | | == c 32 & >= c 9 <= c 13 & >= c 28 <= c 31 }

// AGORA-1054: what each `inout` parameter is left holding views of, as
// A2's `Fn.outHolds`: nurlc's `vholds` (`:` then `h>k` words, parameter `h`
// may be left holding a view in what parameter `k` is; `?` for a value it
// keeps that is no parameter). Each pair `h>k`, `h` not `k`, `h` `inout`
// and `k` lendable (read only or `inout`), as `(h + shift, k + shift,
// .view)`, in ascending order, each once; a word of another form names no
// pair. The checker verifies the body against it (`FnOK`: an `inout`
// parameter holds at every exit only what these say), and a caller takes
// a call's views from it. (C.Elab's outHoldsOf.)
@ __hold_pairs TlMod m s f i np → ( Vec i ) {
    : String v ( string_from ( __sval m f `vholds` `` ) )
    : ( Vec i ) prs ( vec_new [i] )
    : ( Slice u ) t ( slice_of_str ( string_data v ) )
    : i n ( slice_len [u] t )
    ? & > n 0 == ( slice_byte t 0 ) 58 {
        : ~ i k 1
        ~ < k n {
            ~ & < k n ( __ws_byte ( slice_byte t k ) ) { = k + k 1 }
            : ~ i h 0
            : ~ i hd 0
            ~ & < k n & >= ( slice_byte t k ) 48 <= ( slice_byte t k ) 57 { = h + * h 10 - ( slice_byte t k ) 48 = hd + hd 1 = k + k 1 }
            : ~ i q 0
            : ~ i qd 0
            : ~ b ok & > hd 0 & < k n == ( slice_byte t k ) 62
            ? ok {
                = k + k 1
                ~ & < k n & >= ( slice_byte t k ) 48 <= ( slice_byte t k ) 57 { = q + * q 10 - ( slice_byte t k ) 48 = qd + qd 1 = k + k 1 }
            } {}
            = ok & & ok > qd 0 | >= k n ( __ws_byte ( slice_byte t k ) )
            ~ & < k n ! ( __ws_byte ( slice_byte t k ) ) { = k + k 1 = ok F }
            ? & & & ok != h q < h np < q np {
                : i key + * h 65536 q
                ? ! ( __in prs key ) { ( vec_push [i] prs key ) } {}
            } {}
        }
    } {}
    ^ prs
}

// `Fn.outHolds` from pairs `ps` (h * 65536 + k) and the parameters' modes:
// each pair whose `h` is `inout` and `k` read only or `inout`, ascending,
// shifted.
@ __holds_of ( Vec i ) ps ( Vec String ) modes i shift → String {
    : ( Vec i ) prs ( vec_new [i] )
    : i nps ( vec_len [i] ps )
    : ~ i z 0
    ~ < z nps {
        : i key ( vec_at [i] ps z )
        : s mh ( string_data ( vec_at [String] modes / key 65536 ) )
        : s mq ( string_data ( vec_at [String] modes % key 65536 ) )
        ? & ( __sw mh `(.inout` ) | ( __eq mq `.inp` ) ( __sw mq `(.inout` ) {
            ? ! ( __in prs key ) { ( vec_push [i] prs key ) } {}
        } {}
        = z + z 1
    }
    // ascending (a pair list a few long: an insertion)
    : i npr ( vec_len [i] prs )
    : ~ i a 1
    ~ < a npr {
        : ~ i b a
        ~ & > b 0 > ( vec_at [i] prs - b 1 ) ( vec_at [i] prs b ) {
            : i x ( vec_at [i] prs b )
            ( vec_set [i] prs b ( vec_at [i] prs - b 1 ) )
            ( vec_set [i] prs - b 1 x )
            = b - b 1
        }
        = a + a 1
    }
    : String out ( string_new )
    = a 0
    ~ < a npr {
        : i key ( vec_at [i] prs a )
        ? > a 0 { ( string_push_str out `, ` ) } {}
        ( string_push_str out ( string_data ( __f2 `(%, %, .view)` ( string_data ( __ns + / key 65536 shift ) ) ( string_data ( __ns + % key 65536 shift ) ) ) ) )
        = a + a 1
    }
    ^ out
}

// Is `x` a number's decimal digits, one at least?
@ __digits s x → b {
    : ( Slice u ) b ( slice_of_str x )
    : i n ( slice_len [u] b )
    : ~ i j 0
    ~ < j n { ? | < ( slice_byte b j ) 48 > ( slice_byte b j ) 57 { ^ F } {} = j + j 1 }
    ^ > n 0
}

// (AGORA-1644) Does `oh`, the `outHolds` text of function `f`, name every
// view its summary says it leaves in a parameter (`vkeeps`, a word `h>k`: a
// view of parameter k in h; `h>%k`: what k holds, too; `k`: in one of them)?
// Any other word (`h>.s`, a view of a field stored beside it) it cannot say.
// A word of an `h` whose type holds no view says nothing, it is given a copy;
// nor does one of an `h` the function takes over.
// (C.Elab's keepsSaid.)
@ __keeps_said TlMod m inout TlSt t s f s oh → b {
    : String v ( string_from ( __sval m f `vkeeps` `` ) )
    ? < ( string_len v ) 2 { ^ T } {}
    : ( Vec String ) ws ( string_split ( string_substr v 1 - ( string_len v ) 1 ) ` ` )
    : ~ i j 0
    ~ < j ( vec_len [String] ws ) {
        : s w ( string_data ( vec_at [String] ws j ) )
        : i g ( nurl_str_find w `>` )
        : String h ? < g 0 ( string_new ) ( __sl w 0 g )
        : ~ String k ? < g 0 ( string_from w ) ( __from w + g 1 )
        ? & >= g 0 ( __sw ( string_data k ) `%` ) { = k ( __from w + g 2 ) } {}
        // (…of a type that holds no view: what it is given is a copy; or
        // taken over: nothing of it is left with the caller)
        ? & >= g 0 ( __digits ( string_data h ) ) {
            : ~ b closed F
            ? < ( __pint ( string_data h ) ) ( __np m . t p ) {
                ?? ( __vlean m t ( __pint ( string_data h ) ) ) {
                    T hx → { = closed & ! ( __has ( string_data hx ) `.slice` ) ! | ( __has ( string_data hx ) `] .any)` ) ( __has ( string_data hx ) `] .lent)` ) }
                    F _ → {}
                }
            } {}
            ? & ! closed < ( __pint ( string_data h ) ) ( __np m . t p ) {
                ?? ( __mode m t ( __pint ( string_data h ) ) ) { T md → { = closed ( __eq ( string_data md ) `.sink` ) } F _ → {} }
            } {}
            ? closed { = j + j 1 continue } {}
        } {}
        ? ! ( __digits ( string_data k ) ) { ^ F } {}
        : String e ? < g 0 ( __f1 `, %, .view)` ( string_data k ) ) ( __f2 `(%, %, .view)` ( string_data h ) ( string_data k ) )
        ? ! ( __has oh ( string_data e ) ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// A function's own `outHolds` (its summary's `vholds`, its modes).
@ __out_holds TlMod m s f ( Vec String ) modes i shift → String {
    ^ ( __holds_of ( __hold_pairs m f ( vec_len [String] modes ) ) modes shift )
}

// The modes of a function's parameters (`__mode`), in order.
@ __param_modes TlMod m inout TlSt t → !( Vec String ) String {
    : ( Vec String ) ms ( vec_new [String] )
    : i np . t np
    : ~ i j 0
    ~ < j np {
        : String md \ ( __mode m t j )
        ( vec_push [String] ms md )
        = j + j 1
    }
    ^ @ !( Vec String ) String { T ms }
}

// (AGORA-1319) Which of closure code `p`'s type's result and arguments are
// passed by their address (__clo_sig2): none where it has no type entry.
@ __code_addrs TlMod m i p → ( Vec b ) {
    : ( Vec b ) adr ( vec_new [b] )
    : i ci ( vec_at [i] . m code_cu p )
    ? < ci 0 { ^ adr } {}
    : ( Vec String ) sig ( vec_new [String] )
    ?? ( __clo_sig2 ( string_data ( vec_at [String] . m cu_ty ci ) ) sig adr ) {
        T _ok → {}
        F _e → { ^ ( vec_new [b] ) }
    }
    ^ adr
}

// A closure code's parameters' modes (`__cu_mode` of its type's union),
// in order.
@ __code_modes TlMod m inout TlSt t → !( Vec String ) String {
    : ( Vec String ) ms ( vec_new [String] )
    : i ci ( vec_at [i] . m code_cu . t p )
    : ( Vec i ) mk ? >= ci 0 ( vec_clone [i] ( vec_at [( Vec i )] . m cu_mask ci ) ) ( vec_new [i] )
    : ( Vec b ) adr ( __code_addrs m . t p )
    : ( Vec i ) prms ( vec_clone [i] . t prms )
    : i npr ( vec_len [i] prms )
    : ~ i j 0
    ~ < j npr {
        : String vl \ ( __vlean m t ( vec_at [i] prms j ) )
        // (AGORA-1319: one its type passes by its address, as a
        // function's `inout` parameter)
        ? & < + j 1 ( vec_len [b] adr ) ( vec_at [b] adr + j 1 ) { ( vec_push [String] ms ( string_from `(.inout .replace)` ) ) } {
            ( vec_push [String] ms ( __cu_mode mk j ( string_data vl ) ) )
        }
        = j + j 1
    }
    ^ @ !( Vec String ) String { T ms }
}

// The closure type `ty`'s entry in TlMod.cu_* (`send:` / `take:` taken
// off: every interface of a type takes its codes' modes), or -1.
@ __cu_of_ty TlMod m s ty → i {
    // (AGORA-1368: `send:take:` first — `send:` alone would match it)
    : String base ? ( __sw ty `send:take:` ) ( __from ty 10 ) ? | | ( __sw ty `send:` ) ( __sw ty `take:` ) ( __sw ty `lent:` ) ( __from ty 5 ) ( string_from ty )
    : i nt ( vec_len [String] . m cu_ty )
    : ~ i k 0
    ~ < k nt { ? ( __eq ( string_data ( vec_at [String] . m cu_ty k ) ) ( string_data base ) ) { ^ k } {} = k + k 1 }
    ^ -1
}

// (AGORA-2169) The closure type of closure code `p`, as nurlc writes the type
// its literal is bound at: its result, and its parameters after the
// environment, one taken `inout` by its address (__clo_sig2). (C.Elab's
// codeTyW.)
@ __code_ty TlMod m i p → String {
    : ( Vec i ) ids ( __ids_sorted m p )
    : String o ( __f1 `{ % (i8*` ( __ret m p ) )
    : ~ i j 0
    ~ < j ( vec_len [i] ids ) {
        : i k ( vec_at [i] ids j )
        ? == ( __vkind m p k ) 0 {
            ( string_push_str o `, ` )
            ( string_push_str o ( __vtyd m p k `` ) )
            ? != 0 & ( __vflags_raw m p k ) 2 { ( string_push_str o ` addrspace(0)*` ) } {}
        } {}
        = j + j 1
    }
    ( string_push_str o `)*, i8* }` )
    ^ o
}

// Closure code `q`, whose literal is of type `ty`, entered in its type's union
// (the first entry of the type; a new one where there is none).
@ __clo_union_add inout TlMod m i q s ty → v {
    : ~ i ci -1
    : i nt ( vec_len [String] . m cu_ty )
    : ~ i k 0
    ~ < k nt { ? ( __eq ( string_data ( vec_at [String] . m cu_ty k ) ) ty ) { = ci k } {} = k + k 1 }
    ? < ci 0 {
        = ci nt
        ( vec_push [String] . m cu_ty ( string_from ty ) )
        ( vec_push [( Vec i )] . m cu_mask ( vec_new [i] ) )
        ( vec_push [( Vec i )] . m cu_pair ( vec_new [i] ) )
    } {}
    ( vec_set [i] . m code_cu q ci )
    : String qn ( string_from ( __name m q ) )
    : i nq ( __np m q )
    : ~ ( Vec i ) mk ( vec_clone [i] ( vec_at [( Vec i )] . m cu_mask ci ) )
    ~ < ( vec_len [i] mk ) nq { ( vec_push [i] mk 0 ) }
    : ~ i j 0
    ~ < j nq {
        : ~ i b 0
        ? ( __sum_drops m ( string_data qn ) j ) { = b | b 1 } {}
        ? ( __sum_has_word m ( string_data qn ) `reallocs` j ) { = b | b 2 } {}
        ? ( __sum_has_word m ( string_data qn ) `ireallocs` j ) {
            = b | b 4
            // (AGORA-2252) through a cursor over the parameter, or a name for
            // a field of it: the parameter's own buffer moves, as __mode says
            // of a function's
            ? ( __cursor_of_at m q ( vec_new [i] ) ( __param_id m q j ) ) { = b | b 8 } {}
        } {}
        ? ( __sum_has_word m ( string_data qn ) `mutates` j ) { = b | b 8 } {}
        ( vec_set [i] mk j | ( vec_at [i] mk j ) b )
        = j + j 1
    }
    ( vec_set [( Vec i )] . m cu_mask ci mk )
    : ~ ( Vec i ) pr ( vec_clone [i] ( vec_at [( Vec i )] . m cu_pair ci ) )
    : ( Vec i ) qp ( __hold_pairs m ( string_data qn ) nq )
    : i nqp ( vec_len [i] qp )
    = j 0
    ~ < j nqp { ? ! ( __in pr ( vec_at [i] qp j ) ) { ( vec_push [i] pr ( vec_at [i] qp j ) ) } {} = j + j 1 }
    // (AGORA-1319) …and those of the program functions the
    // code calls on its own parameters: a callee's pair `h>k`
    // whose arguments `h` and `k` are the code's parameters
    // is the code's (nurlc writes no answer for a closure's
    // code past an indirect call, `unverified`; its A2 body
    // leaves the parameter holding what the callee says)
    : ( Vec i ) cp ( __code_call_pairs m q nq )
    = j 0
    ~ < j ( vec_len [i] cp ) { ? ! ( __in pr ( vec_at [i] cp j ) ) { ( vec_push [i] pr ( vec_at [i] cp j ) ) } {} = j + j 1 }
    ( vec_set [( Vec i )] . m cu_pair ci pr )
}

// AGORA-1054: the closure types' tables (TlMod.cu_*): each closure
// code's type is its literal's binding's (`let X closure CODE`, the first
// one met); per type, over its codes, the union of what each code's
// summary says it does to parameter `j` and of its `vholds` pairs. Every
// code of a type and every interface of it (`ty`, `send:`, `take:`,
// `send:take:`) then take the same modes (A2's `Implements`: a code's
// parameters are its interface's). (C.Elab's cloUnions.)
@ __clo_unions inout TlMod m → v {
    : i nf ( vec_len [i] . m prog )
    : ~ i p 0
    ~ < p nf { ( vec_push [i] . m code_cu -1 ) = p + p 1 }
    = p 0
    ~ < p nf {
        : i nl ( __nl m p )
        : ~ i l 0
        ~ < l nl {
            ? & & > ( __nw m p l ) 3 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `closure` ) {
                : i q ( __mget . m names ( __wd m p l 3 ) )
                ? & >= q 0 < ( vec_at [i] . m code_cu q ) 0 {
                    : s ty ( __vtyd m p ( __pint ( __wd m p l 1 ) ) `` )
                    ( __clo_union_add m q ty )
                } {}
            } {}
            = l + l 1
        }
        = p + p 1
    }
    // (AGORA-2169) A code whose literal is in a function that has no term, and
    // so not in the module any more: its type is its own signature's.
    = p 0
    ~ < p nf {
        ? & < ( vec_at [i] . m code_cu p ) 0 ( __sw ( __name m p ) `__closure_` ) {
            : String ty ( __code_ty m p )
            ( __clo_union_add m p ( string_data ty ) )
        } {}
        = p + p 1
    }
}

// (AGORA-1319) The hold pairs (h * 65536 + k, as __hold_pairs) closure
// code `q` takes from the program functions it calls (`call f n a…`,
// `let` or `eval`): a callee's pair whose two arguments are `q`'s own
// parameters `h'` and `k'` (below `nq`), as `h'>k'`. (C.Elab's codeCallPairs.)
// The position among function `q`'s arguments of its variable `j`: `j`
// itself for a parameter of a function, and in a closure's code, whose
// captures are numbered before its parameters, its index among its `kind 0`
// variables (C.Elab's paramIds); -1 for any other variable.
@ __param_pos TlMod m i q i j → i {
    ? | < j 0 ! ( __vhas m q j ) { ^ -1 } {}
    ? ! ( __sw ( __name m q ) `__closure_` ) { ^ ? < j ( __np m q ) j -1 } {}
    ? != ( __vkind m q j ) 0 { ^ -1 } {}
    // (the declared variables in the order of their `v` lines, as
    // paramIds filters them: the cost is theirs, whatever the ids are;
    // review of #3020)
    : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m q ) )
    : i nv ( vec_len [CoreVar] . fn vars )
    : ~ i n 0
    : ~ i z 0
    ~ < z nv {
        : CoreVar v ( vec_at [CoreVar] . fn vars z )
        ? == . v id j { ^ n } {}
        ? == . v kind 0 { = n + n 1 } {}
        = z + z 1
    }
    ^ -1
}

@ __code_call_pairs TlMod m i q i nq → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i nl ( __nl m q )
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m q l )
        : ~ i c -1
        ? & > nw 4 & ( __eq ( __wd m q l 0 ) `let` ) ( __eq ( __wd m q l 2 ) `call` ) { = c 3 } {}
        ? & > nw 3 & ( __eq ( __wd m q l 0 ) `eval` ) ( __eq ( __wd m q l 1 ) `call` ) { = c 2 } {}
        ? >= c 0 {
            : s f ( __wd m q l c )
            : i fi ( __mget . m names f )
            ? >= fi 0 {
                : i na ( __pcount ( __wd m q l + c 1 ) )
                : ( Vec i ) fp ( __hold_pairs m f ( __np m fi ) )
                : ~ i z 0
                ~ < z ( vec_len [i] fp ) {
                    : i h / ( vec_at [i] fp z ) 65536
                    : i k % ( vec_at [i] fp z ) 65536
                    : i hk ? > h k h k
                    ? & & < h na < k na < + + c 2 hk nw {
                        : s ah ( __wd m q l + + c 2 h )
                        : s ak ( __wd m q l + + c 2 k )
                        ? & & & ( __vref ah ) ( __vref ak ) ! ( __has ah `/` ) ! ( __has ak `/` ) {
                            // (by position among q's parameters: a closure
                            // code's captures are numbered first, __param_pos;
                            // review of #3020)
                            : i ph ( __param_pos m q ( __pint_from ah 1 ) )
                            : i pk ( __param_pos m q ( __pint_from ak 1 ) )
                            ? & & >= ph 0 >= pk 0 != ph pk {
                                : i key + * ph 65536 pk
                                ? ! ( __in out key ) { ( vec_push [i] out key ) } {}
                            } {}
                        } {}
                    } {}
                    = z + z 1
                }
            } {}
        } {}
        = l + l 1
    }
    ^ out
}

// The mode a closure code's parameter `j` takes, of A2 type `vl`, from
// its type's union of changes `mk` (`__summary_change`'s rule on it, for a
// `Vec`, a struct or an enum, as a function's parameter: AGORA-1434).
@ __cu_mode ( Vec i ) mk i j s vl → String {
    ? ! | | ( __sw vl `(.vec ` ) ( __sw vl `(.prod ` ) ( __sw vl `(.sum ` ) { ^ ( string_from `.inp` ) } {}
    : i b ? < j ( vec_len [i] mk ) ( vec_at [i] mk j ) 0
    ? | | != 0 & b 1 != 0 & b 8 == 6 & b 6 { ^ ( string_from `(.inout .drop)` ) } {}
    ? != 0 & b 2 { ^ ( string_from `(.inout .realloc)` ) } {}
    ? != 0 & b 4 { ^ ( string_from `(.inout .dropIn)` ) } {}
    ^ ( string_from `.inp` )
}

// AGORA-1054: what a function's result holds (`rholds`): what it lends,
// and, for a closure it returns, a view of each parameter its summary's
// `retclo` names (the closure's lending captures: `__lend_caps`), read
// only or `inout`. (C.Elab's retHolds.)
@ __rholds TlMod m inout TlSt t String lends → !String String {
    : ~ String out ( string_clone lends )
    // (AGORA-1187) a struct handed back holding views of raw-text
    // parameters (__svr_ks): a view of each
    ? ! ( __sw ( string_data . t res_ty ) `(.fn ` ) {
        : ( Vec i ) sk ( __svr_ks m . t p )
        : ~ i q 0
        ~ < q ( vec_len [i] sk ) {
            ? > ( string_len out ) 0 { ( string_push_str out `, ` ) } {}
            ( string_push_str out ( string_data ( __f1 `(%, .view)` ( string_data ( __ns ( vec_at [i] sk q ) ) ) ) ) )
            = q + q 1
        }
        ^ @ !String String { T out }
    } {}
    : ( Vec String ) modes \ ( __param_modes m t )
    : i np ( vec_len [String] modes )
    : s nm ( __name m . t p )
    : ~ i j 0
    ~ < j np {
        : s md ( string_data ( vec_at [String] modes j ) )
        ? & ( __sum_has_word m nm `retclo` j ) | ( __eq md `.inp` ) ( __sw md `(.inout` ) {
            ? > ( string_len out ) 0 { ( string_push_str out `, ` ) } {}
            ( string_push_str out ( string_data ( __f1 `(%, .view)` ( string_data ( __ns j ) ) ) ) )
        } {}
        = j + j 1
    }
    ^ @ !String String { T out }
}

// (AGORA-1664) What an owned result of a stub holds where its type holds a
// view and its summary names nothing it holds, but names the parameters it
// may lend (`lkind`: slice_sub's option of a slice of its argument): a view
// of each. (C.Elab's lkHolds.)
@ __lk_holds TlMod m TlSt t → String {
    : String out ( string_new )
    ? | ! ( __has ( string_data . t res_ty ) `(.slice` ) ( __sw ( string_data . t res_ty ) `(.fn ` ) { ^ out } {}
    : s lk ( __sval m ( __name m . t p ) `lkind` `` )
    : ( Slice u ) b ( slice_of_str lk )
    : ~ i j 0
    ~ & < j ( slice_len [u] b ) < j ( __np m . t p ) {
        ? & != ( slice_byte b j ) 48 ! ( __int_ty ( __vtyd m . t p j `` ) ) {
            ? > ( string_len out ) 0 { ( string_push_str out `, ` ) } {}
            ( string_push_str out ( string_data ( __f1 `(%, .view)` ( string_data ( __ns j ) ) ) ) )
        } {}
        = j + j 1
    }
    ^ out
}

// (AGORA-2154) Does the type `ty` name the type `e`, or hold a closure or a
// recursion, which may? (C.Elab's namesTyB.)
@ __names_ty s ty s e → b {
    ^ | | ( __has ty e ) | ( __has ty `(.fn ` ) ( __has ty `.rv` ) | ( __has ty `(.mus ` ) ( __has ty `(.mup ` )
}

// (AGORA-2154) Is the type `ty` a `Vec` of `e`, or a struct with one in a
// field that names `e` nowhere but as the element of such a `Vec`?
// (C.Elab's inVecsB.)
@ __in_vecs s ty s e → b {
    ? ( __eq ty ( string_data ( __f1 `(.vec %)` e ) ) ) { ^ T } {}
    ? | ! ( __sw ty `(.prod ` ) ( __eq ty e ) { ^ F } {}
    // where the first of the pair ends
    : ( Slice u ) t ( slice_of_str ty )
    : i n ( slice_len [u] t )
    : ~ i k 7
    : ~ i d 0
    ~ & < k n | > d 0 != ( slice_byte t k ) 32 {
        : i c ( slice_byte t k )
        ? == c 40 { = d + d 1 } {}
        ? == c 41 { = d - d 1 } {}
        = k + k 1
    }
    : String a ( __sl ty 7 k )
    : String b ( __sl ty + k 1 - n 1 )
    : b ia ( __in_vecs ( string_data a ) e )
    : b ib ( __in_vecs ( string_data b ) e )
    ^ | & ia | ib ! ( __names_ty ( string_data b ) e ) & ib ! ( __names_ty ( string_data a ) e )
}

// (AGORA-2101) Is the result of `t`'s function of the type of an element of
// its parameter `j`, a `Vec`, or an option of one (`vec_get`'s, `vec_at`'s)?
// (AGORA-2154: or of a `Vec` in a field of `j`, a struct that names the type
// nowhere else?)
// Lent from `j`, it then lies inside the elements (`.inner`): it is neither
// the `Vec`'s handle nor a view of its buffer, which are of other types. The
// element's type holds no view, no closure and no recursion, and is not of
// numbers alone. (C.Elab's elemLends.)
@ __elem_lent TlMod m inout TlSt t i j → b {
    : s rt ( string_data . t res_ty )
    ?? ( __lean_ty m t ( __vtyd m . t p j `` ) ) {
        T pty → {
            : s pt ( string_data pty )
            : b opt & ! ( __in_vecs pt rt ) ( __sw rt `(.sum .int ` )
            : String el ? opt ( __sl rt 11 - ( nurl_str_len rt ) 1 ) ( string_from rt )
            : s e ( string_data el )
            ? ! ( __in_vecs pt e ) { ^ F } {}
            ? | | ( __has e `(.slice ` ) ( __has e `(.fn ` ) | | ( __has e `(.mus ` ) ( __has e `(.mup ` ) ( __has e `.rv` ) { ^ F } {}
            ^ ! ( __nums_only e )
        }
        F _ → { ^ F }
    }
}

// (AGORA-1664) Does the summary of function `p` say its result may lend a
// parameter that is no number (`lkind`, a digit each, 0 never)?
@ __may_lend TlMod m i p → b {
    : ( Slice u ) b ( slice_of_str ( __sval m ( __name m p ) `lkind` `` ) )
    : ~ i j 0
    ~ & < j ( slice_len [u] b ) < j ( __np m p ) {
        ? & != ( slice_byte b j ) 48 ! ( __int_ty ( __vtyd m p j `` ) ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

// (AGORA-2244) Is the place `op` a parameter that the function's result is lent
// from inside of (`.inner`, __elem_lent), or a field of one? (C.Elab's
// lentInsideB.)
@ __lent_inside TlMod m TlSt t s op → b {
    : i j ( __root_id op )
    ? | . t res_own | < j 0 >= j ( __np m . t p ) { ^ F } {}
    : String w ( __f1 `(%, .inner)` ( string_data ( __ns j ) ) )
    : ~ i k 0
    ~ < k ( vec_len [String] . t lends ) {
        ? ( __eq ( string_data ( vec_at [String] . t lends k ) ) ( string_data w ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __fn_lends TlSt t → String {
    : String lends ( string_new )
    : i nle ( vec_len [String] . t lends )
    : ~ i j 0
    ~ < j nle {
        ? > j 0 { ( string_push_str lends `, ` ) } {}
        ( string_push_str lends ( string_data ( vec_at [String] . t lends j ) ) )
        = j + j 1
    }
    ^ lends
}

// (AGORA-1674) A value of A2 type `ty`, of numbers alone and no sum, whose
// numbers are any numbers: the bindings that make it (`pre`) and its
// variable. (C.Elab's anyNumsS.)
@ __any_nums TlMod m inout TlSt t s ty Pre pre → !i String {
    ? ( __eq ty `.int` ) {
        : i v ( __fresh t )
        ( __pre_add pre v `.expr .any` )
        ^ @ !i String { T v }
    } {}
    ? ! ( __sw ty `(.prod ` ) { ^ @ !i String { F ( __u m . t p `a value of numbers with a choice in it, taken inout` ) } } {}
    : String a ( __sl ty 7 ( __ty_end ty 7 ) )
    : i k + 8 ( string_len a )
    : String b ( __sl ty k - ( nurl_str_len ty ) 1 )
    : i va \ ( __any_nums m t ( string_data a ) pre )
    : i vb \ ( __any_nums m t ( string_data b ) pre )
    : i v ( __fresh t )
    ( __pre_add pre v ( string_data ( __f2 `.pair % %` ( string_data ( __ns va ) ) ( string_data ( __ns vb ) ) ) ) )
    ^ @ !i String { T v }
}

// (AGORA-1644) A copy of `y`, a value of A2 type `ty`, of numbers and views
// alone: the bindings that make it (`pre`) and its variable. (C.Elab's
// viewCopyS.)
@ __view_copy TlMod m inout TlSt t s ty i y Pre pre → !i String {
    : i v0 ( __fresh t )
    ? ! ( __sw ty `(.prod ` ) {
        ( __pre_add pre v0 ( string_data ( __f1 ? ( __eq ty `.int` ) `.expr (.var %)` `.var %` ( string_data ( __ns y ) ) ) ) )
        ^ @ !i String { T v0 }
    } {}
    : i fb ( __fresh t )
    : String a ( __sl ty 7 ( __ty_end ty 7 ) )
    : i k + 8 ( string_len a )
    : String b ( __sl ty k - ( nurl_str_len ty ) 1 )
    ( __pre_add pre v0 ( string_data ( __f1 `.fst %` ( string_data ( __ns y ) ) ) ) )
    : i va \ ( __view_copy m t ( string_data a ) v0 pre )
    ( __pre_add pre fb ( string_data ( __f1 `.snd %` ( string_data ( __ns y ) ) ) ) )
    : i vb \ ( __view_copy m t ( string_data b ) fb pre )
    : i v ( __fresh t )
    ( __pre_add pre v ( string_data ( __f2 `.pair % %` ( string_data ( __ns va ) ) ( string_data ( __ns vb ) ) ) ) )
    ^ @ !i String { T v }
}

// Where the A2 type that starts at byte `at` of `ty` ends.
@ __ty_end s ty i at → i {
    : ( Slice u ) b ( slice_of_str ty )
    : i n ( slice_len [u] b )
    : ~ i d 0
    : ~ i k at
    ~ < k n {
        : i c ( slice_byte b k )
        ? == c 40 { = d + d 1 } {}
        ? == c 41 { ? == d 0 { ^ k } {} = d - d 1 ? == d 0 { ^ + k 1 } {} } {}
        ? & == c 32 == d 0 { ^ k } {}
        = k + k 1
    }
    ^ n
}

// (AGORA-1674) Is parameter `j` of function `q` a value of numbers alone it
// takes `inout`: its A2 type, or ""?
@ __nums_inout TlMod m inout TlSt t i q i j → String {
    ? == 0 & ( __vflags m q j ) 2 { ^ ( string_new ) } {}
    ?? ( __lean_ty m t ( __vtyd m q j `` ) ) {
        T ty → { ? ( __nums_only ( string_data ty ) ) { ^ ty } {} }
        F _ → {}
    }
    ^ ( string_new )
}

// (AGORA-1674) The copies of its own a body makes of the numbers it takes
// `inout`, before its statements: each parameter stands for its copy from
// there on (`ren_k`). (C.Elab's fnElab, `Ctx.nio`.)
@ __nums_entry TlMod m inout TlSt t Pre pre → !b String {
    ? . t closure { ^ @ !b String { T F } } {}
    : ~ i j 0
    ~ < j . t np {
        : String ty ( __nums_inout m t . t p j )
        ? > ( string_len ty ) 0 {
            ? g_tl_vals { ^ @ !b String { F ( __u m . t p `a number taken inout (values)` ) } } {}
            : ~ i v 0
            ? ( __eq ( string_data ty ) `.int` ) {
                = v ( __fresh t )
                ( __pre_add pre v ( string_data ( __f1 `.expr (.var %)` ( string_data ( __ns j ) ) ) ) )
            } { = v \ ( __any_nums m t ( string_data ty ) pre ) }
            ( vec_push [i] . t ren_k j )
            ( vec_push [i] . t ren_v v )
        } {}
        = j + j 1
    }
    ^ @ !b String { T T }
}

// (AGORA-1674) What follows a call of function `q` that takes argument `j`,
// a value of numbers alone, `inout`: the caller's variable, or the field of a
// struct it was read from, holds any number now. (C.Elab's numsAfterS.)
@ __nums_after TlMod m inout TlSt t i q i j s op → !String String {
    : String ty ( __nums_inout m t q j )
    ? == ( string_len ty ) 0 { ^ ( __ok ( string_new ) ) } {}
    ? g_tl_vals { ^ @ !String String { F ( __u m . t p `a number handed over inout (values)` ) } } {}
    ? ( __vref op ) {
        : i x ( __var t ( __pint_from op 1 ) )
        ? ( __eq ( string_data ty ) `.int` ) { ^ ( __ok ( __f1 `(.assign % (.expr .any))` ( string_data ( __ns x ) ) ) ) } {}
        : Pre pre ( __pre_new )
        : i v \ ( __any_nums m t ( string_data ty ) pre )
        ^ ( __ok ( __wrap pre ( string_data ( __f2 `(.assign % (.var %))` ( string_data ( __ns x ) ) ( string_data ( __ns v ) ) ) ) ) )
    } {}
    : i k ( __fstore_field m t op )
    ? < k 0 { ^ @ !String String { F ( __u m . t p ( string_data ( __f1 `the place % handed over inout` op ) ) ) } } {}
    : i y ( __root_id op )
    ^ ( __fstore m t op y k ( __nf m ( __sfields m ( __vty m . t p y ) ) ) )
}

// (AGORA-2168) A body whose last statement is a loop that nothing leaves but
// the function's `ret`s (`~ T { … }` with no `break`, marked where it was
// made): a panic after it, which no run comes to. The checker takes the end of
// what cannot go on to be where an exit left, the function's result set; the
// loop's own end is its beginning, where it is not. The marks taken out.
// (C.Elab's deadEnd.)
@ __dead_end s inner b res → String {
    : s mark `(.block (.loop  `
    : ( Slice u ) t ( slice_of_str inner )
    : i n ( slice_len [u] t )
    : ~ i at -1
    ~ res {
        : i f ( slice_find_bytes t + at 1 ( slice_of_str mark ) )
        ? < f 0 { break } {}
        = at f
    }
    : ~ String out ( string_from inner )
    ? >= at 0 {
        : ~ i d 0
        : ~ i e at
        ~ < e n {
            : i c ( slice_byte t e )
            = e + e 1
            ? == c 40 { = d + d 1 } {}
            ? == c 41 { = d - d 1 ? == d 0 { break } {} } {}
        }
        : ~ b last T
        : ~ i k e
        ~ & last < k n { = last == ( slice_byte t k ) 41 = k + k 1 }
        ? last {
            = out ( __sl inner 0 at )
            ( string_push_str out `(.seq ` )
            ( string_push_str out ( string_data ( __sl inner at e ) ) )
            ( string_push_str out ` .panic)` )
            ( string_push_str out ( string_data ( __from inner e ) ) )
        } {}
    } {}
    ^ ( string_replace out mark `(.block (.loop ` )
}

// Fn.lean: the function as A2's `Fn`.
@ __lean TlMod m inout TlSt t → !String String {
    : i p . t p
    : ( Vec i ) all ( vec_new [i] )
    : i nl ( __nl m p )
    : ~ i j 0
    ~ < j nl { ( vec_push [i] all j ) = j + j 1 }
    // (a `void` function may fall off its end: its result is the unit)
    : String tail ? ( __eq ( __ret m p ) `void` ) ( __f1 `(.assign % (.expr (.lit 0)))` ( string_data ( __ns . t rslot ) ) ) ( string_from `.skip` )
    : Pre npre ( __pre_new )
    : b _ne \ ( __nums_entry m t npre )
    : ~ String inner \ ( __stmts m t all 0 nl ( string_data tail ) )
    // (every literal temporary is bound at the statement that consumes it:
    // __stmts leaves none)
    ? > + ( vec_len [i] . t lits ) ( vec_len [i] . t cpv ) 0 { = g_tl_unread T ^ @ !String String { F ( string_from `internal: a literal temporary bound by no statement` ) } } {}
    ? . t lnd { = inner ( __dead_end ( string_data inner ) ( __eq ( string_data tail ) `.skip` ) ) } {}
    ? . t closure { = inner \ ( __read_caps m t ( string_data inner ) ) } {}
    = inner ( __wrap npre ( string_data inner ) )
    : String body ( __f1 `(.block %)` ( string_data inner ) )
    : String params \ ( __fn_params m t )
    : String lends ( __fn_lends t )
    : s own ? . t res_own `true` `false`
    : String rh ( __free_holds own ( string_data . t res_ty ) \ ( __rholds m t lends ) )
    : String a ( __f5 `{ params := [%], resTy := %, resOwn := %, lends := [%], rholds := [%],\n` ( string_data params ) ( string_data . t res_ty ) own ( string_data lends ) ( string_data rh ) )
    : ~ String oh ( string_new )
    ? ! . t closure {
        : ( Vec String ) modes \ ( __param_modes m t )
        = oh ( __out_holds m ( __name m p ) modes 0 )
    } {
        // (a closure's code: its type's union, past the environment)
        : i ci ( vec_at [i] . m code_cu p )
        ? >= ci 0 {
            : ( Vec String ) cms \ ( __code_modes m t )
            = oh ( __holds_of ( vec_at [( Vec i )] . m cu_pair ci ) cms 1 )
        } {}
    }
    ^ ( __ok ( __f4 `%    outHolds := [%], body := %, nvars := % }` ( string_data a ) ( string_data oh ) ( string_data body ) ( string_data ( __ns + . t next 1 ) ) ) )
}

// ── The program ──────────────────────────────────────────────────────

// (AGORA-1678) May function `f` hand back what it was handed, its summary
// says (`retclo`, `retcap`, `ret_alias`, a digit of `lkind`; one not
// finished says nothing: it may)? (C.Elab's handsBackB.)
@ __hands_back TlMod m s f → b {
    ? ! ( __eq ( __sval m f `body_done` `` ) `1` ) { ^ T } {}
    ? | | ( __shas m f `retclo` ) ( __shas m f `retcap` ) ( __shas m f `ret_alias` ) { ^ T } {}
    : ( Slice u ) b ( slice_of_str ( __sval m f `lkind` `` ) )
    : ~ i j 0
    ~ < j ( slice_len [u] b ) { ? != ( slice_byte b j ) 48 { ^ T } {} = j + j 1 }
    ^ F
}

// (AGORA-1678) May function `p` hand back a value made from variable `x`,
// bound at line `li`: into another variable that is no number (a move, a
// literal, a payload, the result of a call that may hand back what it was
// handed, __hands_back), then a `ret` of one? Twice over the lines after it,
// for a loop. (C.Elab's leavesFnB.)
@ __clo_leaves TlMod m i p i li i x → b {
    : i nl ( __nl m p )
    : ( Vec i ) ts ( vec_new [i] )
    ( vec_push [i] ts x )
    : ~ i round 0
    ~ < round 2 {
        : ~ i l ( __next_any m p ts + li 1 )
        ~ < l nl {
            : i nw ( __nw m p l )
            : s w0 ( __wd m p l 0 )
            ? >= nw 2 {
                ? | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) {
                    ? ( __in ts ( __root_id ( __wd m p l 1 ) ) ) { ^ T } {}
                } {
                    : b lt ( __eq w0 `let` )
                    ? | lt ( __eq w0 `assign` ) {
                        : ~ b hit F
                        : ~ i j 2
                        ~ & ! hit < j nw { = hit ( __in ts ( __root_id ( __wd m p l j ) ) ) = j + j 1 }
                        // (a call that hands nothing it was handed back)
                        ? & & hit > nw 3 ( __eq ( __wd m p l 2 ) `call` ) { = hit ( __hands_back m ( __wd m p l 3 ) ) } {}
                        ? hit {
                            : i k ? lt ( __pint ( __wd m p l 1 ) ) ( __root_id ( __wd m p l 1 ) )
                            ? & & >= k 0 ! ( __in ts k ) ! ( __int_ty ( __vtyd m p k `` ) ) { ( vec_push [i] ts k ) } {}
                        } {}
                    } {}
                }
            } {}
            = l ( __next_any m p ts + l 1 )
        }
        = round + round 1
    }
    ^ F
}

// (AGORA-1678) Does the core IR say that an environment of closure code `q`
// owns its capture `j` (in the code's order): taken over (flag 4), given away
// by the body (64), or returned where it is made (2048)? (C.Elab's capOwnedB.)
@ __cap_owned TlMod m i q i j → b {
    ? < q 0 { ^ F } {}
    : ( Vec i ) ids ( __ids_sorted m q )
    : ~ i c 0
    : ~ i k 0
    ~ < k ( vec_len [i] ids ) {
        : i id ( vec_at [i] ids k )
        ? == ( __vkind m q id ) 3 {
            ? == c j { ^ != 0 & ( __vflags_raw m q id ) 2116 } {}
            = c + c 1
        } {}
        = k + k 1
    }
    ^ F
}

// moved_caps: per closure code, the captures (its kind-3 variables) that
// every literal of it moves into the environment: the creating function
// releases the binding nowhere and reads it no more after the literal
// (AGORA-994). Raw text (`i8*`) is never one: it is no handle, so codegen
// copies its pointer into the environment and the binding's scope releases
// it (`__is_handle_ty`); the capture is a view of the binding (AGORA-1076:
// a closure handed back over a local raw string reads freed memory, as
// nurlc says).
// (AGORA-1678) A closure of `code` the function may hand back moves a
// capture in only where the IR says that its environment owns it
// (__cap_owned, __clo_leaves; C.Elab's isMovedQ).
@ __moved_caps TlMod m → ( Vec ( Vec i ) ) {
    : i nf ( vec_len [i] . m prog )
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    : ( Vec b ) seen ( vec_new [b] )
    : ~ i q 0
    ~ < q nf { ( vec_push [( Vec i )] out ( vec_new [i] ) ) ( vec_push [b] seen F ) = q + q 1 }
    : ~ i p 0
    ~ < p nf {
        : i nl ( __nl m p )
        : ~ i li 0
        ~ < li nl {
            ? & & >= ( __nw m p li ) 5 ( __eq ( __wd m p li 0 ) `let` ) ( __eq ( __wd m p li 2 ) `closure` ) {
                : s code ( __wd m p li 3 )
                : i n ( __pcount ( __wd m p li 4 ) )
                : ( Vec i ) moved ( vec_new [i] )
                : ~ i j 0
                ~ & < j n < + 5 j ( __nw m p li ) {
                    : s op ( __wd m p li + 5 j )
                    ? ( __vref op ) {
                        // (only a binding of the function's own, a local or a
                        // temporary, is moved)
                        : i kd ( __vkind m p ( __pint_from op 1 ) )
                        ? & | == kd 1 == kd 2 ! ( __eq ( __vtyd m p ( __pint_from op 1 ) `` ) `i8*` ) {
                            : i y ( __pint_from op 1 )
                            : b gone | ( __dropped m p y ( string_data ( __from op 1 ) ) ) ( __read_after m p li y op )
                            // (AGORA-1678: not one the function may hand
                            // back, where the IR does not say that the
                            // environment owns the capture: nurlc's holds
                            // the handle, and the frame releases the value)
                            ? & ! gone | ( __cap_owned m ( __mget . m names code ) j ) ! ( __clo_leaves m p li ( __pint ( __wd m p li 1 ) ) ) { ( vec_push [i] moved j ) } {}
                        } {}
                    } {}
                    = j + j 1
                }
                : i ci ( __mget . m names code )
                ? >= ci 0 {
                    ? ( vec_at [b] seen ci ) {
                        // the intersection with the literals before
                        : ( Vec i ) prev ( vec_at [( Vec i )] out ci )
                        : ( Vec i ) both ( vec_new [i] )
                        : i npv ( vec_len [i] prev )
                        : ~ i k 0
                        ~ < k npv {
                            ? ( __in moved ( vec_at [i] prev k ) ) { ( vec_push [i] both ( vec_at [i] prev k ) ) } {}
                            = k + k 1
                        }
                        ( vec_put [( Vec i )] out ci both )
                    } {
                        ( vec_put [( Vec i )] out ci moved )
                        ( vec_put [b] seen ci T )
                    }
                } {}
            } {}
            = li + li 1
        }
        = p + p 1
    }
    ^ out
}

// The variables' flags of each program function: a parameter the walk
// inferred consumed (`sink=`) or kept (`keeps=`) is one the callee takes
// over, as a declared `sink` is (AGORA-994).
// (AGORA-1187) A summary's value of `key`, "" where it has none.
@ __cs_val CoreSum sm s key → s {
    : i k ( core_sum_key sm key )
    ? < k 0 { ^ `` } {}
    ^ ( string_data ( vec_at [String] . sm vals k ) )
}

// (AGORA-1187) Does a summary's value of `key` hold the word of `j` (as
// nurlc writes a number: no leading zero; C.Elab's sumHasWord)?
@ __cs_word CoreSum sm s key i j → b {
    : ( Vec String ) ws ( vec_new [String] )
    : ( Slice u ) t ( slice_of_str ( __cs_val sm key ) )
    ( core_split_words t 0 ( slice_len [u] t ) ws )
    ^ ( __sin ws ( string_data ( __ns j ) ) )
}

// (AGORA-1187) The parameters a summary's `rviews` names (after the `:`,
// between commas or blanks, one at least), each once: `k`, its own buffer or
// handle, and (AGORA-1758) `%k`, what it views itself; none where any word
// is another (`^k`), or longer than 18 digits (a number past what an index
// is read as, never wrapped). (C.Elab's rvNamed.)
@ __cs_rv_named CoreSum sm → ( Vec i ) {
    : ( Vec i ) none ( vec_new [i] )
    : ( Vec i ) out ( vec_new [i] )
    : ( Slice u ) t ( slice_of_str ( __cs_val sm `rviews` ) )
    : i n ( slice_len [u] t )
    : ~ i a 0
    ~ & < a n == ( slice_byte t a ) 58 { = a + a 1 }
    ~ < a n {
        : ~ i z a
        ~ & < z n & != ( slice_byte t z ) 44 != ( slice_byte t z ) 32 { = z + z 1 }
        ? > z a {
            : ~ i x ? == ( slice_byte t a ) 37 + a 1 a
            ? | == z x > - z x 18 { ^ none } {}
            : ~ i v 0
            ~ < x z {
                : i c ( slice_byte t x )
                ? | < c 48 > c 57 { ^ none } {}
                = v + * v 10 - c 48
                = x + x 1
            }
            ? ! ( __in out v ) { ( vec_push [i] out v ) } {}
        } {}
        = a + z 1
    }
    ^ out
}

// (AGORA-1187) Does a function keep its parameter `j` only in the value it
// hands back, as a view: its summary's `keeps` names it, `sink` and
// `escapes` do not, its `rviews` (each a parameter's own buffer) names it,
// and no answer aliases, copies, is lent or per call, owned or a closure
// (no `ret_alias`, `retdyn`, `ret_owned`, `ret_unowned=1`, `retclo`)?
// `mk_pair`'s `s k` stored in the struct it hands back. Such a parameter is
// a view, not a `sink` (__flags, __view_param_at), and the result holds it
// (__svr_ks). (C.Elab's svrKeepB.)
@ __svr_keep CoreSum sm i j → b {
    ? | | ! ( __cs_word sm `keeps` j ) ( __cs_word sm `sink` j ) ( __cs_word sm `escapes` j ) { ^ F } {}
    ? | | >= ( core_sum_key sm `ret_alias` ) 0 >= ( core_sum_key sm `ret_owned` ) 0 >= ( core_sum_key sm `retclo` ) 0 { ^ F } {}
    ? | ( __eq ( __cs_val sm `retdyn` ) `1` ) ( __eq ( __cs_val sm `ret_unowned` ) `1` ) { ^ F } {}
    ^ ( __in ( __cs_rv_named sm ) j )
}

// (AGORA-1187) Is `f` a function of the module handing back a struct that
// holds views of raw-text parameters (__svr_ks): an owned result, no view.
@ __svr_fn TlMod m s f → b {
    : i q ( __mget . m names f )
    ? < q 0 { ^ F } {}
    ^ > ( vec_len [i] ( __svr_ks m q ) ) 0
}

// (AGORA-1758) Does function `p` hand back a slice of numbers whose `rviews`
// names parameters only, each one `lkind` or `retptr` names too (`mt_key`'s
// window of a buffer in its argument): what `__fn_sig_init` reads as a lent
// slice, a borrow of each? (C.Elab's lentSliceB.)
@ __lent_slice_fn TlMod m i p → b {
    : s rt ( __ret m p )
    ? | ! ( __sw rt `%Slice__` ) ! ( __int_ty ( string_data ( __from rt 8 ) ) ) { ^ F } {}
    : s nm ( __name m p )
    ? ( __sw nm `__closure_` ) { ^ F } {}
    : i si ( core_sum_index . m ir nm )
    ? < si 0 { ^ F } {}
    : CoreSum sm ( vec_at [CoreSum] . . m ir sums si )
    ? ! ( __cs_plain_res sm ) { ^ F } {}
    : ( Vec i ) ks ( __cs_rv_named sm )
    : i nk ( vec_len [i] ks )
    ? == nk 0 { ^ F } {}
    : ( Slice u ) lk ( slice_of_str ( __cs_val sm `lkind` ) )
    : ~ i q 0
    ~ < q nk {
        : i k ( vec_at [i] ks q )
        : b lent & < k ( slice_len [u] lk ) & >= ( slice_byte lk k ) 49 <= ( slice_byte lk k ) 57
        ? | >= k ( __np m p ) ! | lent ( __cs_word sm `retptr` k ) { ^ F } {}
        = q + q 1
    }
    ^ T
}

// (AGORA-1758) Does no answer alias, or come per call, or as a closure or
// marked owned or as a view of nothing (`__svr_keep`'s keys)?
@ __cs_plain_res CoreSum sm → b {
    ^ ! | | | | >= ( core_sum_key sm `ret_alias` ) 0 >= ( core_sum_key sm `ret_owned` ) 0 >= ( core_sum_key sm `retclo` ) 0
    ( __eq ( __cs_val sm `retdyn` ) `1` ) ( __eq ( __cs_val sm `ret_unowned` ) `1` )
}

// `__svr_keep` of function `f` of the module.
@ __svr_keep_m TlMod m s f i j → b {
    : i si ( core_sum_index . m ir f )
    ? < si 0 { ^ F } {}
    ^ ( __svr_keep ( vec_at [CoreSum] . . m ir sums si ) j )
}

// (AGORA-1187) The parameters a struct handed back holds views of: a
// function handing back other than raw text whose `rviews` names
// parameters, each one below `np`, of raw text (`i8*`), that it keeps only
// there (__svr_keep), or (AGORA-1758), where it hands back a named struct,
// of any type but a number (`( slice_from_vec [u] buf )` in a cursor). None
// otherwise. Its result is owned, and holds a
// view of each (__rholds; C.Elab's svrKs).
@ __svr_ks TlMod m i p → ( Vec i ) {
    : ( Vec i ) none ( vec_new [i] )
    : s nm ( __name m p )
    : s rt ( __ret m p )
    ? | ( __eq rt `i8*` ) ( __sw nm `__closure_` ) { ^ none } {}
    : i si ( core_sum_index . m ir nm )
    ? < si 0 { ^ none } {}
    // (AGORA-1758: a struct or an enum of its own name)
    : b wide & ( __sw rt `%` ) ! | | ( __sw rt `%Slice__` ) ( __sw rt `%Vec__` ) ( __eq rt `%String` )
    : CoreSum sm ( vec_at [CoreSum] . . m ir sums si )
    : ( Vec i ) ks ( __cs_rv_named sm )
    ? == 0 ( vec_len [i] ks ) { ^ none } {}
    : ~ i q 0
    ~ < q ( vec_len [i] ks ) {
        : i k ( vec_at [i] ks q )
        ? >= k ( __np m p ) { ^ none } {}
        // (raw text: kept there. AGORA-1758: any other parameter but a
        // number, a slice, a buffer, a struct holding one: kept there, or
        // only viewed)
        : b txt ( __eq ( __vtyd m p k `` ) `i8*` )
        ? & ! ( __svr_keep sm k ) | txt | ( __cs_word sm `keeps` k ) | ( __cs_word sm `sink` k ) ( __cs_word sm `escapes` k ) { ^ none } {}
        ? & ! txt | | ( __int_ty ( __vtyd m p k `` ) ) ! wide ! ( __cs_plain_res sm ) { ^ none } {}
        = q + q 1
    }
    ^ ks
}

@ __flags CoreIR ir ( Vec i ) prog ( Vec ( Vec i ) ) sinkp → ( Vec ( Vec i ) ) {
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    : i nf ( vec_len [i] prog )
    : ~ i p 0
    ~ < p nf {
        : CoreFn fn ( vec_at [CoreFn] . ir fns ( vec_at [i] prog p ) )
        : ( Vec i ) fl ( vec_new [i] )
        : i nv ( vec_len [i] . fn vids )
        : ~ i k 0
        ~ < k nv {
            ( vec_push [i] fl . ( vec_at [CoreVar] . fn vars ( vec_at [i] . fn vrec k ) ) flags )
            = k + k 1
        }
        : ( Vec i ) sk ( vec_new [i] )
        : i si ( core_sum_index ir ( string_data . fn name ) )
        ? >= si 0 {
            : CoreSum sm ( vec_at [CoreSum] . ir sums si )
            : ( Vec String ) ws ( vec_new [String] )
            : i ks ( core_sum_key sm `sink` )
            ? >= ks 0 {
                : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] . sm vals ks ) ) )
                ( core_split_words t 0 ( slice_len [u] t ) ws )
            } {}
            : i kk ( core_sum_key sm `keeps` )
            ? >= kk 0 {
                : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] . sm vals kk ) ) )
                ( core_split_words t 0 ( slice_len [u] t ) ws )
            } {}
            : i nw ( vec_len [String] ws )
            = k 0
            ~ < k nw {
                : s w ( string_data ( vec_at [String] ws k ) )
                ? ( __isdig w ) {
                    // (past 64 bits: past every parameter count)
                    : i v ( __pidx w )
                    // (AGORA-1187: not one kept only in the value handed
                    // back, a view the result holds: __svr_keep)
                    ? & & >= v 0 & < v . fn np ! ( __in sk v ) ! ( __svr_keep sm v ) { ( vec_push [i] sk v ) } {}
                } {}
                = k + k 1
            }
        } {}
        ( vec_push [( Vec i )] out fl )
        ( vec_push [( Vec i )] sinkp sk )
        = p + p 1
    }
    ^ out
}

// AGORA-1293: is variable `id` of function `p` a temporary (kind 2) bound
// once, by a closure literal (`let id closure code …`)?
@ __clo_temp_lit TlMod m i p i id → b {
    ? != ( __vkind m p id ) 2 { ^ F } {}
    // (each binding and store by the number its word parses to: __nid,
    // __root_id)
    : i nl ( __nl m p )
    : ~ i nb 0
    : ~ b lit F
    : ~ i l ( __next_line m p id 0 )
    ~ < l nl {
        ? & >= ( __nw m p l ) 3 & ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) id {
            = nb + nb 1
            = lit ( __eq ( __wd m p l 2 ) `closure` )
        } {}
        ? & >= ( __nw m p l ) 2 & ( __eq ( __wd m p l 0 ) `assign` ) == ( __root_id ( __wd m p l 1 ) ) id { = nb + nb 2 } {}
        = l ( __next_line m p id + l 1 )
    }
    ^ & lit == nb 1
}

// Does function `fn`'s body call a closure: a `callind` line, as an
// `eval`, a `let` or an `assign` (`callind` its second or third word)?
@ __cf_callind CoreFn fn → b {
    : i nl - ( vec_len [i] . fn wstart ) 1
    : ~ i l 0
    ~ < l nl {
        : i nw ( core_nwords fn l )
        ? & > nw 1 ( __eq ( core_word fn l 1 ) `callind` ) { ^ T } {}
        ? & > nw 2 ( __eq ( core_word fn l 2 ) `callind` ) { ^ T } {}
        = l + l 1
    }
    ^ F
}

// AGORA-1293: per function of the IR, may its body, as nurlc wrote it, call
// a closure: a `callind` line of its own (`__cf_callind`), or a call of a
// function that may (a library function that hands a closure on to one
// that runs it, `heap_free_with` to `vec_each`)? The least such set: each
// call read once (callee and caller), the callers grouped by callee, and
// each function found to call one marks its callers in turn.
@ __clo_callers CoreIR ir → ( Vec b ) {
    : i nall ( vec_len [CoreFn] . ir fns )
    : ( HashMap String i ) ix ( map_new [String i] )
    : ( Vec b ) out ( vec_new [b] )
    : ~ i k 0
    ~ < k nall {
        : CoreFn fn ( vec_at [CoreFn] . ir fns k )
        ( __mset ix ( string_data . fn name ) k )
        ( vec_push [b] out ( __cf_callind fn ) )
        = k + k 1
    }
    // each call of a function of the IR: its callee and its caller
    : ( Vec i ) eg ( vec_new [i] )
    : ( Vec i ) ek ( vec_new [i] )
    = k 0
    ~ < k nall {
        : CoreFn fn ( vec_at [CoreFn] . ir fns k )
        : i nl - ( vec_len [i] . fn wstart ) 1
        : ~ i l 0
        ~ < l nl {
            : i nw ( core_nwords fn l )
            : ~ i j 0
            ~ < + j 1 nw {
                ? ( __eq ( core_word fn l j ) `call` ) {
                    : i g ( __mget ix ( core_word fn l + j 1 ) )
                    ? >= g 0 { ( vec_push [i] eg g ) ( vec_push [i] ek k ) } {}
                } {}
                = j + j 1
            }
            = l + l 1
        }
        = k + k 1
    }
    // the callers grouped by callee: callee g's are at [at g, at g+1) of `by`
    : i ne ( vec_len [i] eg )
    : ( Vec i ) at ( vec_new [i] )
    = k 0
    ~ <= k nall { ( vec_push [i] at 0 ) = k + k 1 }
    : ~ i e 0
    ~ < e ne {
        : i g1 + ( vec_at [i] eg e ) 1
        : b _c ( vec_set [i] at g1 + ( vec_at [i] at g1 ) 1 )
        = e + e 1
    }
    = k 0
    ~ < k nall {
        : b _p ( vec_set [i] at + k 1 + ( vec_at [i] at + k 1 ) ( vec_at [i] at k ) )
        = k + k 1
    }
    : ( Vec i ) fill ( vec_new [i] )
    : ( Vec i ) by ( vec_new [i] )
    = k 0
    ~ < k nall { ( vec_push [i] fill ( vec_at [i] at k ) ) = k + k 1 }
    = e 0
    ~ < e ne { ( vec_push [i] by 0 ) = e + e 1 }
    = e 0
    ~ < e ne {
        : i g ( vec_at [i] eg e )
        : i q ( vec_at [i] fill g )
        : b _b ( vec_set [i] by q ( vec_at [i] ek e ) )
        : b _f ( vec_set [i] fill g + q 1 )
        = e + e 1
    }
    // from each function found to call a closure, its callers in turn
    : ( Vec i ) work ( vec_new [i] )
    = k 0
    ~ < k nall {
        ? ( vec_at [b] out k ) { ( vec_push [i] work k ) } {}
        = k + k 1
    }
    : ~ i w 0
    ~ < w ( vec_len [i] work ) {
        : i g ( vec_at [i] work w )
        : ~ i q ( vec_at [i] at g )
        : i qe ( vec_at [i] at + g 1 )
        ~ < q qe {
            : i c ( vec_at [i] by q )
            ? ! ( vec_at [b] out c ) {
                : b _s ( vec_set [b] out c T )
                ( vec_push [i] work c )
            } {}
            = q + q 1
        }
        = w + w 1
    }
    ^ out
}

// Does program function `p`'s own body, as nurlc wrote it, call a closure,
// itself or through a function it calls (`__clo_callers`, read before a
// library function's statements are left out: TlMod's `libclo`)?
@ __has_callind TlMod m i p → b { ^ ( vec_at [b] . m libclo ( __cf m p ) ) }

// Does function `f` run its closure parameter `j` and no more: its summary's
// `invoke_only` (nurlc verified, or declares, that it keeps it nowhere and
// hands it to nothing that may), and no `keeps`, `stores`, `escapes` or `sink`
// of it?
@ __only_runs TlMod m s f i j → b {
    ^ && && && && ( __sum_has_word m f `invoke_only` j ) ! ( __sum_has_word m f `keeps` j ) ! ( __sum_has_word m f `stores` j ) ! ( __sum_has_word m f `escapes` j ) ! ( __sum_has_word m f `sink` j )
}

// AGORA-1293: the closure values each program function hands to a library
// function that keeps them. A function of the standard library's whose
// body calls no closure, itself or through a function it calls (no
// `callind`, `__clo_callers`), takes a closure parameter over to keep it,
// or hands it on to one that keeps it; not where its summary says it only
// runs it (`__only_runs`, AGORA-2171: `recover`, whose closure the runtime
// runs at once): a router's handler is stored in the route's cell (`Shared RouteImpl`), whose payload holds closures of
// class `send` (`__lean_ty`). Its closure parameters are of class `send`,
// and so is each closure value a call hands it: the argument, through its
// `use` copies back to its literal (`let v closure code …`), no binding of
// the chain given another value. A pack of class `send` holds no view and
// captures nothing by name: the checker asks it (`Cross.Fits`) where the
// literal is made.
@ __cell_scan TlMod m → ( Vec ( Vec i ) ) {
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    : i nf ( vec_len [i] . m prog )
    : ~ i p 0
    ~ < p nf {
        : ( Vec i ) cv ( vec_new [i] )
        ? & ( __sw ( __file m p ) `stdlib/` ) ! ( __has_callind m p ) {
            : i np ( __np m p )
            : ~ i k 0
            ~ < k np {
                : ( Vec String ) sig ( vec_new [String] )
                ?? ( __clo_sig ( __vty m p k ) sig ) { T isclo → { ? & isclo ! ( __only_runs m ( __name m p ) k ) { ( vec_push [i] cv k ) } {} } F _e → {} }
                = k + k 1
            }
        } {}
        ( vec_push [( Vec i )] out cv )
        = p + p 1
    }
    // the callers: an argument at a closure parameter of class `send`
    = p 0
    ~ < p nf {
        : i nl ( __nl m p )
        : ~ i l 0
        ~ < l nl {
            : i nw ( __nw m p l )
            : ~ i cw -1
            ? & >= nw 4 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `call` ) { = cw 3 } {}
            ? & >= nw 3 & ( __eq ( __wd m p l 0 ) `eval` ) ( __eq ( __wd m p l 1 ) `call` ) { = cw 2 } {}
            ? >= cw 0 {
                : i g ( __mget . m names ( __wd m p l cw ) )
                ? & >= g 0 > ( vec_len [i] ( vec_at [( Vec i )] out g ) ) 0 {
                    : ( Vec i ) gv ( vec_clone [i] ( vec_at [( Vec i )] out g ) )
                    : ~ i a 0
                    ~ < + + cw 2 a nw {
                        : s op ( __wd m p l + + cw 2 a )
                        ? & ( __in gv a ) ( __vref op ) {
                            : ( Vec i ) chain ( __clo_chain m p ( __nid ( string_data ( __from op 1 ) ) ) )
                            : ( Vec i ) mine ( vec_at [( Vec i )] out p )
                            : ~ i q 0
                            ~ < q ( vec_len [i] chain ) {
                                ? ! ( __in mine ( vec_at [i] chain q ) ) { ( vec_push [i] ( vec_at [( Vec i )] out p ) ( vec_at [i] chain q ) ) } {}
                                = q + q 1
                            }
                        } {}
                        = a + a 1
                    }
                } {}
            } {}
            = l + l 1
        }
        = p + p 1
    }
    ^ out
}

// The bindings of closure value `id` in program function `p`, through its
// `let v use w` copies back to its literal (`let v closure code …`), none
// given another value (no `assign` names one); empty where the chain does
// not end at a literal (a parameter, a call's answer).
@ __clo_chain TlMod m i p i id0 → ( Vec i ) {
    : ( Vec i ) chain ( vec_new [i] )
    : i nl ( __nl m p )
    : ~ i id id0
    : ~ i steps 0
    : ~ b lit F
    : ~ b go T
    ~ & go < steps nl {
        = steps + steps 1
        : i d ( __bound_at m p id )
        ? >= d nl { = go F } {
            ( vec_push [i] chain id )
            : s h ( __wd m p d 2 )
            ? & & ( __eq h `use` ) == ( __nw m p d ) 4 ( __vref ( __wd m p d 3 ) ) {
                = id ( __nid ( string_data ( __from ( __wd m p d 3 ) 1 ) ) )
            } {
                = lit & ( __eq h `closure` ) >= ( __nw m p d ) 4
                = go F
            }
        }
    }
    ? ! lit { ^ ( vec_new [i] ) } {}
    ~ k chain { ? ( __ever_assigned m p k ) { ^ ( vec_new [i] ) } {} }
    ^ chain
}

// A3: the spawns of each program function: `call thread_spawn_owned 1 vC`
// whose closure value vC is, through `let v use w` copies, a literal of
// the function (`let v closure code …`), no binding of the chain assigned.
// Every value of the chain goes to sendv (its code to sendc), each code to
// spawned (once). T when the program spawns at all.
// A count word, 0 where it is not one (__wellformed refuses it later).
@ __wcount s w → i { ^ ? ( __int_syntax w ) ( __pcount w ) 0 }

// The word positions of line l that are operands or places (a call's
// callee, a count, a variant, a field name and the like are not): what a
// statement reads or writes.
@ __operand_words TlMod m i p i l → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i nw ( __nw m p l )
    : s w ( __wd m p l 0 )
    // (`assign <place> …`, `if/match/loopcond/ret <op>`, `foreach <x> <op>`)
    ? | | | | ( __eq w `assign` ) ( __eq w `if` ) ( __eq w `match` ) ( __eq w `loopcond` ) ( __eq w `ret` ) { ( vec_push [i] out 1 ) } {}
    ? ( __eq w `foreach` ) { ( vec_push [i] out 2 ) } {}
    : i off ( __wf_rv m p l )
    ? & >= off 0 < off nw {
        : s h ( __wd m p l off )
        : ~ i from -1
        : ~ i cnt 0
        ? | ( __eq h `use` ) ( __eq h `payload` ) { = from + off 1 = cnt 1 } {}
        ? | | | ( __eq h `call` ) ( __eq h `closure` ) ( __eq h `agg` ) ( __eq h `opaque` ) {
            ? < + off 2 nw { = from + off 3 = cnt ( __wcount ( __wd m p l + off 2 ) ) } {}
        } {}
        ? | ( __eq h `callind` ) ( __eq h `scalar` ) {
            ? < + off 1 nw { = from + off 2 = cnt ( __wcount ( __wd m p l + off 1 ) ) } {}
        } {}
        : ~ i j 0
        ~ & & >= from 0 < j cnt < + from j nw {
            ( vec_push [i] out + from j )
            = j + j 1
        }
    } {}
    ^ out
}

// Does line l name one of `chain`'s variables as an operand (a whole
// variable `v<id>`, or the root of a place `v<id>/…`) other than where it
// may: the spawn line `sl` its argument chain[0], the copy line dl[i] of
// chain[i] its source chain[i + 1]?
@ __names_chain TlMod m i p i l ( Vec i ) chain ( Vec i ) dl i sl → b {
    : ( Vec i ) ops ( __operand_words m p l )
    : i no ( vec_len [i] ops )
    : i nc ( vec_len [i] chain )
    : ~ i q 0
    ~ < q no {
        : s word ( __wd m p l ( vec_at [i] ops q ) )
        : i sl2 ( nurl_str_find word `/` )
        : String root ? < sl2 0 ( string_from word ) ( __sl word 0 sl2 )
        : ~ i c 0
        ~ < c nc {
            ? ( __is_v ( string_data root ) ( vec_at [i] chain c ) ) {
                : b at_spawn & == l sl == c 0
                : b at_copy & > c 0 == l ( vec_at [i] dl - c 1 )
                ? ! | at_spawn at_copy { ^ T } {}
            } {}
            = c + c 1
        }
        = q + q 1
    }
    ^ F
}

// A3: is the spawn of `chain` (its literal bound at line dl[last], the
// spawn at line sl) the closure's only use? thread_spawn_owned copies the
// environment, and the translation moves the closure into the wrapper:
// one used again (after the spawn, or a spawn repeated by a loop around
// it), passed on, or read in any other way is not translated (""
// when it is the only use, else why).
@ __spawn_uses TlMod m i p ( Vec i ) chain ( Vec i ) dl i sl → String {
    : i nl ( __nl m p )
    : i lit ( vec_at [i] dl - ( vec_len [i] dl ) 1 )
    // (a loop opened between the literal and the spawn, still open there)
    ? ( __loop_since m p lit sl ) {
        ^ ( string_from `a spawned closure used again after its spawn (thread_spawn_owned copies the environment; the copy is not translated yet)` )
    } {}
    : ~ i l ( __next_any m p chain 0 )
    ~ < l nl {
        ? ( __names_chain m p l chain dl sl ) {
            ? > l sl {
                ^ ( string_from `a spawned closure used again after its spawn (thread_spawn_owned copies the environment; the copy is not translated yet)` )
            } {}
            : i off ( __wf_rv m p l )
            ? & >= off 0 ( __eq ( __wd m p l off ) `call` ) {
                ^ ( string_from `a spawned closure passed to a function that takes the ordinary closure type` )
            } {}
            ^ ( string_from `a spawned closure used other than by its spawn` )
        } {}
        = l ( __next_any m p chain + l 1 )
    }
    ^ ( string_new )
}

@ __spawn_scan TlMod m ( Vec ( Vec i ) ) sendv ( Vec ( Vec i ) ) sendc ( Vec i ) spawned ( Vec String ) serr → b {
    : ~ b threaded F
    : i nf ( vec_len [i] . m prog )
    : ~ i p 0
    ~ < p nf {
        : ( Vec i ) sv ( vec_new [i] )
        : ( Vec i ) sc ( vec_new [i] )
        : ~ String err ( string_new )
        : i nl ( __nl m p )
        : ~ i l 0
        ~ < l nl {
            : i nw ( __nw m p l )
            : ~ i ap -1
            ? & & & >= nw 6 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `call` ) ( __eq ( __wd m p l 3 ) `thread_spawn_owned` ) { = ap 5 } {}
            ? & & & >= nw 5 ( __eq ( __wd m p l 0 ) `eval` ) ( __eq ( __wd m p l 1 ) `call` ) ( __eq ( __wd m p l 2 ) `thread_spawn_owned` ) { = ap 4 } {}
            ? >= ap 0 {
                = threaded T
                : s op ( __wd m p l ap )
                ? ( __vref op ) {
                    : ( Vec i ) chain ( vec_new [i] )
                    : ( Vec i ) dl ( vec_new [i] )
                    : ~ i id ( __pidx ( string_data ( __from op 1 ) ) )
                    : ~ i code -1
                    : ~ i steps 0
                    : ~ b go T
                    ~ & go < steps nl {
                        = steps + steps 1
                        // (the statement that binds it, by the text of its number)
                        : i d ( __let_line m p id )
                        ? < d 0 { = go F } {
                            ( vec_push [i] chain id )
                            ( vec_push [i] dl d )
                            : s h ( __wd m p d 2 )
                            ? & & ( __eq h `use` ) == ( __nw m p d ) 4 ( __vref ( __wd m p d 3 ) ) {
                                = id ( __pidx ( string_data ( __from ( __wd m p d 3 ) 1 ) ) )
                            } {
                                ? & ( __eq h `closure` ) >= ( __nw m p d ) 4 { = code ( __mget . m names ( __wd m p d 3 ) ) } {}
                                = go F
                            }
                        }
                    }
                    // (no binding of the chain given another value)
                    : ~ b assigned F
                    ~ k chain { = assigned | assigned ( __reassigned m p k ) }
                    ? & & >= code 0 ! assigned == 0 ( string_len err ) {
                        : String why ( __spawn_uses m p chain dl l )
                        ? > ( string_len why ) 0 { = err ( __u m p ( string_data why ) ) } {}
                    } {}
                    ? & >= code 0 ! assigned {
                        : ~ i q 0
                        ~ < q ( vec_len [i] chain ) {
                            ( vec_push [i] sv ( vec_at [i] chain q ) )
                            ( vec_push [i] sc code )
                            = q + q 1
                        }
                        ? ! ( __in spawned code ) { ( vec_push [i] spawned code ) } {}
                    } {}
                } {}
            } {}
            = l + l 1
        }
        ( vec_push [( Vec i )] sendv sv )
        ( vec_push [( Vec i )] sendc sc )
        ( vec_push [String] serr err )
        = p + p 1
    }
    ^ threaded
}

// AGORA-1054: run-once closures. A closure whose code takes a capture
// over (CORE_VF_TAKEN, 64: the body gives it away and marks it
// taken in its environment, and a later use panics, `__clo_taken_check`)
// is A2's package of an option, `inr` of the capture: its code takes the
// environment `inout .replace` and the capture out of it (`take`, which
// panics on `none`, as the mark's check does) where nurlc gives it away.
// (AGORA-1840) Of several captures, each one taken is an option of its own
// in the environment, the others stay in it. One of those taken is read
// once, in the body's first statement: a later run stops there, before
// anything else of it, so taking them all at the top of the body stops where
// the binary does. (One given away later, or on some runs only, is the
// body's from the top on, and released with it: sooner than with the
// environment, which nothing reads after.)
@ __take_codes TlMod m → ( Vec b ) {
    : ( Vec b ) out ( vec_new [b] )
    : i nf ( vec_len [i] . m prog )
    : ~ i p 0
    ~ < p nf {
        ( vec_push [b] out ( __take_code m p ) )
        = p + p 1
    }
    ^ out
}

@ __take_code TlMod m i p → b {
    ? ! ( __sw ( __name m p ) `__closure_` ) { ^ F } {}
    : ( Vec i ) ids ( __ids_sorted m p )
    : ~ i j 0
    ~ < j ( vec_len [i] ids ) {
        : i k ( vec_at [i] ids j )
        ? ( __cap_taken m p k ) { ? ( __taken_first m p k ) { ^ T } {} } {}
        = j + j 1
    }
    ^ F
}

// Does closure code `p` take its capture `k` over (`CORE_VF_TAKEN`)?
@ __cap_taken TlMod m i p i k → b { ^ & == ( __vkind m p k ) 3 != 0 & ( __vflags m p k ) 64 }

// …and is `k` read once, in the first statement past the scopes and line
// marks?
@ __taken_first TlMod m i p i cap → b {
    : i nl ( __nl m p )
    : ~ i first 0
    ~ & < first nl | | ( __eq ( __wd m p first 0 ) `scope` ) ( __eq ( __wd m p first 0 ) `line` ) ( __eq ( __wd m p first 0 ) `end` ) { = first + first 1 }
    : ~ i uses 0
    : ~ i l ( __next_line m p cap 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        : ~ i k 1
        ~ < k nw {
            ? ( __is_v ( __wd m p l k ) cap ) {
                = uses + uses 1
                ? != l first { ^ F } {}
            } {}
            = k + k 1
        }
        = l ( __next_line m p cap + l 1 )
    }
    ^ == uses 1
}

@ __any_true ( Vec b ) v → b { ~ x v { ? x { ^ T } {} } ^ F }

// An empty answer for each of `n` functions.
@ __none_each i n → ( Vec ( Vec i ) ) {
    : ( Vec ( Vec i ) ) out ( vec_with_cap [( Vec i )] n )
    : ~ i k 0
    ~ < k n { ( vec_push [( Vec i )] out ( vec_new [i] ) ) = k + k 1 }
    ^ out
}

// The closure values of each function that hold a run-once closure: the
// literal's binding, and the `use` copies that move it on (none given
// another value: such a chain is not marked, and its literal not typed).
@ __take_vals TlMod m → ( Vec ( Vec i ) ) {
    : i nf ( vec_len [i] . m prog )
    // (no run-once code, the common case: no function's lines are read for it)
    ? ! ( __any_true . m takec ) { ^ ( __none_each nf ) } {}
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    : ~ i p 0
    ~ < p nf {
        : ( Vec i ) tv ( vec_new [i] )
        : i nl ( __nl m p )
        : ~ i l 0
        ~ < l nl {
            ? & & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `closure` ) {
                : i q ( __mget . m names ( __wd m p l 3 ) )
                ? & >= q 0 ( vec_at [b] . m takec q ) {
                    : i v0 ( __pidx ( __wd m p l 1 ) )
                    ? >= v0 0 { ( vec_push [i] tv v0 ) } {}
                } {}
            } {}
            = l + l 1
        }
        // (its `use` copies, to a fixed point)
        : ~ b more T
        ~ more {
            = more F
            = l 0
            ~ < l nl {
                ? & & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) {
                    : i src ( __pidx ( string_data ( __from ( __wd m p l 3 ) 1 ) ) )
                    : i dst ( __pidx ( __wd m p l 1 ) )
                    ? & & ( __in tv src ) >= dst 0 ! ( __in tv dst ) { ( vec_push [i] tv dst ) = more T } {}
                } {}
                = l + l 1
            }
        }
        // (none given another value)
        : ~ b assigned F
        = l 0
        ~ < l nl {
            ? & >= ( __nw m p l ) 2 ( __eq ( __wd m p l 0 ) `assign` ) {
                : ~ i q 0
                ~ < q ( vec_len [i] tv ) {
                    ? ( __is_v ( __wd m p l 1 ) ( vec_at [i] tv q ) ) { = assigned T } {}
                    = q + q 1
                }
            } {}
            = l + l 1
        }
        ? assigned { ( vec_push [( Vec i )] out ( vec_new [i] ) ) } { ( vec_push [( Vec i )] out tv ) }
        = p + p 1
    }
    ^ out
}

// The `use` copies of the closure value `v0` in function `p`, `v0` first.
@ __use_chain TlMod m i p i v0 → ( Vec i ) {
    : ( Vec i ) ds ( __vec1 v0 )
    : i nl ( __nl m p )
    : ~ i q 0
    ~ < q ( vec_len [i] ds ) {
        : i src ( vec_at [i] ds q )
        : ~ i l ( __next_line m p src 0 )
        ~ < l nl {
            ? & & & == ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `use` ) ( __vref ( __wd m p l 3 ) ) {
                : i dst ( __pidx ( __wd m p l 1 ) )
                ? & & == ( __pidx ( string_data ( __from ( __wd m p l 3 ) 1 ) ) ) src >= dst 0 ! ( __in ds dst ) { ( vec_push [i] ds dst ) } {}
            } {}
            = l ( __next_line m p src + l 1 )
        }
        = q + q 1
    }
    ^ ds
}

// (AGORA-2038) Do the statements of `p` only call the closure that the
// variables `ds` hold (`__use_chain`)? Each is given a value once, and a line
// names one as the closure it calls or as the source of a copy, no other way.
@ __only_called TlMod m i p ( Vec i ) ds → b {
    : ~ i lets 0
    : ( Vec i ) ls ( __lines_any m p ds )
    ~ l ls {
        : i nw ( __nw m p l )
        : s w0 ? > nw 0 ( __wd m p l 0 ) ``
        : b isl & ( __eq w0 `let` ) > nw 1
        ? isl { ? ( __in ds ( __pidx ( __wd m p l 1 ) ) ) { = lets + lets 1 } {} } {}
        // (the words that may name one, from `from` on)
        : ~ i from 0
        ? & & isl == nw 4 ( __eq ( __wd m p l 2 ) `use` ) {
            ? & ( __vref ( __wd m p l 3 ) ) ( __in ds ( __root_id ( __wd m p l 3 ) ) ) { = from nw } {}
        } {}
        ? & & isl > nw 4 ( __eq ( __wd m p l 2 ) `callind` ) { = from 5 } {}
        ? & & ( __eq w0 `eval` ) > nw 3 ( __eq ( __wd m p l 1 ) `callind` ) { = from 4 } {}
        // (a callee's name, a type's or a variant's: no variable)
        : i rv ( __wf_rv m p l )
        : s h ? & >= rv 0 < rv nw ( __wd m p l rv ) ``
        : i skip ? | | ( __eq h `call` ) ( __eq h `closure` ) ( __eq h `agg` ) + rv 1 -1
        : ~ i q from
        ~ < q nw {
            // (of a place, its root: the fields name no variable)
            ? & != q skip ( __in ds ( __root_id ( __wd m p l q ) ) ) { ^ F } {}
            = q + q 1
        }
    }
    ^ == lets ( vec_len [i] ds )
}

// direct_vals: per function, the variables that hold a closure whose code
// gives a binding it captures by name a new value, where the function does
// nothing with it but call it: each with the line of its literal. Such a
// variable holds the environment alone, and a call of it is a call of the
// code, which is what a call through the package runs (`Step.callc`). A
// package would name the captured binding, and the first call, which replaces
// what the binding holds, would end it (AGORA-2038).
@ __direct_vals TlMod m → ( Vec ( Vec i ) ) {
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    : i nf ( vec_len [i] . m prog )
    // (the codes that give a capture a new value)
    : ( Vec b ) repl ( vec_new [b] )
    : ~ i q 0
    ~ < q nf {
        : ~ b r F
        ? & ( __sw ( __name m q ) `__closure_` ) ! ( vec_at [b] . m takec q ) {
            : ( Vec i ) ids ( __ids_sorted m q )
            : ~ i j 0
            ~ & ! r < j ( vec_len [i] ids ) {
                : i k ( vec_at [i] ids j )
                ? & == ( __vkind m q k ) 3 ( __replaces m q k ) { = r T } {}
                = j + j 1
            }
        } {}
        ( vec_push [b] repl r )
        = q + q 1
    }
    // (none, the common case: no function's lines are read for it)
    ? ! ( __any_true repl ) { ^ ( __none_each nf ) } {}
    : ~ i p 0
    ~ < p nf {
        : ( Vec i ) dv ( vec_new [i] )
        : i nl ( __nl m p )
        : ~ i l 0
        ~ < l nl {
            ? & & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `closure` ) {
                : i c ( __mget . m names ( __wd m p l 3 ) )
                : i v0 ( __pidx ( __wd m p l 1 ) )
                ? & & >= c 0 >= v0 0 ( vec_at [b] repl c ) {
                    : ( Vec i ) ds ( __use_chain m p v0 )
                    ? ( __only_called m p ds ) {
                        : ~ i j 0
                        ~ < j ( vec_len [i] ds ) {
                            ( vec_push [i] dv ( vec_at [i] ds j ) )
                            ( vec_push [i] dv l )
                            = j + j 1
                        }
                    } {}
                } {}
            } {}
            = l + l 1
        }
        ( vec_push [( Vec i )] out dv )
        = p + p 1
    }
    ^ out
}

// The line of the literal whose environment variable `k` of function `p`
// holds (`__direct_vals`), or -1.
@ __direct_line TlMod m i p i k → i {
    : ( Vec i ) dv ( vec_at [( Vec i )] . m directv p )
    : ~ i j 0
    ~ < j ( vec_len [i] dv ) {
        ? == ( vec_at [i] dv j ) k { ^ ( vec_at [i] dv + j 1 ) } {}
        = j + j 2
    }
    ^ -1
}

// `@W<j>@` → wrapper j's index, base + j.
@ __subst_wrappers s text i base → String {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : String o ( string_with_cap + n 16 )
    : ~ i k 0
    : ~ i st 0
    ~ < k n {
        ? & & == ( slice_byte t k ) 64 < + k 1 n == ( slice_byte t + k 1 ) 87 {
            : ~ i e + k 2
            : ~ i v 0
            ~ & < e n & >= ( slice_byte t e ) 48 <= ( slice_byte t e ) 57 {
                = v + * v 10 - ( slice_byte t e ) 48
                = e + e 1
            }
            ? & < e n == ( slice_byte t e ) 64 {
                ( string_push_window o t st - k st )
                ( string_push_int o + base v )
                = st + e 1
                = k e
            } {}
        } {}
        = k + k 1
    }
    ( string_push_window o t st - n st )
    ^ o
}

// A function of the program's own that the translation does not cover:
// its name, and why (the reason the program would be refused with, were it
// the first).
: TlMiss {
    String name
    String why
    // why it can not be assumed either (AGORA-1644); empty where a stub
    // stands for it
    String nostub
    // 1 where `why` says that the core IR of it can not be read, 2 where
    // `nostub` does; else 0 (told by what met it, not by the reason's text: a
    // function may be called `internal`)
    i unread
}

// A stub emitted for an assumed function (AGORA-1033, formal/C/Complete.lean):
// its index in P, name, signature summary, callee list, local hasThru bit,
// and why it was not translated.
: TlStub {
    i idx
    String name
    String sig
    String callees
    b has_thru
    String why
}

// (AGORA-1644) Is A2 type `x` one of `__cell_pay_ok`'s that holds no
// closure either (C.Elab's cellPayB)?
@ __plain_pay s x → b { ^ & ( __cell_pay_ok x ) ! ( __has x `.fn ` ) }

// (AGORA-1187) Is A2 type `x` (its text) built only of numbers, buffers,
// pairs, sums, lock shares, cell shares and (AGORA-1293) closures of class
// `send`? Such a payload is a cell's (`Ty.ok` of `.cell x`: no view, no
// closure that may hold one, no guard, no destructor value).
@ __cell_pay_ok s x → b {
    : ( Slice u ) t ( slice_of_str x )
    : ( Slice u ) w_int ( slice_of_str `.int` )
    : ( Slice u ) w_vec ( slice_of_str `.vec ` )
    : ( Slice u ) w_prod ( slice_of_str `.prod ` )
    : ( Slice u ) w_sum ( slice_of_str `.sum ` )
    : ( Slice u ) w_lk ( slice_of_str `.lk ` )
    : ( Slice u ) w_cell ( slice_of_str `.cell ` )
    : ( Slice u ) w_arc ( slice_of_str `.arc ` )
    : ( Slice u ) w_fn ( slice_of_str `.fn [` )
    : ( Slice u ) w_snd ( slice_of_str `] .send` )
    : i n ( slice_len [u] t )
    : ~ i i 0
    ~ < i n {
        : i c ( slice_byte t i )
        // (AGORA-1293) a closure of class `send`, `.fn [σ] .send`: its
        // environment holds no view (`Cross.views .send = false`)
        ? & == c 46 ( __thr_at t i w_fn ) {
            : ~ i j + i 5
            ~ & < j n & >= ( slice_byte t j ) 48 <= ( slice_byte t j ) 57 { = j + j 1 }
            ? | == j + i 5 ! ( __thr_at t j w_snd ) { ^ F } {}
            = i + j 7
        } {
            ? == c 46 {
                ? ! | | | | | | ( __thr_at t i w_arc ) ( __thr_at t i w_int ) ( __thr_at t i w_vec ) ( __thr_at t i w_prod ) ( __thr_at t i w_sum ) ( __thr_at t i w_lk ) ( __thr_at t i w_cell ) { ^ F } {}
                // (`.int` closes a word: what follows is a space, `)` or the end)
                ? ( __thr_at t i w_int ) {
                    ? & < + i 4 n & != ( slice_byte t + i 4 ) 32 != ( slice_byte t + i 4 ) 41 { ^ F } {}
                } {}
            } {
                ? ! | | == c 40 == c 41 | == c 32 & >= c 97 <= c 122 { ^ F } {}
            }
            = i + i 1
        }
    }
    ^ T
}

// (AGORA-2030) Is each variable, no number, that the call on line `l` is given
// and may lend (`lkind`, a digit each, 0 never) one the function is lent
// itself? (C.Elab's lkArgs.)
@ __lk_args TlMod m i p i np i l inout ( Vec i ) done → b {
    : ( Slice u ) lk ( slice_of_str ( __sval m ( __wd m p l 3 ) `lkind` `` ) )
    : i n ( __pint ( __wd m p l 4 ) )
    : ~ i j 0
    ~ & & < j n < j ( slice_len [u] lk ) < + j 5 ( __nw m p l ) {
        : i y ( __root_id ( __wd m p l + j 5 ) )
        ? & & & != ( slice_byte lk j ) 48 >= y 0 ! ( __int_ty ( __vtyd m p y `` ) ) ! ( __dc_lent_d m p np y done ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// (AGORA-2030) Is the literal bound to `k` one that nurlc marks as holding its
// parts lent (CORE_VF_AGGLEND)? (C.Elab's aggLendB.)
@ __agg_lend TlMod m i p i k → b { ^ != 0 & ( __vflags_raw m p k ) 1024 }

// (AGORA-2030) Is each part of the literal on line `l`, but a number or a
// constant, one the function lends (`lent`), or is none of them?
@ __agg_parts TlMod m i p i np i l b lent inout ( Vec i ) done → b {
    : i n ( __pint ( __wd m p l 4 ) )
    : ~ i j 0
    ~ & < j n < + j 5 ( __nw m p l ) {
        : s o ( __wd m p l + j 5 )
        ? ( __vref o ) {
            : i y ( __pint_from o 1 )
            ? & ! ( __int_ty ( __vtyd m p y `` ) ) != lent ( __dc_lent_d m p np y done ) { ^ F } {}
        } { ? & lent ( __sw o `v` ) { ^ F } {} }
        = j + j 1
    }
    ^ T
}

// (AGORA-1286) Is core variable `k` of function `p` a fresh owned value,
// the one an owner cell takes: bound once, by a call whose result is owned
// on every call (no lend key, not borrowed, not answered per call), or by
// a literal of its own (`agg`), its parts taken over?
@ __dc_fresh TlMod m i p i np i k → b {
    : ~ ( Vec i ) done ( vec_new [i] )
    : String ks ( __ns k )
    : i nl ( __nl m p )
    : ~ i nb 0
    : ~ b ok F
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        ? & & >= nw 3 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 1 ) ( string_data ks ) ) {
            = nb + nb 1
            : s rv ( __wd m p l 2 )
            ? ( __eq rv `agg` ) { = ok & ! ( __agg_lend m p k ) ( __agg_parts m p np l F done ) } {}
            // (AGORA-1625: or a name that such a temporary moves into)
            ? & & ( __eq rv `use` ) == nw 4 ( __vref ( __wd m p l 3 ) ) {
                : i y ( __var_id ( __wd m p l 3 ) )
                = ok & & & != y k == ( __vkind m p y ) 2 == ( __vkind m p k ) 1 ( __dc_fresh m p np y )
            } {}
            ? & ( __eq rv `call` ) >= nw 4 {
                : s g ( __wd m p l 3 )
                ? ! | | ( __lends_any m g ) ( __borrowed m g ) ( __eq ( __sval m g `retdyn` `` ) `1` ) { = ok T } {}
            } {}
        } {}
        // (given another value: whose, the line does not say)
        ? & & > nw 1 ( __eq ( __wd m p l 0 ) `assign` ) ( __is_var ( __wd m p l 1 ) k ) { ^ F } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ & ok == nb 1
}

// (AGORA-1286) Is `f` a library call that only reads its arguments and
// hands back nothing of them it owns (a length, a view, a comparison, a
// print)? Any other one may take a result read through an owner cell over.
@ __dc_reads s f → b {
    ? | | | | ( __eq f `string_len` ) ( __eq f `string_data` ) ( __eq f `nurl_str_len` ) ( __eq f `nurl_print` ) ( __eq f `nurl_println` ) { ^ T } {}
    ? | | | | ( __eq f `nurl_eprint` ) ( __eq f `nurl_eprintln` ) ( __eq f `nurl_str_eq` ) ( __eq f `nurl_str_cmp` ) ( __eq f `nurl_str_find` ) { ^ T } {}
    ? | | ( __eq f `nurl_str_starts` ) ( __eq f `nurl_str_ends` ) ( __eq f `nurl_str_to_int` ) { ^ T } {}
    // (AGORA-2246: a copy reads, and its answer has nothing of the value's)
    ? ( __eq f `nurl_strdup` ) { ^ T } {}
    ^ | | | ( __sw f `vec_len__` ) ( __sw f `vec_at__` ) ( __sw f `slice_from_vec__` ) ( __sw f `slice_len__` )
}

// (AGORA-2267) Does library function `f`, by its summary, only read the raw
// text it is handed at place `j`: its body was walked, and it neither takes it
// over nor keeps it, nor a view of it? (C.Elab's textReadB.)
@ __text_read TlMod m s f i j → b {
    ? | ! ( __eq ( __sval m f `body_done` `` ) `1` ) | ( __sum_has_word m f `sink` j ) | ( __sum_has_word m f `keeps` j ) ( __sum_has_word m f `escapes` j ) { ^ F } {}
    ^ & ( __eq ( __sval m f `vkeeps` `` ) `:` ) ( __eq ( __sval m f `vholds` `` ) `:` )
}

// (AGORA-1625) Does function `p`, which answers through an owner cell itself,
// do nothing with `x`, the answer of a call that goes through one, but hand it
// back at once? The call gets `p`'s own cell then, and the answer is `p`'s.
@ __dc_passed TlMod m i p i x → b {
    ? | ! ( __dyncell_fn m p ( __name m p ) ) != ( __vkind m p x ) 2 { ^ F } {}
    : ~ ( Vec i ) done ( vec_new [i] )
    : i nl ( __nl m p )
    : ~ i nr 0
    : ~ i l ( __next_line m p x 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        // (AGORA-2030: it lends nothing but what the function is lent itself)
        ? & & > nw 4 ( __eq ( __wd m p l 0 ) `let` ) & ( __is_id ( __wd m p l 1 ) x ) ( __eq ( __wd m p l 2 ) `call` ) {
            ? ! ( __lk_args m p ( __np m p ) l done ) { ^ F } {}
        } {}
        : ~ i q 1
        ~ < q nw {
            : s w ( __wd m p l q )
            ? | ( __is_var w x ) ( __is_place_under w x ) {
                ? ! & == nw 2 | ( __eq ( __wd m p l 0 ) `ret` ) ( __eq ( __wd m p l 0 ) `retnx` ) { ^ F } {}
                = nr + nr 1
            } {}
            = q + q 1
        }
        = l ( __next_line m p x + l 1 )
    }
    ^ > nr 0
}

// (AGORA-1625) Is `x` bound by a call whose answer is passed on so?
@ __dc_pass_var TlMod m i p i x → b {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p x 0 )
    ~ < l nl {
        ? & & > ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) & ( __is_id ( __wd m p l 1 ) x ) ( __eq ( __wd m p l 2 ) `call` ) {
            : s g ( __wd m p l 3 )
            : i gi ( __mget . m names g )
            ^ & & >= gi 0 ( __dyncell_fn m gi g ) ( __dc_passed m p x )
        } {}
        = l ( __next_line m p x + l 1 )
    }
    ^ F
}

// (AGORA-1286) Does function `p` move its variable `x` (the result of a
// call answering per call)? Handing it back (`ret`), binding or giving it
// to another (`use`), or handing it to a parameter of the program's own
// that takes it over or may replace it (`sink`, `inout`).
@ __dc_moved TlMod m i p i x → b {
    : String xs ( __f1 `v%` ( string_data ( __ns x ) ) )
    : s xw ( string_data xs )
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p x 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        : ~ i q 0
        ~ < q nw {
            ? ( __eq ( __wd m p l q ) xw ) {
                : s w0 ( __wd m p l 0 )
                ? | ( __eq w0 `ret` ) ( __eq w0 `retnx` ) { ^ T } {}
                // (a binding of it, `let K use vX`, is it under another name:
                // moved where that one is; any other `use` moves it)
                ? & > q 0 ( __eq ( __wd m p l - q 1 ) `use` ) {
                    ? & & == q 3 ( __eq w0 `let` ) != ( __pint ( __wd m p l 1 ) ) x {
                        ? ( __dc_moved m p ( __pint ( __wd m p l 1 ) ) ) { ^ T } {}
                    } { ^ T }
                } {}
                ? & ( __eq w0 `assign` ) == q 1 { ^ T } {}
                // (an argument: the callee's parameter flags)
                : ~ i c 0
                ~ & < c q ! ( __eq ( __wd m p l c ) `call` ) { = c + c 1 }
                ? & < c q > q + c 2 {
                    : s gn ( __wd m p l + c 1 )
                    : i gi ( __mget . m names gn )
                    ? >= gi 0 {
                        ? != 0 & ( __vflags m gi - - q c 3 ) 6 { ^ T } {}
                    } {
                        // (a library call the translation makes a construct
                        // of: only one known to read its argument and keep
                        // nothing of it leaves the result where it is;
                        // `string_free`, a push, a send take it over)
                        ? ! | ( __dc_reads gn ) & ( __eq ( __vtyd m p x `` ) `i8*` ) ( __text_read m gn - - q c 3 ) { ^ T } {}
                    }
                } {}
            } {}
            = q + q 1
        }
        = l ( __next_line m p x + l 1 )
    }
    ^ F
}

// (AGORA-1286) tv's question: is function `p` read through an owner cell
// (its result slot then np + 1, past the cell)?
@ tolean_dyncell TlMod m i p → b { ^ ( __dyncell_fn m p ( __name m p ) ) }

// (AGORA-1286) Is core variable `k` of function `p` (np parameters) a
// parameter, or a binding a `let … use` chain gives one's value: an answer
// the function lends, not a fresh one for its owner cell?
@ __dc_lent TlMod m i p i np i k → b {
    : i known ? == np ( __np m p ) ( __told m p k ASK_LENT ) -1
    ? >= known 0 { ^ == known 1 } {}
    : ~ ( Vec i ) done ( vec_new [i] )
    : b yes ( __dc_lent_d m p np k done )
    ^ ? == np ( __np m p ) ( __tell m p k ASK_LENT yes ) yes
}

// (`done`: the variables found so, `k` among them if it is one; each is asked
// once, however many calls it is handed to)
@ __dc_lent_d TlMod m i p i np i k inout ( Vec i ) done → b {
    ? ( __in done k ) { ^ T } {}
    : b r ( __dc_lent_ m p np k done )
    ? r { ( vec_push [i] done k ) } {}
    ^ r
}

@ __dc_lent_ TlMod m i p i np i k inout ( Vec i ) done → b {
    : i nl ( __nl m p )
    : ~ i x k
    : ~ i hops 0
    ~ < hops nl {
        // (a binding given another value, `assign vX` - a split cursor's
        // fresh value - lends nothing of the parameter: not lent)
        // (most are never assigned: the parameter a hundred views lead to is asked once)
        ? & ( __ever_assigned m p x ) ( __reassigned m p x ) { ^ F } {}
        ? < x np { ^ T } {}
        : ~ i y -1
        : String xs ( __ns x )
        : ~ i l ( __next_line m p x 0 )
        ~ < l nl {
            ? & & >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `use` ) {
                ? & ( __eq ( __wd m p l 1 ) ( string_data xs ) ) ( __vref ( __wd m p l 3 ) ) { = y ( __pint_from ( __wd m p l 3 ) 1 ) } {}
            } {}
            // (a literal of such values, marked as holding its parts lent)
            ? & & & >= ( __nw m p l ) 5 ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `agg` ) ( __is_id ( __wd m p l 1 ) x ) {
                ^ & ( __agg_lend m p x ) ( __agg_parts m p np l T done )
            } {}
            // (AGORA-2030: a payload a `match` lends out of such a value; and what
            // a call lends on every call, or on the calls that it hands back
            // something on)
            ? & & == ( __nw m p l ) 6 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 2 ) `payload` ) ( __is_id ( __wd m p l 1 ) x ) { = y ( __var_id ( __wd m p l 3 ) ) } {}
            ? & & > ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) & ( __eq ( __wd m p l 2 ) `call` ) ( __is_id ( __wd m p l 1 ) x ) {
                : s g ( __wd m p l 3 )
                // (AGORA-2267: raw text that no call of `g` hands over; of
                // nurl_str_cat nurlc says both that and `ret_owned=str`)
                ? & & ( __eq ( __sval m g `ret_unowned` `` ) `1` ) ! ( __shas m g `ret_owned` ) ( __eq ( __vtyd m p x `` ) `i8*` ) { ^ T } {}
                ^ & & & ( __shas m g `lkind` ) ! ( __shas m g `retost` ) | | ( __eq ( __sval m g `retdyn` `` ) `1` ) ( __eq ( __sval m g `ret_borrow` `` ) `1` ) ( __shas m g `retlend` ) ( __lk_args m p np l done )
            } {}
            = l ( __next_line m p x + l 1 )
        }
        ? < y 0 { ^ F } {}
        = x y
        = hops + hops 1
    }
    ^ F
}

// (AGORA-1286) Does function `p` (named `name`) answer per call, a fresh
// owned value on some calls and a lend of its parameters on others
// (`retdyn`, `retost` and a lend key), with a result of a String or a Vec?
// Such a result is read through an owner cell its caller hands it, A2's
// encoding of the ownership bit (A2/DynCell.lean): parameter np, an
// option the callee fills with its fresh answer (`inout .replace`), the
// result a borrow of its payload or of the parameters `lkind` names. The
// cell's drop in the caller is nurlc's release under the bit.
@ __dyncell_fn TlMod m i p s name → b {
    ? ( __sw name `__closure_` ) { ^ F } {}
    ? ! ( __eq ( __sval m name `retdyn` `` ) `1` ) { ^ F } {}
    ? | ! ( __shas m name `retost` ) ! ( __shas m name `lkind` ) { ^ F } {}
    ? | ( __borrowed m name ) ! ( __lends_any m name ) { ^ F } {}
    : s r ( __ret m p )
    // (AGORA-1625: or a slice of numbers, the cell its buffer's, the result a view)
    ? | ( __dc_slice m p name ) | ( __eq r `%String` ) ( __sw r `%Vec__` ) { ^ T } {}
    ^ ( __dc_plain m r 6 )
}

// (AGORA-2030) Is `ty` a struct, an enum, an option or a result that owns
// something, made of numbers, raw text, `String`s, `Vec`s and such types: no
// handle (a share is copied where it goes), closure or destructor of the
// program's? (C.Elab's dcPlainB.)
@ __dc_plain TlMod m s ty i fuel → b {
    ? <= fuel 0 { ^ F } {}
    ? | | ( __eq ty `%String` ) ( __eq ty `i8*` ) ( __int_ty ty ) { ^ T } {}
    ? ( __sw ty `%Vec__` ) { ^ T } {}
    ? & ( __sw ty `{ i1, ` ) ( __ew ty ` }` ) {
        : String inner ( __sl ty 6 -2 )
        : i cm ( __result_split ( string_data inner ) )
        ? < cm 0 { ^ ( __dc_plain m ( string_data inner ) - fuel 1 ) } {}
        : String a ( __sl ( string_data inner ) 0 cm )
        : String e ( __from ( string_data inner ) + cm 2 )
        ^ & ( __dc_plain m ( string_data a ) - fuel 1 ) ( __dc_plain m ( string_data e ) - fuel 1 )
    } {}
    ? ! ( __sw ty `%` ) { ^ F } {}
    : i ti ( core_ty_index . m ir ty )
    ? | < ti 0 ( __is_dtor m ty ) { ^ F } {}
    : CoreTy ct ( vec_at [CoreTy] . . m ir tys ti )
    ^ | ( __eq ( string_data . ct drops ) `1c--------` ) ( __eq ( string_data . ct drops ) `1c-----l--` )
}

// (AGORA-1625) Is `p`'s result a slice of numbers, of a function of the program's
// own? Through an owner cell (`__dyncell_fn`) the fresh answer's buffer goes
// into the cell, and the result is a view, `.slice .int`, of it or of a
// parameter.
@ __dc_slice TlMod m i p s name → b {
    // (AGORA-2267: or raw text, whose buffer is numbers' too)
    ^ | ( __eq ( __ret m p ) `i8*` ) & ! ( __sw ( __file m p ) `stdlib/` ) ( __num_slice_ty m ( __ret m p ) )
}

// (AGORA-1625) Does a call of `f` hand back a slice of numbers that its caller
// reads as a view: one lent on every call (`__slice_lend_fn`), or one read
// through an owner cell?
@ __slice_view_fn TlMod m s f → b {
    ? ( __slice_lend_fn m f ) { ^ T } {}
    : i fq ( __mget . m names f )
    ? < fq 0 { ^ F } {}
    ^ & ( __dc_slice m fq f ) ( __dyncell_fn m fq f )
}

// (AGORA-1187) Does the text `t` hold the word `w` at byte `k`?
@ __thr_at ( Slice u ) t i k ( Slice u ) w → b {
    : i m ( slice_len [u] w )
    ? > + k m ( slice_len [u] t ) { ^ F } {}
    : ~ i j 0
    ~ < j m {
        ? != ( slice_byte t + k j ) ( slice_byte w j ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// (AGORA-1187) The number at byte `k` of `t` (after spaces), `k` left past
// it; -1 if none.
@ __thr_num ( Slice u ) t inout i k → i {
    : i n ( slice_len [u] t )
    ~ & < k n == ( slice_byte t k ) 32 { = k + k 1 }
    ? | >= k n | < ( slice_byte t k ) 48 > ( slice_byte t k ) 57 { ^ -1 } {}
    : ~ i v 0
    ~ & < k n & >= ( slice_byte t k ) 48 <= ( slice_byte t k ) 57 {
        = v + * v 10 - ( slice_byte t k ) 48
        = k + k 1
    }
    ^ v
}

// (AGORA-1187) What a function's A2 text `s` (its `def fn<p>`'s record)
// says of A2's `ThruFn`: whether its body changes elements through a borrow
// itself (`Stmt.hasThru`: `.edit true`, `.takeB`), the result; the
// functions it calls (`Stmt.calls`: `.letcall`, `.letrec`, `.letd`, and the
// interface a `.callc` calls through), pushed to `calls` (a spawn's
// wrapper `j`, still `@Wj@` in the text, as `-1 - j`); and the code and
// the interface of each closure package it makes (`.pack`), pushed to
// `packs` as pairs. (C.Elab's `thruIfaces`, on the terms.)
@ __thr_scan s s ( Vec i ) calls ( Vec i ) packs → b {
    : ( Slice u ) t ( slice_of_str s )
    : ( Slice u ) k_ed ( slice_of_str `(.edit true ` )
    : ( Slice u ) k_tb ( slice_of_str `(.takeB ` )
    : ( Slice u ) k_lc ( slice_of_str `(.letcall ` )
    : ( Slice u ) k_lr ( slice_of_str `(.letrec ` )
    : ( Slice u ) k_ld ( slice_of_str `(.letd ` )
    : ( Slice u ) k_cc ( slice_of_str `(.callc ` )
    : ( Slice u ) k_pk ( slice_of_str `(.pack [` )
    : i n ( slice_len [u] t )
    : ~ b thru F
    : ~ i i 0
    ~ < i n {
        ? == ( slice_byte t i ) 40 {
            ? | ( __thr_at t i k_ed ) ( __thr_at t i k_tb ) { = thru T } {}
            : ~ i k -1
            ? ( __thr_at t i k_lc ) { = k + i ( slice_len [u] k_lc ) } {}
            ? ( __thr_at t i k_lr ) { = k + i ( slice_len [u] k_lr ) } {}
            ? ( __thr_at t i k_ld ) { = k + i ( slice_len [u] k_ld ) } {}
            ? >= k 0 {
                : i _x ( __thr_num t k )
                // (a spawn's call of wrapper `j`, `@Wj@` until the
                // interfaces are counted: `-1 - j`)
                ? & & < + k 2 n == ( slice_byte t + k 1 ) 64 == ( slice_byte t + k 2 ) 87 {
                    = k + k 3
                    : i wj ( __thr_num t k )
                    ? >= wj 0 { ( vec_push [i] calls - -1 wj ) } {}
                } {
                    : i f ( __thr_num t k )
                    ? >= f 0 { ( vec_push [i] calls f ) } {}
                }
            } {}
            ? ( __thr_at t i k_cc ) {
                : ~ i kc + i ( slice_len [u] k_cc )
                : i _x ( __thr_num t kc )
                : i _c ( __thr_num t kc )
                : i _j ( __thr_num t kc )
                : i sg ( __thr_num t kc )
                ? >= sg 0 { ( vec_push [i] calls sg ) } {}
            } {}
            // `(.pack [q] env [σ] …`: the environment's type a word or a
            // parenthesised term
            ? ( __thr_at t i k_pk ) {
                : ~ i kp + i ( slice_len [u] k_pk )
                : i q ( __thr_num t kp )
                = kp + kp 2
                ? & < kp n == ( slice_byte t kp ) 40 {
                    : ~ i d 0
                    : ~ b go T
                    ~ & go < kp n {
                        : i c ( slice_byte t kp )
                        ? == c 40 { = d + d 1 } {}
                        ? == c 41 { = d - d 1 ? == d 0 { = go F } {} } {}
                        = kp + kp 1
                    }
                } {
                    ~ & < kp n != ( slice_byte t kp ) 32 { = kp + kp 1 }
                }
                = kp + kp 2
                : i sg ( __thr_num t kp )
                ? & >= q 0 >= sg 0 { ( vec_push [i] packs q ) ( vec_push [i] packs sg ) } {}
            } {}
        } {}
        = i + i 1
    }
    ^ thru
}

// Is `f` a known non-own intrinsic that changes elements through a borrow
// (`.edit true` in `__intrinsic_`)?
@ __stub_is_thru_intr s f → b {
    ? ( __host_fills f ) { ^ T } {}
    ^ | | | | | | | | ( __sw f `vec_clear__` ) ( __sw f `vec_truncate__` ) ( __sw f `vec_reserve__` )
    ( __sw f `vec_shrink_to_fit__` ) ( __eq f `string_push_str` ) ( __eq f `string_push_char` )
    ( __sw f `vec_set__` ) ( __sw f `vec_put__` ) ( __eq f `string_push_int` )
}

// Is `f` a known non-own intrinsic or pure/IO runtime call that never
// changes elements through a borrow?
@ __stub_is_nonthru_intr s f → b {
    ? | | | | ( __eq f `nurl_println_int` ) ( __eq f `nurl_println` ) ( __eq f `nurl_print` )
    ( __eq f `nurl_print_int` ) ( __eq f `nurl_eprint` ) { ^ T } {}
    ? | | | | ( __eq f `nurl_eprintln` ) ( __eq f `nurl_free_count` ) ( __eq f `nurl_alloc_count` )
    ( __eq f `nurl_str_cat` ) ( __eq f `nurl_str_len` ) { ^ T } {}
    ? | | | | ( __eq f `nurl_str_eq` ) ( __eq f `nurl_str_cmp` ) ( __eq f `nurl_str_starts` )
    ( __eq f `nurl_str_ends` ) ( __eq f `nurl_str_find` ) { ^ T } {}
    ? | | | | ( __eq f `nurl_str_to_int` ) ( __eq f `string_from` ) ( __eq f `string_data` )
    ( __eq f `string_len` ) ( __eq f `string_free` ) { ^ T } {}
    ? | | | | | ( __eq f `nurl_eprint_int` ) ( __eq f `nurl_eprintln_int` ) ( __eq f `nurl_str_int` )
    ( __eq f `nurl_str_cat3` ) ( __eq f `nurl_str_cat4` ) ( __eq f `nurl_strdup` ) { ^ T } {}
    ? | | | ( __eq f `nurl_str_float` ) ( __eq f `nurl_argv_get` ) ( __eq f `nurl_argv_count` ) ( __eq f `slice_of_str` ) { ^ T } {}
    ? | | ( __eq f `nurl_is_nan` ) ( __eq f `nurl_is_inf` ) ( __eq f `nurl_str_get` ) { ^ T } {}
    ? | | ( __eq f `nurl_read_file` ) ( __eq f `nurl_read_line` ) ( __eq f `puts` ) { ^ T } {}
    // (AGORA-1306)
    ? | | | | ( __eq f `string_new` ) ( __eq f `string_with_cap` ) ( __eq f `string_eq` ) ( __eq f `string_get` ) ( __eq f `rand_hex_str` ) { ^ T } {}
    // (AGORA-1187)
    ? | | | ( __eq f `string_substr` ) ( __eq f `string_from_slice` ) ( __eq f `string_to_lower` ) ( __eq f `string_to_upper` ) { ^ T } {}
    ? | | | | | ( __sw f `vec_new__` ) ( __sw f `vec_push__` ) ( __sw f `vec_len__` )
    ( __sw f `vec_free__` ) ( __sw f `vec_at__` ) & ( __sw f `vec_with_cap__` ) ( __int_ty ( string_data ( __from f 14 ) ) ) { ^ T } {}
    // (AGORA-1329) `vec_get` of numbers (C.Elab's `vgOtherB`: of anything
    // else, a library function assumed by a stub)
    ? & ( __sw f `vec_get__` ) ( __int_ty ( string_data ( __from f 9 ) ) ) { ^ T } {}
    ? | | | | ( __sw f `slice_from_vec__` ) ( __sw f `slice_len__` ) ( __sw f `chan_new__` )
    ( __sw f `Channel_share__` ) ( __sw f `chan_send__` ) { ^ T } {}
    ? | | ( __sw f `chan_recv__` ) ( __sw f `chan_try_recv__` ) ( __sw f `chan_close__` ) { ^ T } {}
    // (AGORA-1299) the standard library's `Box T`: `box_new`, `box_get`
    ? | ( __sw f `box_new__` ) ( __sw f `box_get__` ) { ^ T } {}
    // (AGORA-1738) …its `Arc T`
    ? | | ( __sw f `arc_new__` ) ( __sw f `arc_clone__` ) ( __sw f `arc_get__` ) { ^ T } {}
    ? | | >= ( __host_num f ) 0 ( __host_vec_read f ) ( __eq f `canvas_open` ) { ^ T } {}
    ? > ( nurl_str_len ( __host_call f ) ) 0 { ^ ! ( __host_fills f ) } {}
    ^ | | ( __eq f `thread_join` ) ( __eq f `slice_byte` ) ( __eq f `slice_index_unquoted` )
}

// Is `f` the name of a library call the translation makes a construct of
// (`__intrinsic_`; C.Elab's `intrinsicName`: the same names, exact and by
// prefix)? A library call's result, its views and a spawn are told by the
// callee's name, here and in C.Elab, so no function of the program may bear
// one (`__emit`).
// (AGORA-1303) The interface `σ` of a closure type's text `(.fn [σ] .any)`,
// a closure of class `any` and nothing around it; -1 for any other text.
@ __clo_param_sigma s ct → i {
    ? ! & ( __sw ct `(.fn [` ) ( __ew ct `] .any)` ) { ^ -1 } {}
    : i n ( nurl_str_len ct )
    : String ds ( __sl ct 6 - n 7 )
    ? | == 0 ( string_len ds ) ! ( __isdig_from ( string_data ds ) 0 ) { ^ -1 } {}
    ^ ( __pidx ( string_data ds ) )
}

@ __lib_call_name s f → b {
    ^ | | ( __stub_is_thru_intr f ) ( __stub_is_nonthru_intr f ) ( __eq f `thread_spawn_owned` )
}

// (AGORA-1263) Is core function `f` a library call the translation lowers
// itself (its result bound to the binding, not to a temporary): tv's test.
@ tolean_lib_call s f → b { ^ ( __lib_call_name f ) }

// Is every operand that library call `f` (its operands from word `off` on)
// changes through a borrow the frame's own (`__own_place`)? Of a
// host call those are the Vecs it writes over, of another its first
// operand. (C.Elab's `stubChanged`.)
@ __stub_changes_own TlMod m i p i l i off s f → b {
    : i nw ( __nw m p l )
    : s hk ( __host_call f )
    ? == ( nurl_str_len hk ) 0 { ^ & < off nw ( __own_place m p ( __wd m p l off ) ) } {}
    : ( Slice u ) kv ( slice_of_str hk )
    : ~ b own T
    : ~ i j 1
    ~ < j ( slice_len [u] kv ) {
        : i at - + off j 1
        ? == ( slice_byte kv j ) 119 { = own & own & < at nw ( __own_place m p ( __wd m p l at ) ) } {}
        = j + j 1
    }
    ^ own
}

// A reason without the `<name>: ` it starts with, and without `stub: `.
@ __after_name String e s name → String {
    : ~ i k 0
    : String pre ( __f1 `%: ` name )
    ? ( string_starts_with e ( string_data pre ) ) { = k ( string_len pre ) } {}
    ? ( string_starts_with ( string_substr e k - ( string_len e ) k ) `stub: ` ) { = k + k 6 } {}
    ^ ( string_substr e k - ( string_len e ) k )
}

// (AGORA-1644) Is `f` one of the runtime's own functions, declared by no
// `&` line, that calls nothing back and writes to none of its arguments: the
// command line, a bit count, an operation on SIMD vectors or a load of one, a
// panic, a byte read, a copy of a buffer?
// (C.Elab's runtimeReaders.)
@ __runtime_reader s f → b {
    ^ | | ( __eq f `nurl_argc` ) ( __eq f `nurl_argv` ) | | ( __eq f `nurl_panic` ) | >= ( __scalar_prim_ar f ) 0 ( __vec_prim f ) | | ( __eq f `mem_dup` ) ( __eq f `nurl_peek` ) & ( __vec_mem f ) ( __has f `_ld` )
}

// (AGORA-1644) Is `f`, no function of the program's (`si`: its summary's
// index), one that calls the program back only through the closures it is
// handed: a foreign one, or the library's whose summary finished its body, no
// generic's instance or one over numbers and `String`s alone? (C.Elab's
// plainCalleeB.)
@ __plain_callee TlMod m s f i si → b {
    ? < si 0 { ^ F } {}
    ? | ( __eq ( __sval m f `ffi` `` ) `1` ) ( __runtime_reader f ) { ^ T } {}
    ? ! ( __eq ( __sval m f `body_done` `` ) `1` ) { ^ F } {}
    : i at ( nurl_str_find f `__` )
    ? < at 0 { ^ T } {}
    : ( Vec String ) ws ( string_split ( string_from f ) `__` )
    : ~ i k 1
    ~ < k ( vec_len [String] ws ) {
        : s w ( string_data ( vec_at [String] ws k ) )
        ? ! | ( __int_ty w ) | ( __eq w `String` ) ( __eq w `f64` ) { ^ F } {}
        = k + k 1
    }
    ^ > ( vec_len [String] ws ) 1
}

// (AGORA-1644) Does the call at word offset `off` of line `l`, of a function
// `f` outside the program, change nothing through a borrow of function `p`'s:
// a foreign one whose declaration says it writes to none of its arguments (no
// `ffi_writes`), or one whose summary finished its body, moves no element's
// buffer, and is handed at each parameter it changes a buffer of the frame's
// own (`__own_fresh`)? (C.Elab's leftOutNoThruB.)
@ __left_out_nothru TlMod m i p i l i off s f b ffi → b {
    // (a foreign one first: a program may declare one of any name, and what its
    // `&` line says it writes is so whatever it is called)
    ? ffi { ^ ! ( __shas m f `ffi_writes` ) } {}
    ? ( __runtime_reader f ) { ^ T } {}
    ? | | ! ( __eq ( __sval m f `body_done` `` ) `1` ) ( __shas m f `ireallocs` ) ( __shas m f `thru` ) { ^ F } {}
    : i na ( __pcount ( __wd m p l + off 2 ) )
    : ( Vec String ) keys ( string_split ( string_from `mutates reallocs drops inout` ) ` ` )
    : ~ i q 0
    ~ < q ( vec_len [String] keys ) {
        : s key ( string_data ( vec_at [String] keys q ) )
        ? ( __shas m f key ) {
            // (a word that is no parameter's number, `0.__x`: a part of one)
            ? ! ( __sum_words_below m f key na ) { ^ F } {}
            : ~ i j 0
            ~ < j na {
                ? & ( __sum_has_word m f key j ) ! ( __own_fresh m p ( __wd m p l + + off 3 j ) ) { ^ F } {}
                = j + j 1
            }
        } {}
        = q + q 1
    }
    ^ T
}

// Classify rvalue at word offset `off` of line `l` in function `p` for a stub:
// records own callees / closure interfaces in `callees` and sets `has_thru`
// when an intrinsic changes elements through a borrow. Refuses (F) any
// rvalue or unknown call whose effect on `calls` or `hasThru` cannot be
// determined syntactically (never guesses).
@ __stub_rv TlMod m inout TlSt t i p i l i off ( Vec i ) callees ( Vec String ) callee_names inout b has_thru → !v String {
    : i nw ( __nw m p l )
    ? >= off nw { ^ @ !v String { F ( __u m p `stub: missing rvalue` ) } } {}
    : s rw ( __wd m p l off )
    // (`none`: a slot not yet given a value, no call and no change)
    ? | | | | | ( __eq rw `use` ) ( __eq rw `agg` ) ( __eq rw `scalar` ) ( __eq rw `payload` ) ( __eq rw `closure` ) ( __eq rw `none` ) {
        ^ @ !v String { T }
    } {}
    ? ( __eq rw `callind` ) {
        ? < nw + off 3 { ^ @ !v String { F ( __u m p `stub: malformed callind` ) } } {}
        : s c0 ( __wd m p l + off 2 )
        ? ! ( __vref c0 ) { ^ @ !v String { F ( __u m p ( string_data ( __f1 `stub: callind through %` c0 ) ) ) } } {}
        // (AGORA-2038) a closure it only calls: its code, which the
        // function's term would call (C.Elab's directCalls)
        : i dl ( __direct_line m p ( __pint_from c0 1 ) )
        ? >= dl 0 {
            : s df ( __wd m p dl 3 )
            : i di ( __mget . m names df )
            ? & >= di 0 ! ( __in callees di ) {
                ( vec_push [i] callees di )
                ( vec_push [String] callee_names ( string_from df ) )
            } {}
            ^ @ !v String { T }
        } {}
        : String vl \ ( __vlean m t ( __pint_from c0 1 ) )
        : i sigma \ ( __fn_sigma ( string_data vl ) )
        ? ! ( __in callees sigma ) {
            ( vec_push [i] callees sigma )
            ( vec_push [String] callee_names ( __f1 `fn%` ( string_data ( __ns sigma ) ) ) )
        } {}
        ^ @ !v String { T }
    } {}
    ? ( __eq rw `call` ) {
        ? < nw + off 2 { ^ @ !v String { F ( __u m p `stub: malformed call` ) } } {}
        : s f ( __wd m p l + off 1 )
        : i fi ( __mget . m names f )
        ? >= fi 0 {
            ? ! ( __in callees fi ) {
                ( vec_push [i] callees fi )
                ( vec_push [String] callee_names ( string_from f ) )
            } {}
            ^ @ !v String { T }
        } {}
        ? ( __stub_is_thru_intr f ) {
            // (AGORA-1298) a change of the frame's own buffer is `edit false`
            // in the body: no change through a borrow, as the stub's
            // `hasThru` must be the body's
            ? ! ( __stub_changes_own m p l + off 3 f ) { = has_thru T } {}
            ^ @ !v String { T }
        } {}
        ? ( __stub_is_nonthru_intr f ) {
            // (AGORA-1351) a push into a borrow is a change through it, as
            // it is in the body (__push_lent); into a borrow's variable
            // given a value of its own somewhere, it depends on where: no
            // guess
            : s op0 ? < + off 3 nw ( __wd m p l + off 3 ) ``
            ? & ( __sw f `vec_push__` ) ( __push_lent m t op0 1 ) {
                ? & ( __vref op0 ) ( __assigned m p op0 ) { ^ @ !v String { F ( __u m p ( string_data ( __f1 `stub: a push into %, a borrow given another value` op0 ) ) ) } } {}
                = has_thru T
            } {}
            ^ @ !v String { T }
        } {}
        // A stdlib function whose core summary finished its body and neither
        // mutates, reallocates, drops elements of, nor takes inout any
        // parameter cannot change elements through a borrow.
        : i si ( core_sum_index . m ir f )
        ? & >= si 0 & ( __eq ( __sval m f `body_done` `` ) `1` )
        & ! ( __shas m f `mutates` ) & ! ( __shas m f `reallocs` )
        & ! ( __shas m f `ireallocs` ) & ! ( __shas m f `drops` ) & ! ( __shas m f `thru` ) ! ( __shas m f `inout` ) {
            ^ @ !v String { T }
        } {}
        // (AGORA-1644) any other callee outside the program: a foreign one, or
        // the library's with no stub of its own. A completion runs it in place,
        // so what it may change through a borrow is this body's change, and a
        // closure it is handed is one this body may call. One that could call
        // the program in another way, a method through a `dyn` value or an
        // instance over a type whose traits the program implements, is not
        // answered for (`__plain_callee`).
        ? ! ( __plain_callee m f si ) { ^ @ !v String { F ( __u m p ( string_data ( __f1 `stub: cannot classify call of % for hasThru` f ) ) ) } } {}
        : i na ( __pcount ( __wd m p l + off 2 ) )
        : b ffi & >= si 0 ( __eq ( __sval m f `ffi` `` ) `1` )
        : ~ i j 0
        ~ < j na {
            : s op ( __wd m p l + + off 3 j )
            ? & ( __vref op ) ! | ffi ( __int_ty ( __vtyd m p ( __pint_from op 1 ) `` ) ) {
                : String at \ ( __vlean m t ( __pint_from op 1 ) )
                ? ( __sw ( string_data at ) `(.fn [` ) {
                    : i sg \ ( __fn_sigma ( string_data at ) )
                    ? ! ( __in callees sg ) {
                        ( vec_push [i] callees sg )
                        ( vec_push [String] callee_names ( __f1 `fn%` ( string_data ( __ns sg ) ) ) )
                    } {}
                } {
                    ? ( __has ( string_data at ) `(.fn [` ) {
                        ^ @ !v String { F ( __u m p ( string_data ( __f1 `stub: a value holding closures handed to %` f ) ) ) }
                    } {}
                }
            } {}
            = j + j 1
        }
        // (yes is always a body's: one may change a buffer of its own through
        // a borrow. No is said only where the callee's summary shows it: a
        // foreign function that writes nothing, or a library one that changes
        // parameters handed only what this frame made)
        ? ( __left_out_nothru m p l off f ffi ) {} { = has_thru T }
        ^ @ !v String { T }
    } {}
    ^ @ !v String { F ( __u m p ( string_data ( __f1 `stub: cannot classify rvalue %` rw ) ) ) }
}

// (AGORA-1187) Is `ty` a data enum met inside itself (a recursive one, the
// translation's `.mus`: `Json`)? (C.Elab, stricter, takes no recursive
// type: it answers no term.)
@ __rec_enum TlMod m s ty → b {
    // (a named type alone; the standard library's String and Vec are none)
    ? | | ! ( __sw ty `%` ) ( __eq ty `%String` ) ( __sw ty `%Vec__` ) { ^ F } {}
    : i k ( __denum m ty )
    ? < k 0 { ^ F } {}
    : CoreTy ct ( vec_at [CoreTy] . . m ir tys k )
    : i n ( vec_len [String] . ct vtys )
    : String inner ( string_from `__` )
    ( string_push_str inner ( string_data ( __from ty 1 ) ) )
    : ~ i j 0
    ~ < j n {
        // (itself, or inside a type argument: `%Vec__Json`)
        : s vt ( string_data ( vec_at [String] . ct vtys j ) )
        ? | ( __eq vt ty ) ( __ew vt ( string_data inner ) ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

// (AGORA-2136) Is there a library function in the program that its summary
// says changes something in place through a view of numbers (`slice_put`)?
// Its stub does not say so (__lib_nothru), so a number read out of a buffer
// by a loop is any number. (C.Elab's numWritesB.)
@ __num_writes TlMod m → b {
    : ~ TlSt t ( __st_new m )
    : i nf ( vec_len [i] . m prog )
    : ~ i p 0
    ~ < p nf {
        ? ( __sw ( __file m p ) `stdlib/` ) {
            : s ln ( __name m p )
            : i np ( __np m p )
            : ~ i j 0
            ~ < j np {
                ? | ( __sum_has_word m ln `mutates` j ) ( __sum_has_word m ln `drops` j ) {
                    : s ty ( __vtyd m p j `` )
                    : b nv ?? ( __lean_ty m t ty ) { T pty → & ( __nums_views ( string_data pty ) ) ( __has ( string_data pty ) `(.slice ` ) F _ → F }
                    ? & nv ! ( __eq ty `i8*` ) { ^ T } {}
                } {}
                = j + j 1
            }
        } {}
        = p + p 1
    }
    ^ F
}

// (AGORA-2136) Does a function of the program's own name an element of a slice
// of numbers `{ T*, i64 }` (`v3/*`, `v3/#1`), which the term reads out of the
// model's memory (`__slice_num_rhs`)? (A number out of a `Vec` or a `Slice` is
// any number.) (C.Elab's eltReadB.)
@ __elt_read TlMod m → b {
    : i nf ( vec_len [i] . m prog )
    : ~ i p 0
    ~ < p nf {
        ? ! ( __sw ( __file m p ) `stdlib/` ) {
            : i nl ( __nl m p )
            : ~ i l 0
            ~ < l nl {
                : i nw ( __nw m p l )
                : ~ i k 0
                ~ < k nw {
                    : s w ( __wd m p l k )
                    ? ( __has w `/` ) {
                        : i y ( __root_id w )
                        ? & & >= y 0 ( __slice_elt w y ) ( __num_slice_ty m ( __vtyd m p y `` ) ) { ^ T } {}
                    } {}
                    = k + k 1
                }
                = l + l 1
            }
        } {}
        = p + p 1
    }
    ^ F
}

// (AGORA-1298) Does library function `p` change nothing through a borrow:
// its summary finished its body, no element's buffer moves (no
// `ireallocs`), and every parameter it changes, reallocates, drops elements
// of or takes `inout` (`mutates`, `reallocs`, `drops`, `inout`) is a
// `String` or a `Vec` of numbers: a buffer whose elements hold none, which
// a body changes as its own (`edit false` of a fresh borrow of it), with no
// change inside an element. Or (AGORA-2136), changed only in place
// (`mutates`, `drops`), views of numbers, alone or beside numbers: a number
// written over a number, which ends nothing; a slice moves no buffer. The term
// does not show the write then, so not where a function of the program's own
// reads such a number as the model holds it (`__elt_read`). (C.Elab's
// libNoThruB.)
@ __lib_nothru TlMod m inout TlSt t i p → b {
    : s ln ( __name m p )
    // (AGORA-1644) one more share of an `Rc`: what changes is the count, which
    // A2 keeps (`cellClone`) and no body does
    ? & ( __eq ( __file m p ) `stdlib/std/rc.nu` ) ( __sw ln `rc_clone__` ) { ^ T } {}
    : i si ( core_sum_index . m ir ln )
    ? | | < si 0 ! ( __eq ( __sval m ln `body_done` `` ) `1` ) ( __shas m ln `thru` ) { ^ F } {}
    // (AGORA-1187: an inner buffer moved only of raw text, which no code
    // changes through, is no change: what holds the view moved its own)
    ? ( __shas m ln `ireallocs` ) {
        : ( Vec String ) iws ( vec_new [String] )
        : ( Slice u ) itx ( slice_of_str ( __sval m ln `ireallocs` `` ) )
        ( core_split_words itx 0 ( slice_len [u] itx ) iws )
        : ~ i ik 0
        ~ < ik ( vec_len [String] iws ) {
            : s iw ( string_data ( vec_at [String] iws ik ) )
            ? ! ( __isdig iw ) { ^ F } {}
            : i ij ( __pidx iw )
            ? | < ij 0 >= ij ( __np m p ) { ^ F } {}
            : s ity ( __vtyd m p ij `` )
            ? ! ( __eq ity `i8*` ) { ? ! ( __rec_enum m ity ) { ^ F } {} } {}
            = ik + ik 1
        }
    } {}
    : ( Vec String ) keys ( string_split ( string_from `mutates reallocs drops inout` ) ` ` )
    : ~ i q 0
    ~ < q ( vec_len [String] keys ) {
        : ( Vec String ) ws ( vec_new [String] )
        : ( Slice u ) tx ( slice_of_str ( __sval m ln ( string_data ( vec_at [String] keys q ) ) `` ) )
        ( core_split_words tx 0 ( slice_len [u] tx ) ws )
        : ~ i k 0
        ~ < k ( vec_len [String] ws ) {
            : s w ( string_data ( vec_at [String] ws k ) )
            ? ! ( __isdig w ) { ^ F } {}
            : i j ( __pidx w )
            ? | < j 0 >= j ( __np m p ) { ^ F } {}
            : s ty ( __vtyd m p j `` )
            // (AGORA-1187: or raw text, which no code changes through: what
            // the summary names changed is what holds the view, __mode)
            // (…or a recursive data enum, taken `inout` (__mode): changed as
            // the caller's owner)
            ? ! | | ( __eq ty `%String` ) ( __eq ty `i8*` ) & ( __sw ty `%Vec__` ) ( __int_ty ( string_data ( __from ty 6 ) ) ) {
                // (AGORA-1644: or, taken `inout` and no more, numbers and
                // views of numbers: nothing of its own to change through)
                : b plain ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] keys q ) ) `inout` ) {
                    ?? ( __lean_ty m t ty ) { T pty → ( __nums_views ( string_data pty ) ) F _ → F }
                } {
                    // (AGORA-2136: or, changed only in place, views of
                    // numbers, alone or beside numbers: slice_put's)
                    ? ( __eq ( string_data ( vec_at [String] keys q ) ) `reallocs` ) F {
                        ? ?? ( __lean_ty m t ty ) { T pty → ( __nums_views ( string_data pty ) ) F _ → F } ! . m ner F
                    }
                }
                ? & ! plain ! ( __rec_enum m ty ) { ^ F } {}
            } {}
            = k + k 1
        }
        = q + q 1
    }
    ^ T
}

// Build a stub `Fn` for function `p` (formal/C/Complete.lean): its signature
// from the core IR (`__fn_sig_init` + `__fn_params` + `__fn_lends`), and a
// body `(.seq s .panic)` whose `Stmt.calls` and `Stmt.hasThru` match the real
// body's. Returns F if any part of the signature or body cannot be classified.
// (AGORA-1299) Is `f` the standard library's `box_null` or `box_zero`: a
// null Box, or one whose value is zero bytes? No node of one value of its
// type stands for it, which a `Box` is taken for (B.box_new_refines): it
// gets no stub, so a call of it is refused, not assumed. (C.Elab's
// boxUnvaluedB.)
@ __box_unvalued s f → b { ^ | ( __sw f `box_null__` ) ( __sw f `box_zero__` ) }

// (AGORA-1674) Is the value of word `op` in function `p` lent by a call out
// of a handle whose contents threads share (A2's `.lk`: an `Arc`'s payload),
// through bindings and matches (`d`: how many are followed)? (C.Elab's
// shareLentB.)
@ __share_lent TlMod m inout TlSt t i p s op i d → b {
    // (too long a way to follow: not known, so yes)
    ? <= d 0 { ^ T } {}
    : i k ( __path_root op )
    ? < k 0 { ^ F } {}
    // (what a closure captured, its maker knows)
    ? == 3 ( __vkind m p k ) { ^ T } {}
    : i nl ( __nl m p )
    : ~ b r F
    : ~ i l ( __next_line m p k 0 )
    ~ & ! r < l nl {
        : i nw ( __nw m p l )
        // (bound, or given a value later: a join's arms, a `=`)
        ? & >= nw 4 | & ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) k & ( __eq ( __wd m p l 0 ) `assign` ) == ( __path_root ( __wd m p l 1 ) ) k {
            : s h ( __wd m p l 2 )
            ? ( __eq h `use` ) { = r ( __share_lent m t p ( __wd m p l 3 ) - d 1 ) } {}
            // (a literal holds what its parts hold)
            ? ( __eq h `agg` ) {
                : ~ i q 5
                ~ & ! r < q nw { = r ( __share_lent m t p ( __wd m p l q ) - d 1 ) = q + q 1 }
            } {}
            ? ( __eq h `payload` ) { = r ( __share_lent m t p ( __wd m p l 3 ) - d 1 ) } {}
            ? & ( __eq h `call` ) ( __call_lends m ( __wd m p l 3 ) ) {
                : ~ i q 5
                ~ & ! r < q nw {
                    : i a ( __path_root ( __wd m p l q ) )
                    ? >= a 0 {
                        : String aty ( __lean_ty_try m t ( __vtyd m p a `` ) )
                        = r | ( __has ( string_data aty ) `(.lk ` ) ( __has ( string_data aty ) `(.arc ` )
                        ? ! r { = r ( __share_lent m t p ( __wd m p l q ) - d 1 ) } {}
                    } {}
                    = q + q 1
                }
            } {}
        } {}
        // (an element a loop goes over)
        ? & & & ! r >= nw 3 ( __eq ( __wd m p l 0 ) `foreach` ) == ( __nid ( __wd m p l 1 ) ) k { = r ( __share_lent m t p ( __wd m p l 2 ) - d 1 ) } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ r
}

// Does `f`'s summary say that its result is lent (`retlend`, `ret_alias`,
// `ret_borrow=1`)? (C.Elab's callLendsB.)
@ __call_lends TlMod m s f → b {
    ^ | | ( __shas m f `retlend` ) ( __shas m f `ret_alias` ) ( __eq ( __sval m f `ret_borrow` `` ) `1` )
}

// The variable a word names or a place starts from (`v3`, `v3/items`), or -1.
@ __path_root s op → i {
    ? != ( nurl_str_get op 0 ) 118 { ^ -1 } {}
    : ~ i k 1
    : ~ i v 0
    : ~ b go T
    ~ go {
        : i c ( nurl_str_get op k )
        ? & >= c 48 <= c 57 { = v + * v 10 - c 48 = k + k 1 } { = go F }
    }
    : i e ( nurl_str_get op k )
    ^ ? & > k 1 | == e 0 == e 47 v -1
}

// (AGORA-1674) The code of the closure variable `k` of function `p` holds,
// where it is bound to a literal of the same function, through bindings,
// and never assigned (`d`: how many are followed); -1 where that is not
// known. (C.Elab's cloLitOf.)
@ __clo_lit_of TlMod m i p i k i d → i {
    ? <= d 0 { ^ -1 } {}
    : i nl ( __nl m p )
    : ~ i code -1
    : ~ i l ( __next_line m p k 0 )
    ~ < l nl {
        ? & & >= ( __nw m p l ) 2 ( __eq ( __wd m p l 0 ) `assign` ) == ( __path_root ( __wd m p l 1 ) ) k { ^ -1 } {}
        ? & & & < code 0 >= ( __nw m p l ) 4 ( __eq ( __wd m p l 0 ) `let` ) == ( __nid ( __wd m p l 1 ) ) k {
            ? ( __eq ( __wd m p l 2 ) `closure` ) { = code ( __mget . m names ( __wd m p l 3 ) ) } {
                : i y ( __path_root ( __wd m p l 3 ) )
                ? & & ( __eq ( __wd m p l 2 ) `use` ) >= y 0 ! ( __has ( __wd m p l 3 ) `/` ) { = code ( __clo_lit_of m p y - d 1 ) } {}
            }
        } {}
        = l ( __next_line m p k + l 1 )
    }
    ^ code
}

// (AGORA-1674) Does a code of closure type `ci` change its parameter `j`,
// but for what it changes through a handle that locks for itself (`syncd`: a
// send on a channel the parameter holds; not in `unsafe` code, whose
// `arc_set` says `syncd` too)? With `code` not -1, only that code is asked. (C.Elab's cloChangesB.)
@ __clo_changes TlMod m i ci i j i code → b {
    : i nf ( vec_len [i] . m code_cu )
    : ~ i q 0
    ~ < q nf {
        ? & == ( vec_at [i] . m code_cu q ) ci | < code 0 == q code {
            : s f ( __name m q )
            ? & | | | ( __sum_drops m f j ) ( __sum_has_word m f `reallocs` j ) ( __sum_has_word m f `ireallocs` j ) ( __sum_has_word m f `mutates` j )
            ! & ( __sum_has_word m f `syncd` j ) == 0 & . ( vec_at [CoreFn] . . m ir fns ( __cf m q ) ) flags 1 { ^ T } {}
        } {}
        = q + q 1
    }
    ^ F
}

// (AGORA-1674) Does function `p` of the program's own call a closure whose
// type's codes change their parameter `j` (__clo_changes, or a parameter
// passed by its address) with what a shared handle lends (__share_lent)?
// (C.Elab's shareChangedB.)
@ __stub_share_changed TlMod m inout TlSt t i p → b {
    ? ( __sw ( __file m p ) `stdlib/` ) { ^ F } {}
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m p l )
        : i at ? & > nw 3 ( __eq ( __wd m p l 1 ) `callind` ) 2 ? & > nw 4 ( __eq ( __wd m p l 2 ) `callind` ) 3 -1
        ? > at 0 {
            : i g ( __path_root ( __wd m p l + at 1 ) )
            : i ci ? >= g 0 ( __cu_of_ty m ( __vtyd m p g `` ) ) -1
            : i code ? >= g 0 ( __clo_lit_of m p g 8 ) -1
            ? >= ci 0 {
                : ( Vec String ) sig ( vec_new [String] )
                : ( Vec b ) adr ( vec_new [b] )
                : b _ok ?? ( __clo_sig2 ( string_data ( vec_at [String] . m cu_ty ci ) ) sig adr ) { T _o → T F _e → F }
                : ~ i q + at 2
                ~ < q nw {
                    : i j - q + at 2
                    : b byadr & < + j 1 ( vec_len [b] adr ) ( vec_at [b] adr + j 1 )
                    ? & | byadr ( __clo_changes m ci j code ) ( __share_lent m t p ( __wd m p l q ) 8 ) { ^ T } {}
                    = q + q 1
                }
            } {}
        } {}
        = l + l 1
    }
    ^ F
}

// The variable that is parameter `j` of function `q`, the inverse of
// __param_pos: `j` itself, and in a closure's code, whose captures are numbered
// first, the `j`th of its `kind 0` variables; -1 where there is none. (C.Elab's
// paramIds.)
@ __param_id TlMod m i q i j → i {
    ? ! ( __sw ( __name m q ) `__closure_` ) { ^ j } {}
    : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m q ) )
    : i nv ( vec_len [CoreVar] . fn vars )
    : ~ i n 0
    : ~ i z 0
    ~ < z nv {
        : CoreVar v ( vec_at [CoreVar] . fn vars z )
        ? == . v kind 0 {
            ? == n j { ^ . v id } {}
            = n + n 1
        } {}
        = z + z 1
    }
    ^ -1
}

// (AGORA-2264) Does closure code `p` leave in what its parameter `h` is handed
// a view of a part of it (`vkeeps`, a word `h>.^v`), which no pair of
// parameters says, nor its type's interface? Not where `h`'s type holds no
// view: what it is given is a copy. (C.Elab's codeKeepsPartB.)
@ __code_keeps_part TlMod m inout TlSt t i p → b {
    : String v ( string_from ( __sval m ( __name m p ) `vkeeps` `` ) )
    ? < ( string_len v ) 2 { ^ F } {}
    : ( Vec String ) ws ( string_split ( string_substr v 1 - ( string_len v ) 1 ) ` ` )
    : ~ i j 0
    ~ < j ( vec_len [String] ws ) {
        : s w ( string_data ( vec_at [String] ws j ) )
        : i g ( nurl_str_find w `>` )
        ? >= g 0 {
            : String h ( __sl w 0 g )
            : ~ String k ( __from w + g 1 )
            ? ( __sw ( string_data k ) `%` ) { = k ( __from w + g 2 ) } {}
            ? & ( __digits ( string_data h ) ) ! ( __digits ( string_data k ) ) {
                : String hx ( __lean_ty_try m t ( __vtyd m p ( __param_id m p ( __pint ( string_data h ) ) ) `` ) )
                : s hs ( string_data hx )
                ? | | | == ( string_len hx ) 0 ( __has hs `.slice` ) ( __has hs `] .any)` ) ( __has hs `] .lent)` ) { ^ T } {}
            } {}
        } {}
        = j + j 1
    }
    ^ F
}

@ __fn_stub TlMod m inout TlSt t i p s why ( Vec TlStub ) stubs → !String String {
    ? ( __text_written m p ) { ^ @ !String String { F ( __u m p `stub: a write into a text, which nurlc refuses` ) } } {}
    ? ( __share_written m p ) { ^ @ !String String { F ( __u m p `stub: a write into what an Arc shares, which nurlc refuses` ) } } {}
    ? ( __is_open m p ) {
        ( vec_push [TlStub] stubs @ TlStub { p ( string_from ( __name m p ) ) ( string_new ) ( string_new ) F ( string_from why ) } )
        ^ ( __ok ( string_from `{ params := [], resTy := .int, resOwn := false, lends := [], rholds := [],\n    outHolds := [], body := (.seq .panic .panic), nvars := 0 }` ) )
    } {}
    ? ( __box_unvalued ( __name m p ) ) { ^ @ !String String { F ( __u m p `stub: a null or zeroed Box` ) } } {}
    // (AGORA-1091) a raw-text parameter the function keeps (its summary's
    // `keeps`, not taken as a `sink`): the translation reads it as a `sink`,
    // where nurlc's code keeps a view and the caller's binding releases the
    // text at its scope's end. A checked body cannot keep a view of a `sink`
    // past its end, but a stub's signature cannot say what it keeps: no stub
    : s snm ( __name m p )
    : i snp ( __np m p )
    // (most functions change nothing they are handed: asked of the summary once)
    : b chg | | | | ( __shas m snm `drops` ) ( __shas m snm `mutates` ) ( __shas m snm `reallocs` ) ( __shas m snm `ireallocs` ) ( __shas m snm `thru` )
    : ~ i sj 0
    ~ < sj snp {
        ? & & & ( __eq ( __vtyd m p sj `` ) `i8*` ) ( __sum_has_word m snm `keeps` sj ) ! ( __sum_has_word m snm `sink` sj ) ! ( __svr_keep_m m snm sj ) {
            ^ @ !String String { F ( __u m p `stub: a raw-text parameter the function keeps` ) }
        } {}
        // (AGORA-1644: nor a slice's)
        ? & ( __kept_view m p sj ) ! ( __svr_keep_m m snm sj ) {
            ^ @ !String String { F ( __u m p `stub: a slice parameter the function keeps` ) }
        } {}
        // (AGORA-1738) what an `Arc` shares, changed in place (`arc_set`, in
        // an `unsafe` function): A2's payload is frozen, so no body that
        // meets the signature does it. (Not, in safe code, through a handle
        // in it that locks for itself, `syncd`: a send on its channel. An
        // `unsafe` function's `arc_set` says `syncd` too. Nor where the
        // Arc module's own release takes a share over, which changes a
        // count: any other function that takes one over leaves the payload
        // to the other shares.)
        // (AGORA-2264) Nor what a slice views, changed or released through it
        // (`( vec_clear [String] ( slice_at … ss 0 ) )`): the slice is a view
        // (`.inp`, frozen), so no body that meets the signature does it, and
        // the caller would keep what it ends. Not where it views numbers.
        ? & chg ( __changed_by m snm sj ) {
            : i sid ( __param_id m p sj )
            : String aty ( __lean_ty_try m t ( __vtyd m p sid `` ) )
            ? ( __sw ( string_data aty ) `(.arc ` ) {
                ? & ! & ( __sum_has_word m snm `syncd` sj ) == 0 & . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) flags 1 ! & ( __eq ( __file m p ) `stdlib/std/arc.nu` ) != 0 & ( __vflags m p sid ) 4 {
                    ^ @ !String String { F ( __u m p `stub: what an Arc shares, changed in place` ) }
                } {}
            } {}
            ? ( __sw ( string_data aty ) `(.slice ` ) {
                ? ! ( __nums_only ( string_data ( __sl ( string_data aty ) 8 -1 ) ) ) { ^ @ !String String { F ( __u m p `stub: what a slice it is handed views, changed` ) } } {}
            } {}
        } {}
        = sj + sj 1
    }
    \ ( __fn_sig_init m t p F )
    // (AGORA-1187) a result that views what the function was handed: a
    // slice handed back as owned no checked body has (a caller would keep a
    // view with no lender behind it), and raw text lent from a view an
    // argument holds is left to a body the translation checks; the stub
    // assumes neither (C.Elab's fnStubElab: `.slice`, `borrowedB`). A slice
    // nurlc marks lent (AGORA-1193: `retlend`, `lkind`) is a borrow of the
    // parameters it names (__fn_sig_init), as a result aliasing one is.
    // (AGORA-1270) A view of nothing the function was handed (its summary's
    // `ret_unowned=1` and no `rviews`, lending no parameter): static or
    // global text, `→ s` of a literal. A view that depends on no binding,
    // as a static block's (`Rhs.slit`, AGORA-1243), is the caller's to keep;
    // the stub states it (`lends := []`).
    : b static_view & & ! . t res_own ( __static_view m snm ) == 0 ( string_len ( __fn_lends t ) )
    // (AGORA-1187) …and raw text pointing into the parameters nurlc names
    // (`retptr`), a view of each (__rptr_lends, g_tl_rptr; C.Elab's
    // rptrLends): what the stub states
    ? & ( __sw ( string_data . t res_ty ) `(.slice` ) | . t res_own & & & ( __borrowed m snm ) ! static_view ! g_tl_rptr ! g_tl_svr {
        ^ @ !String String { F ( __u m p `stub: a result that views what the function was handed` ) }
    } {}
    // (AGORA-1678) `ireallocs` alone: a buffer reached from the parameter,
    // its own through another name of it, may move. A checked body shows
    // which; a stub says the most, `.drop` (C.Elab's fnStubElab)
    : String params0 \ ( __fn_params m t )
    : String params ? . t closure params0 ( string_replace params0 `(.inout .dropIn)` `(.inout .drop)` )
    // (AGORA-1187) a library function that can be handed a closure: its body
    // calls it, the closure's interface, which a stub, its statements left
    // out, does not name. No real body would then complete the stub
    // (`C.Completes` asks the same calls), and the conditional certificate
    // would say nothing of the callback. Left out, as C.Elab's `fnStubElab`
    // leaves it (`tyHoldsClo`). (AGORA-1293: not one whose body calls no
    // closure, which keeps or hands on what it is handed: its closure
    // parameters are of class `send`, `__cell_scan`, and its stub names
    // every call it makes.)
    // (AGORA-1303) …but a closure handed as a parameter of its own that the
    // function only runs (its summary's `invoke_only`: nurlc verified it
    // keeps it nowhere and hands it to nothing that may; and no `keeps`,
    // `stores`, `escapes` or `sink` of it): the stub names its interface `σ` as a
    // call (`__stub_sigmas`). A real body runs it in place, inlined through
    // the library functions it hands it to, and calls `σ` (`Stmt.calls` of
    // `.callc`); one that never runs it completes the stub by a call on a
    // path it never takes. A closure held inside another value, or kept,
    // is still left out.
    : ( Vec i ) sigmas ( vec_new [i] )
    ? ( __sw ( __file m p ) `stdlib/` ) {
        : i snp2 ( __np m p )
        : ~ i cj 0
        ~ < cj snp2 {
            // (a closure the function keeps, of class `send`, AGORA-1293's
            // `__cell_scan`: its stub names every call it makes, as before)
            : !String String cr ( __lean_ty m t ( __vtyd m p cj `` ) )
            : !String String cr2 ? ( __in ( vec_at [( Vec i )] . m cellv p ) cj ) @ !String String { F ( string_from `send` ) } cr
            ?? cr2 {
                T cty → {
                    : s ct ( string_data cty )
                    : i sg ( __clo_param_sigma ct )
                    ? & >= sg 0 ( __only_runs m snm cj ) {
                        ? ! ( __in sigmas sg ) { ( vec_push [i] sigmas sg ) } {}
                    } {
                        // (…or of class `lent`, AGORA-1319: the stub would not
                        // name the call its body makes; C.Elab refuses it,
                        // tyHoldsClo; review of #3020. One of class `send` kept
                        // in a cell is the cell scan's, AGORA-1293.)
                        ? | ( __has ct `] .any)` ) ( __has ct `] .lent)` ) {
                            ^ @ !String String { F ( __u m p `stub: a library function handed a closure` ) }
                        } {}
                    }
                }
                F _ce → {}
            }
            = cj + cj 1
        }
    } {}
    // (AGORA-1304) a result lent from a parameter that holds a cell share
    // (`(.cell`): a view of the state the library changes in place through
    // any share, or of the share, which a stub's signature cannot tell
    // apart. Left out, as C.Elab's `fnStubElab` leaves it (`tyHoldsCell`).
    // (AGORA-1187) The standard library's element read of a `Vec` of shares
    // (`vec_get` of a `Vec Regex`) lends the element, the share
    // itself, which no change through a share moves (`__share_elem_read`).
    : i cnp ( __np m p )
    : ~ i cj 0
    ~ < cj cnp {
        ?? ( __lean_ty m t ( __vtyd m p cj `` ) ) {
            T cty → {
                ? & | ( __has ( string_data cty ) `(.cell` ) ( __has ( string_data cty ) `(.lk .int)` ) ! & == cj 0 ( __share_elem_read m p ( string_data cty ) ) {
                    : String pre ( __f1 `(%,` ( string_data ( __ns cj ) ) )
                    : i nle ( vec_len [String] . t lends )
                    : ~ i q 0
                    ~ < q nle {
                        ? ( __sw ( string_data ( vec_at [String] . t lends q ) ) ( string_data pre ) ) {
                            ^ @ !String String { F ( __u m p `stub: a result lent from a library handle's state` ) }
                        } {}
                        = q + q 1
                    }
                } {}
            }
            F _ce → {}
        }
        = cj + cj 1
    }
    : String lends ( __fn_lends t )
    : s own ? . t res_own `true` `false`
    : ( Vec i ) callees ( vec_new [i] )
    : ( Vec String ) callee_names ( vec_new [String] )
    : ~ b has_thru F
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        : i nw ( __nw m p l )
        ? > nw 0 {
            : s w0 ( __wd m p l 0 )
            ? | | | | | ( __eq w0 `line` ) ( __eq w0 `nop` ) ( __eq w0 `scope` ) ( __eq w0 `end` ) ( __eq w0 `if` ) ( __eq w0 `else` ) {
            } {
                ? | | | | | ( __eq w0 `match` ) ( __eq w0 `arm` ) ( __eq w0 `loop` ) ( __eq w0 `loopcond` ) ( __eq w0 `foreach` ) ( __eq w0 `break` ) {
                } {
                    ? | | | | ( __eq w0 `continue` ) ( __eq w0 `drop` ) ( __eq w0 `ret` ) ( __eq w0 `retnx` ) ( __eq w0 `defer` ) {
                    } {
                        ? ( __eq w0 `let` ) {
                            ? < nw 3 { ^ @ !String String { F ( __u m p `stub: malformed let` ) } } {}
                            : i vid ( __pint ( __wd m p l 1 ) )
                            ? ( __is_dtor m ( __vtyd m p vid `` ) ) {
                                : i df ( __dtor_f m ( __vty m p vid ) )
                                ? < df 0 { ^ @ !String String { F ( __u m p `stub: unknown destructor` ) } } {}
                                ? ! ( __in callees df ) {
                                    ( vec_push [i] callees df )
                                    ( vec_push [String] callee_names ( string_from ( __name m df ) ) )
                                } {}
                            } {}
                            \ ( __stub_rv m t p l 2 callees callee_names has_thru )
                        } {
                            ? ( __eq w0 `assign` ) {
                                // (AGORA-1074) a global given anything but a number
                                // or a constant: a stub's signature cannot say what
                                // the global keeps (a view of a parameter, say), so
                                // the function gets none and its program is refused
                                ? & >= nw 3 ( __sw ( __wd m p l 1 ) `g:` ) {
                                    : s gv ( __wd m p l 2 )
                                    : ~ b num ( __eq gv `scalar` )
                                    ? & ( __eq gv `use` ) >= nw 4 {
                                        : s gop ( __wd m p l 3 )
                                        ? ( __eq gop `c` ) { = num T } {
                                            ? ( __vref gop ) { = num ( __int_ty ( __vtyd m p ( __pint_from gop 1 ) `` ) ) } {}
                                        }
                                    } {}
                                    ? ! num { ^ @ !String String { F ( __u m p `stub: a global given a value that is no number` ) } } {}
                                } {}
                                \ ( __stub_rv m t p l 2 callees callee_names has_thru )
                            } {
                                ? ( __eq w0 `eval` ) {
                                    \ ( __stub_rv m t p l 1 callees callee_names has_thru )
                                } {
                                    ^ @ !String String { F ( __u m p ( string_data ( __f1 `stub: cannot classify statement %` w0 ) ) ) }
                                }
                            }
                        }
                    }
                }
            }
        } {}
        = l + l 1
    }
    // (AGORA-1187) a library function taken in as a stub: its statements
    // are left out, so what it changes is read off its summary, as a call
    // of it is classed (`__stub_rv`): through a borrow unless its body was
    // summarised whole and what it changes is its own Strings and Vecs of
    // numbers (__lib_nothru, AGORA-1298)
    // (AGORA-1303) the interfaces of the closures it is handed, after the
    // calls its statements make (C.Elab's fnStubElab, the same order)
    : ~ i sq 0
    ~ < sq ( vec_len [i] sigmas ) {
        : i sgv ( vec_at [i] sigmas sq )
        ? ! ( __in callees sgv ) {
            ( vec_push [i] callees sgv )
            ( vec_push [String] callee_names ( __f1 `fn%` ( string_data ( __ns sgv ) ) ) )
        } {}
        = sq + sq 1
    }
    ? ( __sw ( __file m p ) `stdlib/` ) { = has_thru ! ( __lib_nothru m t p ) } {}
    // (AGORA-1830) the result views a parameter, or holds a view of one, and
    // no word the signature is made of says so (`rlend`, nurlc's own answer):
    // the caller would keep it past the parameter's end
    ? ( __shas m ( __name m p ) `rlend` ) { ^ @ !String String { F ( __u m p `stub: a result that views a parameter, which its signature does not say` ) } } {}
    // (AGORA-1830: or as nurlc says of it, whatever its statements show)
    ? ( __shas m ( __name m p ) `thru` ) { = has_thru T } {}
    : ~ String s ? has_thru ( string_from `(.edit true 0 (.trunc (.lit 0)))` ) ( string_from `.skip` )
    : ~ i q - ( vec_len [i] callees ) 1
    ~ >= q 0 {
        : String gs ( __ns ( vec_at [i] callees q ) )
        ? ( __eq ( string_data s ) `.skip` ) {
            = s ( __f1 `(.letcall 0 % [] .skip)` ( string_data gs ) )
        } {
            = s ( __f2 `(.seq (.letcall 0 % [] .skip) %)` ( string_data gs ) ( string_data s ) )
        }
        = q - q 1
    }
    : String body ( __f1 `(.seq % .panic)` ( string_data s ) )
    : String rh0 \ ( __rholds m t lends )
    : String rh ( __free_holds own ( string_data . t res_ty ) ? & . t res_own == 0 ( string_len rh0 ) ( __lk_holds m t ) rh0 )
    // (AGORA-1664) An owned result that lends nothing and holds nothing,
    // where the summary says it may lend a parameter (`lkind`), or that it
    // is a borrow of something else (`ret_borrow=1`): what a caller keeps
    // of it past its source's end the term would not see, so no stub says
    // it. (C.Elab's fnStubElab.)
    ? & & & . t res_own == 0 ( string_len rh ) ! ( __nums_prod ( string_data . t res_ty ) ) | ( __may_lend m p ) ( __eq ( __sval m ( __name m p ) `ret_borrow` `` ) `1` ) { ^ @ !String String { F ( __u m p `stub: a result that may be lent, as a value of the caller's own` ) } } {}
    : String a ( __f5 `{ params := [%], resTy := %, resOwn := %, lends := [%], rholds := [%],\n` ( string_data params ) ( string_data . t res_ty ) own ( string_data lends ) ( string_data rh ) )
    // (what its `inout` parameters are left holding: the real function's,
    // which the stub's signature is, `SameSig`; a closure code's, its
    // type's union past the environment, as __lean has it)
    : ~ String oh ( string_new )
    ? ! . t closure {
        : ( Vec String ) modes \ ( __param_modes m t )
        = oh ( __out_holds m ( __name m p ) modes 0 )
        // (AGORA-1644) A stub says all its summary says of what the caller is
        // left with: a view the function leaves in a parameter that the
        // signature does not name (`vkeeps`: a view of a value stored into
        // the value itself), or a closure it hands back that changes what
        // the function was handed (`retclomut`; a result holds a view of
        // it, never its change), is a premise no real body meets, and the
        // caller would keep a view the run ends
        ? ! ( __keeps_said m t ( __name m p ) ( string_data oh ) ) { ^ @ !String String { F ( __u m p `stub: a view the function leaves in a parameter, which its signature does not say` ) } } {}
        ? ( __shas m ( __name m p ) `retclomut` ) { ^ @ !String String { F ( __u m p `stub: a closure handed back that changes what the function was handed` ) } } {}
    } {
        // (AGORA-2264: as of a function above)
        ? ( __code_keeps_part m t p ) { ^ @ !String String { F ( __u m p `stub: a view the function leaves in a parameter, which its signature does not say` ) } } {}
        : i ci ( vec_at [i] . m code_cu p )
        ? >= ci 0 {
            : ( Vec String ) cms \ ( __code_modes m t )
            = oh ( __holds_of ( vec_at [( Vec i )] . m cu_pair ci ) cms 1 )
        } {}
    }
    // (AGORA-1674) What a shared handle lends, handed to a closure that
    // changes it: A2 changes a share's contents under its lock only, so no
    // body that meets the signature does this
    ? ( __stub_share_changed m t p ) { ^ @ !String String { F ( __u m p `stub: what a shared handle lends, handed to a closure that changes it` ) } } {}
    : String cstr ( string_new )
    : i nc ( vec_len [String] callee_names )
    : ~ i ci 0
    ~ < ci nc {
        ? > ci 0 { ( string_push_str cstr `, ` ) } {}
        ( string_push_str cstr ( string_data ( vec_at [String] callee_names ci ) ) )
        = ci + ci 1
    }
    // (its signature is read off the term once the parameters are marked, `__emit`)
    ( vec_push [TlStub] stubs @ TlStub { p ( string_from ( __name m p ) ) ( string_new ) cstr has_thru ( string_from why ) } )
    ^ ( __ok ( __f3 `%    outHolds := [%], body := %, nvars := 0 }` ( string_data a ) ( string_data oh ) ( string_data body ) ) )
}

// __fn_lean_safe, but a library function taken in (AGORA-1187) whose body
// crossed the raw boundary is never translated: it is assumed, by a stub
// made from its signature and summary.
@ __fn_lean_lib TlMod m inout TlSt t i p → !String String {
    ? ( __sw ( __file m p ) `stdlib/` ) {
        // (AGORA-1305) …unless the IR holds its body whole
        // (`__lib_body_whole`): then it is translated as the program's own
        // are, and only where that fails is it assumed. Bit 0 of its flags
        // is the library's (code it may write raw), not an `unsafe` the
        // program vouches for: the term is the IR's, checked like any.
        ? ! ( __lib_body_whole . m ir ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) ) {
            ^ @ !String String { F ( __f1 `%: a library function, assumed` ( __name m p ) ) }
        } {}
        ^ ( __fn_lean m t p )
    } {}
    ^ ( __fn_lean_safe m t p )
}

// One function's term (`__fn_init`, then `__lean`), or why not.
@ __fn_lean TlMod m inout TlSt t i p → !String String {
    \ ( __fn_init m t p )
    ^ ( __lean m t )
}

// __fn_lean of a function the rules hold; an `unsafe` function of the
// program's own (bit 0 of its `fn` line's flags: the body may use raw
// memory, and the program vouches for it, CLAIM.md's trusted base) is not
// translated, whatever its body: a body the rules were not asked of is not
// one the certificate may call proved (AGORA-1068). It is refused with
// this reason, and a conditional certificate assumes it by a stub.
// (AGORA-1644) Is `p` a `main` whose program holds functions with no term:
// `open` or `open threads`, its one statement, in the place of all it had
// (`reach_open`)? Its stub is an open
// one (`C.CompletesOpen`): nothing is said of its body. (C.Elab's openFnB,
// asked of `main` without a parameter in fnStubElab: the open stub has none,
// and only `main` is called by nothing.)
@ __is_open TlMod m i p → b {
    ? | ! ( __eq ( __name m p ) `main` ) != ( __np m p ) 0 { ^ F } {}
    ? | != ( __nl m p ) 1 ! ( __eq ( __wd m p 0 0 ) `open` ) { ^ F } {}
    ^ | == ( __nw m p 0 ) 1 & == ( __nw m p 0 ) 2 ( __eq ( __wd m p 0 1 ) `threads` )
}

@ __fn_lean_safe TlMod m inout TlSt t i p → !String String {
    ? ( __is_open m p ) { ^ @ !String String { F ( __f1 `%: it calls functions that have no term` ( __name m p ) ) } } {}
    ? != 0 & . ( vec_at [CoreFn] . . m ir fns ( __cf m p ) ) flags 1 {
        ^ @ !String String { F ( __f1 `%: an unsafe function, vouched for by the program and not proved` ( __name m p ) ) }
    } {}
    ? ( __text_written m p ) { ^ @ !String String { F ( __f1 `%: a write into a text, which may be a literal's: nurlc refuses it` ( __name m p ) ) } } {}
    ? ( __share_written m p ) { ^ @ !String String { F ( __f1 `%: a write into what an Arc shares, which other threads may read: nurlc refuses it` ( __name m p ) ) } } {}
    ^ ( __fn_lean m t p )
}

// (AGORA-2212) Does function `p` of the program's own write a text through a
// view of it, or hand one to a function that writes it (its summary's
// `textw=1`, which nurlc's engine refuses)? A literal's text lies in memory
// that may not be written. A2 has no such write: the stub of `slice_put` says
// that a number written over a number harms nothing (__lib_nothru), which holds
// of a buffer's numbers alone. So the function has no term, and no stub: no
// body like it is one that may be assumed. (C.Elab's textWrittenB.)
@ __text_written TlMod m i p → b { ^ ( __eq ( __sval m ( __name m p ) `textw` `` ) `1` ) }

// (AGORA-2245) …or change in place what an `Arc` shares or a `% Frozen` handle
// lends (`sharew=1`, which nurlc's engine refuses, through any calls)? Another
// thread may read it at that moment, and the stub of `slice_put` does not say
// that it writes. So no term, and no stub. (C.Elab's shareWrittenB.)
@ __share_written TlMod m i p → b { ^ ( __eq ( __sval m ( __name m p ) `sharew` `` ) `1` ) }

// The module of core IR `ir`: its program functions, their names, the
// types with a destructor and each variable's flags; the fields made from
// these are filled in by `__mod_fill`, in place: a module made again from
// another's fields copies the whole core IR, which took a quarter of a
// large program's translation and two more copies of the IR in memory
// (AGORA-1049).
@ __mod_base CoreIR ir → TlMod { ^ ( __mod_base_x ir ( map_new [String i] ) F ) }

// (AGORA-1187) A library function taken in as a stub, its statements left
// out but the calls its body makes of the program's functions (`names`):
// one `eval call g 0` line for each such callee `g`, in the order its body
// first names it. Its stub names them (`__fn_stub`), so a real body, which
// makes those calls, completes it (`C.Completes`: the same calls); before,
// such a function was left out of the program and a call of it refused.
// (C.Elab's `libCallsBody`.)
@ __lib_calls CoreFn fn ( HashMap String i ) names → CoreFn {
    : ~ CoreFn h ( __fn_header fn )
    : ( Vec String ) seen ( vec_new [String] )
    : i nl - ( vec_len [i] . fn wstart ) 1
    : ~ i l 0
    ~ < l nl {
        : i nw ( core_nwords fn l )
        : ~ i j 0
        ~ < + j 1 nw {
            ? ( __eq ( core_word fn l j ) `call` ) {
                : s cn ( core_word fn l + j 1 )
                ? >= ( __mget names cn ) 0 {
                    : ~ b dup F
                    : ~ i q 0
                    ~ & ! dup < q ( vec_len [String] seen ) { ? ( __eq ( string_data ( vec_at [String] seen q ) ) cn ) { = dup T } {} = q + q 1 }
                    ? ! dup {
                        ( vec_push [String] seen ( string_from cn ) )
                        ( vec_push [String] . h words ( string_from `eval` ) )
                        ( vec_push [String] . h words ( string_from `call` ) )
                        ( vec_push [String] . h words ( string_from cn ) )
                        ( vec_push [String] . h words ( string_from `0` ) )
                        ( vec_push [i] . h wstart ( vec_len [String] . h words ) )
                        ( vec_push [i] . h vstart 0 )
                    } {}
                } {}
                = j + j 2
            } { = j + j 1 }
        }
        = l + l 1
    }
    ^ h
}

// Function `fn` with its statements left out: its header and variables.
@ __fn_header CoreFn fn → CoreFn {
    : ~ CoreFn h @ CoreFn { ( string_clone . fn name ) ( string_clone . fn ret ) . fn np . fn line ( string_clone . fn file ) . fn flags ( string_clone . fn template )
        ( vec_clone [CoreVar] . fn vars ) ( vec_clone [i] . fn vids ) ( vec_clone [i] . fn vrec ) ( vec_new [String] ) ( __vec1 0 ) ( vec_new [String] ) ( __vec1 0 ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
    ^ h
}

@ __vec1 i x → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v x )
    ^ v
}

// (AGORA-1187) The library functions the program's own functions call
// (`call f`, a word of a statement) that the program takes in as assumed
// stubs: of the standard library's file, named like no library call the
// translation lowers (`__lib_call_name`) and no destructor, and not in
// `excl` (those whose stub cannot be built). One flag a function.
@ __lib_stubs CoreIR ir ( HashMap String i ) excl → ( Vec b ) {
    : i nall ( vec_len [CoreFn] . ir fns )
    : ( Vec b ) take ( vec_new [b] )
    : ( HashMap String i ) lib ( map_new [String i] )
    : ( HashMap String i ) own ( map_new [String i] )
    // (AGORA-1359) a library destructor function (`drop__T`), by its name:
    // a translated body that binds a value of `T` runs `drop__T` at the
    // binding's scope end (`__dtor_of`'s `letd`), so it must be in the
    // module's names — taken in here, a stub like every library function
    // a translated body needs.
    : ( HashMap String i ) dtors ( map_new [String i] )
    : ~ i k 0
    ~ < k nall {
        : CoreFn fn ( vec_at [CoreFn] . ir fns k )
        ( vec_push [b] take F )
        : s nm ( string_data . fn name )
        ? ! ( __sw ( string_data . fn file ) `stdlib/` ) { ( __mset own nm k ) } {}
        ? & & & ( __sw ( string_data . fn file ) `stdlib/` ) ! ( __lib_call_name nm ) ! ( __sw nm `drop__` ) < ( __mget excl nm ) 0 {
            ? < ( __mget lib nm ) 0 { ( __mset lib nm k ) } {}
        } {}
        ? & & ( __sw ( string_data . fn file ) `stdlib/` ) ( __sw nm `drop__` ) < ( __mget excl nm ) 0 {
            ? < ( __mget dtors nm ) 0 { ( __mset dtors nm k ) } {}
        } {}
        = k + k 1
    }
    // (AGORA-1359) the named types whose own `% Drop` a translated body
    // must run: exactly the ones `__mod_base_x` marks in its `dtor` map (a
    // `d` flag and not a library state's — a state's destructor is the
    // library's alone, AGORA-1304).
    : ( HashMap String i ) dty ( map_new [String i] )
    : i nty ( vec_len [CoreTy] . ir tys )
    : ~ i ti 0
    ~ < ti nty {
        : CoreTy ct ( vec_at [CoreTy] . ir tys ti )
        ? & ( __has ( string_data . ct drops ) `d` ) ! | ( __lib_state_drops ( string_data . ct drops ) ) ( __lib_opaque_drops ( string_data . ct drops ) ) {
            ( __mset dty ( string_data . ct name ) 1 )
        } {}
        = ti + ti 1
    }
    = k 0
    ~ < k nall {
        : CoreFn fn ( vec_at [CoreFn] . ir fns k )
        ? ! ( __sw ( string_data . fn file ) `stdlib/` ) {
            : i nl - ( vec_len [i] . fn wstart ) 1
            : ~ i l 0
            ~ < l nl {
                : i nw ( core_nwords fn l )
                : ~ i j 0
                ~ < + j 1 nw {
                    ? ( __eq ( core_word fn l j ) `call` ) {
                        : i g ( __mget lib ( core_word fn l + j 1 ) )
                        ? >= g 0 { : b _t ( vec_set [b] take g T ) } {}
                        = j + j 2
                    } { = j + j 1 }
                }
                = l + l 1
            }
        } {}
        = k + k 1
    }
    // (AGORA-1639) …and each that sets a global of the program's at start:
    // the entry point calls it
    = k 0
    ~ < k ( vec_len [CoreInit] . ir inits ) {
        : i g ( __mget lib ( string_data . ( vec_at [CoreInit] . ir inits k ) func ) )
        ? >= g 0 { : b _t ( vec_set [b] take g T ) } {}
        = k + k 1
    }
    // (AGORA-1305) …and, in turn, each such function a taken one calls
    // whose body the IR holds whole (`__lib_body_whole`): that body is
    // translated where it can be, and its callees are then the program's
    // too. A taken function whose body crossed the raw boundary is a stub
    // whatever it calls.
    : ~ b chg T
    ~ chg {
        = chg F
        = k 0
        ~ < k nall {
            : CoreFn fn ( vec_at [CoreFn] . ir fns k )
            ? & ( vec_at [b] take k ) ( __lib_body_whole ir fn ) {
                : i nl - ( vec_len [i] . fn wstart ) 1
                : ~ i l 0
                ~ < l nl {
                    : i nw ( core_nwords fn l )
                    : ~ i j 0
                    ~ < + j 1 nw {
                        ? ( __eq ( core_word fn l j ) `call` ) {
                            : i g ( __mget lib ( core_word fn l + j 1 ) )
                            ? & >= g 0 ! ( vec_at [b] take g ) { : b _t ( vec_set [b] take g T ) = chg T } {}
                            = j + j 2
                        } { = j + j 1 }
                    }
                    = l + l 1
                }
            } {}
            // (AGORA-1359) …and the destructors a translated body runs.
            // A value of a type with its own `% Drop` is bound by `letd`,
            // whose scope's end runs `drop__T` (the IR's `drop` lines are
            // that end), so every such value a function whose body is
            // translated declares — the program's own functions, and the
            // taken ones whose bodies are whole — needs `drop__T` in the
            // module's names. No call edge reaches a destructor (the IR
            // shows no call of it), which is why the call edges above
            // never took one in. With them, to a fixpoint: a destructor
            // taken in whose body is whole is translated too, and its own
            // values may need another.
            ? | ! ( __sw ( string_data . fn file ) `stdlib/` ) & ( vec_at [b] take k ) ( __lib_body_whole ir fn ) {
                : i nv ( vec_len [CoreVar] . fn vars )
                : ~ i vi 0
                ~ < vi nv {
                    : CoreVar cv ( vec_at [CoreVar] . fn vars vi )
                    : s ty ( string_data . cv ty )
                    ? & ( __sw ty `%` ) > ( __mget dty ty ) 0 {
                        : String dn ( __f1 `drop__%` ( string_data ( __lstrip_pct ty ) ) )
                        : i g ( __mget dtors ( string_data dn ) )
                        ? & >= g 0 ! ( vec_at [b] take g ) { : b _t ( vec_set [b] take g T ) = chg T } {}
                    } {}
                    = vi + vi 1
                }
            } {}
            = k + k 1
        }
    }
    // (A taken function whose own body calls a function of the program,
    // its own or one taken here, itself included, stays: its stub names
    // those callees, `__lib_calls`, so a real body completes it
    // (`C.Completes` asks the same calls).)
    ^ take
}

// (AGORA-1305) Does the translation read library function `fn`'s body
// (`g_tl_bodies`), and does the IR hold it whole: its `fn` line's flags do
// not say that its body crossed the raw boundary (2: raw memory, 4: a
// foreign function), past which nurlc keeps only whom the body calls
// (core_raw_use)? Bit 0 alone says only that the library may write raw
// code there (bck_unsafe_ctx). (C.Elab's `bodyWholeB`, under `bw`.)
// (AGORA-1307) A foreign function the body calls does not cut it short
// when each one it calls is a foreign function of numbers alone
// (`__ffi_leaf`): the call is that row's construct, and the body is still
// the IR's whole.
@ __lib_body_whole CoreIR ir CoreFn fn → b {
    ? | ! g_tl_bodies != 0 & . fn flags 2 { ^ F } {}
    ? == 0 & . fn flags 4 { ^ T } {}
    : i nw ( vec_len [String] . fn words )
    : ~ i k 0
    ~ < + k 2 nw {
        ? ( __eq ( string_data ( vec_at [String] . fn words k ) ) `call` ) {
            : s cf ( string_data ( vec_at [String] . fn words + k 1 ) )
            ? ( __ffi_of ir cf ) {
                ? ! ( __ffi_leaf ir cf ( __pint ( string_data ( vec_at [String] . fn words + k 2 ) ) ) ) { ^ F } {}
            } {}
        } {}
        = k + k 1
    }
    ^ T
}

// (AGORA-1307) Is `f` a foreign function the program declares (its
// summary's `ffi=1`: nurlc holds no body of it)? (AGORA-1308: a function
// with a body, `body_done`, never is, whatever an older nurlc wrote beside
// it: C.Elab's `ffiOfB`.)
@ __ffi_of CoreIR ir s f → b {
    : i si ( core_sum_index ir f )
    ? < si 0 { ^ F } {}
    : CoreSum sm ( vec_at [CoreSum] . ir sums si )
    ? >= ( core_sum_key sm `body_done` ) 0 { ^ F } {}
    : i k ( core_sum_key sm `ffi` )
    ? < k 0 { ^ F } {}
    ^ ( __eq ( string_data ( vec_at [String] . sm vals k ) ) `1` )
}

// (AGORA-1307) The foreign functions of numbers alone (B.summaryTable's
// `assumed` rows of them): the C library's mathematics (libm) and the C
// runtime's clocks, sleep, fiber questions and deterministic exp/log. Each reads the numbers it
// is handed and answers a number; it reads or writes no memory of the
// program's, keeps nothing and allocates nothing. Its operand count;
// -1: none of them. (C.Elab's `ffiNumB`.)
@ __ffi_num_ar s f → i {
    ? | | | | | ( __eq f `sqrt` ) ( __eq f `fabs` ) ( __eq f `floor` ) ( __eq f `ceil` ) ( __eq f `round` ) ( __eq f `rint` ) { ^ 1 } {}
    ? | | | | | ( __eq f `log` ) ( __eq f `exp` ) ( __eq f `sin` ) ( __eq f `cos` ) ( __eq f `tan` ) ( __eq f `trunc` ) { ^ 1 } {}
    ? | | | | | ( __eq f `cbrt` ) ( __eq f `log2` ) ( __eq f `log10` ) ( __eq f `erf` ) ( __eq f `erfc` ) ( __eq f `nurl_det_exp` ) { ^ 1 } {}
    ? | | ( __eq f `nurl_det_log` ) ( __eq f `nurl_sleep_blocking_ms` ) ( __eq f `nurl_fiber_sleep_ms` ) { ^ 1 } {}
    ? | | ( __eq f `pow` ) ( __eq f `atan2` ) ( __eq f `hypot` ) { ^ 2 } {}
    ? | | | | ( __eq f `nurl_monotonic_ns` ) ( __eq f `nurl_realtime_ns` ) ( __eq f `nurl_fiber_current` ) ( __eq f `nurl_runtime_is_cooperative` ) ( __eq f `nurl_float_scanned` ) { ^ 0 } {}
    ^ -1
}

// (AGORA-1644) The compiler's own scalar instructions, of numbers alone
// (B.summaryTable's `assumed` rows of them): nurlc defines each in the module
// itself, over an LLVM intrinsic or wide arithmetic. Its operand count; -1:
// none of them. (C.Elab's `scalarPrimB`.)
@ __scalar_prim_ar s f → i {
    ? ! ( __sw f `nurl_` ) { ^ -1 } {}
    ? | ( __eq f `nurl_cpu_x86_v3` ) ( __eq f `nurl_cpu_x86_v4` ) { ^ 0 } {}
    ? | | | | ( __eq f `nurl_ctz` ) ( __eq f `nurl_clz` ) ( __eq f `nurl_popcnt` ) ( __eq f `nurl_bswap32` ) ( __eq f `nurl_bswap64` ) { ^ 1 } {}
    ? | | | | | ( __eq f `nurl_rotl32` ) ( __eq f `nurl_rotr32` ) ( __eq f `nurl_rotl64` ) ( __eq f `nurl_rotr64` ) ( __eq f `nurl_umulhi` ) ( __eq f `nurl_smulhi` ) { ^ 2 } {}
    ? | | | ( __eq f `nurl_addc_lo` ) ( __eq f `nurl_addc_hi` ) ( __eq f `nurl_subb_lo` ) ( __eq f `nurl_subb_hi` ) { ^ 3 } {}
    ? | ( __eq f `nurl_mac_lo` ) ( __eq f `nurl_mac_hi` ) { ^ 4 } {}
    ^ -1
}

// (AGORA-2234) Is `f` named as one of the compiler's own operations on SIMD
// vectors is, but those that take a pointer, the loads and the stores (raw
// memory, which only `unsafe` code calls)? Every other takes vectors and
// numbers and answers one (tools/tests/test_raw_writers.py knows each that is
// handed a pointer). (B.summaryTable's `assumed` rows of them; C.Elab's
// `vecPrimB`.)
@ __vec_prim s f → b {
    ? ! | | ( __sw f `nurl_v128_` ) ( __sw f `nurl_v256_` ) ( __sw f `nurl_v512_` ) { ^ F } {}
    ^ ! ( __vec_mem f )
}

// …and one of the loads and stores.
@ __vec_mem s f → b {
    ? ! ( __sw f `nurl_v` ) { ^ F } {}
    ? | | | ( __eq f `nurl_v128_ld` ) ( __eq f `nurl_v128_ldn` ) ( __eq f `nurl_v256_ld` ) ( __eq f `nurl_v512_ld` ) { ^ T } {}
    ^ | | | ( __eq f `nurl_v128_st` ) ( __eq f `nurl_v128_stn` ) ( __eq f `nurl_v256_st` ) ( __eq f `nurl_v512_st` )
}

// Is `f` one of them in this module: its summary has no arity and nothing to
// say (`sum nurl_ctz 0`: a function of the program of that name has a body,
// and one it declares an `ffi`)? (C.Elab's `scalarPrimOfB`.)
@ __scalar_prim CoreIR ir s f → b {
    ? & < ( __scalar_prim_ar f ) 0 ! ( __vec_prim f ) { ^ F } {}
    : i si ( core_sum_index ir f )
    ? < si 0 { ^ F } {}
    ^ == 0 ( vec_len [String] . ( vec_at [CoreSum] . ir sums si ) keys )
}

// (AGORA-1310) The foreign functions of a text and numbers alone: each
// reads its text, up to its NUL and no further, and answers a number; it
// writes no memory of the program's, keeps nothing and allocates nothing
// (B.summaryTable's `assumed` rows of them): the C runtime's strict float
// parse. Its operand count, the text first; -1: none of them. (C.Elab's
// `ffiTextB`.)
@ __ffi_text_ar s f → i {
    ? ( __eq f `nurl_float_parse_strict` ) { ^ 1 } {}
    // (AGORA-1187) a path's type, by lstat or stat (stdlib/runtime_core.c)
    ? | ( __eq f `nurl_path_type` ) ( __eq f `nurl_path_type_follow` ) { ^ 1 } {}
    ^ -1
}

// (AGORA-1307) Is a call of `f` with `n` operands one of a foreign
// function of numbers alone?
@ __ffi_leaf CoreIR ir s f i n → b { ^ & ( __ffi_of ir f ) | == n ( __ffi_num_ar f ) == n ( __ffi_text_ar f ) }

// (AGORA-1310) …and of one of a text and numbers?
@ __ffi_text_leaf CoreIR ir s f i n → b { ^ & ( __ffi_of ir f ) == n ( __ffi_text_ar f ) }

// (AGORA-1305) Library function `p`'s stub, made from its header
// (`__lib_hdr`), its whole body put back after.
@ __lib_stub_hdr inout TlMod m inout TlSt t i p s why ( Vec TlStub ) stubs → !String String {
    : CoreFn qo ( __lib_hdr m p )
    : !String String r ( __fn_stub m t p why stubs )
    : b _qb ( vec_set [CoreFn] . . m ir fns ( __cf m p ) qo )
    = . m slpd ( map_new [i i] )
    = . m told ( map_new [i i] )
    ^ r
}

// (AGORA-1305) Library function `p` of module `m` with its statements left
// out but its calls of the program's functions (`__lib_calls`), in place
// of its whole body; the body it had, handed back. Its stub is made, and
// probed, from this header alone, as before its body was kept.
@ __lib_hdr inout TlMod m i p → CoreFn {
    : i cf ( __cf m p )
    : ~ CoreFn h ( __lib_calls ( vec_at [CoreFn] . . m ir fns cf ) . m names )
    ( core_index h )
    : ?CoreFn r ( vec_replace [CoreFn] . . m ir fns cf h )
    // (what `__slice_param_d` and `__told` keep was read off the other body)
    = . m slpd ( map_new [i i] )
    = . m told ( map_new [i i] )
    ^ ?? r { T o → o F → ( __fn_header ( vec_at [CoreFn] . . m ir fns cf ) ) }
}

// The module of core IR `ir`, with the library functions `__lib_stubs`
// takes (`lib`) as functions of the program whose statements are left out:
// each is assumed, by a stub made from its header, its variables and its
// summary alone.
// (AGORA-1187) `defer`: a `defer` at a function's top level runs its block
// when the function returns, the last one registered first. One whose
// block names no variable and only evaluates (`scope`, `end`, `line`,
// `eval` lines: a `puts` of a literal) is the same function with its lines
// in place before each `ret` it reaches and before the function's end. Any
// other `defer` stays as it is, outside the subset. Not in the values mode,
// whose output order a destructor's print could tell apart. (C.Elab's
// deferExpand.)

// Line k of `fn` copied onto the end of `out` (its words and its value
// words).
@ __dx_copy CoreFn fn i k inout CoreFn out → v {
    : ~ i j ( vec_at [i] . fn wstart k )
    ~ < j ( vec_at [i] . fn wstart + k 1 ) { ( vec_push [String] . out words ( string_clone ( vec_at [String] . fn words j ) ) ) = j + j 1 }
    ( vec_push [i] . out wstart ( vec_len [String] . out words ) )
    ? < + k 1 ( vec_len [i] . fn vstart ) {
        = j ( vec_at [i] . fn vstart k )
        ~ < j ( vec_at [i] . fn vstart + k 1 ) { ( vec_push [String] . out vwords ( string_clone ( vec_at [String] . fn vwords j ) ) ) = j + j 1 }
    } {}
    ( vec_push [i] . out vstart ( vec_len [String] . out vwords ) )
}

// The end of the block a `defer` on line `a` opens (its `end`'s line), or
// -1 where it has none.
@ __dx_end CoreFn fn i a → i {
    : i nl - ( vec_len [i] . fn wstart ) 1
    : ~ i d 1
    : ~ i l + a 1
    ~ < l nl {
        : s w ( core_word fn l 0 )
        ? ( __eq w `end` ) {
            ? == d 1 { ^ l } {}
            = d - d 1
        } { ? ( __opener w ) { = d + d 1 } {} }
        = l + l 1
    }
    ^ -1
}

// Are lines (a, e) of `fn` a deferred block the expansion takes: `scope`,
// `end`, `line` and `eval` lines, naming no variable?
@ __dx_ok CoreFn fn i a i e → b {
    : ~ i l + a 1
    ~ < l e {
        : i nw ( core_nwords fn l )
        ? == nw 0 { ^ F } {}
        : s w ( core_word fn l 0 )
        ? ! | | | ( __eq w `scope` ) ( __eq w `end` ) ( __eq w `line` ) ( __eq w `eval` ) { ^ F } {}
        : ~ i j 0
        ~ < j nw { ? >= ( __root_id ( core_word fn l j ) ) 0 { ^ F } {} = j + j 1 }
        = l + l 1
    }
    ^ T
}

@ __defer_any CoreFn fn → b {
    : i nl - ( vec_len [i] . fn wstart ) 1
    : ~ i l 0
    ~ < l nl { ? & > ( core_nwords fn l ) 0 ( __eq ( core_word fn l 0 ) `defer` ) { ^ T } {} = l + l 1 }
    ^ F
}

@ __defer_expand CoreFn fn → CoreFn {
    : i nl - ( vec_len [i] . fn wstart ) 1
    : ~ i l 0
    : ~ CoreFn out ( __fn_header fn )
    = . out words ( vec_new [String] )
    = . out wstart ( __vec1 0 )
    = . out vwords ( vec_new [String] )
    = . out vstart ( __vec1 0 )
    // the deferred blocks, oldest first: each (opener, end) line pair
    : ( Vec i ) act ( vec_new [i] )
    : ~ i d 0
    = l 0
    ~ < l nl {
        : s w ? > ( core_nwords fn l ) 0 ( core_word fn l 0 ) ``
        : ~ b done F
        ? & ( __eq w `defer` ) == d 1 {
            : i e ( __dx_end fn l )
            ? & >= e 0 ( __dx_ok fn l e ) {
                ( vec_push [i] act l ) ( vec_push [i] act e )
                = l + e 1
                = done T
            } {}
        } {}
        ? ! done {
            ? | | ( __eq w `ret` ) ( __eq w `retnx` ) & ( __eq w `end` ) == d 1 {
                // the blocks deferred so far, the newest first
                : ~ i q - ( vec_len [i] act ) 2
                ~ >= q 0 {
                    : ~ i bl + ( vec_at [i] act q ) 1
                    ~ < bl ( vec_at [i] act + q 1 ) { ( __dx_copy fn bl out ) = bl + bl 1 }
                    = q - q 2
                }
            } {}
            ( __dx_copy fn l out )
            ? ( __opener w ) { = d + d 1 } { ? ( __eq w `end` ) { = d - d 1 } {} }
            = l + l 1
        } {}
    }
    ^ out
}

// (AGORA-1315) `__nurl_ret_copyif`: nurlc's copy, at a `^ ( g … )`, of
// what the call g answers, made on the runs where that answer lends a
// local of the returning frame (gen_ret). Each such run's condition is
// ANDed with g's module-end lend constants (`@.__nurl_lend<kind>.N`,
// mem_lend_const), whether g's result is (`one`) or may be part of
// (`part`) an argument: mem_fn_lend_kind, the summary's `lkind` digit (1,
// 2) for that argument. Where g's own summary (body_done: its own, not its
// generic's) has no `lkind` other than 0, every one of them is false, the
// copy is never made, and the line hands g's answer back as it is: a
// `use` of it (core_copyif_dead). Any other copy of a whole value, `mem_dup`'s too,
// is the one `nurl_strdup` is, which has a term (core_copy_made,
// AGORA-2246). (C.Elab's copyifUse.)
@ __copyif_any CoreIR ir CoreFn fn → b {
    : i nl - ( vec_len [i] . fn wstart ) 1
    : ~ i l 0
    ~ < l nl { ? | ( core_copyif_dead ir fn l ) ( core_copy_made fn l ) { ^ T } {} = l + l 1 }
    ^ F
}

@ __copyif_use CoreIR ir CoreFn fn → CoreFn {
    : i nl - ( vec_len [i] . fn wstart ) 1
    : ~ i l 0
    : ~ CoreFn out ( __fn_header fn )
    = . out words ( vec_new [String] )
    = . out wstart ( __vec1 0 )
    = . out vwords ( vec_new [String] )
    = . out vstart ( __vec1 0 )
    = l 0
    ~ < l nl {
        ? ( core_copyif_dead ir fn l ) {
            ( vec_push [String] . out words ( string_from `let` ) )
            ( vec_push [String] . out words ( string_from ( core_word fn l 1 ) ) )
            ( vec_push [String] . out words ( string_from `use` ) )
            ( vec_push [String] . out words ( string_from ( core_word fn l 5 ) ) )
            ( vec_push [i] . out wstart ( vec_len [String] . out words ) )
            ? < + l 1 ( vec_len [i] . fn vstart ) {
                : ~ i j ( vec_at [i] . fn vstart l )
                ~ < j ( vec_at [i] . fn vstart + l 1 ) { ( vec_push [String] . out vwords ( string_clone ( vec_at [String] . fn vwords j ) ) ) = j + j 1 }
            } {}
            ( vec_push [i] . out vstart ( vec_len [String] . out vwords ) )
        } {
            : i cw + ( vec_len [String] . out words ) - ( core_nwords fn l ) 3
            ( __dx_copy fn l out )
            // (AGORA-2246: any other copy of a whole value is the one that has a term)
            ? ( core_copy_made fn l ) { ( vec_put [String] . out words cw ( string_from `nurl_strdup` ) ) } {}
        }
        = l + l 1
    }
    ^ out
}

// (AGORA-1676) Does a function of the program's own store into a field of a
// struct: an assignment to other than a whole variable, or a number a field
// holds handed to a call that takes it `inout`? (Read before the module is
// made: a literal bound to a name would copy the whole IR into it.)
// (C.Elab's fieldStoredB.)
@ __field_stored CoreIR ir ( Vec i ) prog ( HashMap String i ) names ( Vec ( Vec i ) ) flg → b {
    : i np ( vec_len [i] prog )
    : ~ i p 0
    ~ < p np {
        : i cf ( vec_at [i] prog p )
        : CoreFn fn ( vec_at [CoreFn] . ir fns cf )
        ? ! ( __sw ( string_data . fn file ) `stdlib/` ) {
            : ( Vec String ) ws . fn words
            : i nl - ( vec_len [i] . fn wstart ) 1
            : ~ i l 0
            ~ < l nl {
                : i a ( vec_at [i] . fn wstart l )
                : i z ( vec_at [i] . fn wstart + l 1 )
                : s w ? > - z a 1 ( string_data ( vec_at [String] ws a ) ) ``
                ? & ( __eq w `assign` ) ! ( __vref ( string_data ( vec_at [String] ws + a 1 ) ) ) { ^ T } {}
                : i at ? ( __eq w `eval` ) + a 1 ? | ( __eq w `let` ) ( __eq w `assign` ) + a 2 z
                ? & < + at 2 z ( __eq ( string_data ( vec_at [String] ws at ) ) `call` ) {
                    : ~ i j + at 3
                    ~ < j z {
                        : s o ( string_data ( vec_at [String] ws j ) )
                        ? & ! ( __vref o ) ( __has o `/` ) {
                            : i q ( __mget names ( string_data ( vec_at [String] ws + at 1 ) ) )
                            ? & >= q 0 ( __num_taken_inout ( vec_at [CoreFn] . ir fns ( vec_at [i] prog q ) ) ( vec_at [( Vec i )] flg q ) - j + at 3 ) { ^ T } {}
                        } {}
                        = j + j 1
                    }
                } {}
                = l + l 1
            }
        } {}
        = p + p 1
    }
    ^ F
}

// Does `fn` (its variables' flags `fl`) take its parameter `k`, a number,
// `inout`?
@ __num_taken_inout CoreFn fn ( Vec i ) fl i k → b {
    : i v ( core_var_pos fn k )
    ? < v 0 { ^ F } {}
    ^ & != 0 & ( vec_at [i] fl v ) 2 ( __int_ty ( string_data . ( vec_at [CoreVar] . fn vars ( core_var fn k ) ) ty ) )
}

// Makes what `__lines` answers from, for the functions `which` of `ir`: they stand as they will
// be read (all but one that `__lib_hdr` puts a header in the place of).
@ __index_fns inout CoreIR ir ( Vec i ) which → v {
    ~ k which { : b _x ( vec_update [CoreFn] . ir fns k \ inout CoreFn f → v { ( core_index f ) } ) }
}

@ __mod_base_x sink CoreIR ir ( HashMap String i ) excl b lib → TlMod {
    // (AGORA-1187) each function's top-level deferred blocks in place
    // (__defer_expand), but in the values mode
    // (AGORA-1315) …and a copy nurlc never makes a `use` of the answer it
    // takes (__copyif_use), in both modes
    // (each made again only where it has one: a function handed back as it
    // is would be copied whole)
    : ~ i dk 0
    ~ < dk ( vec_len [CoreFn] . ir fns ) {
        ? ( __copyif_any ir ( vec_at [CoreFn] . ir fns dk ) ) {
            : CoreFn cfn ( __copyif_use ir ( vec_at [CoreFn] . ir fns dk ) )
            : b _c ( vec_set [CoreFn] . ir fns dk cfn )
        } {}
        ? & ! g_tl_vals ( __defer_any ( vec_at [CoreFn] . ir fns dk ) ) {
            : CoreFn dfn ( __defer_expand ( vec_at [CoreFn] . ir fns dk ) )
            : b _d ( vec_set [CoreFn] . ir fns dk dfn )
        } {}
        = dk + dk 1
    }
    : ( Vec i ) prog ( vec_new [i] )
    : ( HashMap String i ) names ( map_new [String i] )
    : ( HashMap String i ) dtor ( map_new [String i] )
    : i nall ( vec_len [CoreFn] . ir fns )
    : ( Vec b ) take ? lib ( __lib_stubs ir excl ) ( vec_new [b] )
    : ~ i k 0
    ~ < k nall {
        : CoreFn fn ( vec_at [CoreFn] . ir fns k )
        : b tk & lib ( vec_at [b] take k )
        // a library function: its file starts with `stdlib/` (caps.nu's
        // `__cp_is_lib` is the same rule: N.cap's indices are these)
        ? | tk ! ( __sw ( string_data . fn file ) `stdlib/` ) {
            ( __mset names ( string_data . fn name ) ( vec_len [i] prog ) )
            ( vec_push [i] prog k )
            // a `% Drop` of the program's own: it runs at the end of every
            // value of the type (MEMORY.md §2.14)
            ? ( __sw ( string_data . fn name ) `drop__` ) {
                : String dn ( __pct ( string_data ( __from ( string_data . fn name ) 6 ) ) )
                ( __mset dtor ( string_data dn ) 1 )
            } {}
        } {}
        = k + k 1
    }
    // (AGORA-1293) whether each function's own body calls a closure, read
    // before the statements of a library function taken in are left out
    : ( Vec b ) libclo ( __clo_callers ir )
    // (AGORA-1187) a library function taken in: its statements left out,
    // what C.Elab reads of it
    ? lib {
        = k 0
        ~ < k nall {
            // (AGORA-1305: one whose body the IR holds whole keeps it, for the
            // translation to try; where that fails, or to probe its stub,
            // its header stands in, `__lib_hdr`)
            ? & ( vec_at [b] take k ) ! ( __lib_body_whole ir ( vec_at [CoreFn] . ir fns k ) ) {
                : CoreFn sf ( __lib_calls ( vec_at [CoreFn] . ir fns k ) names )
                : b _s ( vec_set [CoreFn] . ir fns k sf )
            } {}
            = k + k 1
        }
    } {}
    : i nty ( vec_len [CoreTy] . ir tys )
    = k 0
    ~ < k nty {
        : CoreTy ct ( vec_at [CoreTy] . ir tys k )
        // (AGORA-1304: a library handle's state, `s`, is a cell share, its
        // destructor the library's alone)
        ? & ( __has ( string_data . ct drops ) `d` ) ! | ( __lib_state_drops ( string_data . ct drops ) ) ( __lib_opaque_drops ( string_data . ct drops ) ) { ( __mset dtor ( string_data . ct name ) 1 ) } {}
        // (a hooked handle, `k`: marked 2, and refused first by __dtor_of)
        ? ( __has ( string_data . ct drops ) `k` ) { ( __mset dtor ( string_data . ct name ) 2 ) } {}
        = k + k 1
    }
    : ( Vec ( Vec i ) ) sinkp ( vec_new [( Vec i )] )
    : ( Vec ( Vec i ) ) flg ( __flags ir prog sinkp )
    // (not in the values mode, whose term carries the numbers)
    : b nst & ! g_tl_vals ( __field_stored ir prog names flg )
    : ~ TlMod m @ TlMod { ir prog names dtor flg sinkp ( vec_new [( Vec i )] ) F ( vec_new [( Vec i )] ) ( vec_new [( Vec i )] ) ( vec_new [i] ) ( vec_new [String] ) ( vec_new [b] ) ( vec_new [( Vec i )] ) ( vec_new [( Vec i )] ) ( vec_new [String] ) ( vec_new [( Vec i )] ) ( vec_new [( Vec i )] ) ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [( Vec i )] ) ( vec_new [( Vec i )] ) libclo ( vec_new [String] ) ( vec_new [String] ) nst ( map_new [String i] ) ( map_new [i i] ) ( map_new [i i] ) F F ( map_new [String i] ) ( map_new [String i] ) ( vec_new [String] ) }
    ( __index_fns . m ir . m prog )
    ^ m
}

// The fields of module `mm` made from its program functions: the captures
// each closure literal moves, the spawns, the closure codes and values a
// call takes, the lending captures and the closure types' unions.
@ __mod_fill inout TlMod mm → v {
    : ( Vec ( Vec i ) ) moved ( __moved_caps mm )
    = . mm moved moved
    : ( Vec ( Vec i ) ) sendv ( vec_new [( Vec i )] )
    : ( Vec ( Vec i ) ) sendc ( vec_new [( Vec i )] )
    : ( Vec i ) spawned ( vec_new [i] )
    : ( Vec String ) serr ( vec_new [String] )
    // (AGORA-1644: …or what has no term may start one)
    : b spawns ( __spawn_scan mm sendv sendc spawned serr )
    : i mix ( __mget . mm names `main` )
    : b threaded | spawns & & >= mix 0 ( __is_open mm mix ) == ( __nw mm mix 0 ) 2
    = . mm threaded threaded
    = . mm sendv sendv
    = . mm sendc sendc
    = . mm spawned spawned
    = . mm serr serr
    : ( Vec b ) takec ( __take_codes mm )
    = . mm takec takec
    : ( Vec ( Vec i ) ) takev ( __take_vals mm )
    = . mm takev takev
    : ( Vec ( Vec i ) ) directv ( __direct_vals mm )
    = . mm directv directv
    : ( Vec ( Vec i ) ) lendcap ( __lend_caps mm )
    = . mm lendcap lendcap
    : ( Vec ( Vec i ) ) statcap ( __stat_caps mm )
    = . mm statcap statcap
    : ( Vec ( Vec i ) ) cellv ( __cell_scan mm )
    = . mm cellv cellv
    = . mm lentty ( __lent_scan mm )
    ? . mm nst {
        : ( HashMap String i ) kio ( __keeps_inout mm )
        = . mm kio kio
    } {}
    ( __clo_unions mm )
    // (not in the values mode, whose term carries the numbers)
    : ~ ( HashMap String i ) nsp ? g_tl_vals ( map_new [String i] ) ( __nums_written mm )
    : b nwr | > ( map_len [String i] nsp ) 0 ( __num_writes mm )
    = . mm nwr nwr
    : b ner & nwr ( __elt_read mm )
    = . mm ner ner
    ? ner { = nsp ( map_new [String i] ) } {}
    = . mm nsp nsp
    ? ! g_tl_vals { ( __fields_changed mm ) } {}
}

// ── The fields a function changes (AGORA-2282) ───────────────────────
//
// A function that is handed a struct and changes one field of it ends in A2
// what its parameter's bound says: `.inout .drop`, every loan of the struct.
// nurlc's engine has the paths; here they are read off the lines: each change
// through the parameter, of a place under it, by a call it is handed on to, or
// through what was lent of it. A line that is not understood, or a change of the
// struct whole, and the parameter has no entry. The checker proves the bound of
// the body, so a path left out refuses the program and never accepts one.
// (C.Elab's fieldsChanged and what stands before it.)
//
// A set of paths is text: each path a `p`, a digit for each step through a pair
// (`1` the second, `0` the first), and a `;`. `p;` is the struct whole.

// The set `ps` and the paths of `qs`, less those that lie in another.
// (C.Elab's addPaths.)
@ __fc_add s ps s qs → String {
    : ~ ( Vec String ) acc ( __fc_split ps )
    : ( Vec String ) new ( __fc_split qs )
    ~ q new {
        : ~ b in F
        ~ p acc { ? ( __sw ( string_data q ) ( string_data p ) ) { = in T } {} }
        ? ! in {
            : ( Vec String ) kept ( vec_new [String] )
            ~ p acc { ? ! ( __sw ( string_data p ) ( string_data q ) ) { ( vec_push [String] kept ( string_clone p ) ) } {} }
            ( vec_push [String] kept ( string_clone q ) )
            = acc kept
        } {}
    }
    ^ ( __fc_text acc )
}

@ __fc_split s ps → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( nurl_str_len ps )
    : ( Slice u ) t ( slice_of_str ps )
    : ~ i a 0
    : ~ i k 0
    ~ < k n {
        ? == ( slice_byte t k ) 59 {
            ( vec_push [String] out ( __sl ps a k ) )
            = a + k 1
        } {}
        = k + k 1
    }
    ^ out
}

@ __fc_text ( Vec String ) ps → String {
    : ~ String o ( string_new )
    ~ p ps { ( string_push_str o ( string_data p ) ) ( string_push_str o `;` ) }
    ^ o
}

// Each path of `qs` behind each of `ps`: what a call changes of the place it is
// handed.
@ __fc_under s ps s qs → String {
    : ~ String o ( string_new )
    : ( Vec String ) qv ( __fc_split qs )
    : ( Vec String ) pv ( __fc_split ps )
    ~ p pv {
        ~ q qv {
            ( string_push_str o ( string_data p ) )
            ( string_push_str o ( string_data ( __from ( string_data q ) 1 ) ) )
            ( string_push_str o `;` )
        }
    }
    ^ o
}

// Does a set hold the struct whole?
@ __fc_whole s ps → b {
    : ( Vec String ) pv ( __fc_split ps )
    ~ p pv { ? ( __eq ( string_data p ) `p` ) { ^ T } {} }
    ^ F
}

// The set as a term: `[[true, false], [false]]`.
@ __fc_term s ps → String {
    : ~ String o ( string_from `[` )
    : ~ b first T
    : ( Vec String ) pv ( __fc_split ps )
    ~ p pv {
        ? ! first { ( string_push_str o `, ` ) } {}
        = first F
        ( string_push_str o `[` )
        : ( Slice u ) t ( slice_of_str ( string_data p ) )
        : ~ i k 1
        ~ < k ( slice_len [u] t ) {
            ? > k 1 { ( string_push_str o `, ` ) } {}
            ( string_push_str o ? == ( slice_byte t k ) 49 `true` `false` )
            = k + k 1
        }
        ( string_push_str o `]` )
    }
    ( string_push_str o `]` )
    ^ o
}

// Is `ty` a struct of the program's, its fields read by name? (C.Elab's
// structNameB.)
@ __fc_struct s ty → b {
    ? ! ( __sw ty `%` ) { ^ F } {}
    ? | | ( __sw ty `%Vec__` ) ( __sw ty `%Slice__` ) ( __sw ty `%Channel__` ) { ^ F } {}
    ? | ( __eq ty `%str` ) ( __eq ty `%String` ) { ^ F } {}
    : String bare ( __lstrip_pct ty )
    ^ ! ( __int_ty ( string_data bare ) )
}

// The path of the fields at the front of `rest` (`b`, `n/y`) in a struct of type
// `ty`, as far as they are a struct's. (C.Elab's fieldPre, fieldStep, pathOf.)
@ __fc_pre TlMod m s ty s rest → String {
    : ~ String o ( string_from `p` )
    : ~ String bt ( string_from ty )
    : ~ String r ( string_from rest )
    ~ > ( string_len r ) 0 {
        : i sl ( nurl_str_find ( string_data r ) `/` )
        : String f ? < sl 0 ( string_clone r ) ( __sl ( string_data r ) 0 sl )
        = r ? < sl 0 ( string_new ) ( __from ( string_data r ) + sl 1 )
        ? | ! ( __fc_struct ( string_data bt ) ) ( __is_dtor m ( string_data bt ) ) { ^ o } {}
        : i fs ( __sfields m ( string_data bt ) )
        ? < fs 0 { ^ o } {}
        : i n ( __nf m fs )
        ? < n 2 { ^ o } {}
        : ~ i at -1
        : ~ i k 0
        ~ & < k n < at 0 { ? ( __eq ( __fnm m fs k ) ( string_data f ) ) { = at k } {} = k + k 1 }
        ? < at 0 { ^ o } {}
        = k 0
        ~ < k at { ( string_push_str o `1` ) = k + k 1 }
        ? < at - n 1 { ( string_push_str o `0` ) } {}
        = bt ( string_from ( __fty m fs at ) )
    }
    ^ o
}

// What the word `w` lends of the parameter `j`, a struct of type `ty`: of a
// place under it, its path; of a variable of `dv`, its set in `dl`; else "".
// (C.Elab's fldLoan.)
@ __fc_loan TlMod m s ty i j ( Vec i ) dv ( Vec String ) dl s w → String {
    : i r ( __root_id w )
    ? < r 0 { ^ ( string_new ) } {}
    ? == r j {
        : i sl ( nurl_str_find w `/` )
        : ~ String p ( __fc_pre m ty ? < sl 0 `` ( string_data ( __from w + sl 1 ) ) )
        ( string_push_str p `;` )
        ^ p
    } {}
    : ~ i k 0
    ~ < k ( vec_len [i] dv ) { ? == ( vec_at [i] dv k ) r { ^ ( string_clone ( vec_at [String] dl k ) ) } {} = k + k 1 }
    ^ ( string_new )
}

// Variable `y`, `h`'s word, holds what `ps` is lent too, if it is no value of
// numbers. F where `h` names no variable. (C.Elab's fldLine, bind.)
@ __fc_bind TlMod m i p inout ( Vec i ) dv inout ( Vec String ) dl s h s ps → b {
    : i y ( __nid h )
    ? < y 0 { ^ F } {}
    ? | == ( nurl_str_len ps ) 0 ( __nums_copy m ( __vtyd m p y `` ) 8 ) { ^ T } {}
    : ~ i k 0
    ~ < k ( vec_len [i] dv ) {
        ? == ( vec_at [i] dv k ) y {
            : String now ( __fc_add ( string_data ( vec_at [String] dl k ) ) ps )
            ( vec_put [String] dl k now )
            ^ T
        } {}
        = k + k 1
    }
    ( vec_push [i] dv y )
    ( vec_push [String] dl ( __fc_add `` ps ) )
    ^ T
}

// A call of `g`, its operands from word `q` of line `l` on: the paths it changes,
// added to `acc`; what it lends to its answer (`answers`: it has one), added to `lent`; the
// entries of the table it asked, to `deps`. F where it changes the struct whole,
// or takes it over. (C.Elab's fldCall.)
@ __fc_call TlMod m ( HashMap String i ) cfi ( Vec String ) cfv i p s ty i j ( Vec i ) dv ( Vec String ) dl i l i q b answers ( Vec ( Vec i ) ) said inout String acc inout String lent ( Vec i ) deps → b {
    : i nw ( __nw m p l )
    : s g ( __wd m p l - q 2 )
    : i gi ( __mget . m names g )
    : ~ i k q
    ~ < k nw {
        : String lo ( __fc_loan m ty j dv dl ( __wd m p l k ) )
        ? > ( string_len lo ) 0 {
            : i a - k q
            : i fl ? >= gi 0 ( __vflags_raw m gi a ) 0
            : i does ( __fc_does m said g gi a )
            ? | != 0 & fl 4 != 0 & does 2 { ^ F } {}
            ? | != 0 & does 1 != 0 & fl 2 {
                // (a name for a field, handed to a function that changes what it is
                // handed: marks.nu has that one change it through a borrow, which
                // A2 takes for a change of the name's whole root, `thruEff`)
                : s o ( __wd m p l k )
                ? & & >= gi 0 ( __vref o ) != ( __root_id o ) j { ^ F } {}
                : i at ? >= gi 0 ( __mget cfi ( string_data ( __kio_key gi a ) ) ) -1
                ? & >= at 0 ! ( __in deps at ) { ( vec_push [i] deps at ) } {}
                : String more ? & >= at 0 ! ( __eq ( string_data ( vec_at [String] cfv ? < at 0 0 at ) ) `-` ) ( __fc_under ( string_data lo ) ( string_data ( vec_at [String] cfv at ) ) ) ( string_clone lo )
                = acc ( __fc_add ( string_data acc ) ( string_data more ) )
            } {}
            ? ( __fc_whole ( string_data acc ) ) { ^ F } {}
            // (a call of a function of the program forgets which field it lent)
            ? answers { = lent ( __fc_add ( string_data lent ) ? >= gi 0 `p;` ( string_data lo ) ) } {}
        } {}
        = k + k 1
    }
    ^ T
}

// What the summary of `g`, the program's function `gi` or -1, says of its parameter
// `a`: 1 it changes it, 2 it takes it over. Of a function of the program asked
// once (`said`).
@ __fc_does TlMod m ( Vec ( Vec i ) ) said s g i gi i a → i {
    ? & >= gi 0 < a ( vec_len [i] ( vec_at [( Vec i )] said ? < gi 0 0 gi ) ) {
        : i had ( vec_at [i] ( vec_at [( Vec i )] said gi ) a )
        ? >= had 0 { ^ had } {}
    } {}
    : i is | ? ( __changed_by m g a ) 1 0 ? ( __sum_takes m g a ) 2 0
    ? >= gi 0 {
        ~ <= ( vec_len [i] ( vec_at [( Vec i )] said gi ) ) a { ( vec_push [i] ( vec_at [( Vec i )] said gi ) -1 ) }
        ( vec_set [i] ( vec_at [( Vec i )] said gi ) a is )
    } {}
    ^ is
}

// Does the summary of `f` say that it takes its parameter `a` over? (C.Elab's
// sinkP.)
@ __sum_takes TlMod m s f i a → b {
    ^ | ( __sum_has_word m f `sink` a ) & ( __sum_has_word m f `keeps` a ) ! ( __svr_keep_m m f a )
}

// The fields of its parameter `j` that function `p` changes, where those of the
// functions of `cfi` are as it says; "-" for no entry. The lines are read twice,
// for what a loop gives a variable at its end. `deps`: the entries of the table it asked.
// (C.Elab's fldsOf, fldLine.)
@ __fc_of TlMod m ( HashMap String i ) cfi ( Vec String ) cfv i p i j ( Vec ( Vec i ) ) said ( Vec i ) deps → String {
    : s ty ( __vtyd m p j `` )
    : ~ String acc ( string_new )
    : ~ ( Vec i ) dv ( vec_new [i] )
    : ~ ( Vec String ) dl ( vec_new [String] )
    // (the parameter, and the variables of `dv`)
    : ( Vec i ) ts ( __vec1 j )
    : i nl ( __nl m p )
    : ~ i round 0
    ~ < round 2 {
        : ~ i l ( __next_any m p ts 0 )
        ~ < l nl {
            : i nw ( __nw m p l )
            : ~ b named F
            : ~ i k 0
            ~ < k nw {
                : i r ( __root_id ( __wd m p l k ) )
                ? & >= r 0 ( __in ts r ) { = named T } {}
                = k + k 1
            }
            ? named {
                ? < nw 2 { ^ ( string_from `-` ) } {}
                : s w ( __wd m p l 0 )
                : s h ( __wd m p l 1 )
                : ~ b ok F
                ? ( __eq w `eval` ) {
                    ? & ( __eq h `call` ) >= nw 4 {
                        : ~ String lent ( string_new )
                        = ok ( __fc_call m cfi cfv p ty j dv dl l 4 F said acc lent deps )
                    } {}
                    ? ( __eq h `scalar` ) { = ok T } {}
                } {}
                ? & ( __eq w `let` ) >= nw 4 {
                    : s c ( __wd m p l 2 )
                    ? & ( __eq c `call` ) >= nw 5 {
                        : ~ String lent ( string_new )
                        ? ( __fc_call m cfi cfv p ty j dv dl l 5 T said acc lent deps ) { = ok ( __fc_bind m p dv dl h ( string_data lent ) ) } {}
                    } {}
                    ? | ( __eq c `use` ) ( __eq c `payload` ) {
                        : String lo ( __fc_loan m ty j dv dl ( __wd m p l 3 ) )
                        = ok ( __fc_bind m p dv dl h ( string_data lo ) )
                    } {}
                    ? ( __eq c `scalar` ) { = ok T } {}
                } {}
                ? & ( __eq w `foreach` ) == nw 3 {
                    : String lo ( __fc_loan m ty j dv dl ( __wd m p l 2 ) )
                    = ok ( __fc_bind m p dv dl h ( string_data lo ) )
                } {}
                ? ( __eq w `match` ) { = ok T } {}
                ? ! ok { ^ ( string_from `-` ) } {}
                // (a variable bound on this line is read on those after it)
                ~ < ( vec_len [i] ts ) + 1 ( vec_len [i] dv ) { ( vec_push [i] ts ( vec_at [i] dv - ( vec_len [i] ts ) 1 ) ) }
            } {}
            = l ( __next_any m p ts + l 1 )
        }
        // (with nothing lent the second reading is the first)
        = round ? == ( vec_len [i] dv ) 0 2 + round 1
    }
    ^ acc
}

// May a parameter of type `ty` have an entry: a struct of two fields or more?
// Asked once of each type (`tys`: 1 or 0).
@ __fc_type TlMod m ( HashMap String i ) tys s ty → b {
    ? ! ( __sw ty `%` ) { ^ F } {}
    : i had ( __mget tys ty )
    ? >= had 0 { ^ == had 1 } {}
    : ~ b ok & ( __fc_struct ty ) ! ( __is_dtor m ty )
    : i fs ? ok ( __sfields m ty ) -1
    ? | < fs 0 < ( __nf m ? < fs 0 0 fs ) 2 { = ok F } {}
    ( __mset tys ty ? ok 1 0 )
    ^ ok
}

// May function `p`'s parameter `j`, of such a type, have one: does it change it,
// and not take it over? (C.Elab's fldCand, with __fc_type.)
@ __fc_cand TlMod m i p i j → b {
    : i fl ( __vflags_raw m p j )
    : s f ( __name m p )
    ? | != 0 & fl 4 ( __sum_takes m f j ) { ^ F } {}
    ^ | != 0 & fl 2 > ( string_len ( __summary_change m f j ) ) 0
}

// Does function `p` bind something, no value of numbers, to a place under its
// variable `v`? (C.Elab's fldAsked, held.)
@ __fc_holds TlMod m i p i v → b {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p v 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        : s w ? > nw 1 ( __wd m p l 0 ) ``
        : ~ b under F
        : ~ i k 2
        ~ < k nw {
            : s o ( __wd m p l k )
            ? & == ( __root_id o ) v ! ( __vref o ) { = under T } {}
            = k + k 1
        }
        ? under {
            ? ( __eq w `foreach` ) { ^ T } {}
            ? ( __eq w `let` ) {
                : i y ( __nid ( __wd m p l 1 ) )
                ? & >= y 0 ! ( __nums_copy m ( __vtyd m p y `` ) 8 ) { ^ T } {}
            } {}
        } {}
        = l ( __next_line m p v + l 1 )
    }
    ^ F
}

// Each candidate (`at`: by function and parameter, its place, or -1) that function
// `p` hands its variable `v`, marked in `out`: whole, where `held` asks for one that
// something is lent of by a field meanwhile (C.Elab's fldAsked), else or a place
// under it. Answers whether one is new.
@ __fc_hands TlMod m i p i v b held ( Vec ( Vec i ) ) at ( Vec b ) out → b {
    : i nl ( __nl m p )
    : ~ b new F
    // (-1: not asked yet)
    : ~ i holds ? held -1 1
    : ~ i l ( __next_line m p v 0 )
    ~ & < l nl != holds 0 {
        : i nw ( __nw m p l )
        : s w ? > nw 2 ( __wd m p l 0 ) ``
        : i c ? ( __eq w `eval` ) 1 ? | ( __eq w `let` ) ( __eq w `assign` ) 2 nw
        ? & < + c 2 nw ( __eq ( __wd m p l c ) `call` ) {
            : i g ( __mget . m names ( __wd m p l + c 1 ) )
            : i na ? < g 0 0 ( vec_len [i] ( vec_at [( Vec i )] at g ) )
            : ~ i k + c 3
            ~ & & < k nw < - k + c 3 na != holds 0 {
                : i e ( vec_at [i] ( vec_at [( Vec i )] at g ) - k + c 3 )
                ? & >= e 0 ! ( vec_at [b] out ? < e 0 0 e ) {
                    : s o ( __wd m p l k )
                    ? & == ( __root_id o ) v | ! held ( __vref o ) {
                        ? < holds 0 { = holds ? ( __fc_holds m p v ) 1 0 } {}
                        ? == holds 1 {
                            ( vec_set [b] out e T )
                            = new T
                        } {}
                    } {}
                } {}
                = k + k 1
            }
        } {}
        = l ( __next_line m p v + l 1 )
    }
    ^ new
}

// (C.Elab's fieldsChanged: asked of the parameters a caller holds something of by
// its field meanwhile, and of those they are handed on to; then the least answer.)
@ __fields_changed inout TlMod m → v {
    : i nf ( vec_len [i] . m prog )
    : ( HashMap String i ) tys ( map_new [String i] )
    : ( Vec ( Vec i ) ) at ( vec_new [( Vec i )] )
    : ( Vec i ) cp ( vec_new [i] )
    : ( Vec i ) cj ( vec_new [i] )
    : ( Vec b ) all ( vec_new [b] )
    : ~ i p 0
    ~ < p nf {
        : ( Vec i ) ap ( vec_new [i] )
        ? ! ( __sw ( __file m p ) `stdlib/` ) {
            : i np ( __np m p )
            : ~ i j 0
            ~ < j np {
                : ~ i e -1
                ? & ( __fc_type m tys ( __vtyd m p j `` ) ) ( __fc_cand m p j ) {
                    = e ( vec_len [i] cp )
                    ( vec_push [i] cp p )
                    ( vec_push [i] cj j )
                    ( vec_push [b] all F )
                } {}
                ( vec_push [i] ap e )
                = j + j 1
            }
        } {}
        ( vec_push [( Vec i )] at ap )
        = p + p 1
    }
    : i nc ( vec_len [i] cp )
    ? == nc 0 { ^ } {}
    : ~ b any F
    = p 0
    ~ < p nf {
        : CoreFn fn ( vec_at [CoreFn] . . m ir fns ( __cf m p ) )
        : ~ i k 0
        ~ < k ( vec_len [CoreVar] . fn vars ) {
            : CoreVar v ( vec_at [CoreVar] . fn vars k )
            ? ( __fc_type m tys ( string_data . v ty ) ) { ? ( __fc_hands m p . v id T at all ) { = any T } {} } {}
            = k + k 1
        }
        = p + p 1
    }
    ? ! any { ^ } {}
    : ( Vec b ) seen ( vec_new [b] )
    : ~ i k 0
    ~ < k nc { ( vec_push [b] seen F ) = k + k 1 }
    : ~ b more T
    ~ more {
        = more F
        = k 0
        ~ < k nc {
            ? & ( vec_at [b] all k ) ! ( vec_at [b] seen k ) {
                ( vec_set [b] seen k T )
                ? ( __fc_hands m ( vec_at [i] cp k ) ( vec_at [i] cj k ) F at all ) { = more T } {}
            } {}
            = k + k 1
        }
    }
    // from no field on, as long as one grows or has to go (`-`); what asked none
    // of those that did is as it was
    : ( HashMap String i ) cfi ( map_new [String i] )
    : ~ ( Vec String ) cfv ( vec_new [String] )
    : ( Vec i ) ep ( vec_new [i] )
    : ( Vec i ) ej ( vec_new [i] )
    : ( Vec ( Vec i ) ) deps ( vec_new [( Vec i )] )
    : ~ ( Vec b ) grew ( vec_new [b] )
    = k 0
    ~ < k ( vec_len [i] cp ) {
        ? ( vec_at [b] all k ) {
            : String key ( __kio_key ( vec_at [i] cp k ) ( vec_at [i] cj k ) )
            ( __mset cfi ( string_data key ) ( vec_len [String] cfv ) )
            ( vec_push [String] cfv ( string_new ) )
            ( vec_push [i] ep ( vec_at [i] cp k ) )
            ( vec_push [i] ej ( vec_at [i] cj k ) )
            ( vec_push [( Vec i )] deps ( __vec1 ( vec_len [b] grew ) ) )
            ( vec_push [b] grew T )
        } {}
        = k + k 1
    }
    : i ne ( vec_len [String] cfv )
    : ( Vec ( Vec i ) ) said ( vec_new [( Vec i )] )
    = p 0
    ~ < p nf { ( vec_push [( Vec i )] said ( vec_new [i] ) ) = p + p 1 }
    : ~ i steps + 4 * 4 ne
    : ~ b same F
    ~ & ! same > steps 0 {
        : ( Vec String ) nv ( vec_new [String] )
        : ( Vec b ) ng ( vec_new [b] )
        = same T
        = k 0
        ~ < k ne {
            : s old ( string_data ( vec_at [String] cfv k ) )
            : ~ b ask F
            : ( Vec i ) dk ( vec_clone [i] ( vec_at [( Vec i )] deps k ) )
            ~ d dk { ? ( vec_at [b] grew d ) { = ask T } {} }
            : ~ String now ( string_from old )
            ? & ask ! ( __eq old `-` ) {
                : ( Vec i ) ds ( vec_new [i] )
                : String ps ( __fc_of m cfi cfv ( vec_at [i] ep k ) ( vec_at [i] ej k ) said ds )
                = now ? ( __eq ( string_data ps ) `-` ) ps ( __fc_add old ( string_data ps ) )
                ( vec_put [( Vec i )] deps k ds )
            } {}
            : b g ! ( __eq old ( string_data now ) )
            ? g { = same F } {}
            ( vec_push [b] ng g )
            ( vec_push [String] nv now )
            = k + k 1
        }
        = cfv nv
        = grew ng
        = steps - steps 1
    }
    ? ! same { ^ } {}
    = . m cfi cfi
    = . m cfv cfv
}

// The fields of its parameter `i` that function `p` changes and no more, as the
// bound of its parameter; "" for no entry. (C.Elab's cfsOf.)
@ __fc_mode TlMod m i p i i → String {
    : i at ( __mget . m cfi ( string_data ( __kio_key p i ) ) )
    ? < at 0 { ^ ( string_new ) } {}
    : s ps ( string_data ( vec_at [String] . m cfv at ) )
    ? ( __eq ps `-` ) { ^ ( string_new ) } {}
    ^ ( __f1 `(.inout (.dropFld %))` ( string_data ( __fc_term ps ) ) )
}

// `<function> <number>`, the key of a parameter.
@ __kio_key i p i j → String { ^ ( __f2 `% %` ( string_data ( __ns p ) ) ( string_data ( __ns j ) ) ) }

// (AGORA-1644) The parameters taken `inout`, of a type that is not numbers
// alone, that change as a whole or may: a library function's, whose lines the
// term has not read; one of which the summary says more than that numbers in
// its fields change (`__nums_changed`); one an assignment gives a value whole;
// and one handed on, whole or a place under it, to such a parameter. Any other
// is read (`__mode`). (C.Elab's keepsInout.)
@ __keeps_inout TlMod m → ( HashMap String i ) {
    : ( HashMap String i ) tys ( map_new [String i] )
    : ( HashMap String i ) kio ( map_new [String i] )
    // the ones not yet in `kio`, as (function, parameter)
    : ( Vec i ) left ( vec_new [i] )
    : i nf ( vec_len [i] . m prog )
    : ~ i p 0
    ~ < p nf {
        : ~ TlSt t ( __st_new m )
        = . t p p
        : i np ( __np m p )
        : ~ i j 0
        ~ < j np {
            ? != 0 & ( __vflags m p j ) 2 {
                // (asked once of each type)
                : s pty ( __vtyd m p j `` )
                : ~ i nums ( __mget tys pty )
                ? < nums 0 {
                    = nums ?? ( __lean_ty m t pty ) { T ty → ? ( __nums_only ( string_data ty ) ) 1 0 F _ → 0 }
                    ( __mset tys pty nums )
                } {}
                ? == nums 0 {
                    ? | | ( __sw ( __file m p ) `stdlib/` ) ! ( __nums_changed m ( __name m p ) j ) ( __given_whole m p j ) {
                        ( __mset kio ( string_data ( __kio_key p j ) ) 1 )
                    } {
                        ( vec_push [i] left p )
                        ( vec_push [i] left j )
                    }
                } {}
            } {}
            = j + j 1
        }
        = p + p 1
    }
    : ~ b more > ( map_len [String i] kio ) 0
    ~ more {
        = more F
        : ~ i k 0
        ~ < k ( vec_len [i] left ) {
            : i f ( vec_at [i] left k )
            : i j ( vec_at [i] left + k 1 )
            ? & < ( __mget kio ( string_data ( __kio_key f j ) ) ) 0 ( __handed_on m f j kio F ) {
                ( __mset kio ( string_data ( __kio_key f j ) ) 1 )
                = more T
            } {}
            = k + k 2
        }
    }
    ^ kio
}

// (AGORA-2258) Does a call of `g` (the program's function `gi`, or -1) answer a
// number, text, a slice of numbers or nothing: a function of the program's own
// by its type, and of the library's the reads and writes of a `Vec` of numbers?
// (C.Elab's numAnswerB.)
@ __num_answer TlMod m s g i gi → b {
    ? >= gi 0 {
        : s rt ( __ret m gi )
        ^ | | ( __int_ty rt ) ( __eq rt `i8*` ) & ( __sw rt `%Slice__` ) ( __int_ty ( string_data ( __from rt 8 ) ) )
    } {}
    ? ( __sw g `vec_len__` ) { ^ T } {}
    ? | | ( __sw g `vec_at__` ) ( __sw g `vec_put__` ) ( __sw g `vec_set__` ) {
        ^ ( __int_ty ( string_data ( __from g ? ( __sw g `vec_at__` ) 8 9 ) ) )
    } {}
    ^ & ( __sw g `slice_from_vec__` ) ( __int_ty ( string_data ( __from g 16 ) ) )
}

// (AGORA-2151) Is line `l` of `p` one after which variable `j`, a `Vec` of
// numbers, holds the same buffer of the same length: `j` is not named, or is
// an operand, whole, of a call that does not change it, that writes a number
// at an index (`vec_put`, `vec_set`) or that hands it to a parameter in
// `cand`; or a place under it is read?
// (AGORA-2258) Where `j` is a struct (`st`), the buffers are those of its
// fields, and a place under it may be the operand that is written to or handed
// on. What the line binds is then a number, a slice of numbers or text: no
// second name of a part of it, which a later line could change it through. So
// is what a call answers that no name is given (`__num_answer`), for the next
// line may take it. (C.Elab's numWriteLine.)
@ __num_write_line TlMod m i p i l i j b st ( HashMap String i ) cand → b {
    : i nw ( __nw m p l )
    : ~ b named F
    : ~ i k 0
    ~ < k nw { ? == ( __root_id ( __wd m p l k ) ) j { = named T } {} = k + k 1 }
    ? ! named { ^ T } {}
    ? < nw 2 { ^ F } {}
    : s w ( __wd m p l 0 )
    : b bind | ( __eq w `let` ) ( __eq w `assign` )
    // (what the line gives a value is not the parameter, nor in it)
    ? & | bind ( __eq w `foreach` ) == ( __root_id ( __wd m p l 1 ) ) j { ^ F } {}
    ? && st | bind ( __eq w `foreach` ) {
        : s bt ( __vtyd m p ? ( __eq w `assign` ) ( __root_id ( __wd m p l 1 ) ) ( __nid ( __wd m p l 1 ) ) `` )
        ? ! | | ( __int_ty bt ) ( __eq bt `i8*` ) & ( __sw bt `%Slice__` ) ( __int_ty ( string_data ( __from bt 8 ) ) ) { ^ F } {}
    } {}
    ? ( __eq w `foreach` ) { ^ T } {}
    : i at ? ( __eq w `eval` ) 1 ? bind 2 nw
    ? & < at nw ( __eq ( __wd m p l at ) `call` ) {
        ? <= nw + at 2 { ^ F } {}
        : s g ( __wd m p l + at 1 )
        : i gi ( __mget . m names g )
        ? & & st ! bind ! ( __num_answer m g gi ) { ^ F } {}
        = k + at 3
        ~ < k nw {
            : s o ( __wd m p l k )
            ? == ( __root_id o ) j {
                ? ! | st ( __vref o ) { ^ F } {}
                : i a - k + at 3
                : b put & & == a 0 | ( __sw g `vec_put__` ) ( __sw g `vec_set__` ) ( __int_ty ( string_data ( __from g 9 ) ) )
                : b hand & >= gi 0 >= ( __mget cand ( string_data ( __kio_key gi a ) ) ) 0
                ? & & ( __changed_by m g a ) ! put ! hand { ^ F } {}
            } {}
            = k + k 1
        }
        ^ T
    } {}
    = k ? bind 2 1
    ~ < k nw {
        : s o ( __wd m p l k )
        ? & ( __vref o ) == ( __root_id o ) j { ^ F } {}
        = k + k 1
    }
    ^ T
}

// (AGORA-2258) Is `ty` a type of the program's or the library's own, no `Vec`
// and no `String`, whose fields may be `Vec`s of numbers? (Of one that is no
// struct no line passes `__num_write_line`.) (C.Elab's ownStructB.)
@ __own_struct s ty → b { ^ & ( __sw ty `%` ) ! | ( __sw ty `%Vec__` ) ( __eq ty `%String` ) }

// (AGORA-2151) The parameters lent to a function of the program's own,
// `Vec`s of numbers, or (AGORA-2258) structs with such `Vec`s in their fields,
// that its summary says it changes (`mutates`, and nothing
// more) and each of its lines changes by writing a number over a number, or
// hands on to such a parameter. That moves no buffer, releases nothing and
// stores no view, so A2, which holds no number of a `Vec` for its value, sees
// no change (as AGORA-2136). (C.Elab's numsWritten.)
@ __nums_written TlMod m → ( HashMap String i ) {
    : ~ ( HashMap String i ) cand ( map_new [String i] )
    // (as function, parameter)
    : ~ ( Vec i ) left ( vec_new [i] )
    : i nf ( vec_len [i] . m prog )
    : ~ i p 0
    ~ < p nf {
        : s ln ( __name m p )
        ? & & ! ( __sw ( __file m p ) `stdlib/` ) ! ( __sw ln `__closure_` ) ( __shas m ln `mutates` ) {
            : i np ( __np m p )
            : ~ i j 0
            ~ < j np {
                : s ty ( __vtyd m p j `` )
                : b st ( __own_struct ty )
                : b vec | st & ( __sw ty `%Vec__` ) ( __int_ty ( string_data ( __from ty 6 ) ) )
                ? & & & vec ( __sum_has_word m ln `mutates` j ) == 0 & ( __vflags m p j ) 6 == ( __vkind m p j ) 0 {
                    : b more | | | | ( __sum_has_word m ln `reallocs` j ) ( __sum_has_word m ln `ireallocs` j ) ? st ( __sum_has_word m ln `drops` j ) ( __sum_drops m ln j ) ( __sum_has_word m ln `replaces` j ) ( __sum_has_word m ln `thru` j )
                    ? ! more {
                        ( __mset cand ( string_data ( __kio_key p j ) ) 1 )
                        ( vec_push [i] left p )
                        ( vec_push [i] left j )
                    } {}
                } {}
                = j + j 1
            }
        } {}
        = p + p 1
    }
    // (each one a line changes otherwise is out, until none is)
    : ~ b more > ( vec_len [i] left ) 0
    ~ more {
        : ( HashMap String i ) next ( map_new [String i] )
        : ( Vec i ) kept ( vec_new [i] )
        : ~ i k 0
        ~ < k ( vec_len [i] left ) {
            : i f ( vec_at [i] left k )
            : i j ( vec_at [i] left + k 1 )
            : i nl ( __nl m f )
            : b st ( __own_struct ( __vtyd m f j `` ) )
            : ~ b ok T
            : ~ i l 0
            ~ & ok < l nl { = ok ( __num_write_line m f l j st cand ) = l + l 1 }
            ? ok {
                ( __mset next ( string_data ( __kio_key f j ) ) 1 )
                ( vec_push [i] kept f )
                ( vec_push [i] kept j )
            } {}
            = k + k 2
        }
        = more < ( vec_len [i] kept ) ( vec_len [i] left )
        = cand next
        = left kept
    }
    ^ cand
}

// (AGORA-2103) The terms `texts`, a parameter that its function's summary
// makes `inout .dropIn` (`ireallocs` alone) written `inout .drop` where the
// function hands it on, whole, to one that takes it so: an assumed
// function's, whose stub says the most, one a body changes through another
// name (`__cursor_of`), or in turn one written so here. The body could not
// be checked otherwise: a parameter held at `.dropIn` lends no `.drop`.
// (C.Elab's raiseOf.)
@ __raise_modes TlMod m ( Vec i ) assumed ( Vec String ) texts → v {
    : i nf ( vec_len [String] texts )
    : ( HashMap String i ) up ( map_new [String i] )
    // the ones not yet in `up`, as (function, parameter)
    : ( Vec i ) left ( vec_new [i] )
    : ~ i p 0
    ~ < p nf {
        : s irs ( __sval m ( __name m p ) `ireallocs` `` )
        ? & > ( nurl_str_len irs ) 0 ! ( __sw ( __name m p ) `__closure_` ) {
            : ~ TlSt t ( __st_new m )
            = . t p p
            : i np ( __np m p )
            : ~ i j 0
            ~ < j np {
                ? ( __drop_in m t j ) {
                    ? | ( __in assumed p ) ( __cursor_of m t j ) { ( __mset up ( string_data ( __kio_key p j ) ) 1 ) } {
                        ( vec_push [i] left p )
                        ( vec_push [i] left j )
                    }
                } {}
                = j + j 1
            }
        } {}
        = p + p 1
    }
    : ~ b more > ( map_len [String i] up ) 0
    ~ more {
        = more F
        : ~ i k 0
        ~ < k ( vec_len [i] left ) {
            : i f ( vec_at [i] left k )
            : i j ( vec_at [i] left + k 1 )
            ? & < ( __mget up ( string_data ( __kio_key f j ) ) ) 0 ( __handed_on m f j up T ) {
                ( __mset up ( string_data ( __kio_key f j ) ) 1 )
                ( vec_set [String] texts f ( cert_raise_param ( string_bytes ( vec_at [String] texts f ) ) j ) )
                = more T
            } {}
            = k + k 2
        }
    }
}

// (AGORA-2103) Is parameter `j` of `t`'s function one that its summary alone
// makes `inout .dropIn` (`__mode`)? (C.Elab's dropInB.)
@ __drop_in TlMod m inout TlSt t i j → b {
    ? != 0 & ( __vflags m . t p j ) 6 { ^ F } {}
    ? ! ( __eq ( string_data ( __summary_change m ( __name m . t p ) j ) ) `.dropIn` ) { ^ F } {}
    : s ty ( __vtyd m . t p j `` )
    ? ( __eq ty `i8*` ) { ^ F } {}
    ^ ?? ( __lean_ty m t ty ) {
        T vl → | | ( __sw ( string_data vl ) `(.vec ` ) ( __sw ( string_data vl ) `(.prod ` ) ( __sw ( string_data vl ) `(.sum ` )
        F _ → F
    }
}

// Is variable `j` of function `p` given a value whole by an `assign`?
@ __given_whole TlMod m i p i j → b {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p j 0 )
    ~ < l nl {
        ? & > ( __nw m p l ) 1 ( __eq ( __wd m p l 0 ) `assign` ) {
            : s o ( __wd m p l 1 )
            ? & ( __vref o ) == ( __root_id o ) j { ^ T } {}
        } {}
        = l ( __next_line m p j + l 1 )
    }
    ^ F
}

// Does function `p` hand its variable `j`, or (not `whole`) a place under it,
// to a parameter in `kio`?
@ __handed_on TlMod m i p i j ( HashMap String i ) kio b whole → b {
    : i nl ( __nl m p )
    : ~ i l ( __next_line m p j 0 )
    ~ < l nl {
        : i nw ( __nw m p l )
        : s w ? > nw 1 ( __wd m p l 0 ) ``
        : i at ? ( __eq w `eval` ) 1 ? | ( __eq w `let` ) ( __eq w `assign` ) 2 nw
        ? & < + at 2 nw ( __eq ( __wd m p l at ) `call` ) {
            : i g ( __mget . m names ( __wd m p l + at 1 ) )
            : ~ i k + at 3
            ~ & >= g 0 < k nw {
                ? ? whole ( __is_var ( __wd m p l k ) j ) == ( __root_id ( __wd m p l k ) ) j {
                    ? >= ( __mget kio ( string_data ( __kio_key g - k + at 3 ) ) ) 0 { ^ T } {}
                } {}
                = k + k 1
            }
        } {}
        = l ( __next_line m p j + l 1 )
    }
    ^ F
}

// (AGORA-1319) The closure types (a literal's binding's LLVM type) the
// program copies, as nurlc does with `nurl_closure_clone`: one a closure
// literal captures, or one a function's result keeps (`retclo`) that it
// was handed. Kept where every literal of each such type captures only
// numbers or closures of the kept types: an environment that owns
// nothing, A2's class `lent` (`Cross.lent`), whose copy is `Rhs.dup`.
// (C.Elab's lentTys.)
@ __lent_scan TlMod m → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i nf ( vec_len [i] . m prog )
    : ~ i p 0
    ~ < p nf {
        : s fname ( __name m p )
        : i np ( __np m p )
        : ~ i j 0
        ~ < j np {
            : s ty ( __vty m p j )
            : b pclo ?? ( __is_clo ty ) { T x → x F _ → F }
            ? & pclo ( __sum_has_word m fname `retclo` j ) {
                ? ! ( __sin out ty ) { ( vec_push [String] out ( string_from ty ) ) } {}
            } {}
            = j + j 1
        }
        : i nl ( __nl m p )
        : ~ i l 0
        ~ < l nl {
            : i nw ( __nw m p l )
            ? & > nw 4 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `closure` ) {
                : ~ i k 5
                ~ < k nw {
                    : s w ( __wd m p l k )
                    ? & ( __vref w ) ! ( __has w `/` ) {
                        : i c ( __pint_from w 1 )
                        ? ( __vhas m p c ) {
                            : s ct ( __vty m p c )
                            : b cclo ?? ( __is_clo ct ) { T x → x F _ → F }
                            ? cclo {
                                ? ! ( __sin out ct ) { ( vec_push [String] out ( string_from ct ) ) } {}
                            } {}
                        } {}
                    } {}
                    = k + k 1
                }
            } {}
            = l + l 1
        }
        = p + p 1
    }
    // (each literal of a kept type captures numbers or kept closures only,
    // to a fixed point: a type dropped may drop the types that capture it)
    : ~ b changed T
    ~ changed {
        = changed F
        = p 0
        ~ < p nf {
            : i nl ( __nl m p )
            : ~ i l 0
            ~ < l nl {
                : i nw ( __nw m p l )
                ? & > nw 4 & ( __eq ( __wd m p l 0 ) `let` ) ( __eq ( __wd m p l 2 ) `closure` ) {
                    : s vw ( __wd m p l 1 )
                    : i v ? ( __isdig vw ) ( __pint vw ) -1
                    ? & >= v 0 ( __vhas m p v ) {
                        : s lt ( __vty m p v )
                        : i at ( __sidx out lt )
                        ? >= at 0 {
                            : ~ b ok T
                            : ~ i k 5
                            ~ < k nw {
                                : s w ( __wd m p l k )
                                ? | ! ( __vref w ) ( __has w `/` ) { = ok F } {
                                    : i c ( __pint_from w 1 )
                                    ? ! ( __vhas m p c ) { = ok F } {
                                        : s ct ( __vty m p c )
                                        ? ! | ( __int_ty ct ) ( __sin out ct ) { = ok F } {}
                                    }
                                }
                                = k + k 1
                            }
                            ? ! ok {
                                ( vec_remove [String] out at )
                                = changed T
                            } {}
                        } {}
                    } {}
                } {}
                = l + l 1
            }
            = p + p 1
        }
    }
    ^ out
}

// (AGORA-1319) Is `f` a program function whose result keeps only copies
// of `lent` closures it is handed (`__clo_ret_lent`)?
@ __lent_ret_name TlMod m s f → b {
    : i q ( __mget . m names f )
    ? < q 0 { ^ F } {}
    ^ ( __clo_ret_lent m q )
}

// (AGORA-1319) Is closure type `ty` of class `lent` (`__lent_scan`)?
@ __lent_ty TlMod m s ty → b { ^ ( __sin . m lentty ty ) }

// (AGORA-1319) Is parameter `j` of function `p` a closure of class `lent`
// its result keeps (`retclo`)? Taken `sink`; each call hands it a copy.
@ __lent_param TlMod m i p i j → b {
    ? | >= j ( __np m p ) ! ( __vhas m p j ) { ^ F } {}
    ? ! ( __lent_ty m ( __vty m p j ) ) { ^ F } {}
    ^ ( __sum_has_word m ( __name m p ) `retclo` j )
}

// A translation's state over module `mm`, before its first function.
@ __st_new TlMod mm → TlSt {
    : ( Vec i ) wsig ( vec_new [i] )
    : ~ i k1 0
    ~ < k1 ( vec_len [i] . mm spawned ) { ( vec_push [i] wsig -1 ) = k1 + k1 1 }
    ^ @ TlSt { ( vec_new [String] ) ( vec_len [i] . mm prog ) ( vec_new [String] ) 0 0 0 F ( vec_new [i] ) ( vec_new [i] ) 0 ( vec_new [i] ) F ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [String] ) ( vec_new [String] ) ( vec_new [i] ) 0 ( string_new ) F ( vec_new [i] ) ( vec_new [String] ) wsig -1 ( vec_new [i] ) ( vec_new [b] ) ( vec_new [b] ) ( vec_new [i] ) ( vec_new [b] ) ( vec_new [i] ) ( vec_new [i] ) -1 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [b] ) ( vec_new [( Vec i )] ) ( vec_new [i] ) F 0 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [b] ) F F ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
}

// (AGORA-1127) Program function `p`'s variables as its term in Program.lean
// numbers them, for Drops.lean's slot maps (tv_core.nu's `tv_slot_maps`):
// what `__var` makes of each core variable once `__fn_sig_init` has set the
// function up as its translation does (a parameter keeps its id, the result
// is variable np, any other variable is its id + 1, but a name with an owner
// beside it (__own_names) is that owner, which is what its slot holds and its
// drop flag speaks of; a closure's code is
// numbered afresh, `vmap`). Made from the module alone, without the term,
// so verify makes it without translating again. `nvars` is the term's own
// (its `def fn<p>`'s `nvars :=`); a `stub` (an assumed function) has no
// variables of A2's, `ids` empty. Where a cursor can be split at an `assign`
// of the body (`__split_ok`, the translation's SPLIT: from there on the
// cursor is another A2 variable, `ren_k`), one core variable stands for two
// of A2's and the function has no one numbering: `split`, `ids` empty. That
// asks every `assign` line the translation's question, so it holds for each
// one the translation split at. A closure's code needs the whole module
// (`tolean_fill`: its captures by name and those its literals move); any
// other function only the module's base (`tolean_mod`).
@ tolean_num TlMod m inout TlSt t i p i nvars b stub → A2Num {
    : String nm ( string_from ( __name m p ) )
    ? stub { ^ @ A2Num { nm nvars F ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) } } {}
    ? ( __sw ( __name m p ) `__closure_` ) {
        : ~ b set F
        ?? ( __fn_sig_init m t p F ) {
            T _ → { = set T }
            F _ → {}
        }
        ? ! set { ^ @ A2Num { nm nvars T ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) } } {}
    } {
        // (what `__fn_sig_init` sets of a function that is no closure's
        // code, as far as `__var` and `__split_ok` read it: the numbering
        // it gives is the module's alone)
        = . t p p
        = . t np ( __np m p )
        = . t has_vmap F
        = . t closure F
        // (AGORA-1286: a function read through an owner cell numbers its
        // own variables one further on, as `__fn_sig_init` sets it)
        = . t dcell ( __dyncell_fn m p ( __name m p ) )
        = . t ren_k ( vec_new [i] )
        = . t ren_v ( vec_new [i] )
        // (AGORA-2201: the names with an owner beside them, their numbers
        // from the first after the core variables on, as the translation
        // takes them)
        = . t ow_k ( vec_new [i] )
        = . t ow_v ( vec_new [i] )
        : ( Vec i ) sids ( __ids_sorted m p )
        : i ns ( vec_len [i] sids )
        : ~ i top - . t np 1
        ? > ns 0 { ? > ( vec_at [i] sids - ns 1 ) top { = top ( vec_at [i] sids - ns 1 ) } {} } {}
        = . t next + top 2
        ( __own_names m t )
    }
    : i nl ( __nl m p )
    : ~ i l 0
    ~ < l nl {
        ? & > ( __nw m p l ) 0 ( __eq ( __wd m p l 0 ) `assign` ) {
            ? >= ( __split_ok m t l ) 0 { ^ @ A2Num { nm nvars T ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) } } {}
        } {}
        = l + l 1
    }
    : ( Vec i ) ids ( __ids_sorted m p )
    : ( Vec i ) a2 ( vec_new [i] )
    : i n ( vec_len [i] ids )
    : ~ i j 0
    ~ < j n {
        // (AGORA-2201: the slot of a name with an owner beside it, and the
        // drop flag of it, are the owner's: the name itself owns nothing)
        : i ow ( __own_var t ( vec_at [i] ids j ) )
        ( vec_push [i] a2 ? >= ow 0 ow ( __var t ( vec_at [i] ids j ) ) )
        = j + j 1
    }
    ^ @ A2Num { nm nvars F ids a2 ? ( __sw ( __name m p ) `__closure_` ) ( vec_clone [i] . t caps ) ( vec_new [i] ) }
}

// (AGORA-1250) The copies nurlc hands raw-text `sink` parameters in program
// function `p` (`__nurl_sinkstr`), each its call's source line, its argument
// position and its variable in `p`'s term, three by three: `p` translated
// on a state of its own, as Program.lean's translation numbers it (empty
// where the translation refuses it).
@ tolean_sink_copies TlMod m i p → ( Vec i ) {
    : ~ TlSt t ( __st_new m )
    ?? ( __fn_lean m t p ) {
        T _ → { ^ ( vec_clone [i] . t scopy ) }
        F _ → { ^ ( vec_new [i] ) }
    }
}

// The module of core IR `ir`, its base alone (`__mod_base`), and a
// translation's state over a module, for `tolean_num`: no function
// translated.
@ tolean_mod CoreIR ir → TlMod { ^ ( __mod_base ir ) }

// The rest of module `m` (`__mod_fill`), once: what a closure's code needs.
@ tolean_fill inout TlMod m → v { ( __mod_fill m ) }

@ tolean_st TlMod m → TlSt { ^ ( __st_new m ) }

// Is program function `p` a closure's code (`tolean_fill` first)?
@ tolean_is_closure TlMod m i p → b { ^ ( __sw ( __name m p ) `__closure_` ) }

// A program function's index in `m` (A2's `Prog`: its `def fn<p>`), by its
// core IR name; -1 for none (a function of the standard library).
@ tolean_prog_ix TlMod m s name → i { ^ ( __mget . m names name ) }

// (AGORA-1187) The module a translation of core IR `text` settles on, from
// `mm`, its base (`__mod_base_x` with no exclusion): a conditional one
// (`all`) takes in the library functions the program's own call, each
// assumed by a stub; one whose stub cannot be built (its signature is
// outside the translation) is left out, so a call of it is refused as
// before, and the module is made again without it, and probed again, until
// none more is left out. The numbering is A2's
// `Prog`: Drops.lean's slot maps read it (`tolean_mod_settled`), so it is
// made here alone. T when `mm` is left filled (`__mod_fill`).
@ __mod_settle s text b all inout TlMod mm → !b String {
    ? ! all { ^ @ !b String { T F } } {}
    : ( HashMap String i ) excl ( map_new [String i] )
    : ( Vec String ) why ( vec_new [String] )
    // (each module made again is probed in turn: a library function it
    // takes in that the one before left out, as calling one this leaves
    // out, is probed over the program it joins, until none more is left
    // out; C.Elab's `settleExcl`)
    : ~ b go T
    ~ go {
        ( __mod_fill mm )
        : ~ TlSt ts ( __st_new mm )
        : ( Vec TlStub ) sstubs ( vec_new [TlStub] )
        : ~ i ne 0
        : ~ i q 0
        ~ < q ( vec_len [i] . mm prog ) {
            ? ( __sw ( __file mm q ) `stdlib/` ) {
                // (a probe that fails leaves no type expansion behind for the
                // next: its stacks back where they were, as the translation's
                // own loop restores them)
                : i nclo0 ( vec_len [String] . ts clo_list )
                : i nexp0 ( vec_len [String] . ts expanding )
                : i nrv0 ( vec_len [b] . ts rvhit )
                // (AGORA-1305: one whose whole body it keeps, from its header)
                : b whole ( __lib_body_whole . mm ir ( vec_at [CoreFn] . . mm ir fns ( __cf mm q ) ) )
                : !String String qr ? whole ( __lib_stub_hdr mm ts q `a library function, assumed` sstubs ) ( __fn_stub mm ts q `a library function, assumed` sstubs )
                ?? qr {
                    T _l → {}
                    F _e → {
                        : b _a ( vec_truncate [String] . ts clo_list nclo0 )
                        : b _b ( vec_truncate [String] . ts expanding nexp0 )
                        : b _c ( vec_truncate [b] . ts rvhit nrv0 )
                        = . ts mch ( vec_new [( Vec i )] )
                        ( __mset excl ( __name mm q ) 1 ) = ne + ne 1
                        ( vec_push [String] why ( string_from ( __name mm q ) ) )
                        ( vec_push [String] why ( string_clone _e ) )
                    }
                }
            } {}
            = q + q 1
        }
        ? > ne 0 {
            : CoreIR ir2 \ ( core_read_strict text )
            = mm ( __mod_base_x ir2 excl all )
            : ~ i wk 0
            ~ < wk ( vec_len [String] why ) { ( vec_push [String] . mm exclwhy ( string_clone ( vec_at [String] why wk ) ) ) = wk + wk 1 }
        } { = go F }
    }
    ^ @ !b String { T T }
}

// The module of core IR `text` numbered as certify's translation numbers
// it (`tolean_translate_fns`: the library functions the program's own call
// taken in), so a function's index is its `def fn<p>` in Program.lean;
// `filled` says whether it is filled (`tolean_fill`). (AGORA-1305)
// `bodies`: the term read library bodies (it assumes nothing: no `def
// assumed`), so the library functions a taken one whose body is whole
// calls are taken in too, and the stubs settled as that translation
// settled them (`g_tl_bodies`, for this module alone).
@ tolean_mod_settled s text b bodies inout b filled → !TlMod String {
    = g_tl_bodies bodies
    : !CoreIR String rir ( core_read_strict text )
    ?? rir {
        T ir → {
            : ~ TlMod m ( __mod_base_x ir ( map_new [String i] ) T )
            : !b String rf ( __mod_settle text T m )
            = g_tl_bodies F
            ?? rf {
                T f → { = filled f }
                F e → { ^ @ !TlMod String { F e } }
            }
            ^ @ !TlMod String { T m }
        }
        F e → {
            = g_tl_bodies F
            ^ @ !TlMod String { F e }
        }
    }
}

// (AGORA-1187) What raw text a closure hands back lends (its interface's
// and each of its codes' `lends`, the same, so `Implements` holds): a view
// of what the receiver, at 0, and each raw string argument, at its place in
// the closure type's signature `sig` (its result first), views. Its codes
// hand back only static text or such a view (`__raw_res_ok`). (C.Elab's
// rawResLends.)
@ __raw_res_lends ( Vec String ) sig → String {
    : String o ( string_from `(0, .view)` )
    : i ns ( vec_len [String] sig )
    : ~ i j 1
    ~ < j ns {
        ? ( __eq ( string_data ( vec_at [String] sig j ) ) `i8*` ) {
            ( string_push_str o ( string_data ( __f1 `, (%, .view)` ( string_data ( __ns j ) ) ) ) )
        } {}
        = j + j 1
    }
    ^ o
}

// The Lean file of the program in core IR `text` (the prototype's `emit`), or
// why it is not translated; each of its own functions not translated goes
// into `miss`, and `cur` holds the name of the function being translated.
// With `all` F it stops at the first one, as the prototype does: the verdict
// and its reason are the same either way. With `all` T and a single-threaded
// program, each missed function whose signature and body can be classified
// gets a stub (`__fn_stub`, `stubs`, `def assumed`), so the rest of the
// program can be certified conditionally (AGORA-1033). `reached` gets an
// entry once the functions are translated at all.
@ __emit s text ( Vec TlMiss ) miss ( Vec TlStub ) stubs ( Vec String ) cur b all ( Vec i ) reached ( Vec String ) libs ( Vec String ) names → !String String {
    // Strictly: an `fn` line's flags are relied on (bit 0 marks an `unsafe`
    // function, which is never translated as a proved body), so one that is
    // not an integer refuses the IR rather than reading as 0 (AGORA-1068).
    = g_tl_unread T
    : CoreIR ir \ ( core_read_strict text )
    = g_tl_unread F
    // Code the binary runs that no statement of the IR shows (AGORA-1068):
    // - a global set at start: the entry point calls its initialiser
    //   before `main` (an `init` line), a declaration of the term's (A3.6,
    //   AGORA-1639, below); the values mode's entry is `main` alone;
    ? & g_tl_vals > ( vec_len [CoreInit] . ir inits ) 0 {
        : CoreInit gi ( vec_at [CoreInit] . ir inits 0 )
        ^ @ !String String { F ( __f2 `the global % is set at start by %, which runs before main: not translated yet` ( string_data . gi global ) ( string_data . gi func ) ) }
    } {}
    // - a handle type of the program's own with a copy, share, trace or
    //   crossing hook: the compiler calls it wherever a value of the type
    //   is copied, traced or sent, and the IR shows no call there. nurlc
    //   says so on the type's `ty` line (`k`), and a value of the type is
    //   refused where it is met (`__dtor_of`), as one whose drop runs a
    //   destructor the translation does not see (`d`).
    // The standard library's functions are A2's constructs (`intrinsic`),
    // not bodies to check: their code is phase B's.
    // (AGORA-1187) a conditional translation (`all`) takes in the library
    // functions the program's own call, each assumed by a stub; one whose
    // stub cannot be built (its signature is outside the translation) is
    // left out, so a call of it is refused as before, and the module is
    // made again without it
    : ~ TlMod mm ( __mod_base_x ir ( map_new [String i] ) all )
    // (AGORA-1305) a library function taken in whose body crossed the raw
    // boundary is a stub whatever else is read: the term has one assumed
    // anyway, so no library body is read (`g_tl_bodies`), each taken in a
    // stub, and the module is made again
    ? g_tl_bodies {
        : ~ b rawlib F
        : ~ i qb 0
        ~ < qb ( vec_len [i] . mm prog ) {
            ? & ( __sw ( __file mm qb ) `stdlib/` ) ! ( __lib_body_whole . mm ir ( vec_at [CoreFn] . . mm ir fns ( __cf mm qb ) ) ) { = rawlib T } {}
            = qb + qb 1
        }
        ? rawlib {
            = g_tl_bodies F
            : CoreIR irb \ ( core_read_strict text )
            = mm ( __mod_base_x irb ( map_new [String i] ) all )
        } {}
    } {}
    : ~ b filled \ ( __mod_settle text all mm )
    : i nfn ( vec_len [i] . mm prog )
    // A function of the program's own named like a library call (a program
    // that does not import the library's module may define its own
    // `string_len` or `nurl_str_eq`): the translation tells a library call,
    // the view its result is and a spawn by the callee's name, so a call of
    // that function would be read as the library's. The program is refused
    // whole, as C.Elab refuses it (`names.any intrinsicName`), before any
    // function of it is translated (AGORA-1059).
    : ~ i kn 0
    ~ < kn nfn {
        : s pn ( __name mm kn )
        ? ( __lib_call_name pn ) {
            ^ @ !String String { F ( __f1 `a function of the program named like the library call %` pn ) }
        } {}
        = kn + kn 1
    }
    : i main_ix ( __mget . mm names `main` )
    ? < main_ix 0 { ^ @ !String String { F ( string_from `no main` ) } } {}
    ? ! filled { ( __mod_fill mm ) } {}
    : ~ TlSt t ( __st_new mm )
    // (A3: a program that spawns is decided by A3's checker, C.Cert3)
    // (AGORA-1639: with globals set at start, C.CertG's, spawning or not)
    : ~ String out ( string_from ? > ( vec_len [CoreInit] . . mm ir inits ) 0 `import C.CertG\nopen A2 C\n\n` ? . mm threaded `import C.Cert3\nopen A2 C\n\n` `import C.A2Prog\nopen A2 C\n\n` )
    // Every function is translated, also after one that is not (AGORA-1015):
    // each one the translation does not cover goes into `miss` with its
    // reason, and the program is refused with the first of them, as
    // the prototype refuses it — unless `all` is set on a single-threaded
    // program and every missed function gets a stub (AGORA-1033).
    ( vec_push [i] reached 1 )
    : ~ i p 0
    : ~ String first ( string_new )
    : ~ String first_own ( string_new )
    : ~ String no_stub ( string_new )
    : ~ b failed F
    : ~ b first_unread F
    : ~ b stub_ok all
    : ( Vec i ) assumed ( vec_new [i] )
    // each function's term, its text
    : ( Vec String ) texts ( vec_new [String] )
    // (AGORA-1187) each function's `ThruFn` facts (`__thr_scan`): its own
    // change through a borrow, its calls, and the packages it makes
    : ( Vec b ) thr_own ( vec_new [b] )
    : ( Vec ( Vec i ) ) thr_calls ( vec_new [( Vec i )] )
    : ( Vec i ) thr_packs ( vec_new [i] )
    : ~ i tq 0
    ~ < tq nfn { ( vec_push [String] texts ( string_new ) ) ( vec_push [b] thr_own F ) ( vec_push [( Vec i )] thr_calls ( vec_new [i] ) ) = tq + tq 1 }
    // (AGORA-1305: reading library bodies, the first function missed ends
    // it, `__translate`)
    ~ & < p nfn & | all ! failed ! & g_tl_bodies failed {
        // (AGORA-1293: each function says for itself whether a value may
        // hold closures, __fn_sig_init; none past them, the interfaces')
        = g_tl_cloval F
        : i nclo0 ( vec_len [String] . t clo_list )
        : i nexp0 ( vec_len [String] . t expanding )
        : i nrv0 ( vec_len [b] . t rvhit )
        = g_tl_unread F
        ( vec_clear [String] cur )
        ( vec_push [String] cur ( string_from ( __name mm p ) ) )
        ?? ( __fn_lean_lib mm t p ) {
            T l → { ( vec_set [String] texts p ( string_clone l ) ) }
            F e → {
                : b _a ( vec_truncate [String] . t clo_list nclo0 )
                : b _b ( vec_truncate [String] . t expanding nexp0 )
                : b _r ( vec_truncate [b] . t rvhit nrv0 )
                = . t mch ( vec_new [( Vec i )] )
                : ~ String nst ( string_new )
                : ~ i unread ? g_tl_unread 1 0
                ? ! failed {
                    = first ( string_clone e )
                    = first_unread g_tl_unread
                    = failed T
                } {}
                // (a library function taken in is assumed by design: the
                // reason the program is refused for is an own function's)
                ? & == 0 ( string_len first_own ) ! ( __sw ( __file mm p ) `stdlib/` ) { = first_own ( string_clone e ) } {}
                ? & & all ! g_tl_bodies == unread 0 {
                    ( __clo_meet mm t p )
                    ?? ( __fn_stub mm t p ( string_data e ) stubs ) {
                        T sl → {
                            ( vec_set [String] texts p ( string_clone sl ) )
                            ( vec_push [i] assumed p )
                        }
                        F se → {
                            = nst ( __after_name se ( __name mm p ) )
                            // (it may be left out: its body is read for that
                            // first, which neither the refusal of an unsafe
                            // function nor a stub's earliest ones did)
                            ? ! ( __sw ( __file mm p ) `stdlib/` ) {
                                ?? ( __readable mm p ) {
                                    T _v → {}
                                    F we → { = nst ( __after_name we ( __name mm p ) ) }
                                }
                            } {}
                            // (AGORA-1644: the first own function that is
                            // neither translated nor assumed is why the
                            // program has no term: it is named, with both
                            // reasons)
                            ? & == 0 ( string_len no_stub ) ! ( __sw ( __file mm p ) `stdlib/` ) {
                                : String w0 ( __after_name e ( __name mm p ) )
                                : String w1 ( __after_name se ( __name mm p ) )
                                = no_stub ? ( eq_string ( string_data w0 ) ( string_data w1 ) )
                                ( __f2 `%: %; neither translated nor assumed` ( __name mm p ) ( string_data w0 ) )
                                ( __f3 `%: not translated (%), and it can not be assumed either (%)` ( __name mm p ) ( string_data w0 ) ( string_data w1 ) )
                            } {}
                            : b _c ( vec_truncate [String] . t clo_list nclo0 )
                            : b _d ( vec_truncate [String] . t expanding nexp0 )
                            : b _s ( vec_truncate [b] . t rvhit nrv0 )
                            = . t mch ( vec_new [( Vec i )] )
                            = stub_ok F
                            ? g_tl_unread { = unread 2 } {}
                        }
                    }
                } {
                    = stub_ok F
                }
                ( vec_push [TlMiss] miss @ TlMiss { ( string_from ( __name mm p ) ) ( string_clone e ) nst unread } )
            }
        }
        = p + p 1
    }
    = g_tl_unread first_unread
    ( vec_clear [String] cur )
    // (AGORA-1305) the library functions the program takes in, in its
    // order, translated or assumed: certify's numbering and the words C.Elab
    // reads keep these (`cert_lib_names`)
    = p 0
    ~ < p ( vec_len [i] . mm prog ) {
        ? ( __sw ( __file mm p ) `stdlib/` ) { ( vec_push [String] libs ( string_from ( __name mm p ) ) ) } {}
        ( vec_push [String] names ( string_from ( __name mm p ) ) )
        = p + p 1
    }
    // (AGORA-1305: reading library bodies, a term that misses one is not
    // made, `__translate`)
    ? & g_tl_bodies failed { ^ @ !String String { F first } } {}
    // Conditional certificate only when every missed function got a stub and
    // at least one own function was actually translated (not all stubbed).
    : i na ( vec_len [i] assumed )
    : b cond & & & failed stub_ok > na 0 < na nfn
    ? & failed ! cond {
        ( vec_clear [TlStub] stubs )
        ? > ( string_len no_stub ) 0 { ^ @ !String String { F no_stub } } {}
        ? > ( string_len first_own ) 0 { ^ @ !String String { F first_own } } {}
        ^ @ !String String { F first }
    } {}
    = g_tl_cloval F
    // (AGORA-2103) what an assumed function's stub asks of its callers'
    // parameters
    ( __raise_modes mm assumed texts )
    // (AGORA-1316) the lent parameters they change in place through what a
    // caller holds no owner of (marks.nu); the values mode runs the term,
    // and its value layer reads the modes as the translation gave them
    ? ! g_tl_vals { ( cert_mark_params texts ) } {}
    // (each stub's record says what its term does)
    = tq 0
    ~ < tq ( vec_len [TlStub] stubs ) {
        : TlStub sb ( vec_at [TlStub] stubs tq )
        : String tx ( vec_at [String] texts . sb idx )
        ( vec_set [TlStub] stubs tq @ TlStub { . sb idx ( string_clone . sb name ) ( cert_stub_sig ( string_bytes tx ) ) ( string_clone . sb callees ) ( string_contains tx `(.edit true ` ) ( string_clone . sb why ) } )
        = tq + tq 1
    }
    = tq 0
    ~ < tq nfn {
        : s tx ( string_data ( vec_at [String] texts tq ) )
        ( string_push_str out `def fn` )
        ( string_push_int out tq )
        ( string_push_str out ` : Fn :=\n  ` )
        ( string_push_str out tx )
        ( string_push_char out 10 )
        : ( Vec i ) tc ( vec_new [i] )
        ( vec_put [b] thr_own tq ( __thr_scan tx tc thr_packs ) )
        ( vec_set [( Vec i )] thr_calls tq tc )
        = tq + tq 1
    }
    // (AGORA-1187) A2's `ThruFn` over the functions, the interfaces and
    // the spawn wrappers after them: a function or a wrapper changes
    // elements through a borrow itself or calls one that may (`Stmt.calls`:
    // a call through a closure names its interface, a spawn its wrapper, a
    // wrapper the spawned closure's interface); an interface may where a
    // code packed with it may. A call through one runs a code
    // (`Implements`: a through-changing code needs a through-changing
    // interface), so the interface says so for its codes. Grown round by
    // round until a round adds nothing. (C.Elab's `thruIfaces`.)
    : i nif ( vec_len [String] . t clo_list )
    : i nwr ( vec_len [i] . mm spawned )
    : ( Vec b ) thr ( vec_clone [b] thr_own )
    = tq 0
    ~ < tq + nif nwr { ( vec_push [b] thr F ) = tq + tq 1 }
    // (a wrapper's one call: the interface of the closure it spawns)
    = tq 0
    ~ < tq nwr {
        : ( Vec i ) wc ( vec_new [i] )
        ? < tq ( vec_len [i] . t wsig ) { ( vec_push [i] wc ( vec_at [i] . t wsig tq ) ) } {}
        ( vec_push [( Vec i )] thr_calls wc )
        = tq + tq 1
    }
    : ~ b grew T
    ~ grew {
        = grew F
        = tq 0
        ~ < tq + nfn nwr {
            // (function `tq`, or wrapper `tq - nfn`, past the interfaces)
            : i at ? < tq nfn tq + tq nif
            ? ! ( vec_at [b] thr at ) {
                : ( Vec i ) cq ( vec_clone [i] ( vec_at [( Vec i )] thr_calls tq ) )
                : ~ i cj 0
                ~ < cj ( vec_len [i] cq ) {
                    : i g0 ( vec_at [i] cq cj )
                    : i g ? < g0 0 - + + nfn nif -1 g0 g0
                    ? & & >= g 0 < g ( vec_len [b] thr ) ( vec_at [b] thr g ) {
                        ( vec_put [b] thr at T )
                        = grew T
                    } {}
                    = cj + cj 1
                }
            } {}
            = tq + tq 1
        }
        = tq 0
        ~ < tq - ( vec_len [i] thr_packs ) 1 {
            : i q ( vec_at [i] thr_packs tq )
            : i sg ( vec_at [i] thr_packs + tq 1 )
            ? & & & >= q 0 < q ( vec_len [b] thr ) >= sg nfn < sg + nfn nif {
                ? & ( vec_at [b] thr q ) ! ( vec_at [b] thr sg ) {
                    ( vec_put [b] thr sg T )
                    = grew T
                } {}
            } {}
            = tq + tq 2
        }
    }
    // one interface per closure type: the receiver (the closure, lent),
    // then its parameters; its body is never run (a call runs the
    // package's code), so it is one that type-checks: a result of the
    // type, made fresh (a number, or an empty buffer). (AGORA-1187) One a
    // code changes elements through a borrow in says so in its body as
    // that code does, through a borrow of a buffer of its own:
    // `.letv b (.borrow l) (.edit true b …)` of an empty one, `l`.
    : ~ i kc 0
    ~ < kc ( vec_len [String] . t clo_list ) {
        : String key ( string_clone ( vec_at [String] . t clo_list kc ) )
        // (AGORA-1368: `send:take:` + a type: a run-once closure that is also
        // spawned — receiver `inout .replace` at class `send`; read first,
        // `send:` alone would match it)
        : b stakes ( __sw ( string_data key ) `send:take:` )
        // (`send:` + a type: its interface at class `send`, A3)
        : b send ( __sw ( string_data key ) `send:` )
        // (`take:` + a type: a run-once closure's, which takes the
        // receiver `inout .replace`, AGORA-1054)
        : b takes ( __sw ( string_data key ) `take:` )
        // (AGORA-1319: `lent:` + a type: its interface at class `lent`)
        : b lents ( __sw ( string_data key ) `lent:` )
        : String ty ? stakes ( __from ( string_data key ) 10 ) ? | | send takes lents ( __from ( string_data key ) 5 ) ( string_clone key )
        : ( Vec String ) sig ( vec_new [String] )
        : ( Vec b ) adr ( vec_new [b] )
        : b _c \ ( __clo_sig2 ( string_data ty ) sig adr )
        : i sigma + nfn kc
        : String ps ( __f3 `(%, (.fn [%] %))` ? | takes stakes `(.inout .replace)` `.inp` ( string_data ( __ns sigma ) ) ? | send stakes `.send` ? lents `.lent` `.any` )
        : i ns ( vec_len [String] sig )
        // (AGORA-1054: its parameters' modes and what they are left holding,
        // as its codes', the type's union)
        : i cui ( __cu_of_ty mm ( string_data key ) )
        : ( Vec i ) cmk ? >= cui 0 ( vec_clone [i] ( vec_at [( Vec i )] . mm cu_mask cui ) ) ( vec_new [i] )
        : ( Vec String ) ims ( vec_new [String] )
        : ~ i j 1
        ~ < j ns {
            : ~ String lt \ ( __lean_ty mm t ( string_data ( vec_at [String] sig j ) ) )
            // (AGORA-1260) a raw string argument: lent text, a view
            : b rawa ( __eq ( string_data ( vec_at [String] sig j ) ) `i8*` )
            ? rawa { = lt ( string_from `(.slice .int)` ) } {}
            // (AGORA-1319: an argument passed by its address, one its codes
            // take `inout`: as a function's `inout` parameter)
            : b byad & < j ( vec_len [b] adr ) ( vec_at [b] adr j )
            // (…of a type A2 owns: a number or a view taken `inout` is not
            // translated, as C.Elab's ifaceFn leaves it out)
            ? & byad | ( __eq ( string_data lt ) `.int` ) ( __sw ( string_data lt ) `(.slice` ) {
                ^ @ !String String { F ( __f1 `closure type %: a number or a view taken inout` ( string_data ty ) ) }
            } {}
            : String md ? byad ( string_from `(.inout .replace)` ) ( __cu_mode cmk - j 1 ( string_data lt ) )
            // (its codes' union read as for owned text, the type it is lent
            // from: a view's mode is `.inp` whatever the union says)
            : String rmd ( __cu_mode cmk - j 1 `(.vec .int)` )
            ? & rawa ! ( __eq ( string_data rmd ) `.inp` ) {
                ^ @ !String String { F ( __f1 `closure type %: a raw string argument a code takes over or changes` ( string_data ty ) ) }
            } {}
            ( string_push_str ps ( string_data ( __f2 `, (%, %)` ( string_data md ) ( string_data lt ) ) ) )
            ( vec_push [String] ims md )
            = j + j 1
        }
        : String ioh ? >= cui 0 ( __holds_of ( vec_at [( Vec i )] . mm cu_pair cui ) ims 1 ) ( string_new )
        // (AGORA-1187) raw text handed back: a view of what the receiver and
        // the raw string arguments view (`__raw_res_lends`), static text
        // made fresh; not of a spawned closure's
        : b rawr ( __eq ( string_data ( vec_at [String] sig 0 ) ) `i8*` )
        ? & rawr send { ^ @ !String String { F ( __f1 `closure type %: a raw string result of a spawned closure` ( string_data ty ) ) } } {}
        : ~ String rty ( string_from `(.slice .int)` )
        ? ! rawr { = rty \ ( __lean_ty mm t ( string_data ( vec_at [String] sig 0 ) ) ) } {}
        : s rt ( string_data rty )
        : s own ? | rawr ( __eq rt `.int` ) `false` `true`
        : String rlends ? rawr ( __raw_res_lends sig ) ( string_new )
        : i rs ns
        : ~ String made ( string_new )
        // (the variables after the result's: one, or (AGORA-1187) a
        // struct's parts and the struct, __made_let)
        : ~ i nm 1
        ? ( __eq rt `.int` ) { = made ( string_from `(.expr (.lit 0))` ) } {
            ? rawr { = made ( string_from `(.slit [])` ) } {
                // rty.count("(") == 1
                : ( Slice u ) rv ( slice_of_str rt )
                : ~ i np 0
                : ~ i z 0
                ~ < z ( slice_len [u] rv ) { ? == ( slice_byte rv z ) 40 { = np + np 1 } {} = z + z 1 }
                ? & ( __sw rt `(.vec ` ) == np 1 { = made ( __f1 `(.new %)` ( string_data ( __sl rt 6 -1 ) ) ) } {
                    : i mn ? | | | ( __sw rt `(.prod ` ) ( __sw rt `(.sum ` ) ( __sw rt `(.vec ` ) ( __sw rt `(.mus ` ) ( __made_n rt ) -1
                    ? < mn 0 { ^ @ !String String { F ( __f2 `closure type %: a result of type %` ( string_data ty ) rt ) } } {}
                    = nm + 1 mn
                }
            }
        }
        : String sg ( __ns sigma )
        : String a ( __f6 `def fn% : Fn :=\n  { params := [%], resTy := %, resOwn := %, lends := [%], rholds := [%],\n` ( string_data sg ) ( string_data ps ) rt own ( string_data rlends ) ( string_data rlends ) )
        : String fin ? == nm 1 ( __f2 `(.seq (.assign % %) (.exit 0))` ( string_data ( __ns rs ) ) ( string_data made ) ) ( __f1 `(.seq % (.exit 0))` ( string_data ( __made_let + rs 1 ( string_data ( __f2 `(.assign % (.var %))` ( string_data ( __ns rs ) ) ( string_data ( __ns + rs 1 ) ) ) ) rt ) ) )
        : b ithr ( vec_at [b] thr sigma )
        : i nx ? ithr + nm 2 nm
        : String bod ? ithr ( __f5 `(.seq (.letv % (.new .int) (.letv % (.borrow %) (.edit true % (.trunc (.lit 0))))) %)` ( string_data ( __ns + rs nm ) ) ( string_data ( __ns + + rs nm 1 ) ) ( string_data ( __ns + rs nm ) ) ( string_data ( __ns + + rs nm 1 ) ) ( string_data fin ) ) ( string_clone fin )
        ( string_push_str out ( string_data ( __f4 `%    outHolds := [%], body := (.block %), nvars := % }\n` ( string_data a ) ( string_data ioh ) ( string_data bod ) ( string_data ( __ns + rs nx ) ) ) ) )
        = kc + kc 1
    }
    // A3: one spawn wrapper per closure code spawned: it takes the closure
    // over (`sink`, of its class `send`) and calls it, with no arguments;
    // A3 runs a call of it as the new thread
    : i nclo ( vec_len [String] . t clo_list )
    : i nsp ( vec_len [i] . mm spawned )
    : ~ i wj 0
    ~ < wj nsp {
        : i sg ( vec_at [i] . t wsig wj )
        ? < sg 0 { = g_tl_unread T ^ @ !String String { F ( string_from `internal: a spawned closure code whose spawn was not translated` ) } } {}
        : String sgs ( __ns sg )
        // (AGORA-1368: the wrapper's interface takes the receiver
        // `inout .replace` — a run-once closure's, `take:` or
        // `send:take:` — so the call hands the environment over
        // (`callcE`, A2-envhand), not lent (`callc`))
        : ~ b wtake F
        ? >= sg nfn {
            : String wk ( vec_at [String] . t clo_list - sg nfn )
            = wtake | ( __sw ( string_data wk ) `take:` ) ( __sw ( string_data wk ) `send:take:` )
        } {}
        : String a ( __f3 `def fn% : Fn :=\n  { params := [(.sink, (.fn [%] .send))], resTy := .int, resOwn := false, lends := [], rholds := [],\n` ( string_data ( __ns + + nfn nclo wj ) ) ( string_data sgs ) `` )
        ? wtake {
            ( string_push_str out ( string_data ( __f1 `%    outHolds := [], body := (.block (.seq (.callcE 2 0 0 [] .skip) (.seq (.assign 1 (.expr (.lit 0))) (.exit 0)))), nvars := 3 }\n` ( string_data a ) ) ) )
        } {
            ( string_push_str out ( string_data ( __f2 `%    outHolds := [], body := (.block (.seq (.callc 2 0 0 % [] .skip) (.seq (.assign 1 (.expr (.lit 0))) (.exit 0)))), nvars := 3 }\n` ( string_data a ) ( string_data sgs ) ) ) )
        }
        = wj + wj 1
    }
    // (AGORA-1752) A global that is a number is made by a function of the
    // term's own, after the others: it calls the program's and puts the number
    // behind a lock, a value A3.6's `make` may hand back (C.Elab's numMakes)
    : ~ i ntot + + nfn nclo nsp
    : ( Vec i ) gmk ( vec_new [i] )
    : ~ i gq 0
    ~ < gq ( vec_len [CoreInit] . . mm ir inits ) {
        : CoreInit gi ( vec_at [CoreInit] . . mm ir inits gq )
        : i gf ( __mget . mm names ( string_data . gi func ) )
        : b num ?? ( __lean_ty mm t ( string_data . gi ty ) ) { T ty → ( __eq ( string_data ty ) `.int` ) F _ → F }
        ? & num >= gf 0 {
            ( string_push_str out ( string_data ( __f2 `def fn% : Fn :=\n  { params := [], resTy := (.lk .int), resOwn := true, lends := [], rholds := [],\n    outHolds := [], body := (.block (.letcall 1 % [] (.seq (.assign 0 (.lockNew .int 1)) (.exit 0)))), nvars := 2 }\n` ( string_data ( __ns ntot ) ) ( string_data ( __ns gf ) ) ) ) )
            ( vec_push [i] gmk ntot )
            = ntot + ntot 1
        } { ( vec_push [i] gmk -1 ) }
        = gq + gq 1
    }
    ( string_push_str out `\ndef P : Prog := [` )
    : ~ i k 0
    ~ < k ntot {
        ? > k 0 { ( string_push_str out `, ` ) } {}
        ( string_push_str out `fn` )
        ( string_push_int out k )
        = k + k 1
    }
    ( string_push_str out `]\ndef entry : Stmt := .letcall 0 ` )
    ( string_push_int out main_ix )
    // (AGORA-1639) the globals set at start, in the order the entry point
    // makes them: the function that makes each, and its type (C.Elab's
    // declsOf)
    : i ngl ( vec_len [CoreInit] . . mm ir inits )
    ? > ngl 0 {
        ( string_push_str out ` [] .skip\ndef globals : List (Nat × Ty) := [` )
        : ( Vec i ) holes ( vec_new [i] )
        : ~ i gk 0
        ~ < gk ngl {
            : CoreInit gi ( vec_at [CoreInit] . . mm ir inits gk )
            : i gf ( __mget . mm names ( string_data . gi func ) )
            // (AGORA-1644) a hole: what makes it has no term, nor has it
            ? ( __eq ( string_data . gi func ) `-` ) {
                ? > gk 0 { ( string_push_str out `, ` ) } {}
                ( string_push_str out `(0, .rv)` )
                ( vec_push [i] holes gk )
                = gk + gk 1
                continue
            } {}
            ? < gf 0 {
                ^ @ !String String { F ( __f2 `the global % is set at start by %, which is not translated` ( string_data . gi global ) ( string_data . gi func ) ) }
            } {}
            : String gt \ ( __lean_ty mm t ( string_data . gi ty ) )
            ? > gk 0 { ( string_push_str out `, ` ) } {}
            : i gw ( vec_at [i] gmk gk )
            ( string_push_str out ( string_data ( __f2 `(%, %)` ( string_data ( __ns ? >= gw 0 gw gf ) ) ? >= gw 0 `(.lk .int)` ( string_data gt ) ) ) )
            = gk + gk 1
        }
        ( string_push_str out `]` )
        // (their places: C.Elab's holesOf)
        ? > ( vec_len [i] holes ) 0 {
            ( string_push_str out `\ndef holes : List Nat := [` )
            = gk 0
            ~ < gk ( vec_len [i] holes ) {
                ? > gk 0 { ( string_push_str out `, ` ) } {}
                ( string_push_int out ( vec_at [i] holes gk ) )
                = gk + gk 1
            }
            ( string_push_str out `]` )
        } {}
        // (a program that spawns nothing has none, and A3's claims)
        ? ! . mm threaded { ( string_push_str out `\ndef spawns : List Nat := []` ) } {}
    } { ( string_push_str out ` [] .skip` ) }
    ? . mm threaded {
        ( string_push_str out `\ndef spawns : List Nat := [` )
        = wj 0
        ~ < wj nsp {
            ? > wj 0 { ( string_push_str out `, ` ) } {}
            ( string_push_int out + + nfn nclo wj )
            = wj + wj 1
        }
        ? cond {
            ( string_push_str out `]\ndef assumed : List Nat := [` )
            : ~ i ai 0
            ~ < ai na {
                ? > ai 0 { ( string_push_str out `, ` ) } {}
                ( string_push_int out ( vec_at [i] assumed ai ) )
                = ai + ai 1
            }
            ( string_push_str out ? > ngl 0 `]\n\n#eval certOKGBA P spawns assumed (decls globals) entry 1\n` `]\n\n#eval certOK3BA P spawns assumed entry 1\n` )
        } {
            ( string_push_str out ? > ngl 0 `]\n\n#eval certOKGB P spawns (decls globals) entry 1\n` `]\n\n#eval certOK3B P spawns entry 1\n` )
        }
        // the spawn sites name their wrapper `@W<j>@` until the wrappers'
        // indices are known
        ^ @ !String String { T ( __subst_wrappers ( string_data out ) + nfn nclo ) }
    } {}
    ? cond {
        ( string_push_str out `\ndef assumed : List Nat := [` )
        : ~ i ai 0
        ~ < ai na {
            ? > ai 0 { ( string_push_str out `, ` ) } {}
            ( string_push_int out ( vec_at [i] assumed ai ) )
            = ai + ai 1
        }
        ( string_push_str out ? > ngl 0 `]\n\n#eval certOKGBA P [] assumed (decls globals) entry 1\n` `]\n\n#eval certOK2BA P assumed entry 1\n` )
        ^ @ !String String { T out }
    } {}
    ? > ngl 0 { ( string_push_str out `\n\n#eval certOKGB P [] (decls globals) entry 1\n` ) ^ @ !String String { T out } } {}
    ( string_push_str out `\n\n#eval progOK2B P && (checkA2 P entry.vars (fun _ => none) [] entry).isSome && stmtCodesB P entry\n` )
    ^ @ !String String { T out }
}

// The Lean file of the program in core IR `text`, or why it is not
// translated: the prototype's `unsupported` reason, or `internal: …` where
// the core IR is not one the translation can read.
// AGORA-1111: the translation of a values IR in the values mode (g_tl_vals).
@ tolean_translate_values s text → !String String {
    = g_tl_vals T
    = g_tl_pair T
    : ( Vec TlMiss ) miss ( vec_new [TlMiss] )
    : ( Vec TlStub ) stubs ( vec_new [TlStub] )
    : !String String r ( __translate text miss stubs F ( vec_new [String] ) ( vec_new [String] ) F )
    = g_tl_vals F
    = g_tl_pair F
    ^ r
}

// (AGORA-1644) The plain term of a values IR, the one its values term erases to.
@ tolean_translate_erased s text → !String String {
    = g_tl_pair T
    : !String String r ( tolean_translate text )
    = g_tl_pair F
    ^ r
}

@ tolean_translate s text → !String String {
    : ( Vec TlMiss ) miss ( vec_new [TlMiss] )
    : ( Vec TlStub ) stubs ( vec_new [TlStub] )
    ^ ( __translate text miss stubs F ( vec_new [String] ) ( vec_new [String] ) F )
}

// tolean_translate, and each of the program's own functions it does not
// translate into `miss`, with its reason (AGORA-1015), in the order of the
// core IR. When single-threaded and every missed function can be stubbed
// (with at least one own function translated), emits stubs and `def assumed`
// and records each stub in `stubs` (AGORA-1033). Otherwise refuses with the
// first reason, as tolean_translate does.
// (AGORA-1305) `bodies`: the library functions taken in whose bodies the
// IR holds whole are translated as the program's own, where that makes a
// term with nothing assumed; else (and unset) each is a stub. `libs` gets
// the library functions taken in, and `names` every function of the term, in
// its order: `def fn<k>` is the k-th.
@ tolean_translate_fns s text ( Vec TlMiss ) miss ( Vec TlStub ) stubs ( Vec String ) libs ( Vec String ) names b bodies → !String String { ^ ( __translate text miss stubs T libs names bodies ) }

// (AGORA-1305) Reading library bodies (`bodies`) buys a term with nothing
// assumed, or nothing: a term with a stub anyway, or none at all, is made
// again with every library function taken in a stub, as it was before
// library bodies were read (C.Elab reads them only for a term with nothing
// assumed: `bw`).
@ __translate s text ( Vec TlMiss ) miss ( Vec TlStub ) stubs b all ( Vec String ) libs ( Vec String ) names b bodies → !String String {
    = g_tl_bodies bodies
    : !String String r ( __translate1 text miss stubs all libs names )
    ? & g_tl_bodies g_tl_partial {
        ( vec_clear [TlMiss] miss )
        ( vec_clear [TlStub] stubs )
        ( vec_clear [String] libs )
        ( vec_clear [String] names )
        = g_tl_bodies F
        ^ ( __translate1 text miss stubs all libs names )
    } {}
    = g_tl_bodies F
    ^ r
}

@ __translate1 s text ( Vec TlMiss ) miss ( Vec TlStub ) stubs b all ( Vec String ) libs ( Vec String ) names → !String String {
    : ~ String res ( string_new )
    : ~ String why ( string_new )
    : ~ b ok F
    : String tx ( string_from text )
    : ( Vec String ) cur ( vec_new [String] )
    : ( Vec i ) reached ( vec_new [i] )
    : !v PanicInfo r ( recover \ → v {
        ?? ( __emit ( string_data tx ) miss stubs cur all reached libs names ) {
            T o → {
                = res o
                = ok T
            }
            F e → { = why e }
        }
    } )
    ?? r {
        T _ → {}
        F pi → {
            = ok F
            = g_tl_unread T
            ( vec_clear [TlStub] stubs )
            : ~ String iw ( string_clone . pi msg )
            ? ! ( string_starts_with iw `internal: ` ) { = iw ( __f1 `internal: %` ( string_data . pi msg ) ) } {}
            ?? ( vec_get [String] cur 0 ) {
                T fname → {
                    // (a function stopped the translation: before it, a
                    // function not covered refuses the program first, as the
                    // translation one function at a time stopped there)
                    : i nm ( vec_len [TlMiss] miss )
                    ? == nm 0 { = why ( string_clone iw ) } {
                        = why ( string_clone . ( vec_at [TlMiss] miss 0 ) why )
                    }
                    ( vec_push [TlMiss] miss @ TlMiss { ( string_clone fname ) ( string_clone iw ) ( string_new ) 1 } )
                    ( vec_push [TlMiss] miss @ TlMiss { ( string_new ) ( __f1 `internal: the translation stopped in %` ( string_data fname ) ) ( string_new ) 1 } )
                }
                F _ → { = why ( string_clone iw ) }
            }
        }
    }
    = g_tl_partial | ! ok ( string_contains res `def assumed` )
    ? ok { ^ @ !String String { T res } } {}
    // (refused before any function was translated: an entry with an empty
    // name, and no function named before it, says that none was reached)
    ? == ( vec_len [i] reached ) 0 { ( vec_push [TlMiss] miss @ TlMiss { ( string_new ) ( string_clone why ) ( string_new ) ? g_tl_unread 1 0 } ) } {}
    ^ @ !String String { F why }
}
