// interp.nu — an interpreter of nurlc's value-carrying core IR
// (`nurlc --emit-core=values`, AGORA-1021; docs/dev/CORE_IR.md §8).
//
// Untrusted: a test device. It runs a program's IR from `main` and gives
// what the program prints with the runtime's number printers and the
// status it ends with, so a harness can compare them with the compiled
// binary's (tools/ncore/interp.sh). Every mismatch is a gap of the IR or a
// compiler bug. What it does not cover it says, with the reason, and never
// guesses: a computation the IR does not name, an operand the IR does not
// track (`c`), a call of a function it has no model of, a construct it
// does not run.
//
// Numbers are kept as `i`, the 64 bits of the value, normalised to the
// width and sign of their type (`i64`, `i32`, `u8`, `i1`, …) on every
// store. An aggregate (a struct, an option, a result, an enum value), a
// `Vec` and a `String` are values of the run's heap (AGORA-1108): an
// aggregate's items are its fields or its variant's payloads, a Vec's its
// elements, a String's its bytes. The library is run at its API, not its
// raw code: a call of `vec_new`, `vec_push`, `vec_at`, `vec_len`,
// `vec_pop`, `vec_free`, `string_from`, `string_push_str`, `string_len`,
// `string_data` and their kin (`_ix_api`) does what formal/B/Summaries.lean's
// row for it says on the heap's Vec or String, never what its body does
// with the runtime's allocator. A copy of an aggregate is its own: a
// binding, an argument, an element or a field given one gets a copy (a
// Vec or a String is moved or lent, never copied by a `use`). An operator is the one docs/spec.md §6.1 defines (formal/F/Ops.lean
// is the same table in Lean): `+ - *` wrap; `/ %` by zero, and signed
// `MIN / -1`, panic; a shift count outside the width panics.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `coreir.nu`
$ `llvm_ir.nu`

// What a run of statements ended with.
: i IX_NEXT 0
: i IX_BREAK 1
: i IX_CONTINUE 2
: i IX_RET 3
: i IX_PANIC 4
: i IX_UNSUP 5

// (AGORA-1108) the interpreter's bounds: statements run, and what its heap
// holds (`hsize`)
: i IX_STEP_MAX 50000000
: i IX_HEAP_MAX 16000000

// The interpreter's state: what was printed, the value a `ret` gave, and
// the panic's message or the reason a construct is not run.
: IState {
    String out
    String why
    i rv
    i depth
    i steps
    i end
    // (AGORA-1108) what the heap holds: an entry per value, its items, a
    // String's bytes (none is ever given back: a run that keeps making
    // values is refused at IX_HEAP_MAX, as one that keeps running is at
    // IX_STEP_MAX)
    i hsize
    // the texts the run made: a value of type `i8*` is an index here
    ( Vec String ) strs
    // the last call's `inout` parameters: their positions and final values
    ( Vec i ) outi
    ( Vec i ) outv
    // (AGORA-1108) the heap: each value's kind (HK_*), an aggregate's
    // variant (`-`: a struct), its items (fields, payloads, elements) and
    // which of them are values of the heap themselves, a String's bytes
    ( Vec i ) hkind
    ( Vec String ) htag
    ( Vec ( Vec i ) ) hitems
    ( Vec ( Vec i ) ) hrefs
    ( Vec String ) hbytes
    // the IR's functions by name (index into ir.fns), and the library call
    // each runs as (`_ix_api`; 0: its body)
    ( HashMap String i ) fidx
    ( Vec i ) fapi
    // `<type>\t<field>` -> the field's position; the same key -> its type
    ( HashMap String i ) fpos
    ( HashMap String i ) ftyp
    ( Vec String ) ftyv
    // per function: 1 once its computations' types are checked
    // (_ix_check_types, before its first run)
    ( Vec i ) fchk
}

// (AGORA-1108) A value of the heap is IX_HB + its index: `_ix_obj` checks
// the range, and only a value of a type `_ix_isref_ty` names is taken for
// one, so a number is never read as a value of the heap.
: i IX_HB 4611686018427387904
: i HK_AGG 1
: i HK_VEC 2
: i HK_STR 3
// a closure: its body's function (`htag`) and what it captured (`hitems`)
: i HK_CLO 4

// Is a value of type `ty` one of the heap's: a named aggregate, a Vec or a
// String (`%Name`), or an inline aggregate (`{ … }`)? Not a number, a raw
// text (`i8*`), a pointer or `void`.
@ _ix_isref_ty s ty → b {
    : i n ( nurl_str_len ty )
    ? == n 0 { ^ F } {}
    ? == ( nurl_str_get ty - n 1 ) 42 { ^ F } {}
    : i c ( nurl_str_get ty 0 )
    ^ | == c 37 == c 123
}

// The heap index of value `v`, or -1 when it is none.
@ _ix_obj IState st i v → i {
    : i h - v IX_HB
    ? | < h 0 >= h ( vec_len [i] . st hkind ) { ^ -1 } {}
    ^ h
}

@ _ix_kind IState st i v → i {
    : i h ( _ix_obj st v )
    ? < h 0 { ^ 0 } {}
    ^ ( vec_at [i] . st hkind h )
}

@ _ix_new inout IState st i kind s tag ( Vec i ) items ( Vec i ) refs → i {
    : i h ( vec_len [i] . st hkind )
    ( vec_push [i] . st hkind kind )
    ( vec_push [String] . st htag ( string_from tag ) )
    ( vec_push [( Vec i )] . st hitems ( vec_clone [i] items ) )
    ( vec_push [( Vec i )] . st hrefs ( vec_clone [i] refs ) )
    ( vec_push [String] . st hbytes ( string_new ) )
    = . st hsize + + . st hsize 1 ( vec_len [i] items )
    ^ + IX_HB h
}

// A new String of the heap holding `bytes`.
@ _ix_new_str inout IState st String bytes → i {
    : ( Vec i ) none ( vec_new [i] )
    : i v ( _ix_new st HK_STR `-` none none )
    ( vec_put [String] . st hbytes - v IX_HB ( string_clone bytes ) )
    = . st hsize + . st hsize ( string_len bytes )
    ^ v
}

@ _ix_item IState st i h i k → i { ^ ( vec_at [i] ( vec_at [( Vec i )] . st hitems h ) k ) }

@ _ix_isref IState st i h i k → b { ^ != 0 ( vec_at [i] ( vec_at [( Vec i )] . st hrefs h ) k ) }

@ _ix_nitems IState st i h → i { ^ ( vec_len [i] ( vec_at [( Vec i )] . st hitems h ) ) }

@ _ix_set_item inout IState st i h i k i v → v {
    : b _u ( vec_update [( Vec i )] . st hitems h \ inout ( Vec i ) x → v { ( vec_put [i] x k v ) } )
}

// A clone of `v`, as the value's clone makes one: an aggregate, a Vec
// and a String each a new block, the ones among their items cloned too; a
// closure, whose environment no call changes, the same; a number itself.
@ _ix_clone inout IState st i v → i {
    : i h ( _ix_obj st v )
    ? < h 0 { ^ v } {}
    : i kd ( vec_at [i] . st hkind h )
    ? == kd HK_STR { ^ ( _ix_new_str st ( string_clone ( vec_at [String] . st hbytes h ) ) ) } {}
    ? & != kd HK_AGG != kd HK_VEC { ^ v } {}
    : ~ ( Vec i ) its ( vec_clone [i] ( vec_at [( Vec i )] . st hitems h ) )
    : ( Vec i ) rs ( vec_clone [i] ( vec_at [( Vec i )] . st hrefs h ) )
    : String tag ( string_clone ( vec_at [String] . st htag h ) )
    : ~ i k 0
    ~ < k ( vec_len [i] its ) {
        ? != 0 ( vec_at [i] rs k ) { ( vec_put [i] its k ( _ix_clone st ( vec_at [i] its k ) ) ) } {}
        = k + k 1
    }
    ^ ( _ix_new st kd ( string_data tag ) its rs )
}

// A copy of `v` where it is an aggregate: its own items, the aggregates
// among them copied too (a Vec or a String among them is the copy's by a
// move, as the source's was). Anything else is `v`.
@ _ix_copy inout IState st i v → i {
    : i h ( _ix_obj st v )
    ? < h 0 { ^ v } {}
    ? != ( vec_at [i] . st hkind h ) HK_AGG { ^ v } {}
    : ~ ( Vec i ) its ( vec_clone [i] ( vec_at [( Vec i )] . st hitems h ) )
    : ( Vec i ) rs ( vec_clone [i] ( vec_at [( Vec i )] . st hrefs h ) )
    : String tag ( string_clone ( vec_at [String] . st htag h ) )
    : ~ i k 0
    ~ < k ( vec_len [i] its ) {
        ? != 0 ( vec_at [i] rs k ) { ( vec_put [i] its k ( _ix_copy st ( vec_at [i] its k ) ) ) } {}
        = k + k 1
    }
    ^ ( _ix_new st HK_AGG ( string_data tag ) its rs )
}

// `v` handed to a holder of type `ty` (a binding, a field, an element, a
// parameter, a capture): a copy if it is an aggregate; a Vec or a String
// the holder shares - a binding or a literal of a lent one is a view of it
// (h218), a capture holds its binding's handle, and a source that handed
// it over is not read again (the checker's moves).
@ _ix_give inout IState st s ty i v → i {
    ? ( _ix_isref_ty ty ) { ^ ( _ix_copy st v ) } {}
    ^ v
}

// (AGORA-1108) `v` kept by a container (vec_push, vec_set, vec_put): a
// store keeps a copy of the element (docs/MEMORY.md), a String or a Vec
// as well as an aggregate, so a change through the holder it came from
// is not the container's. Of a fresh value the copy is the only name
// left, as the binary's move. A number is never taken for a handle.
@ _ix_keep inout IState st s ty i v → i {
    ? ( _ix_isref_ty ty ) { ^ ( _ix_clone st v ) } {}
    ^ v
}

// The IR's blocks of one function: for each statement that opens one, the
// statement of its `end`, and of its `else` / `loopcond` (-1: none).
: IBlocks {
    ( Vec i ) endof
    ( Vec i ) midof
    // (AGORA-1108) a `match`'s first `arm`, an `arm`'s next one or the
    // match's `end` (-1: none)
    ( Vec i ) armnx
}

@ _ix_w CoreFn fn i k i j → s { ^ ( core_word fn k j ) }

@ _ix_is CoreFn fn i k i j s want → b { ^ != 0 ( nurl_str_eq ( core_word fn k j ) want ) }

@ _ix_nst CoreFn fn → i { ^ - ( vec_len [i] . fn wstart ) 1 }

@ _ix_blocks CoreFn fn → IBlocks {
    : i n ( _ix_nst fn )
    : ( Vec i ) endof ( vec_new [i] )
    : ( Vec i ) midof ( vec_new [i] )
    : ( Vec i ) armnx ( vec_new [i] )
    // (each match's last arm seen so far)
    : ( Vec i ) lasta ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] endof -1 ) ( vec_push [i] midof -1 ) ( vec_push [i] armnx -1 ) ( vec_push [i] lasta -1 ) = k + k 1 }
    : ( Vec i ) st ( vec_new [i] )
    = k 0
    ~ < k n {
        : s w ( _ix_w fn k 0 )
        ? | | | | | != 0 ( nurl_str_eq w `scope` ) != 0 ( nurl_str_eq w `if` ) != 0 ( nurl_str_eq w `loop` )
        != 0 ( nurl_str_eq w `match` ) != 0 ( nurl_str_eq w `foreach` ) != 0 ( nurl_str_eq w `defer` ) {
            ( vec_push [i] st k )
        } {
            ? | != 0 ( nurl_str_eq w `else` ) != 0 ( nurl_str_eq w `loopcond` ) {
                : i m ( vec_len [i] st )
                ? > m 0 { ( vec_put [i] midof ( vec_at [i] st - m 1 ) k ) } {}
            } {
                ? != 0 ( nurl_str_eq w `arm` ) {
                    : i m ( vec_len [i] st )
                    ? > m 0 {
                        : i o ( vec_at [i] st - m 1 )
                        : i la ( vec_at [i] lasta o )
                        ( vec_put [i] armnx ? < la 0 o la k )
                        ( vec_put [i] lasta o k )
                    } {}
                } {
                    ? != 0 ( nurl_str_eq w `end` ) {
                        : i o ?? ( vec_pop [i] st ) { T x → x F _ → -1 }
                        ? >= o 0 {
                            ( vec_put [i] endof o k )
                            : i la ( vec_at [i] lasta o )
                            ? >= la 0 { ( vec_put [i] armnx la k ) } {}
                        } {}
                    } {}
                }
            }
        }
        = k + k 1
    }
    ^ @ IBlocks { endof midof armnx }
}

// A decimal number, or `none`.
@ _ix_num s w i a → ?i {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    : ~ i k a
    : ~ b neg F
    ? & < k n == ( slice_byte t k ) 45 { = neg T = k + k 1 } {}
    ? >= k n { ^ @ ?i { F } } {}
    : ~ i v 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? | < c 48 > c 57 { ^ @ ?i { F } } {}
        = v - * v 10 - c 48
        = k + k 1
    }
    ^ @ ?i { T ? neg v - 0 v }
}

// A type's width in bits and whether it is signed; width 0: not an
// integer type the interpreter runs.
@ _ix_width s ty → i {
    ? != 0 ( nurl_str_eq ty `i64` ) { ^ 64 } {}
    ? != 0 ( nurl_str_eq ty `u64` ) { ^ 64 } {}
    ? != 0 ( nurl_str_eq ty `i32` ) { ^ 32 } {}
    ? != 0 ( nurl_str_eq ty `u32` ) { ^ 32 } {}
    ? != 0 ( nurl_str_eq ty `i16` ) { ^ 16 } {}
    ? != 0 ( nurl_str_eq ty `u16` ) { ^ 16 } {}
    ? != 0 ( nurl_str_eq ty `i8` ) { ^ 8 } {}
    ? != 0 ( nurl_str_eq ty `u8` ) { ^ 8 } {}
    ? != 0 ( nurl_str_eq ty `i1` ) { ^ 1 } {}
    ^ 0
}

// (`i1` is a `b`: one bit, no sign)
@ _ix_signed s ty → b { ^ & == ( nurl_str_get ty 0 ) 105 == 0 ( nurl_str_eq ty `i1` ) }

// 2^w - 1 for 0 < w < 64.
@ _ix_mask i w → i { ^ - << 1 w 1 }

// `x` as a value of a type of width `w`, signed or not.
@ _ix_norm i x i w b sg → i {
    ? | >= w 64 <= w 0 { ^ x } {}
    : i m & x ( _ix_mask w )
    ? & sg != 0 & m << 1 - w 1 { ^ - m << 1 w } {}
    ^ m
}

// Unsigned 64-bit comparison and division.
@ _ix_ult i a i b → b { ^ < ^^ a -9223372036854775808 ^^ b -9223372036854775808 }

@ _ix_lshr i a i n → i {
    ? == n 0 { ^ a } {}
    ^ & >> a n ( _ix_mask - 64 n )
}

@ _ix_udiv i a i b → i {
    ? < b 0 { ^ ? ( _ix_ult a b ) 0 1 } {}
    ? >= a 0 { ^ / a b } {}
    : i q << / ( _ix_lshr a 1 ) b 1
    : i r - a * q b
    ^ ? ( _ix_ult r b ) q + q 1
}

// The bytes `x<hex>` spells.
@ _ix_hexd i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    ? & >= c 97 <= c 102 { ^ - c 87 } {}
    ^ -1
}

@ _ix_unhex s w → ?String {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    ? | < n 1 != ( slice_byte t 0 ) 120 { ^ @ ?String { F } } {}
    ? != 1 % n 2 { ^ @ ?String { F } } {}
    : ~ String out ( string_new )
    : ~ i k 1
    ~ < k n {
        : i hi ( _ix_hexd ( slice_byte t k ) )
        : i lo ( _ix_hexd ( slice_byte t + k 1 ) )
        ? | < hi 0 < lo 0 { ^ @ ?String { F } } {}
        ( string_push_char out + * hi 16 lo )
        = k + k 2
    }
    ^ @ ?String { T out }
}

// The value a `c` operand `oi` of statement `k` carries (`@<oi>=<value>`
// among the line's values), if it carries one: a text `x<hex>` is made a
// text of the run.
@ _ix_cval CoreFn fn inout IState st i k i oi → ?i {
    : String key ( string_from `@` )
    ( string_push_int key oi )
    ( string_push_str key `=` )
    : i kl ( string_len key )
    : ~ i q 0
    ~ < q ( core_nvwords fn k ) {
        : String rest ( string_from ( core_vword fn k q ) )
        ? & > ( string_len rest ) kl ( string_starts_with rest ( string_data key ) ) {
            : String tx ( string_substr rest kl - ( string_len rest ) kl )
            : String txt ?? ( _ix_unhex ( string_data tx ) ) { T x → x F → { ^ @ ?i { F } } }
            : i id ( vec_len [String] . st strs )
            ( vec_push [String] . st strs txt )
            ^ @ ?i { T id }
        } {}
        = q + q 1
    }
    ^ @ ?i { F }
}

// (AGORA-1108) Where place `w` (`vN`, or `vN/<field>/…`) of `fn` ends: the
// variable's frame position, and the aggregate (heap index; -1: the
// variable itself) and item the path reaches, with the item's type. A path
// through an element (`*`) or a member by number (`#n`) is not run.
: IPlace {
    i p
    i h
    i k
    String ty
}

@ _ix_resolve CoreFn fn ( Vec i ) vals IState st s w → !IPlace String {
    : ( Vec String ) parts ( string_split ( string_from w ) `/` )
    : i np ( vec_len [String] parts )
    : s w0 ( string_data ( vec_at [String] parts 0 ) )
    : i id ?? ( _ix_num w0 1 ) { T x → x F _ → -1 }
    : i p ( core_var_pos fn id )
    ? | | < p 0 < ( nurl_str_len w0 ) 2 != ( nurl_str_get w0 0 ) 118 {
        : String m ( string_from `a place of no variable of the frame: ` )
        ( string_push_str m w )
        ^ @ !IPlace String { F m }
    } {}
    : ~ String ty ( string_from ( _ix_vty fn id ) )
    : ~ i h -1
    : ~ i k -1
    : ~ i j 1
    ~ < j np {
        : i cur ? < h 0 ( vec_at [i] vals * p 2 ) ( _ix_item st h k )
        ? & < h 0 == 0 ( vec_at [i] vals + * p 2 1 ) {
            : String m ( string_from `a variable read before the IR gives it a value: ` )
            ( string_push_str m w0 )
            ^ @ !IPlace String { F m }
        } {}
        : i ch ( _ix_obj st cur )
        ? | < ch 0 != ( _ix_kind st cur ) HK_AGG {
            : String m ( string_from `a place through a value that is no aggregate of the run: ` )
            ( string_push_str m w )
            ^ @ !IPlace String { F m }
        } {}
        : String key ( string_clone ty )
        ( string_push_str key `\t` )
        ( string_push_str key ( string_data ( vec_at [String] parts j ) ) )
        : i fi ( ll_map_get . st fpos ( string_data key ) )
        ? | < fi 0 >= fi ( _ix_nitems st ch ) {
            : String m ( string_from `a place the interpreter does not run: ` )
            ( string_push_str m w )
            ^ @ !IPlace String { F m }
        } {}
        = ty ( string_clone ( vec_at [String] . st ftyv ( ll_map_get . st ftyp ( string_data key ) ) ) )
        = h ch
        = k fi
        = j + j 1
    }
    ^ @ !IPlace String { T @ IPlace { p h k ty } }
}

// The value of operand `w`, the `oi`-th of statement `k`, in the frame, or
// the reason it has none.
@ _ix_op CoreFn fn ( Vec i ) vals inout IState st i k i oi s w → !i String {
    ? != 0 ( nurl_str_eq w `T` ) { ^ @ !i String { T 1 } } {}
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 118 {
        ? ( string_contains ( string_from w ) `/` ) {
            : IPlace pl ?? ( _ix_resolve fn vals st w ) { T x → x F e → { ^ @ !i String { F e } } }
            ? < . pl h 0 { ^ @ !i String { T ( vec_at [i] vals * . pl p 2 ) } } {}
            ^ @ !i String { T ( _ix_item st . pl h . pl k ) }
        } {}
        : i id ?? ( _ix_num w 1 ) { T x → x F _ → -1 }
        : i p ( core_var_pos fn id )
        // (a frame holds two words a variable: its value, and whether the
        // run gave it one - a variable the IR reads before any statement
        // gave it a value is not run, never read as 0; a `void` one has
        // the one value there is)
        ? >= p 0 {
            ? == 0 ( vec_at [i] vals + * p 2 1 ) {
                ? != 0 ( nurl_str_eq ( _ix_vty fn id ) `void` ) { ^ @ !i String { T 0 } } {}
                : String m ( string_from `a variable read before the IR gives it a value: ` )
                ( string_push_str m w )
                ^ @ !i String { F m }
            } {}
            ^ @ !i String { T ( vec_at [i] vals * p 2 ) }
        } {}
    } {}
    ? != 0 ( nurl_str_eq w `c` ) {
        ?? ( _ix_cval fn st k oi ) { T x → { ^ @ !i String { T x } } F → {} }
        ^ @ !i String { F ( string_from `an operand the IR does not track (c)` ) }
    } {}
    // (AGORA-1120) an element read's literal index, `c<n>`
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 99 {
        ?? ( _ix_num w 1 ) { T x → { ^ @ !i String { T x } } F _ → {} }
    } {}
    : String m ( string_from `an operand that is no number of the frame: ` )
    ( string_push_str m w )
    ^ @ !i String { F m }
}

// The type of variable `id`.
@ _ix_vty CoreFn fn i id → s {
    : i r ( core_var fn id )
    ? < r 0 { ^ `` } {}
    ^ ( string_data . ( vec_at [CoreVar] . fn vars r ) ty )
}

// The type of operand `w`: a variable's, a field's at the end of a place
// (`<type>\t<field>`, from the `ty` lines), `i64` for a literal index
// (`c<n>`), `i1` for anything else.
@ _ix_opty CoreFn fn IState st s w → String {
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 118 {
        : ( Vec String ) parts ( string_split ( string_from w ) `/` )
        : i id ?? ( _ix_num ( string_data ( vec_at [String] parts 0 ) ) 1 ) { T x → x F _ → -1 }
        : ~ String ty ( string_from ( _ix_vty fn id ) )
        : ~ i j 1
        ~ < j ( vec_len [String] parts ) {
            : String key ( string_clone ty )
            ( string_push_str key `\t` )
            ( string_push_str key ( string_data ( vec_at [String] parts j ) ) )
            : i ti ( ll_map_get . st ftyp ( string_data key ) )
            ? < ti 0 { ^ ( string_new ) } {}
            = ty ( string_clone ( vec_at [String] . st ftyv ti ) )
            = j + j 1
        }
        ^ ty
    } {}
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 99 { ^ ( string_from `i64` ) } {}
    ^ ( string_from `i1` )
}

// A step of the run: T, with the reason, once it is past a bound.
@ _ix_tick inout IState st → b {
    = . st steps + . st steps 1
    ? > . st steps IX_STEP_MAX { = . st why ( string_from `a run longer than the interpreter's bound` ) ^ T } {}
    ? > . st hsize IX_HEAP_MAX { = . st why ( string_from `a run that holds more than the interpreter's heap bound` ) ^ T } {}
    ^ F
}

@ _ix_unsup inout IState st s why → i {
    = . st why ( string_from why )
    ^ IX_UNSUP
}

@ _ix_unsup2 inout IState st s a s b → i {
    : String m ( string_from a )
    ( string_push_str m b )
    = . st why m
    ^ IX_UNSUP
}

@ _ix_panic inout IState st s why → i {
    = . st why ( string_from why )
    ^ IX_PANIC
}

@ _ix_streq s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// The source line statement `k` of `fn` is on: its last `line` before it,
// else the function's own.
@ _ix_line_of CoreFn fn i k → i {
    : ~ i q k
    ~ >= q 0 {
        ? ( _ix_streq ( _ix_w fn q 0 ) `line` ) {
            ^ ?? ( _ix_num ( _ix_w fn q 1 ) 0 ) { T x → x F _ → . fn line }
        } {}
        = q - q 1
    }
    ^ . fn line
}

// The binary operators of the IR's values (`:: <op> <type>`), and those of
// them that compare (their stated type is their result's, `i1`).
@ _ix_binop s op → b {
    ^ | | | | ( _ix_cmpop op ) ( _ix_streq op `add` ) ( _ix_streq op `sub` ) | | ( _ix_streq op `mul` ) ( _ix_streq op `div` ) ( _ix_streq op `rem` ) | | | ( _ix_streq op `shl` ) ( _ix_streq op `shr` ) ( _ix_streq op `and` ) | ( _ix_streq op `or` ) ( _ix_streq op `xor` )
}

// A variable or a place of the frame, `v<n>` or `v<n>/…`.
@ _ix_frame_word s w → b { ^ & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 118 }

@ _ix_cmpop s op → b {
    ^ | | | ( _ix_streq op `eq` ) ( _ix_streq op `ne` ) | ( _ix_streq op `lt` ) ( _ix_streq op `le` ) | ( _ix_streq op `gt` ) ( _ix_streq op `ge` )
}

// Function `fn`'s binary computations, checked once before its first run:
// each operator computes at one type, and the IR binds an operand of
// another through a `conv` to it first (__core_val_coerce). Two operands
// of different types, or an operator whose stated type is not its
// operands' (but a comparison's `i1`), is an IR the binary does not
// compute: read at the first operand's type it would give another answer,
// so the run is refused, naming the statement's function and line.
// IX_NEXT when every one holds.
@ _ix_check_types CoreFn fn inout IState st → i {
    : i ns ( _ix_nst fn )
    : ~ i k 0
    ~ < k ns {
        ? & > ( core_nvwords fn k ) 1 ( _ix_binop ( core_vword fn k 0 ) ) {
            : i nw ( core_nwords fn k )
            : ~ i j 0
            ~ & < j nw ! ( _ix_streq ( _ix_w fn k j ) `scalar` ) { = j + j 1 }
            // (the count read as the run reads it, _ix_rv: `02` is two)
            : i cnt ? < + j 1 nw ?? ( _ix_num ( _ix_w fn k + j 1 ) 0 ) { T x → x F _ → -1 } -1
            ? & < + j 3 nw == cnt 2 {
                : s wa ( _ix_w fn k + j 2 )
                : s wb ( _ix_w fn k + j 3 )
                // (only operands of the frame: an untracked `c` or a global
                // is refused where it is read, _ix_op)
                ? & ( _ix_frame_word wa ) ( _ix_frame_word wb ) {
                    : s op ( core_vword fn k 0 )
                    : s rty ( core_vword fn k 1 )
                    : String ta ( _ix_opty fn st wa )
                    : String tb ( _ix_opty fn st wb )
                    // (numbers only: an address or an aggregate is refused
                    // where a computation reads it, as one the run has no
                    // model of)
                    : b nums & > ( _ix_width ( string_data ta ) ) 0 > ( _ix_width ( string_data tb ) ) 0
                    ? & nums | ! ( _ix_streq ( string_data ta ) ( string_data tb ) ) & ! ( _ix_cmpop op ) ! ( _ix_streq ( string_data ta ) rty ) {
                        ^ ( _ix_unsup_mixed fn st k op ( string_data ta ) ( string_data tb ) rty )
                    } {}
                } {}
            } {}
        } {}
        = k + k 1
    }
    ^ IX_NEXT
}

// Refused: binary operator `op` of statement `k` on operands of types `a`
// and `b`, said to compute at `rty` - a core IR whose operands are not of
// the type the operator computes at. Named with its function and line.
@ _ix_unsup_mixed CoreFn fn inout IState st i k s op s a s b s rty → i {
    : String m ( string_from `operands of another type than the operator's: ` )
    ( string_push_str m op ) ( string_push_str m ` ` ) ( string_push_str m rty )
    ( string_push_str m ` of ` ) ( string_push_str m a )
    ( string_push_str m ` and ` ) ( string_push_str m b )
    ( string_push_str m `, in ` ) ( string_push_str m ( string_data . fn name ) )
    ( string_push_str m ` at ` ) ( string_push_str m ( string_data . fn file ) )
    ( string_push_str m `:` ) ( string_push_int m ( _ix_line_of fn k ) )
    = . st why m
    ^ IX_UNSUP
}

// A computation: operator `op` of the IR (`:: <op> <type>`) on the
// operands of statement `k` from word `w0` (`n` of them); the result in
// st.rv, of type `rty`.
@ _ix_compute CoreFn fn ( Vec i ) vals inout IState st i k i w0 i ob i n s op s rty → i {
    ? | | < n 1 > n 2 & == n 1 & & == 0 ( nurl_str_eq op `not` ) == 0 ( nurl_str_eq op `conv` ) == 0 ( nurl_str_eq op `bnot` ) {
        ^ ( _ix_unsup2 st `a computation of this many operands: ` op )
    } {}
    : s w1 ( _ix_w fn k w0 )
    : i a ?? ( _ix_op fn vals st k ob w1 ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
    : String otys ( _ix_opty fn st w1 )
    : s oty ( string_data otys )
    : i ow ( _ix_width oty )
    : i rw ( _ix_width rty )
    ? | == ow 0 == rw 0 { ^ ( _ix_unsup2 st `a computation on a type the interpreter does not run: ` oty ) } {}
    : b sg ( _ix_signed oty )
    ? == n 1 {
        // `!` is over a `b` only (gen_unary_not); `~` is xor -1
        ? != 0 ( nurl_str_eq op `not` ) {
            ? != ow 1 { ^ ( _ix_unsup st `a logical not of a number that is no b` ) } {}
            = . st rv ( _ix_norm ^^ a 1 rw ( _ix_signed rty ) )
            ^ IX_NEXT
        } {}
        ? != 0 ( nurl_str_eq op `bnot` ) {
            = . st rv ( _ix_norm ^^ a -1 rw ( _ix_signed rty ) )
            ^ IX_NEXT
        } {}
        // conv: the source's sign extends a widening; a narrowing truncates
        = . st rv ( _ix_norm a rw ( _ix_signed rty ) )
        ^ IX_NEXT
    } {}
    : i b ?? ( _ix_op fn vals st k + ob 1 ( _ix_w fn k + w0 1 ) ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
    : ~ i r 0
    : ~ b cmp F
    ? != 0 ( nurl_str_eq op `add` ) { = r + a b } {
        ? != 0 ( nurl_str_eq op `sub` ) { = r - a b } {
            ? != 0 ( nurl_str_eq op `mul` ) { = r * a b } {
                ? != 0 ( nurl_str_eq op `and` ) { = r & a b } {
                    ? != 0 ( nurl_str_eq op `or` ) { = r | a b } {
                        ? != 0 ( nurl_str_eq op `xor` ) { = r ^^ a b } {
                            ? | != 0 ( nurl_str_eq op `div` ) != 0 ( nurl_str_eq op `rem` ) {
                                : b dv != 0 ( nurl_str_eq op `div` )
                                ? == b 0 { ^ ( _ix_panic st ? dv `division by zero` `remainder by zero` ) } {}
                                ? sg {
                                    : i mn ? >= ow 64 -9223372036854775808 - 0 << 1 - ow 1
                                    ? & == a mn == b -1 { ^ ( _ix_panic st ? dv `division overflow` `remainder overflow` ) } {}
                                    = r ? dv / a b % a b
                                } {
                                    : i q ( _ix_udiv a b )
                                    = r ? dv q - a * q b
                                }
                            } {
                                ? | != 0 ( nurl_str_eq op `shl` ) != 0 ( nurl_str_eq op `shr` ) {
                                    ? | < b 0 >= b ow { ^ ( _ix_panic st `shift amount out of range` ) } {}
                                    ? != 0 ( nurl_str_eq op `shl` ) { = r << a b } {
                                        ? sg { = r >> a b } { = r ( _ix_lshr a b ) }
                                    }
                                } {
                                    = cmp T
                                    : b lt ? sg < a b ( _ix_ult a b )
                                    : b gt ? sg > a b ( _ix_ult b a )
                                    ? != 0 ( nurl_str_eq op `eq` ) { = r ? == a b 1 0 } {
                                        ? != 0 ( nurl_str_eq op `ne` ) { = r ? != a b 1 0 } {
                                            ? != 0 ( nurl_str_eq op `lt` ) { = r ? lt 1 0 } {
                                                ? != 0 ( nurl_str_eq op `le` ) { = r ? gt 0 1 } {
                                                    ? != 0 ( nurl_str_eq op `gt` ) { = r ? gt 1 0 } {
                                                        ? != 0 ( nurl_str_eq op `ge` ) { = r ? lt 0 1 } {
                                                            ^ ( _ix_unsup2 st `an operator the interpreter does not run: ` op )
                                                        } } } } } }
                                } } } } } } } }
    = . st rv ( _ix_norm r rw ( _ix_signed rty ) )
    ^ IX_NEXT
}

// The right-hand side of statement `k` from word `j`: its value in st.rv.
@ _ix_rv CoreIR ir CoreFn fn inout ( Vec i ) vals inout IState st i k i j i ob → i {
    : s kind ( _ix_w fn k j )
    ? != 0 ( nurl_str_eq kind `none` ) { = . st rv 0 ^ IX_NEXT } {}
    ? != 0 ( nurl_str_eq kind `use` ) {
        : s uw ( _ix_w fn k + j 1 )
        : i v ?? ( _ix_op fn vals st k ob uw ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
        : String uty ( _ix_opty fn st uw )
        = . st rv ( _ix_give st ( string_data uty ) v )
        ^ IX_NEXT
    } {}
    // (AGORA-1108) a literal: `agg <variant> <n> <op>… <type>`
    ? != 0 ( nurl_str_eq kind `agg` ) {
        : s tag ( _ix_w fn k + j 1 )
        : i n ?? ( _ix_num ( _ix_w fn k + j 2 ) 0 ) { T x → x F _ → -1 }
        ? < n 0 { ^ ( _ix_unsup st `a literal of no count` ) } {}
        // (a slice literal, `{ T*, i64 }`, points at memory the run has no
        // model of)
        : ~ i q + + j 3 n
        ~ < q ( core_nwords fn k ) {
            ? ( string_contains ( string_from ( _ix_w fn k q ) ) `*` ) { ^ ( _ix_unsup st `a literal of a type that holds a pointer (a slice)` ) } {}
            = q + q 1
        }
        : ( Vec i ) items ( vec_new [i] )
        : ( Vec i ) refs ( vec_new [i] )
        // (each item normalised to the type its field or payload declares,
        // as the binary stores it: 257 in a u8 field is 1; d0 is where the
        // literal's items start in the type's ftys ++ vtys, -1 for none)
        : i ti ( core_ty_index ir ( _ix_w fn k + + j 3 n ) )
        : ~ i d0 -1
        ? >= ti 0 {
            : CoreTy dt ( vec_at [CoreTy] . ir tys ti )
            ? != 0 ( nurl_str_eq tag `-` ) { = d0 0 } {
                : ~ i vk 0
                ~ < vk ( vec_len [String] . dt vnames ) {
                    ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . dt vnames vk ) ) tag ) {
                        = d0 + ( vec_at [i] . dt vstart vk ) ( vec_len [String] . dt ftys )
                        = vk ( vec_len [String] . dt vnames )
                    } { = vk + vk 1 }
                }
            }
        } {}
        : ~ i a 0
        ~ < a n {
            : s aw ( _ix_w fn k + + j 3 a )
            : ~ i v ?? ( _ix_op fn vals st k + ob a aw ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
            ? >= d0 0 {
                : CoreTy dt ( vec_at [CoreTy] . ir tys ti )
                : i di + d0 a
                : i nf ( vec_len [String] . dt ftys )
                : i fw ? < di nf ( _ix_width ( string_data ( vec_at [String] . dt ftys di ) ) ) ? < - di nf ( vec_len [String] . dt vtys ) ( _ix_width ( string_data ( vec_at [String] . dt vtys - di nf ) ) ) 0
                : b fs ? < di nf ( _ix_signed ( string_data ( vec_at [String] . dt ftys di ) ) ) ? < - di nf ( vec_len [String] . dt vtys ) ( _ix_signed ( string_data ( vec_at [String] . dt vtys - di nf ) ) ) F
                ? != fw 0 { = v ( _ix_norm v fw fs ) } {}
            } {}
            : String aty ( _ix_opty fn st aw )
            ( vec_push [i] items ( _ix_give st ( string_data aty ) v ) )
            ( vec_push [i] refs ? ( _ix_isref_ty ( string_data aty ) ) 1 0 )
            = a + a 1
        }
        = . st rv ( _ix_new st HK_AGG tag items refs )
        ^ IX_NEXT
    } {}
    // (AGORA-1108) `payload <op> <variant> <i>`: the matched value's
    // payload i, of the variant the arm names
    ? != 0 ( nurl_str_eq kind `payload` ) {
        : i v ?? ( _ix_op fn vals st k ob ( _ix_w fn k + j 1 ) ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
        : i h ( _ix_obj st v )
        ? | < h 0 != ( _ix_kind st v ) HK_AGG { ^ ( _ix_unsup st `a payload of a value that is no aggregate of the run` ) } {}
        ? == 0 ( nurl_str_eq ( string_data ( vec_at [String] . st htag h ) ) ( _ix_w fn k + j 2 ) ) {
            ^ ( _ix_unsup st `a payload of another variant than the value's` )
        } {}
        : i pi ?? ( _ix_num ( _ix_w fn k + j 3 ) 0 ) { T x → x F _ → -1 }
        ? | < pi 0 >= pi ( _ix_nitems st h ) { ^ ( _ix_unsup st `a payload the value does not have` ) } {}
        : i pv ( _ix_item st h pi )
        = . st rv ? ( _ix_isref st h pi ) ( _ix_copy st pv ) pv
        ^ IX_NEXT
    } {}
    ? != 0 ( nurl_str_eq kind `scalar` ) {
        : i n ?? ( _ix_num ( _ix_w fn k + j 1 ) 0 ) { T x → x F _ → -1 }
        ? == 0 ( core_nvwords fn k ) { ^ ( _ix_unsup st `a computation the IR does not name (no values)` ) } {}
        : s op ( core_vword fn k 0 )
        ? & != 0 ( nurl_str_eq op `const` ) != 0 ( nurl_str_eq ( core_vword fn k 1 ) `i8*` ) {
            : String txt ?? ( _ix_unhex ( core_vword fn k 2 ) ) { T x → x F → { ^ ( _ix_unsup st `a text constant that is not x<hex>` ) } }
            = . st rv ( vec_len [String] . st strs )
            ( vec_push [String] . st strs txt )
            ^ IX_NEXT
        } {}
        ? != 0 ( nurl_str_eq op `const` ) {
            : i v ?? ( _ix_num ( core_vword fn k 2 ) 0 ) { T x → x F _ → { ^ ( _ix_unsup st `a constant that is no integer` ) } }
            : s cty ( core_vword fn k 1 )
            ? == 0 ( _ix_width cty ) { ^ ( _ix_unsup2 st `a constant of a type the interpreter does not run: ` cty ) } {}
            = . st rv ( _ix_norm v ( _ix_width cty ) ( _ix_signed cty ) )
            ^ IX_NEXT
        } {}
        ^ ( _ix_compute fn vals st k + j 2 ob n op ( core_vword fn k 1 ) )
    } {}
    // (AGORA-1108) a closure: its body and the values it captures
    ? != 0 ( nurl_str_eq kind `closure` ) {
        : s body ( _ix_w fn k + j 1 )
        : i n ?? ( _ix_num ( _ix_w fn k + j 2 ) 0 ) { T x → x F _ → -1 }
        ? < n 0 { ^ ( _ix_unsup st `a closure of no count` ) } {}
        : ( Vec i ) items ( vec_new [i] )
        : ( Vec i ) refs ( vec_new [i] )
        : ~ i a 0
        ~ < a n {
            : s aw ( _ix_w fn k + + j 3 a )
            : i v ?? ( _ix_op fn vals st k + ob a aw ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
            : String aty ( _ix_opty fn st aw )
            ( vec_push [i] items ( _ix_give st ( string_data aty ) v ) )
            ( vec_push [i] refs ? ( _ix_isref_ty ( string_data aty ) ) 1 0 )
            = a + a 1
        }
        = . st rv ( _ix_new st HK_CLO body items refs )
        ^ IX_NEXT
    } {}
    // (AGORA-1108) a call through a closure: `callind <n> <closure> <op>…`
    ? != 0 ( nurl_str_eq kind `callind` ) {
        : i n ?? ( _ix_num ( _ix_w fn k + j 1 ) 0 ) { T x → x F _ → -1 }
        ? < n 1 { ^ ( _ix_unsup st `a call through no closure` ) } {}
        : i cv ?? ( _ix_op fn vals st k ob ( _ix_w fn k + j 2 ) ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
        : i ch ( _ix_obj st cv )
        ? | < ch 0 != ( _ix_kind st cv ) HK_CLO { ^ ( _ix_unsup st `a call through what is no closure of the run` ) } {}
        : String body ( string_clone ( vec_at [String] . st htag ch ) )
        : i fi ( ll_map_get . st fidx ( string_data body ) )
        ? < fi 0 { ^ ( _ix_unsup2 st `a closure of a body the IR does not have: ` ( string_data body ) ) } {}
        : ( Vec i ) caps ( vec_clone [i] ( vec_at [( Vec i )] . st hitems ch ) )
        : ( Vec i ) args ( vec_new [i] )
        : ~ i a 1
        ~ < a n {
            : i v ?? ( _ix_op fn vals st k + ob a ( _ix_w fn k + + j 2 a ) ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
            ( vec_push [i] args v )
            = a + a 1
        }
        = . st outi ( vec_new [i] )
        = . st outv ( vec_new [i] )
        : i rc ( _ix_invoke ir fi ( string_data body ) args caps st )
        ? != rc IX_NEXT { ^ rc } {}
        : i rv . st rv
        : ~ i q 0
        ~ < q ( vec_len [i] . st outi ) {
            : i wr ( _ix_assign fn vals st ( _ix_w fn k + + + j 2 1 ( vec_at [i] . st outi q ) ) ( vec_at [i] . st outv q ) )
            ? != wr IX_NEXT { ^ wr } {}
            = q + q 1
        }
        = . st rv rv
        ^ IX_NEXT
    } {}
    ? != 0 ( nurl_str_eq kind `call` ) {
        : s callee ( _ix_w fn k + j 1 )
        : i n ?? ( _ix_num ( _ix_w fn k + j 2 ) 0 ) { T x → x F _ → -1 }
        : ( Vec i ) args ( vec_new [i] )
        : ( Vec String ) atys ( vec_new [String] )
        : ~ i a 0
        ~ < a n {
            : s aw ( _ix_w fn k + + j 3 a )
            : i v ?? ( _ix_op fn vals st k + ob a aw ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
            ( vec_push [i] args v )
            ( vec_push [String] atys ( _ix_opty fn st aw ) )
            = a + a 1
        }
        : i rc ( _ix_call ir callee args atys st )
        ? != rc IX_NEXT { ^ rc } {}
        // an `inout` argument gets the parameter's last value back: the
        // borrow rules let nothing else reach it during the call
        : i rv . st rv
        : ~ i q 0
        ~ < q ( vec_len [i] . st outi ) {
            : i pa ( vec_at [i] . st outi q )
            : i wr ( _ix_assign fn vals st ( _ix_w fn k + + j 3 pa ) ( vec_at [i] . st outv q ) )
            ? != wr IX_NEXT { ^ wr } {}
            = q + q 1
        }
        = . st rv rv
        ^ IX_NEXT
    } {}
    ^ ( _ix_unsup2 st `a right-hand side the interpreter does not run: ` kind )
}

// (AGORA-1108) Store `v` in place `w`: a whole variable, or an aggregate's
// field the place's path reaches, normalised to its type.
@ _ix_assign CoreFn fn inout ( Vec i ) vals inout IState st s w i v → i {
    : IPlace pl ?? ( _ix_resolve fn vals st w ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
    ? < . pl h 0 { ( _ix_store fn vals . pl p v ) ^ IX_NEXT } {}
    : i wd ( _ix_width ( string_data . pl ty ) )
    ( _ix_set_item st . pl h . pl k ? == wd 0 v ( _ix_norm v wd ( _ix_signed ( string_data . pl ty ) ) ) )
    ^ IX_NEXT
}

// Is place `w` (`vN`, `vN/field…`) an owner's: a field, or a variable
// that is no temporary?
@ _ix_owner_place CoreFn fn s w → b {
    ? ( string_contains ( string_from w ) `/` ) { ^ T } {}
    : i id ?? ( _ix_num w 1 ) { T x → x F _ → -1 }
    : i p ( core_var_pos fn id )
    ? < p 0 { ^ F } {}
    ^ != . ( vec_at [CoreVar] . fn vars ( vec_at [i] . fn vrec p ) ) kind 2
}

// Store `v` in variable position `p`, normalised to its type.
@ _ix_store CoreFn fn inout ( Vec i ) vals i p i v → v {
    : s ty ( string_data . ( vec_at [CoreVar] . fn vars ( vec_at [i] . fn vrec p ) ) ty )
    : i w ( _ix_width ty )
    ( vec_put [i] vals * p 2 ? == w 0 v ( _ix_norm v w ( _ix_signed ty ) ) )
    ( vec_put [i] vals + * p 2 1 1 )
}

// Statements [a, z) of `fn`.
@ _ix_range CoreIR ir CoreFn fn IBlocks bl inout ( Vec i ) vals inout IState st i a i z → i {
    : ~ i k a
    ~ < k z {
        ? ( _ix_tick st ) { ^ IX_UNSUP } {}
        : s w ( _ix_w fn k 0 )
        ? | | | != 0 ( nurl_str_eq w `line` ) != 0 ( nurl_str_eq w `drop` ) != 0 ( nurl_str_eq w `nop` ) == 0 ( nurl_str_len w ) {
            = k + k 1
        } {
            ? != 0 ( nurl_str_eq w `scope` ) {
                : i e ( vec_at [i] . bl endof k )
                ? < e 0 { ^ ( _ix_unsup st `a scope with no end` ) } {}
                : i r ( _ix_range ir fn bl vals st + k 1 e )
                ? != r IX_NEXT { ^ r } {}
                = k + e 1
            } {
                ? != 0 ( nurl_str_eq w `let` ) {
                    : i id ?? ( _ix_num ( _ix_w fn k 1 ) 0 ) { T x → x F _ → -1 }
                    : i p ( core_var_pos fn id )
                    ? < p 0 { ^ ( _ix_unsup st `a let of no variable` ) } {}
                    // (`let t none` declares a join's temporary: no value yet)
                    ? ! ( _ix_is fn k 2 `none` ) {
                        : i r ( _ix_rv ir fn vals st k 2 0 )
                        ? != r IX_NEXT { ^ r } {}
                        ( _ix_store fn vals p . st rv )
                    } {}
                    = k + k 1
                } {
                    ? != 0 ( nurl_str_eq w `assign` ) {
                        : i r ( _ix_rv ir fn vals st k 2 1 )
                        ? != r IX_NEXT { ^ r } {}
                        // (an assignment into an owner - a binding, a parameter,
                        // a field - of a Vec or a String the source only lent
                        // copies it, #697, and one handed over the source does
                        // not read again: a clone reads the same either way. A
                        // join's temporary takes its arm's value as it is)
                        : s aw ( _ix_w fn k 1 )
                        : ~ i av . st rv
                        : String atys ( _ix_opty fn st aw )
                        ? & ( _ix_isref_ty ( string_data atys ) ) ( _ix_owner_place fn aw ) { = av ( _ix_clone st av ) } {}
                        : i ar ( _ix_assign fn vals st aw av )
                        ? != ar IX_NEXT { ^ ar } {}
                        = k + k 1
                    } {
                        ? != 0 ( nurl_str_eq w `eval` ) {
                            // (a computation whose value is not taken and that the IR does
                            // not name reads its operands in place: an aggregate read where
                            // a call reads it, core_arg_read; it changes nothing)
                            ? & ( _ix_is fn k 1 `scalar` ) == 0 ( core_nvwords fn k ) { = k + k 1 } {
                                : i r ( _ix_rv ir fn vals st k 1 0 )
                                ? != r IX_NEXT { ^ r } {}
                                = k + k 1
                            }
                        } {
                            ? != 0 ( nurl_str_eq w `if` ) {
                                : i c ?? ( _ix_op fn vals st k 0 ( _ix_w fn k 1 ) ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
                                : i e ( vec_at [i] . bl endof k )
                                : i m ( vec_at [i] . bl midof k )
                                ? < e 0 { ^ ( _ix_unsup st `an if with no end` ) } {}
                                : i ez ? < m 0 e m
                                : i r ? != c 0 ( _ix_range ir fn bl vals st + k 1 ez ) ? < m 0 IX_NEXT ( _ix_range ir fn bl vals st + m 1 e )
                                ? != r IX_NEXT { ^ r } {}
                                = k + e 1
                            } {
                                ? != 0 ( nurl_str_eq w `loop` ) {
                                    : i e ( vec_at [i] . bl endof k )
                                    : i m ( vec_at [i] . bl midof k )
                                    ? | < e 0 < m 0 { ^ ( _ix_unsup st `a loop with no loopcond or end` ) } {}
                                    : ~ b go T
                                    ~ go {
                                        // (each round counts, an empty one too)
                                        ? ( _ix_tick st ) { ^ IX_UNSUP } {}
                                        : i rc ( _ix_range ir fn bl vals st + k 1 m )
                                        ? != rc IX_NEXT { ^ rc } {}
                                        : i c ?? ( _ix_op fn vals st m 0 ( _ix_w fn m 1 ) ) { T x → x F ex → { ^ ( _ix_unsup st ( string_data ex ) ) } }
                                        ? == c 0 { = go F } {
                                            : i r ( _ix_range ir fn bl vals st + m 1 e )
                                            ? == r IX_BREAK { = go F } {
                                                ? & != r IX_NEXT != r IX_CONTINUE { ^ r } {}
                                            }
                                        }
                                    }
                                    = k + e 1
                                } {
                                    ? != 0 ( nurl_str_eq w `match` ) {
                                        : i r ( _ix_match ir fn bl vals st k )
                                        ? != r IX_NEXT { ^ r } {}
                                        = k + ( vec_at [i] . bl endof k ) 1
                                    } {
                                        ? != 0 ( nurl_str_eq w `foreach` ) {
                                            : i r ( _ix_foreach ir fn bl vals st k )
                                            ? != r IX_NEXT { ^ r } {}
                                            = k + ( vec_at [i] . bl endof k ) 1
                                        } {
                                            ? != 0 ( nurl_str_eq w `ret` ) {
                                                : s o ( _ix_w fn k 1 )
                                                ? != 0 ( nurl_str_eq o `-` ) { = . st rv 0 ^ IX_RET } {}
                                                : i v ?? ( _ix_op fn vals st k 0 o ) { T x → x F ex → { ^ ( _ix_unsup st ( string_data ex ) ) } }
                                                = . st rv v
                                                ^ IX_RET
                                            } {
                                                ? != 0 ( nurl_str_eq w `break` ) { ^ IX_BREAK } {
                                                    ? != 0 ( nurl_str_eq w `continue` ) { ^ IX_CONTINUE } {
                                                        ^ ( _ix_unsup2 st `a statement the interpreter does not run: ` w )
                                                    } } } } } } } } } } } }
    }
    ^ IX_NEXT
}

// (AGORA-1108) `match <op>` at statement `k`: the first arm whose pattern
// the value has - an aggregate's variant, a number, `T` / `F` of a `b`,
// `_` any - runs, to the next arm. A value no arm takes is not run.
@ _ix_match CoreIR ir CoreFn fn IBlocks bl inout ( Vec i ) vals inout IState st i k → i {
    : i e ( vec_at [i] . bl endof k )
    ? < e 0 { ^ ( _ix_unsup st `a match with no end` ) } {}
    : s ow ( _ix_w fn k 1 )
    : i v ?? ( _ix_op fn vals st k 0 ow ) { T x → x F ex → { ^ ( _ix_unsup st ( string_data ex ) ) } }
    : String oty ( _ix_opty fn st ow )
    : b isagg ( _ix_isref_ty ( string_data oty ) )
    ? & isagg != ( _ix_kind st v ) HK_AGG { ^ ( _ix_unsup st `a match of a value that is no aggregate of the run` ) } {}
    : ~ i a ( vec_at [i] . bl armnx k )
    ~ & >= a 0 < a e {
        : i nx ( vec_at [i] . bl armnx a )
        ? < nx 0 { ^ ( _ix_unsup st `an arm with no end` ) } {}
        // (an or-pattern's variants each a word; `?` or `=` after them: the
        // arm is taken only where a guard or a literal payload holds, which
        // this interpreter does not run)
        : i nw ( core_nwords fn a )
        : ~ b hit F
        : ~ b cond F
        : ~ i j 1
        ~ < j nw {
            : s pat ( _ix_w fn a j )
            ? | != 0 ( nurl_str_eq pat `?` ) != 0 ( nurl_str_eq pat `=` ) { = cond T } {
                ? != 0 ( nurl_str_eq pat `_` ) { = hit T } {
                    ? isagg {
                        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . st htag ( _ix_obj st v ) ) ) pat ) { = hit T } {}
                    } {
                        ? != 0 ( nurl_str_eq pat `T` ) { ? != v 0 { = hit T } {} } {
                            ? != 0 ( nurl_str_eq pat `F` ) { ? == v 0 { = hit T } {} } {
                                : ~ i pn ?? ( _ix_num pat 0 ) { T x → x F _ → { ^ ( _ix_unsup2 st `an arm pattern the interpreter does not run: ` pat ) } }
                                // (compared at the scrutinee's width, as the
                                // binary does: 255 is an i8's -1)
                                : i ptw ( _ix_width ( string_data oty ) )
                                ? != ptw 0 { = pn ( _ix_norm pn ptw ( _ix_signed ( string_data oty ) ) ) } {}
                                ? == pn v { = hit T } {}
                            }
                        }
                    }
                }
            }
            = j + j 1
        }
        ? & hit cond { ^ ( _ix_unsup st `an arm taken on a literal payload or a guard, which the interpreter does not run` ) } {}
        ? hit { ^ ( _ix_range ir fn bl vals st + a 1 nx ) } {}
        = a nx
    }
    ^ ( _ix_unsup st `a value no arm of the match takes` )
}

// (AGORA-1108) `foreach <v> <op>` at statement `k`, over a Vec: each
// element in order bound to v, the body run for it.
@ _ix_foreach CoreIR ir CoreFn fn IBlocks bl inout ( Vec i ) vals inout IState st i k → i {
    : i e ( vec_at [i] . bl endof k )
    ? < e 0 { ^ ( _ix_unsup st `a foreach with no end` ) } {}
    : i id ?? ( _ix_num ( _ix_w fn k 1 ) 0 ) { T x → x F _ → -1 }
    : i p ( core_var_pos fn id )
    ? < p 0 { ^ ( _ix_unsup st `a foreach of no variable` ) } {}
    : i v ?? ( _ix_op fn vals st k 0 ( _ix_w fn k 2 ) ) { T x → x F ex → { ^ ( _ix_unsup st ( string_data ex ) ) } }
    ? != ( _ix_kind st v ) HK_VEC { ^ ( _ix_unsup st `a foreach over what is no Vec of the run` ) } {}
    : i h ( _ix_obj st v )
    : ~ i q 0
    ~ < q ( _ix_nitems st h ) {
        ? ( _ix_tick st ) { ^ IX_UNSUP } {}
        : i ev ( _ix_item st h q )
        ( _ix_store fn vals p ? ( _ix_isref st h q ) ( _ix_copy st ev ) ev )
        : i r ( _ix_range ir fn bl vals st + k 1 e )
        ? == r IX_BREAK { ^ IX_NEXT } {}
        ? & != r IX_NEXT != r IX_CONTINUE { ^ r } {}
        = q + q 1
    }
    ^ IX_NEXT
}

// The bytes of raw text `si` up to its first NUL (a C string's), or none
// when `si` is no text of the run.
@ _ix_cstr IState st i si → ?String {
    ? | < si 0 >= si ( vec_len [String] . st strs ) { ^ @ ?String { F } } {}
    : String t ( vec_at [String] . st strs si )
    : i n ( string_len t )
    : ~ i z 0
    ~ & < z n != 0 ( string_get t z ) { = z + z 1 }
    ? == z n { ^ @ ?String { T ( string_clone t ) } } {}
    ^ @ ?String { T ( string_substr t 0 z ) }
}

// A new raw text of the run.
@ _ix_text inout IState st String t → i {
    : i id ( vec_len [String] . st strs )
    = . st hsize + . st hsize ( string_len t )
    ( vec_push [String] . st strs t )
    ^ id
}

// (AGORA-1108) The library calls run at their API (formal/B/Summaries.lean's
// rows): which one function `f` of the IR is, 0 for none. Only the
// standard library's own functions are: a program's function of the same
// name runs its body.
: i API_VEC_NEW 1
: i API_VEC_WITH_CAP 2
: i API_VEC_LEN 3
: i API_VEC_IS_EMPTY 4
: i API_VEC_AT 5
: i API_VEC_GET 6
: i API_VEC_PUSH 7
: i API_VEC_POP 8
: i API_VEC_FREE 9
: i API_VEC_CLEAR 10
: i API_VEC_SET 11
: i API_VEC_PUT 12
: i API_STR_NEW 20
: i API_STR_WITH_CAP 21
: i API_STR_FROM 22
: i API_STR_PUSH_STR 23
: i API_STR_LEN 24
: i API_STR_DATA 25
: i API_STR_FREE 26
: i API_STR_CLONE 27
: i API_STR_EQ 28
: i API_STR_PUSH_CHAR 29
: i API_STR_PUSH_INT 30
: i API_RAW_CAT 40
: i API_RAW_EQ 41
: i API_RAW_CMP 42

@ _ix_api CoreFn f → i {
    : s fl ( string_data . f file )
    : s t ? > ( string_len . f template ) 0 ( string_data . f template ) ( string_data . f name )
    ? != 0 ( nurl_str_eq fl `stdlib/core/vec.nu` ) {
        ? != 0 ( nurl_str_eq t `vec_new` ) { ^ API_VEC_NEW } {}
        ? != 0 ( nurl_str_eq t `vec_with_cap` ) { ^ API_VEC_WITH_CAP } {}
        ? != 0 ( nurl_str_eq t `vec_len` ) { ^ API_VEC_LEN } {}
        ? != 0 ( nurl_str_eq t `vec_is_empty` ) { ^ API_VEC_IS_EMPTY } {}
        ? | != 0 ( nurl_str_eq t `vec_at` ) != 0 ( nurl_str_eq t `vec_at_loc` ) { ^ API_VEC_AT } {}
        ? != 0 ( nurl_str_eq t `vec_get` ) { ^ API_VEC_GET } {}
        ? != 0 ( nurl_str_eq t `vec_push` ) { ^ API_VEC_PUSH } {}
        ? != 0 ( nurl_str_eq t `vec_pop` ) { ^ API_VEC_POP } {}
        ? != 0 ( nurl_str_eq t `vec_free` ) { ^ API_VEC_FREE } {}
        ? != 0 ( nurl_str_eq t `vec_clear` ) { ^ API_VEC_CLEAR } {}
        ? != 0 ( nurl_str_eq t `vec_set` ) { ^ API_VEC_SET } {}
        ? | != 0 ( nurl_str_eq t `vec_put` ) != 0 ( nurl_str_eq t `vec_put_loc` ) { ^ API_VEC_PUT } {}
        ^ 0
    } {}
    ? != 0 ( nurl_str_eq fl `stdlib/core/string.nu` ) {
        ? != 0 ( nurl_str_eq t `string_new` ) { ^ API_STR_NEW } {}
        ? != 0 ( nurl_str_eq t `string_with_cap` ) { ^ API_STR_WITH_CAP } {}
        ? != 0 ( nurl_str_eq t `string_from` ) { ^ API_STR_FROM } {}
        ? != 0 ( nurl_str_eq t `string_push_str` ) { ^ API_STR_PUSH_STR } {}
        ? != 0 ( nurl_str_eq t `string_len` ) { ^ API_STR_LEN } {}
        ? != 0 ( nurl_str_eq t `string_data` ) { ^ API_STR_DATA } {}
        ? != 0 ( nurl_str_eq t `string_free` ) { ^ API_STR_FREE } {}
        ? != 0 ( nurl_str_eq t `string_clone` ) { ^ API_STR_CLONE } {}
        ? != 0 ( nurl_str_eq t `string_eq` ) { ^ API_STR_EQ } {}
        ? != 0 ( nurl_str_eq t `string_push_char` ) { ^ API_STR_PUSH_CHAR } {}
        ? != 0 ( nurl_str_eq t `string_push_int` ) { ^ API_STR_PUSH_INT } {}
        ? | | != 0 ( nurl_str_eq t `nurl_str_cat` ) != 0 ( nurl_str_eq t `nurl_str_cat3` ) != 0 ( nurl_str_eq t `nurl_str_cat4` ) { ^ API_RAW_CAT } {}
        ? != 0 ( nurl_str_eq t `nurl_str_eq` ) { ^ API_RAW_EQ } {}
        ? != 0 ( nurl_str_eq t `nurl_str_cmp` ) { ^ API_RAW_CMP } {}
        ^ 0
    } {}
    ^ 0
}

// The heap index of argument `a` of a library call when it is a value of
// kind `kind`, else -1.
@ _ix_arg_obj IState st ( Vec i ) args i a i kind → i {
    ? >= a ( vec_len [i] args ) { ^ -1 } {}
    : i v ( vec_at [i] args a )
    ? != ( _ix_kind st v ) kind { ^ -1 } {}
    ^ ( _ix_obj st v )
}

// An option of the run: `T x` (x a value of the heap when `isref`) or `F`.
@ _ix_some inout IState st i x b isref → i {
    : ( Vec i ) its ( vec_new [i] )
    : ( Vec i ) rs ( vec_new [i] )
    ( vec_push [i] its x )
    ( vec_push [i] rs ? isref 1 0 )
    ^ ( _ix_new st HK_AGG `T` its rs )
}

@ _ix_nonev inout IState st → i {
    : ( Vec i ) none ( vec_new [i] )
    ^ ( _ix_new st HK_AGG `F` none none )
}

// Library call `api` (`_ix_api`) of `callee` on `args` (of types `atys`):
// what its row in formal/B/Summaries.lean says it does, on the heap's Vec
// or String. Its value in st.rv.
@ _ix_api_call inout IState st i api s callee ( Vec i ) args ( Vec String ) atys → i {
    : i na ( vec_len [i] args )
    ? | == api API_VEC_NEW == api API_STR_NEW {
        : ( Vec i ) none ( vec_new [i] )
        = . st rv ? == api API_VEC_NEW ( _ix_new st HK_VEC `-` none none ) ( _ix_new_str st ( string_new ) )
        ^ IX_NEXT
    } {}
    ? | == api API_VEC_WITH_CAP == api API_STR_WITH_CAP {
        // (a capacity is no content; one the runtime could not allocate
        // panics there, which the interpreter does not model)
        ? | != na 1 > ( vec_at [i] args 0 ) 4294967296 { ^ ( _ix_unsup2 st `a capacity the interpreter does not model, of ` callee ) } {}
        : ( Vec i ) none ( vec_new [i] )
        = . st rv ? == api API_VEC_WITH_CAP ( _ix_new st HK_VEC `-` none none ) ( _ix_new_str st ( string_new ) )
        ^ IX_NEXT
    } {}
    ? == api API_STR_FROM {
        ? != na 1 { ^ ( _ix_unsup2 st `a library call of another arity than its model's: ` callee ) } {}
        : String t ?? ( _ix_cstr st ( vec_at [i] args 0 ) ) { T x → x F → { ^ ( _ix_unsup2 st `a text the interpreter did not make, given to ` callee ) } }
        = . st rv ( _ix_new_str st t )
        ^ IX_NEXT
    } {}
    // raw texts compared: equal (1 or 0), or ordered (-1, 0 or 1) by the
    // first byte that differs, as unsigned, the shorter first. These use
    // only the sign of strcmp, which C fixes; strcmp's own value is the
    // linked libc's, and a call of it on texts that differ is refused
    ? | == api API_RAW_EQ == api API_RAW_CMP {
        ? != na 2 { ^ ( _ix_unsup2 st `a library call of another arity than its model's: ` callee ) } {}
        : String a ?? ( _ix_cstr st ( vec_at [i] args 0 ) ) { T x → x F → { ^ ( _ix_unsup2 st `a text the interpreter did not make, given to ` callee ) } }
        : String b ?? ( _ix_cstr st ( vec_at [i] args 1 ) ) { T x → x F → { ^ ( _ix_unsup2 st `a text the interpreter did not make, given to ` callee ) } }
        : i la ( string_len a )
        : i lb ( string_len b )
        : ~ i q 0
        : ~ i c 0
        ~ & == c 0 & < q la < q lb {
            : i x ( string_get a q )
            : i y ( string_get b q )
            ? < x y { = c -1 } { ? > x y { = c 1 } {} }
            = q + q 1
        }
        ? == c 0 { = c ? < la lb -1 ? > la lb 1 0 } {}
        = . st rv ? == api API_RAW_EQ ? == c 0 1 0 c
        ^ IX_NEXT
    } {}
    // raw texts joined: a new text of the bytes of each, up to its NUL
    ? == api API_RAW_CAT {
        : ( Vec String ) ps ( vec_new [String] )
        : ~ i tot 0
        : ~ i a 0
        ~ < a na {
            : String p ?? ( _ix_cstr st ( vec_at [i] args a ) ) { T x → x F → { ^ ( _ix_unsup2 st `a text the interpreter did not make, given to ` callee ) } }
            = tot + tot ( string_len p )
            ( vec_push [String] ps p )
            = a + a 1
        }
        // (a join that would take the run past its heap bound is refused
        // before it is made)
        ? > + . st hsize tot IX_HEAP_MAX { ^ ( _ix_unsup st `a run that holds more than the interpreter's heap bound` ) } {}
        : String t ( string_new )
        = a 0
        ~ < a na {
            ( string_push_str t ( string_data ( vec_at [String] ps a ) ) )
            = a + a 1
        }
        = . st rv ( _ix_text st t )
        ^ IX_NEXT
    } {}
    // the rest take a Vec or a String first
    : b isv & >= api API_VEC_NEW < api API_STR_NEW
    : i h ( _ix_arg_obj st args 0 ? isv HK_VEC HK_STR )
    ? < h 0 { ^ ( _ix_unsup2 st `a library call on what is no Vec or String of the run: ` callee ) } {}
    : i n ( _ix_nitems st h )
    ? | == api API_VEC_FREE == api API_STR_FREE { = . st rv 0 ^ IX_NEXT } {}
    ? == api API_VEC_LEN { = . st rv n ^ IX_NEXT } {}
    ? == api API_VEC_IS_EMPTY { = . st rv ? == n 0 1 0 ^ IX_NEXT } {}
    ? | | | == api API_VEC_AT == api API_VEC_GET == api API_VEC_SET == api API_VEC_PUT {
        ? < na 2 { ^ ( _ix_unsup2 st `a library call of another arity than its model's: ` callee ) } {}
        : i idx ( vec_at [i] args 1 )
        : b inb & >= idx 0 < idx n
        ? == api API_VEC_GET {
            // (an item held by value is a copy of its own: only one held
            // by reference is copied, a number is never taken for a handle)
            ? ! inb { = . st rv ( _ix_nonev st ) ^ IX_NEXT } {}
            : i gv ( _ix_item st h idx )
            : b grf ( _ix_isref st h idx )
            = . st rv ( _ix_some st ? grf ( _ix_copy st gv ) gv grf )
            ^ IX_NEXT
        } {}
        ? == api API_VEC_AT {
            ? ! inb { ^ ( _ix_panic st `index out of bounds` ) } {}
            : i ev ( _ix_item st h idx )
            = . st rv ? ( _ix_isref st h idx ) ( _ix_copy st ev ) ev
            ^ IX_NEXT
        } {}
        // vec_set (a `b`: false past the end) and vec_put (a panic there)
        ? < na 3 { ^ ( _ix_unsup2 st `a library call of another arity than its model's: ` callee ) } {}
        ? ! inb {
            ? == api API_VEC_PUT { ^ ( _ix_panic st `index out of bounds` ) } {}
            = . st rv 0
            ^ IX_NEXT
        } {}
        : String ety ( string_clone ( vec_at [String] atys 2 ) )
        ( _ix_set_item st h idx ( _ix_keep st ( string_data ety ) ( vec_at [i] args 2 ) ) )
        = . st rv ? == api API_VEC_SET 1 0
        ^ IX_NEXT
    } {}
    ? == api API_VEC_PUSH {
        ? != na 2 { ^ ( _ix_unsup2 st `a library call of another arity than its model's: ` callee ) } {}
        : String ety ( string_clone ( vec_at [String] atys 1 ) )
        : i x ( _ix_keep st ( string_data ety ) ( vec_at [i] args 1 ) )
        : i rf ? ( _ix_isref_ty ( string_data ety ) ) 1 0
        : b _u ( vec_update [( Vec i )] . st hitems h \ inout ( Vec i ) xs → v { ( vec_push [i] xs x ) } )
        : b _r ( vec_update [( Vec i )] . st hrefs h \ inout ( Vec i ) xs → v { ( vec_push [i] xs rf ) } )
        = . st hsize + . st hsize 1
        = . st rv 0
        ^ IX_NEXT
    } {}
    ? == api API_VEC_POP {
        ? == n 0 { = . st rv ( _ix_nonev st ) ^ IX_NEXT } {}
        : i ev ( _ix_item st h - n 1 )
        : b rf ( _ix_isref st h - n 1 )
        : b _u ( vec_update [( Vec i )] . st hitems h \ inout ( Vec i ) xs → v { : ?i _p ( vec_pop [i] xs ) } )
        : b _r ( vec_update [( Vec i )] . st hrefs h \ inout ( Vec i ) xs → v { : ?i _p ( vec_pop [i] xs ) } )
        = . st rv ( _ix_some st ev rf )
        ^ IX_NEXT
    } {}
    ? == api API_VEC_CLEAR {
        ( vec_put [( Vec i )] . st hitems h ( vec_new [i] ) )
        ( vec_put [( Vec i )] . st hrefs h ( vec_new [i] ) )
        = . st rv 0
        ^ IX_NEXT
    } {}
    // a String's (its bytes read in place: copied only where a model
    // makes a new text or String of them)
    ? == api API_STR_LEN { = . st rv ( string_len ( vec_at [String] . st hbytes h ) ) ^ IX_NEXT } {}
    ? == api API_STR_DATA {
        : String b ( string_clone ( vec_at [String] . st hbytes h ) )
        = . st rv ( _ix_text st b )
        ^ IX_NEXT
    } {}
    ? == api API_STR_CLONE {
        : String b ( string_clone ( vec_at [String] . st hbytes h ) )
        = . st rv ( _ix_new_str st b )
        ^ IX_NEXT
    } {}
    ? == api API_STR_EQ {
        : i h2 ( _ix_arg_obj st args 1 HK_STR )
        ? < h2 0 { ^ ( _ix_unsup2 st `a library call on what is no String of the run: ` callee ) } {}
        = . st rv ? ( string_eq ( vec_at [String] . st hbytes h ) ( vec_at [String] . st hbytes h2 ) ) 1 0
        ^ IX_NEXT
    } {}
    ? == api API_STR_PUSH_STR {
        ? != na 2 { ^ ( _ix_unsup2 st `a library call of another arity than its model's: ` callee ) } {}
        : String t ?? ( _ix_cstr st ( vec_at [i] args 1 ) ) { T x → x F → { ^ ( _ix_unsup2 st `a text the interpreter did not make, given to ` callee ) } }
        : b _u ( vec_update [String] . st hbytes h \ inout String x → v { ( string_push_str x ( string_data t ) ) } )
        = . st hsize + . st hsize ( string_len t )
        = . st rv 0
        ^ IX_NEXT
    } {}
    ? == api API_STR_PUSH_CHAR {
        ? != na 2 { ^ ( _ix_unsup2 st `a library call of another arity than its model's: ` callee ) } {}
        : i c & ( vec_at [i] args 1 ) 255
        : b _u ( vec_update [String] . st hbytes h \ inout String x → v { ( string_push_char x c ) } )
        = . st hsize + . st hsize 1
        = . st rv 0
        ^ IX_NEXT
    } {}
    // (writes the digits into the String's own buffer, so its body is raw)
    ? == api API_STR_PUSH_INT {
        ? != na 2 { ^ ( _ix_unsup2 st `a library call of another arity than its model's: ` callee ) } {}
        : String text ( string_new )
        ( string_push_int text ( vec_at [i] args 1 ) )
        : b _u ( vec_update [String] . st hbytes h \ inout String x → v { ( string_append x text ) } )
        = . st hsize + . st hsize ( string_len text )
        = . st rv 0
        ^ IX_NEXT
    } {}
    ^ ( _ix_unsup2 st `a library call the interpreter has no model of: ` callee )
}

// A call of `callee` on `args`: a function of the IR, or a runtime
// printer of numbers. Its value in st.rv.
@ _ix_call CoreIR ir s callee ( Vec i ) args ( Vec String ) atys inout IState st → i {
    // (a function the IR defines is its body, under whatever name: the
    // runtime's own, modelled here, have none in the IR — `rn` arguments)
    : i fi ( ll_map_get . st fidx callee )
    : i rn ? < fi 0 ( vec_len [i] args ) -1
    // (this call's `inout` values only: a printer has none, and an earlier
    // call's are no one's now)
    = . st outi ( vec_new [i] )
    = . st outv ( vec_new [i] )
    ? & == rn 1 | | != 0 ( nurl_str_eq callee `nurl_print` ) != 0 ( nurl_str_eq callee `nurl_println` ) != 0 ( nurl_str_eq callee `puts` ) {
        : i si ( vec_at [i] args 0 )
        ? | < si 0 >= si ( vec_len [String] . st strs ) { ^ ( _ix_unsup2 st `a text the interpreter did not make, printed by ` callee ) } {}
        ( string_push_str . st out ( string_data ( vec_at [String] . st strs si ) ) )
        ? == 0 ( nurl_str_eq callee `nurl_print` ) { ( string_push_str . st out `\n` ) } {}
        = . st rv 0
        ^ IX_NEXT
    } {}
    ? & == rn 1 | != 0 ( nurl_str_eq callee `nurl_print_int` ) != 0 ( nurl_str_eq callee `nurl_println_int` ) {
        ( string_push_int . st out ( vec_at [i] args 0 ) )
        ? != 0 ( nurl_str_eq callee `nurl_println_int` ) { ( string_push_str . st out `\n` ) } {}
        = . st rv 0
        ^ IX_NEXT
    } {}
    // (AGORA-1108) the runtime's raw-text functions, by what C says they do
    ? & == rn 1 != 0 ( nurl_str_eq callee `nurl_str_int` ) {
        : String t ( string_new )
        ( string_push_int t ( vec_at [i] args 0 ) )
        = . st rv ( _ix_text st t )
        ^ IX_NEXT
    } {}
    ? & == rn 1 != 0 ( nurl_str_eq callee `strlen` ) {
        : String t ?? ( _ix_cstr st ( vec_at [i] args 0 ) ) { T x → x F → { ^ ( _ix_unsup2 st `a text the interpreter did not make, given to ` callee ) } }
        = . st rv ( string_len t )
        ^ IX_NEXT
    } {}
    ? & == rn 2 != 0 ( nurl_str_eq callee `strcmp` ) {
        : String a ?? ( _ix_cstr st ( vec_at [i] args 0 ) ) { T x → x F → { ^ ( _ix_unsup2 st `a text the interpreter did not make, given to ` callee ) } }
        : String b ?? ( _ix_cstr st ( vec_at [i] args 1 ) ) { T x → x F → { ^ ( _ix_unsup2 st `a text the interpreter did not make, given to ` callee ) } }
        // (0 for equal texts; for texts that differ C fixes only the
        // sign, and the value is the linked libc's: refused, not guessed)
        ? == 0 ( nurl_str_eq ( string_data a ) ( string_data b ) ) { ^ ( _ix_unsup st `a strcmp of texts that differ (C fixes only the sign of its value)` ) } {}
        = . st rv 0
        ^ IX_NEXT
    } {}
    ? < fi 0 { ^ ( _ix_unsup2 st `a call of a function the interpreter has no model of: ` callee ) } {}
    // (AGORA-1108) a library call run at its API
    : i api ( vec_at [i] . st fapi fi )
    ? != api 0 { ^ ( _ix_api_call st api callee args atys ) } {}
    : ( Vec i ) nocaps ( vec_new [i] )
    ^ ( _ix_invoke ir fi callee args nocaps st )
}

// Run function `fi` of the IR (`callee`) on `args`, a closure body with
// the values it captured, `caps`, in its captures (variables of kind 3, in
// the order of their `v` lines). Its value in st.rv; its `inout`
// parameters' last values in st.outi / st.outv.
@ _ix_invoke CoreIR ir i fi s callee ( Vec i ) args ( Vec i ) caps inout IState st → i {
    : i na ( vec_len [i] args )
    : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
    ? != na . fn np { ^ ( _ix_unsup2 st `a call with another number of arguments than parameters: ` callee ) } {}
    ? > . st depth 300 { ^ ( _ix_unsup st `a call deeper than the interpreter's bound` ) } {}
    ? == 0 ( vec_at [i] . st fchk fi ) {
        : i tc ( _ix_check_types fn st )
        ? != tc IX_NEXT { ^ tc } {}
        ( vec_put [i] . st fchk fi 1 )
    } {}
    = . st depth + . st depth 1
    : IBlocks bl ( _ix_blocks fn )
    : ~ i k 0
    : ~ ( Vec i ) vals ( vec_new [i] )
    = k 0
    ~ < k ( vec_len [i] . fn vids ) { ( vec_push [i] vals 0 ) ( vec_push [i] vals 0 ) = k + k 1 }
    // parameters: the variables of kind 0, in the order of their `v` lines;
    // captures: those of kind 3 (one the closure changes, taken by
    // pointer, is not run)
    : ~ i pa 0
    : ~ i ca 0
    = k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? == . cv kind 3 {
            ? | != 0 & . cv flags 8 >= ca ( vec_len [i] caps ) { = . st depth - . st depth 1 ^ ( _ix_unsup2 st `a capture the interpreter does not run, of ` callee ) } {}
            ( _ix_store fn vals ( core_var_pos fn . cv id ) ( _ix_give st ( string_data . cv ty ) ( vec_at [i] caps ca ) ) )
            = ca + ca 1
        } {}
        ? & == . cv kind 0 < pa na {
            // (a parameter taken by value gets its own copy of an aggregate;
            // an `inout` one is the caller's)
            : i av ( vec_at [i] args pa )
            ( _ix_store fn vals ( core_var_pos fn . cv id ) ? != 0 & . cv flags 2 av ( _ix_give st ( string_data . cv ty ) av ) )
            = pa + pa 1
        } {}
        = k + k 1
    }
    ? != ca ( vec_len [i] caps ) { = . st depth - . st depth 1 ^ ( _ix_unsup2 st `a closure with other captures than its body's, of ` callee ) } {}
    : i r ( _ix_range ir fn bl vals st 0 ( _ix_nst fn ) )
    = . st depth - . st depth 1
    = . st outi ( vec_new [i] )
    = . st outv ( vec_new [i] )
    = pa 0
    = k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? == . cv kind 0 {
            ? != 0 & . cv flags 2 {
                ( vec_push [i] . st outi pa )
                ( vec_push [i] . st outv ( vec_at [i] vals * ( core_var_pos fn . cv id ) 2 ) )
            } {}
            = pa + pa 1
        } {}
        = k + k 1
    }
    // (a closure's caller owns its result, h217: what the body only lent -
    // a capture, a field of one, a call that lent - comes back a clone, and
    // what it owned leaves whole, which a clone of it reads the same as: no
    // one else holds it)
    ? & == r IX_RET & ( string_starts_with . fn name `__closure_` ) ( _ix_isref_ty ( string_data . fn ret ) ) {
        = . st rv ( _ix_clone st . st rv )
    } {}
    ? == r IX_RET { ^ IX_NEXT } {}
    ? == r IX_NEXT { = . st rv 0 ^ IX_NEXT } {}
    ? | == r IX_BREAK == r IX_CONTINUE { ^ ( _ix_unsup st `a break or continue outside a loop` ) } {}
    ^ r
}

// Run `main` of the IR: what it printed, how it ended (IX_RET with its
// value in st.rv, IX_PANIC, IX_UNSUP), and the message.
@ interp_main CoreIR ir → IState {
    : ~ IState st @ IState {
        ( string_new ) ( string_new ) 0 0 0 0 0 ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [String] ) ( vec_new [( Vec i )] ) ( vec_new [( Vec i )] ) ( vec_new [String] )
        ( map_new [String i] ) ( vec_new [i] )
        ( map_new [String i] ) ( map_new [String i] ) ( vec_new [String] ) ( vec_new [i] )
    }
    // (AGORA-1108) the functions by name, each one's library model, and
    // every type's fields
    : ~ i k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        : CoreFn f ( vec_at [CoreFn] . ir fns k )
        ( ll_map_set . st fidx ( string_data . f name ) k )
        ( vec_push [i] . st fapi ( _ix_api f ) )
        ( vec_push [i] . st fchk 0 )
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [CoreTy] . ir tys ) {
        : CoreTy t ( vec_at [CoreTy] . ir tys k )
        : ~ i q 0
        ~ < q ( vec_len [String] . t fnames ) {
            : String key ( string_clone . t name )
            ( string_push_str key `\t` )
            ( string_push_str key ( string_data ( vec_at [String] . t fnames q ) ) )
            ( ll_map_set . st fpos ( string_data key ) q )
            ( ll_map_set . st ftyp ( string_data key ) ( vec_len [String] . st ftyv ) )
            ( vec_push [String] . st ftyv ( string_clone ( vec_at [String] . t ftys q ) ) )
            = q + q 1
        }
        = k + k 1
    }
    // (a drop hook of the program's own, `% Drop T`'s drop__T, or a type
    // with a copy, share, trace or crossing hook of its own (ty flag `k`):
    // the IR leaves a scope's drops and a value's copies implicit - the
    // decider of drops is stage S3, §7 - so where such a hook runs, and
    // what it prints, is not the interpreter's to say)
    // (a generic type's instances name their generic in `base`: its hook's
    // instances name theirs in `template`)
    : ( HashMap String i ) ty_bases ( map_new [String i] )
    = k 0
    ~ < k ( vec_len [CoreTy] . ir tys ) {
        : CoreTy bt ( vec_at [CoreTy] . ir tys k )
        ? > ( string_len . bt base ) 0 { ( ll_map_set ty_bases ( string_data . bt base ) 1 ) } {}
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        : CoreFn hf ( vec_at [CoreFn] . ir fns k )
        : s hname ? > ( string_len . hf template ) 0 ( string_data . hf template ) ( string_data . hf name )
        // (`@ T_drop sink T`, a struct's own drop hook: T a type of the IR,
        // or a generic one some type of the IR is an instance of)
        : ~ b own_hook F
        : String hs ( string_from hname )
        : i hn ( string_len hs )
        ? & > hn 5 ( string_ends_with hs `_drop` ) {
            : String stem ( string_substr hs 0 - hn 5 )
            : String tn ( string_from `%` )
            ( string_push_str tn ( string_data stem ) )
            = own_hook | >= ( core_ty_index ir ( string_data tn ) ) 0 ( ll_map_has ty_bases ( string_data stem ) )
        } {}
        ? & | own_hook ( string_starts_with hs `drop__` ) ! ( string_starts_with . hf file `stdlib/` ) {
            = . st end ( _ix_unsup2 st `a drop hook of the program's own, whose calls the IR leaves implicit: ` ( string_data . hf name ) )
            ^ st
        } {}
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [CoreTy] . ir tys ) {
        : CoreTy ht ( vec_at [CoreTy] . ir tys k )
        ? & > ( string_len . ht drops ) 6 == ( string_get . ht drops 6 ) 107 {
            = . st end ( _ix_unsup2 st `a type with a copy or share hook of its own, whose calls the IR leaves implicit: ` ( string_data . ht name ) )
            ^ st
        } {}
        = k + k 1
    }
    // (a global set at start: its initialiser runs before main, and the
    // interpreter does not run it)
    ? > ( vec_len [CoreInit] . ir inits ) 0 {
        : CoreInit gi ( vec_at [CoreInit] . ir inits 0 )
        = . st end ( _ix_unsup2 st `a global set at start, before main, by ` ( string_data . gi func ) )
        ^ st
    } {}
    : ( Vec i ) none ( vec_new [i] )
    : ( Vec String ) notys ( vec_new [String] )
    : i r ( _ix_call ir `main` none notys st )
    = . st end ? == r IX_NEXT IX_RET r
    ^ st
}
