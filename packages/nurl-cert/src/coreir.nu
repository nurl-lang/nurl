// coreir.nu — nurlc's core IR (`nurlc --emit-core`) read into records.
//
// The text is docs/dev/CORE_IR.md §2: tab-separated header lines and one
// statement a line.
//
//   fn    <name> <return type> <parameters> <line> <file> <flags> <template>
//   v     <id> <kind> <depth> <flags> <line> <value block> <name> <type>
//   <statements>
//   endfn
//   ty    <type> <class> <drops> <base> A <n> <type>… F <n> (<field> <type>)… V <n> (<variant> <n> <type>…)…
//   virt  <virtual callee> <impl function>…
//   sum   <function> <parameters> (<key>=<words>)…
//   init  <global> <function> <type>
//   unsafe <file:line what>   (read by certify.nu's cert_core_unsafe_rows; passed over here)
//   version <n>               (7: these records, seven ty flags, the engine's answers, `textw` and `sharew` in `sum`; cert_core_version_ok)
//
// One reader for every tool that reads the IR (the certificate's
// translator, tolean.nu, first). It keeps what the text says and decides
// nothing: a function's variables in the order of their `v` lines, its
// statements as lines and as words, each `ty`, `sum` and `virt` line as a
// record. Where a name has more than one record (a `sum` or a `ty` line
// printed twice), the lookups answer the last one, and a variable's id
// its last `v` line.
//
// Lines are split as Python's `str.splitlines` splits ASCII text, and a
// statement's words at ASCII whitespace, so a reader written against the
// Python prototypes (tools/ncore) sees the same lines and words.
//
// A text that is not such an IR is refused (`internal: line N …`), never
// read as something else: a column a record needs that is not an integer
// (as Python's `int()` reads one, within 64 bits; a variable's id within
// core_id_max), a `ty` line with fewer fields than it counts, an `endfn`
// with no function open. So is, deliberately stricter than the retired
// Python prototype was (it read these), what is malformed in shape
// (`internal: line N of the core IR: malformed: …`): a count below 0 (a
// parameter, field, type-argument, variant or payload count), a type
// argument, variant or payload count past what the line holds (or, for
// the type arguments, short of it), columns after its variants, a variable
// id below 0 or a kind outside 0–3, an `fn` line while a function is
// open, and the input ending inside a function. An informative column that
// is not an integer (a source line, a depth, a value block, a function's
// flags, a sum's parameter count) is noted in `CoreIR.bad`, which
// core_read_strict refuses: the translation reads with it, since an `fn`
// line's flags mark an `unsafe` function (AGORA-1068). Variable ids are indexed sparsely: an id costs what its record
// costs, whatever its size.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`

// A variable of a function (a `v` line).
: CoreVar {
    i id
    i kind
    i depth
    i flags
    i line
    i vblock
    String name
    String ty
}

// A function (`fn` … `endfn`).
: CoreFn {
    String name
    String ret
    i np
    i line
    String file
    i flags
    String template
    ( Vec CoreVar ) vars
    // the variables' ids, sorted, each once, and each one's record in
    // `vars` (its last `v` line): a sparse index (ids need not be dense)
    ( Vec i ) vids
    ( Vec i ) vrec
    // every statement's words (a statement is a line: its count is
    // wstart's length less 1 once the function is sealed), line after line: line k's are
    // words[wstart[k] .. wstart[k + 1])
    ( Vec String ) words
    ( Vec i ) wstart
    // `--emit-core=values` (AGORA-1021): the words after a statement's
    // ` :: `, its values; line k's are vwords[vstart[k] .. vstart[k + 1])
    // (none for a line without them, and for every line of plain IR).
    // They are not among `words`: a reader of the ownership IR reads
    // exactly what it read before.
    ( Vec String ) vwords
    ( Vec i ) vstart
    // the lines that name each variable (core_lines): those of vids[q] are
    // uline[ustart[q] .. ustart[q + 1]), and behind the last variable's those
    // that name one `vids` has not. Empty until somebody makes them
    // (core_index)
    ( Vec i ) ustart
    ( Vec i ) uline
    // for a line that opens a block or a further arm of one (`else`, `arm`): the
    // line that ends that arm, an `else`, `arm` or `end`; and for each line the
    // one that opens the arm it lies in, -1 outside of all (core_index)
    ( Vec i ) stop
    ( Vec i ) within
}

// A type (`ty`): its columns, its fields and its variants.
: CoreTy {
    String name
    String cls
    String drops
    String base
    ( Vec String ) targs
    ( Vec String ) fnames
    ( Vec String ) ftys
    ( Vec String ) vnames
    // variant k's payload types are vtys[vstart[k] .. vstart[k + 1])
    ( Vec i ) vstart
    ( Vec String ) vtys
}

// What the walk's summary holds for a function (`sum`): key=value pairs,
// in the line's order.
: CoreSum {
    String name
    i np
    ( Vec String ) keys
    ( Vec String ) vals
}

// The impl functions a `dyn` method call may run (`virt`).
: CoreVirt {
    String callee
    ( Vec String ) impls
}

// A global set at start (`init`): the function of no arguments the entry
// point calls before `main` to make its value. Code the binary runs that no
// statement shows (AGORA-1068): a reader that takes the program to be what
// `main` reaches must ask this list first.
: CoreInit {
    String global
    String func
    String ty
}

// A function's variables as the certificate's term numbers them
// (AGORA-1127): made by tolean.nu's `tolean_num` from the core IR and the
// term's own `nvars`, read by Drops.lean's slot maps (tv_core.nu's
// `tv_slot_maps`). Core variable ids[k] is A2 variable a2[k] all through
// the body, and the term's `Fn` has `nvars` variables (an assumed
// function's stub none, and no `ids`). `split`: a cursor split at its
// `assign` is a fresh A2 variable from there on (tolean.nu's `ren_k`), so
// one core variable stands for two of A2's and the function has no one
// numbering (`ids`, `a2` empty). `env_held`: a closure's captures that its
// environment, A2's parameter 0, holds (the others are parameters by name).
: A2Num {
    String name
    i nvars
    b split
    ( Vec i ) ids
    ( Vec i ) a2
    ( Vec i ) env_held
}

: CoreIR {
    ( Vec CoreFn ) fns
    ( Vec CoreTy ) tys
    ( Vec CoreSum ) sums
    ( Vec CoreVirt ) virts
    ( HashMap String i ) ty_of
    ( HashMap String i ) sum_of
    // the globals set at start, in the order their functions run
    ( Vec CoreInit ) inits
    // the informative columns that were not integers (each read as 0, a
    // value block as -1): a reader that relies on them refuses the IR
    // when this is not empty (`core_read_strict`)
    ( Vec String ) bad
}

// ── Characters and words ─────────────────────────────────────────────

// ASCII whitespace as Python's str.split / str.strip take it. (Nearly every byte
// of a core IR is past a space: asked first.)
@ core_is_ws i c → b { ^ && <= c 32 | | == c 32 & >= c 9 <= c 13 >= c 28 }

// A line break as Python's str.splitlines takes it (\n, \r, \v, \f, \x1c–\x1e).
@ __cr_is_nl i c → b { ^ | | | == c 10 == c 13 | == c 11 == c 12 & >= c 28 <= c 30 }

// The whitespace-separated words of t[a, z), pushed onto `out`.
@ core_split_words ( Slice u ) t i a i z ( Vec String ) out → v {
    : ~ i k a
    ~ < k z {
        ~ & < k z ( core_is_ws ( slice_byte t k ) ) { = k + k 1 }
        ? < k z {
            : ~ i e k
            ~ & < e z ! ( core_is_ws ( slice_byte t e ) ) { = e + e 1 }
            // (sized for the word and its NUL at once: no growth per byte;
            // AGORA-1326)
            : String w ( string_with_cap - e k )
            ( string_push_window w t k - e k )
            ( vec_push [String] out w )
            = k e
        } {}
    }
}

// The tab-separated columns of t[a, z) (an empty one kept).
@ __cr_split_tabs ( Slice u ) t i a i z → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i k a
    : ~ b more T
    ~ more {
        : ~ i e k
        ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
        : String w ( string_with_cap - e k )
        ( string_push_window w t k - e k )
        ( vec_push [String] out w )
        ? < e z { = k + e 1 } { = more F }
    }
    ^ out
}

// The integer `text` is, read as Python's `int()` reads a decimal: ASCII
// whitespace around it, an optional sign, digits with single `_` between
// them. `mode` says what a number past 64 bits is: 0 none, 1 its value
// modulo 2^64 (two's complement: what a test of its bits sees), 2 the
// largest (smallest) 64-bit one. None when `text` is not a number.
@ core_parse_int_mode s text i mode → ?i {
    : ( Slice u ) t ( slice_of_str text )
    : ~ i n ( slice_len [u] t )
    : ~ i k 0
    ~ & < k n ( core_is_ws ( slice_byte t k ) ) { = k + k 1 }
    ~ & > n k ( core_is_ws ( slice_byte t - n 1 ) ) { = n - n 1 }
    : ~ b neg F
    ? & < k n | == ( slice_byte t k ) 45 == ( slice_byte t k ) 43 {
        = neg == ( slice_byte t k ) 45
        = k + k 1
    } {}
    ? >= k n { ^ @ ?i { F 0 } } {}
    : i lim 9223372036854775807
    : ~ i v 0
    : ~ b over F
    : ~ b prev_digit F
    ~ < k n {
        : i c ( slice_byte t k )
        ? == c 95 {
            // `_` only between two digits
            ? | ! prev_digit >= + k 1 n { ^ @ ?i { F 0 } } {}
            = prev_digit F
        } {
            ? | < c 48 > c 57 { ^ @ ?i { F 0 } } {}
            : i d - c 48
            ? > v / - lim d 10 { = over T } {}
            // (wraps past 64 bits: the value modulo 2^64)
            = v + * v 10 d
            = prev_digit T
        }
        = k + k 1
    }
    ? ! prev_digit { ^ @ ?i { F 0 } } {}
    ? & over == mode 0 { ^ @ ?i { F 0 } } {}
    ? & over == mode 2 { ^ @ ?i { T ? neg - - 0 lim 1 lim } } {}
    ^ @ ?i { T ? neg - 0 v v }
}

// The integer `text` is (Python's `int()`), none past 64 bits.
@ core_parse_int s text → ?i { ^ ( core_parse_int_mode text 0 ) }

// The bound on a variable's id: nurlc numbers a function's variables from
// 0; one past 2^62 is not an IR it prints, and A2's numbering of it would
// not fit 64 bits.
@ core_id_max → i { ^ 4611686018427387904 }

@ __cr_col ( Vec String ) f i k → s {
    ? < k ( vec_len [String] f ) { ^ ( string_data ( vec_at [String] f k ) ) } {}
    ^ ``
}

@ __cr_is ( Vec String ) f i k s want → b { ^ != 0 ( nurl_str_eq ( __cr_col f k ) want ) }

@ __cr_hash String x → i { ^ ( hash_string ( string_data x ) ) }

@ __cr_eq String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) }

// ── The reader ───────────────────────────────────────────────────────
//
// A line that does not say what its kind says (a column missing or not an
// integer where one is needed, fewer fields than it counts, an `endfn` with
// no function open) stops the read: the IR is not one nurlc prints, and
// what it would mean is not guessed.

@ __cr_bad i line s what → String {
    : String o ( string_from `internal: line ` )
    ( string_push_int o line )
    ( string_push_str o ` of the core IR: ` )
    ( string_push_str o what )
    ^ o
}

// A line that is malformed where the retired Python prototype read it anyway
// (a count below 0, a function left open, …): refused all the same, and
// named `malformed` (deliberately stricter than the prototype).
@ __cr_mal i line s what → String {
    : String w ( string_from `malformed: ` )
    ( string_push_str w what )
    ^ ( __cr_bad line ( string_data w ) )
}

// A count the retired Python prototype never read (a type's argument, variant
// and payload counts), as an integer: one that is not is malformed.
@ __cr_count ( Vec String ) f i k i line s what → !i String {
    ?? ( core_parse_int ( __cr_col f k ) ) {
        T v → { ^ @ !i String { T v } }
        F → {}
    }
    : String w ( string_from what )
    ( string_push_str w ` is not an integer: ` )
    ( string_push_str w ( __cr_col f k ) )
    ^ @ !i String { F ( __cr_mal line ( string_data w ) ) }
}

// Column k of `f` as an integer (core_parse_int_mode's `mode`).
@ __cr_num ( Vec String ) f i k i mode i line s what → !i String {
    ?? ( core_parse_int_mode ( __cr_col f k ) mode ) {
        T v → { ^ @ !i String { T v } }
        F → {}
    }
    : String w ( string_from what )
    ( string_push_str w ` is not an integer: ` )
    ( string_push_str w ( __cr_col f k ) )
    ^ @ !i String { F ( __cr_bad line ( string_data w ) ) }
}

// An informative column (a source line, a depth, a count no reader
// relies on): a value that is not an integer is noted in `bad` (the line
// and the column) and read as `dflt`.
@ __cr_info ( Vec String ) f i k i dflt i line s what ( Vec String ) bad → i {
    ?? ( core_parse_int ( __cr_col f k ) ) {
        T v → { ^ v }
        F → {}
    }
    : String w ( string_from what )
    ( string_push_str w ` is not an integer: ` )
    ( string_push_str w ( __cr_col f k ) )
    ( vec_push [String] bad ( __cr_bad line ( string_data w ) ) )
    ^ dflt
}

@ __cr_ty ( Vec String ) f i line ( Vec String ) bad → !CoreTy String {
    : ( Vec String ) targs ( vec_new [String] )
    : ( Vec String ) fnames ( vec_new [String] )
    : ( Vec String ) ftys ( vec_new [String] )
    : ( Vec String ) vnames ( vec_new [String] )
    : ( Vec i ) vstart ( vec_new [i] )
    : ( Vec String ) vtys ( vec_new [String] )
    : i n ( vec_len [String] f )
    // ty <type> <class> <drops> <base> A <n> … F <n> … V <n> …
    // The fields are what every reader relies on: they start at the first
    // column `F` (as tools/ncore reads them), with a count and that many
    // complete pairs. The type arguments and the variants are read where
    // they are well formed, and noted in `bad` where not.
    : ~ i fi 0
    ~ & < fi n ! ( __cr_is f fi `F` ) { = fi + fi 1 }
    ? >= fi n { ^ @ !CoreTy String { F ( __cr_bad line `a ty line without its fields (F)` ) } } {}
    : i nf \ ( __cr_num f + fi 1 0 line `a ty line's field count` )
    ? < nf 0 { ^ @ !CoreTy String { F ( __cr_mal line `a ty line's field count below 0` ) } } {}
    : ~ i k + fi 2
    ? > nf / - n k 2 { ^ @ !CoreTy String { F ( __cr_bad line `a ty line with fewer fields than it counts` ) } } {}
    : ~ i j 0
    ~ < j nf {
        ( vec_push [String] fnames ( string_from ( __cr_col f k ) ) )
        ( vec_push [String] ftys ( string_from ( __cr_col f + k 1 ) ) )
        = k + k 2
        = j + j 1
    }
    : i after k
    // (the type arguments, when there is an `A`, are exactly the columns
    // between its count and `F`; with none, `F` follows the base)
    ? ( __cr_is f 5 `A` ) {
        : i na \ ( __cr_count f 6 line `a ty line's type-argument count` )
        ? < na 0 { ^ @ !CoreTy String { F ( __cr_mal line `a ty line's type-argument count below 0` ) } } {}
        ? > na - - fi 7 0 { ^ @ !CoreTy String { F ( __cr_mal line `a ty line with fewer type arguments than it counts` ) } } {}
        ? < na - - fi 7 0 { ^ @ !CoreTy String { F ( __cr_mal line `a ty line with more type arguments than it counts` ) } } {}
        = j 0
        ~ < j na {
            ( vec_push [String] targs ( string_from ( __cr_col f + 7 j ) ) )
            = j + j 1
        }
    } {
        ? != fi 5 { ^ @ !CoreTy String { F ( __cr_mal line `a ty line with columns between its base and its fields` ) } } {}
    }
    ? ( __cr_is f after `V` ) {
        : i nv \ ( __cr_count f + after 1 line `a ty line's variant count` )
        ? < nv 0 { ^ @ !CoreTy String { F ( __cr_mal line `a ty line's variant count below 0` ) } } {}
        = k + after 2
        = j 0
        ~ < j nv {
            ? >= + k 1 n { ^ @ !CoreTy String { F ( __cr_mal line `a ty line with fewer variants than it counts` ) } } {}
            ( vec_push [String] vnames ( string_from ( __cr_col f k ) ) )
            ( vec_push [i] vstart ( vec_len [String] vtys ) )
            : i np \ ( __cr_count f + k 1 line `a variant's payload count` )
            = k + k 2
            ? < np 0 { ^ @ !CoreTy String { F ( __cr_mal line `a variant's payload count below 0` ) } } {}
            ? > np - n k { ^ @ !CoreTy String { F ( __cr_mal line `a variant with fewer payloads than it counts` ) } } {}
            : ~ i q 0
            ~ < q np {
                ( vec_push [String] vtys ( string_from ( __cr_col f k ) ) )
                = k + k 1
                = q + q 1
            }
            = j + j 1
        }
        ? < k n { ^ @ !CoreTy String { F ( __cr_mal line `a ty line with columns after its variants` ) } } {}
    } {
        ? < after n { ^ @ !CoreTy String { F ( __cr_mal line `a ty line with columns after its fields` ) } } {}
    }
    ( vec_push [i] vstart ( vec_len [String] vtys ) )
    ^ @ !CoreTy String { T @ CoreTy { ( string_from ( __cr_col f 1 ) ) ( string_from ( __cr_col f 2 ) ) ( string_from ( __cr_col f 3 ) )
            ( string_from ( __cr_col f 4 ) ) targs fnames ftys vnames vstart vtys } }
}

@ __cr_sum ( Vec String ) f i line ( Vec String ) bad → !CoreSum String {
    : ( Vec String ) keys ( vec_new [String] )
    : ( Vec String ) vals ( vec_new [String] )
    : i n ( vec_len [String] f )
    ? < n 2 { ^ @ !CoreSum String { F ( __cr_bad line `a sum line without its function` ) } } {}
    : ~ i np 0
    ? > n 2 { = np ( __cr_info f 2 0 line `a sum line's parameter count` bad ) } {}
    : ~ i k 3
    ~ < k n {
        : String kv ( vec_at [String] f k )
        ?? ( string_index_of kv `=` ) {
            T e → {
                ( vec_push [String] keys ( string_substr kv 0 e ) )
                ( vec_push [String] vals ( string_substr kv + e 1 - - ( string_len kv ) e 1 ) )
            }
            F → {}
        }
        = k + k 1
    }
    ^ @ !CoreSum String { T @ CoreSum { ( string_from ( __cr_col f 1 ) ) np keys vals } }
}

@ __cr_empty_fn → CoreFn {
    ^ @ CoreFn { ( string_new ) ( string_new ) 0 0 ( string_new ) 0 ( string_new ) ( vec_new [CoreVar] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
}

@ __cr_new_fn ( Vec String ) f i line ( Vec String ) bad → !CoreFn String {
    : i n ( vec_len [String] f )
    ? < n 6 { ^ @ !CoreFn String { F ( __cr_bad line `an fn line without its columns` ) } } {}
    : i np \ ( __cr_num f 3 0 line `an fn line's parameter count` )
    ? < np 0 { ^ @ !CoreFn String { F ( __cr_mal line `an fn line's parameter count below 0` ) } } {}
    : i ln ( __cr_info f 4 0 line `an fn line's source line` bad )
    : ~ i fl 0
    ? > n 6 { = fl ( __cr_info f 6 0 line `an fn line's flags` bad ) } {}
    ^ @ !CoreFn String { T @ CoreFn { ( string_from ( __cr_col f 1 ) ) ( string_from ( __cr_col f 2 ) ) np ln
            ( string_from ( __cr_col f 5 ) ) fl ( string_from ( __cr_col f 7 ) ) ( vec_new [CoreVar] ) ( vec_new [i] )
            ( vec_new [i] ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) } }
}

@ __cr_var ( Vec String ) f i line ( Vec String ) bad → !CoreVar String {
    : i n ( vec_len [String] f )
    ? < n 5 { ^ @ !CoreVar String { F ( __cr_bad line `a v line without its columns` ) } } {}
    : i id \ ( __cr_num f 1 0 line `a variable's id` )
    ? > id ( core_id_max ) { ^ @ !CoreVar String { F ( __cr_bad line `a variable's id past the bound (2^62)` ) } } {}
    ? < id 0 { ^ @ !CoreVar String { F ( __cr_mal line `a variable's id below 0` ) } } {}
    // (a kind is compared, a flag word tested by its bits: past 64 bits,
    // the largest kind, the flags' low 64 bits)
    : i kind \ ( __cr_num f 2 2 line `a variable's kind` )
    ? | < kind 0 > kind 3 { ^ @ !CoreVar String { F ( __cr_mal line `a variable's kind is not 0 to 3` ) } } {}
    : i flags \ ( __cr_num f 4 1 line `a variable's flags` )
    // (a whole record: its depth, line and value block too)
    : ~ i depth 0
    : ~ i ln 0
    : ~ i vb -1
    ? >= n 9 {
        = depth ( __cr_info f 3 0 line `a variable's depth` bad )
        = ln ( __cr_info f 5 0 line `a variable's line` bad )
        = vb ( __cr_info f 6 -1 line `a variable's value block` bad )
    } {}
    : String vname ? >= n 9 ( string_from ( __cr_col f 7 ) ) ( string_new )
    ^ @ !CoreVar String { T @ CoreVar { id kind depth flags ln vb vname ( string_from ( __cr_col f - n 1 ) ) } }
}

// Merge sort of positions `ix` by (key, position): stable, so the last of
// equal keys stays last.
@ __cr_msort ( Vec i ) keys ( Vec i ) ix → ( Vec i ) {
    : i n ( vec_len [i] ix )
    ? <= n 1 { ^ ( vec_clone [i] ix ) } {}
    : i h / n 2
    : ( Vec i ) lo ( vec_new [i] )
    : ( Vec i ) hi ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        ? < k h { ( vec_push [i] lo ( vec_at [i] ix k ) ) } { ( vec_push [i] hi ( vec_at [i] ix k ) ) }
        = k + k 1
    }
    : ( Vec i ) a ( __cr_msort keys lo )
    : ( Vec i ) b ( __cr_msort keys hi )
    : ( Vec i ) out ( vec_with_cap [i] n )
    : ~ i x 0
    : ~ i y 0
    : i na ( vec_len [i] a )
    : i nb ( vec_len [i] b )
    ~ | < x na < y nb {
        ? | >= y nb & < x na <= ( vec_at [i] keys ( vec_at [i] a x ) ) ( vec_at [i] keys ( vec_at [i] b y ) ) {
            ( vec_push [i] out ( vec_at [i] a x ) )
            = x + x 1
        } {
            ( vec_push [i] out ( vec_at [i] b y ) )
            = y + y 1
        }
    }
    ^ out
}

// The numbers of `v` in order, each once.
@ core_sorted ( Vec i ) v → ( Vec i ) {
    : ( Vec i ) ix ( vec_new [i] )
    ~ < ( vec_len [i] ix ) ( vec_len [i] v ) { ( vec_push [i] ix ( vec_len [i] ix ) ) }
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec i ) ord ( __cr_msort v ix )
    ~ k ord {
        : i x ( vec_at [i] v k )
        : i n ( vec_len [i] out )
        ? | == n 0 != ( vec_at [i] out - n 1 ) x { ( vec_push [i] out x ) } {}
    }
    ^ out
}

// A function's record finished: its variables' ids, sorted (each with its
// last record), and the words' end.
@ __cr_seal inout CoreFn fn → v {
    : i nv ( vec_len [CoreVar] . fn vars )
    : ( Vec i ) keys ( vec_new [i] )
    : ( Vec i ) ix ( vec_new [i] )
    : ~ b sorted T
    : ~ i k 0
    ~ < k nv {
        : i id . ( vec_at [CoreVar] . fn vars k ) id
        ? & > k 0 < id ( vec_at [i] keys - k 1 ) { = sorted F } {}
        ( vec_push [i] keys id )
        ( vec_push [i] ix k )
        = k + k 1
    }
    : ( Vec i ) ord ? sorted ix ( __cr_msort keys ix )
    = k 0
    ~ < k nv {
        : i r ( vec_at [i] ord k )
        : i id ( vec_at [i] keys r )
        : i m ( vec_len [i] . fn vids )
        ? & > m 0 == ( vec_at [i] . fn vids - m 1 ) id {
            ( vec_put [i] . fn vrec - m 1 r )
        } {
            ( vec_push [i] . fn vids id )
            ( vec_push [i] . fn vrec r )
        }
        = k + k 1
    }
    ( vec_push [i] . fn wstart ( vec_len [String] . fn words ) )
    ( vec_push [i] . fn vstart ( vec_len [String] . fn vwords ) )
}

// Statement line t[sa, sz) of function `fn`: its words.
@ __cr_stmt inout CoreFn fn ( Slice u ) t i sa i sz b values → v {
    ( vec_push [i] . fn wstart ( vec_len [String] . fn words ) )
    ( vec_push [i] . fn vstart ( vec_len [String] . fn vwords ) )
    // (a line's values follow ` :: `: --emit-core=values)
    : ~ i cut sz
    : ~ i k sa
    ~ & == cut sz < + k 3 sz {
        ? & & & == ( slice_byte t k ) 32 == ( slice_byte t + k 1 ) 58 == ( slice_byte t + k 2 ) 58 == ( slice_byte t + k 3 ) 32 { = cut k } {}
        = k + k 1
    }
    ( core_split_words t sa cut . fn words )
    ? && values < cut sz { ( core_split_words t + cut 4 sz . fn vwords ) } {}
}

// Where the line of `t` (n bytes long) that starts at `a` ends, and where the
// one after it starts (`\r\n` is one break): what reads or cuts the text of a
// core IR takes its lines so.
@ core_line_end ( Slice u ) t i a i n → i {
    : ~ i z a
    ~ & < z n ! ( __cr_is_nl ( slice_byte t z ) ) { = z + z 1 }
    ^ z
}

@ core_line_next ( Slice u ) t i z i n → i { ^ ? >= z n n ? & & < + z 1 n == ( slice_byte t z ) 13 == ( slice_byte t + z 1 ) 10 + z 2 + z 1 }

// The core IR `text` with `\n` for every line break the reader takes: what
// nurlc wrote is made so where it is read (`cert_nurlc_core`), so that whatever
// goes over its lines sees the same ones.
@ core_lf String text → String {
    : ( Slice u ) t ( slice_of_str ( string_data text ) )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ & < k n | == ( slice_byte t k ) 10 ! ( __cr_is_nl ( slice_byte t k ) ) { = k + k 1 }
    ? >= k n { ^ ( string_clone text ) } {}
    : String o ( string_with_cap n )
    : ~ i a 0
    ~ < a n {
        : i z ( core_line_end t a n )
        ( string_push_window o t a - z a )
        ? < z n { ( string_push_str o `\n` ) } {}
        = a ( core_line_next t z n )
    }
    ^ o
}

// Is the line t[a, z) an `endfn` line (1), a `fn` line (2), an `init` line (7)?
// 0: none of them.
@ core_line_fn ( Slice u ) t i a i z → i {
    : i h ( __cr_head t a z )
    ^ ? | <= h 2 == h 7 h 0
}

// The kind of line t[a, z) by its first tab-separated column, read in
// place: 1 `endfn`, 2 `fn`, 3 `v`, 4 `sum`, 5 `ty`, 6 `virt`, 7 `init`, 0 any
// other (a statement).
@ __cr_head ( Slice u ) t i a i z → i {
    : ~ i e a
    ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
    : i n - e a
    : i c0 ? > n 0 ( slice_byte t a ) 0
    : i c1 ? > n 1 ( slice_byte t + a 1 ) 0
    ? == n 1 { ^ ? == c0 118 3 0 } {}
    ? == n 2 {
        ? & == c0 102 == c1 110 { ^ 2 } {}
        ? & == c0 116 == c1 121 { ^ 5 } {}
        ^ 0
    } {}
    ? == n 3 { ^ ? & & == c0 115 == c1 117 == ( slice_byte t + a 2 ) 109 4 0 } {}
    ? == n 4 {
        ? & & & == c0 118 == c1 105 == ( slice_byte t + a 2 ) 114 == ( slice_byte t + a 3 ) 116 { ^ 6 } {}
        ^ ? & & & == c0 105 == c1 110 == ( slice_byte t + a 2 ) 105 == ( slice_byte t + a 3 ) 116 7 0
    } {}
    ? == n 5 {
        ^ ? & & & & == c0 101 == c1 110 == ( slice_byte t + a 2 ) 100 == ( slice_byte t + a 3 ) 102 == ( slice_byte t + a 4 ) 110 1 0
    } {}
    ^ 0
}

// Is the line [a, z) a `v` line that __cr_var takes and finds nothing wrong with? (Its numbers
// plain ones: any other is left to __cr_var.)
@ __cr_var_plain ( Slice u ) t i a i z → b {
    : ~ i k + a 2
    : ~ i col 1
    ~ < col 7 {
        : i k0 k
        ? && < k z && == ( slice_byte t k ) 45 | == col 3 >= col 5 { = k + k 1 } {}
        : i d0 k
        ~ && < k z && >= ( slice_byte t k ) 48 <= ( slice_byte t k ) 57 { = k + k 1 }
        ? | | == k d0 > - k d0 18 | >= k z != ( slice_byte t k ) 9 { ^ F } {}
        ? && == col 2 | > - k k0 1 > ( slice_byte t k0 ) 51 { ^ F } {}
        = k + k 1
        = col + col 1
    }
    // (its name, and then its type)
    ~ && < k z != ( slice_byte t k ) 9 { = k + k 1 }
    ^ < k z
}

// Does the statement [sa, sz) say nothing of a call, nor of what a variable is as a closure? One that
// does has `call` or `opaque` in it, is an `assign`, or a `let` with `closure` or `use`.
@ __cr_no_call ( Slice u ) t i sa i sz → b {
    ? ( __cr_at t sa `assign` ) { ^ F } {}
    : b is_let ( __cr_at t sa `let` )
    : ~ i k sa
    ~ < + k 3 sz {
        : i c ( slice_byte t k )
        ? && == c 99 | ( __cr_at t k `call` ) && is_let ( __cr_at t k `clos` ) { ^ F } {}
        ? && == c 111 ( __cr_at t k `opaq` ) { ^ F } {}
        ? && && is_let == c 117 ( __cr_at t k `use` ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __cr_at ( Slice u ) t i a s w → b {
    : ( Slice u ) x ( slice_of_str w )
    : i n ( slice_len [u] x )
    ? > + a n ( slice_len [u] t ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte t + a k ) ( slice_byte x k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The core IR in `text`, or (`internal: …`) the line that is not one.
@ core_read s text → !CoreIR String { ^ ( core_read_as text F ) }

// …or (`calls`) for a reader that asks what each function calls: refused where core_read refuses, but
// no variable is kept, no statement's values, and no statement that says nothing of a call or a
// closure (__cr_no_call), more than half of a module's.
@ core_read_as s text b calls → !CoreIR String {
    : ( Vec CoreFn ) fns ( vec_new [CoreFn] )
    : ( Vec CoreTy ) tys ( vec_new [CoreTy] )
    : ( Vec CoreSum ) sums ( vec_new [CoreSum] )
    : ( Vec CoreVirt ) virts ( vec_new [CoreVirt] )
    : ( Vec CoreInit ) inits ( vec_new [CoreInit] )
    : ( HashMap String i ) ty_of ( map_new [String i] )
    : ( HashMap String i ) sum_of ( map_new [String i] )
    : ( Vec String ) bad ( vec_new [String] )
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : ~ CoreFn cur ( __cr_empty_fn )
    : ~ b in_fn F
    : ~ i a 0
    : ~ i lno 0
    ~ < a n {
        = lno + lno 1
        : i z ( core_line_end t a n )
        : i nxt ( core_line_next t z n )
        // the line without the whitespace around it
        : ~ i sa a
        ~ & < sa z ( core_is_ws ( slice_byte t sa ) ) { = sa + sa 1 }
        : ~ i sz z
        ~ & > sz sa ( core_is_ws ( slice_byte t - sz 1 ) ) { = sz - sz 1 }
        // (the line's kind from its first column, read in place: a
        // statement line, most of them, is split into its words only)
        : i hd ? < sa sz ( __cr_head t a z ) 0
        : b passed && && calls in_fn ? == hd 3 ( __cr_var_plain t a z ) && == hd 0 ( __cr_no_call t sa sz )
        ? && ! passed & < sa sz | ! in_fn != hd 0 {
            : ( Vec String ) f ? == hd 0 ( vec_new [String] ) ( __cr_split_tabs t a z )
            : s f0 ? == hd 0 `` ( __cr_col f 0 )
            ? != 0 ( nurl_str_eq f0 `endfn` ) {
                ? ! in_fn { ^ @ !CoreIR String { F ( __cr_bad lno `an endfn with no function open` ) } } {}
                ( __cr_seal cur )
                ( vec_push [CoreFn] fns cur )
                = cur ( __cr_empty_fn )
                = in_fn F
            } {
                ? != 0 ( nurl_str_eq f0 `fn` ) {
                    ? in_fn {
                        : String w ( string_from `an fn line while function ` )
                        ( string_push_str w ( string_data . cur name ) )
                        ( string_push_str w ` is open (no endfn)` )
                        ^ @ !CoreIR String { F ( __cr_mal lno ( string_data w ) ) }
                    } {}
                    = cur \ ( __cr_new_fn f lno bad )
                    = in_fn T
                } {
                    ? & in_fn != 0 ( nurl_str_eq f0 `v` ) {
                        : CoreVar cv \ ( __cr_var f lno bad )
                        ( vec_push [CoreVar] . cur vars cv )
                    } {
                        ? & ! in_fn != 0 ( nurl_str_eq f0 `sum` ) {
                            : CoreSum sm \ ( __cr_sum f lno bad )
                            : ?i _o ( map_set [String i] sum_of ( string_clone . sm name ) ( vec_len [CoreSum] sums ) \ String x → i { ^ ( __cr_hash x ) } \ String p String q → b { ^ ( __cr_eq p q ) } )
                            ( vec_push [CoreSum] sums sm )
                        } {
                            ? & ! in_fn != 0 ( nurl_str_eq f0 `ty` ) {
                                : CoreTy ct \ ( __cr_ty f lno bad )
                                : ?i _o ( map_set [String i] ty_of ( string_clone . ct name ) ( vec_len [CoreTy] tys ) \ String x → i { ^ ( __cr_hash x ) } \ String p String q → b { ^ ( __cr_eq p q ) } )
                                ( vec_push [CoreTy] tys ct )
                            } {
                                ? & ! in_fn != 0 ( nurl_str_eq f0 `virt` ) {
                                    : ( Vec String ) impls ( vec_new [String] )
                                    : ~ i k 2
                                    ~ < k ( vec_len [String] f ) { ( vec_push [String] impls ( string_from ( __cr_col f k ) ) ) = k + k 1 }
                                    ( vec_push [CoreVirt] virts @ CoreVirt { ( string_from ( __cr_col f 1 ) ) impls } )
                                } {
                                    ? & ! in_fn != 0 ( nurl_str_eq f0 `init` ) {
                                        // (a line cut short names no function: refused, never read as no initialiser)
                                        ? < ( vec_len [String] f ) 4 { ^ @ !CoreIR String { F ( __cr_bad lno `an init line without its columns` ) } } {}
                                        ( vec_push [CoreInit] inits @ CoreInit { ( string_from ( __cr_col f 1 ) ) ( string_from ( __cr_col f 2 ) ) ( string_from ( __cr_col f 3 ) ) } )
                                    } {
                                        ? in_fn { ( __cr_stmt cur t sa sz ! calls ) } {}
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } {
            ? && ! passed & < sa sz in_fn { ( __cr_stmt cur t sa sz ! calls ) } {}
        }
        = a nxt
    }
    ? in_fn {
        : String w ( string_from `the input ends inside function ` )
        ( string_push_str w ( string_data . cur name ) )
        ( string_push_str w ` (no endfn)` )
        ^ @ !CoreIR String { F ( __cr_mal lno ( string_data w ) ) }
    } {}
    ^ @ !CoreIR String { T @ CoreIR { fns tys sums virts ty_of sum_of inits bad } }
}

// core_read, refusing as well an IR with an informative column that is
// not an integer.
@ core_read_strict s text → !CoreIR String {
    : CoreIR ir \ ( core_read text )
    ? > ( vec_len [String] . ir bad ) 0 { ^ @ !CoreIR String { F ( string_clone ( vec_at [String] . ir bad 0 ) ) } } {}
    ^ @ !CoreIR String { T ir }
}

// ── Lookups ──────────────────────────────────────────────────────────

// The record of type `name`, or -1.
@ core_ty_index CoreIR ir s name → i {
    ^ ?? ( map_get_with [String i s] . ir ty_of name \ s x → i { ^ ( hash_string x ) } \ String p s q → b { ^ ( eq_string ( string_data p ) q ) } ) {
        T k → k
        F → -1
    }
}

// The summary of function `name`, or -1.
@ core_sum_index CoreIR ir s name → i {
    ^ ?? ( map_get_with [String i s] . ir sum_of name \ s x → i { ^ ( hash_string x ) } \ String p s q → b { ^ ( eq_string ( string_data p ) q ) } ) {
        T k → k
        F → -1
    }
}

// The value of `key` in a summary (the last pair with that key), or -1.
@ core_sum_key CoreSum sm s key → i {
    : ~ i k - ( vec_len [String] . sm keys ) 1
    ~ >= k 0 {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . sm keys k ) ) key ) { ^ k } {}
        = k - k 1
    }
    ^ -1
}

// The number of words of statement k.
// (AGORA-1315) Is line k of `fn` a copy nurlc never makes: `let y call
// __nurl_ret_copyif 1 vx` right after `let x call g …` (the copy of g's
// answer at `^ ( g … )`, gen_ret), where g's own summary (`body_done=1`)
// has no `lkind` digit other than 0? Each run's condition of the copy is
// ANDed with g's module-end lend constants (mem_lend_const), which those
// digits are (mem_fn_lend_kind, the summary's `lkind`): false on every
// run, so the line hands g's answer back as it is, a `use` of it.
// (AGORA-1324) …and `let y call nurl_strdup 1 vx` there, where x is no
// raw text: gen_ret's copy of what g may lend at `^ ( g t )`, made on the
// runs g's answer lent (its `@.__nurl_retown` constant false, `xor hbit
// 1`), which nurlc's IR writes as the copy itself. Where g's summary also
// names no `retlend` and no `retdyn`, that constant is true (g lends on
// no run, __callee_lent), the copy is never made, and nurlc's own
// peephole drops it: a `use` too. (Raw text's `nurl_strdup` at a return
// is a copy made on every run, __nurl_ownstr: not this.)
// (AGORA-1644) `__nurl_ret_copy_v` is that same copy, of a type that may
// hold views (gen_ret, `__ty_holds_view`).
// (tolean.nu's __copyif_use; C.Elab's copyifDead.)
@ core_copyif_dead CoreIR ir CoreFn fn i k → b {
    // (most lines are not one: their word count, then the callee's length,
    // before any text is compared)
    : i a ( vec_at [i] . fn wstart k )
    ? | < k 1 != - ( vec_at [i] . fn wstart + k 1 ) a 6 { ^ F } {}
    : s cw ( string_data ( vec_at [String] . fn words + a 3 ) )
    : b dup | & == ( nurl_str_len cw ) 11 != 0 ( nurl_str_eq cw `nurl_strdup` ) & == ( nurl_str_len cw ) 17 != 0 ( nurl_str_eq cw `__nurl_ret_copy_v` )
    ? & ! dup | != ( nurl_str_len cw ) 17 == 0 ( nurl_str_eq cw `__nurl_ret_copyif` ) { ^ F } {}
    ? | | == 0 ( nurl_str_eq ( core_word fn k 0 ) `let` ) == 0 ( nurl_str_eq ( core_word fn k 2 ) `call` ) == 0 ( nurl_str_eq ( core_word fn k 4 ) `1` ) { ^ F } {}
    : i q - k 1
    ? < ( core_nwords fn q ) 4 { ^ F } {}
    ? | == 0 ( nurl_str_eq ( core_word fn q 0 ) `let` ) == 0 ( nurl_str_eq ( core_word fn q 2 ) `call` ) { ^ F } {}
    : s o ( core_word fn k 5 )
    : s x ( core_word fn q 1 )
    : i nx ( nurl_str_len x )
    ? | != ( nurl_str_len o ) + nx 1 != ( nurl_str_get o 0 ) 118 { ^ F } {}
    : ~ i j 0
    ~ < j nx { ? != ( nurl_str_get o + j 1 ) ( nurl_str_get x j ) { ^ F } {} = j + j 1 }
    : i si ( core_sum_index ir ( core_word fn q 3 ) )
    ? < si 0 { ^ F } {}
    : CoreSum sm ( vec_at [CoreSum] . ir sums si )
    : i bk ( core_sum_key sm `body_done` )
    ? < bk 0 { ^ F } {}
    ? == 0 ( nurl_str_eq ( string_data ( vec_at [String] . sm vals bk ) ) `1` ) { ^ F } {}
    ? dup {
        // (no raw text: x's own type; and g lends on no run)
        : i xid ?? ( core_parse_int x ) { T v → v F → -1 }
        ? < xid 0 { ^ F } {}
        : i xr ( core_var fn xid )
        ? < xr 0 { ^ F } {}
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [CoreVar] . fn vars xr ) ty ) `i8*` ) { ^ F } {}
        : i rk ( core_sum_key sm `retlend` )
        ? >= rk 0 { ? > ( string_len ( vec_at [String] . sm vals rk ) ) 0 { ^ F } {} } {}
        : i dk ( core_sum_key sm `retdyn` )
        ? >= dk 0 { ? > ( string_len ( vec_at [String] . sm vals dk ) ) 0 { ^ F } {} } {}
    } {}
    : i lk ( core_sum_key sm `lkind` )
    ? < lk 0 { ^ T } {}
    : s lv ( string_data ( vec_at [String] . sm vals lk ) )
    = j 0
    ~ < j ( nurl_str_len lv ) { ? != ( nurl_str_get lv j ) 48 { ^ F } {} = j + j 1 }
    ^ T
}

// (AGORA-2246) Is line k of `fn` a copy of a whole value: `let y call
// mem_dup 1 vx`, or gen_ret's `__nurl_ret_copyif`, `__nurl_ret_copy_v` where
// the answer before it may lend (core_copyif_dead)? It is then the copy that
// `nurl_strdup` is. Of a variable (gen_ret's of raw text: of a literal, too).
// Not `mem_dup` of raw text, or of any pointer, nor a slice's: each is the
// value itself, another name of what it points to (MEMORY.md §7.6). (Gen_ret makes its copy on the
// runs the answer lent, and hands it on where it did not; the term copies on
// each, and lets the answer go.) A number's copy may have no name: `eval call
// mem_dup 1 vx`.
// (tolean.nu's __copyif_use; C.Elab's copyMade.)
@ core_copy_made CoreFn fn i k → b {
    : i a ( vec_at [i] . fn wstart k )
    : i nw - ( vec_at [i] . fn wstart + k 1 ) a
    ? & != nw 6 != nw 5 { ^ F } {}
    // (the callee's word: behind `let y`, or behind `eval`)
    : i q - nw 3
    : s cw ( string_data ( vec_at [String] . fn words + a q ) )
    : i nc ( nurl_str_len cw )
    ? ! | & == nc 7 != 0 ( nurl_str_eq cw `mem_dup` ) & == nc 17 | != 0 ( nurl_str_eq cw `__nurl_ret_copyif` ) != 0 ( nurl_str_eq cw `__nurl_ret_copy_v` ) { ^ F } {}
    ? | | == 0 ( nurl_str_eq ( core_word fn k 0 ) ? == nw 6 `let` `eval` ) == 0 ( nurl_str_eq ( core_word fn k - q 1 ) `call` ) == 0 ( nurl_str_eq ( core_word fn k + q 1 ) `1` ) { ^ F } {}
    : s o ( core_word fn k + q 2 )
    ? == nw 6 {
        : s yt ( __core_ty_at fn ( core_word fn k 1 ) )
        : i nt ( nurl_str_len yt )
        ? | == 0 nt != 0 ( nurl_str_starts yt `%Slice__` ) { ^ F } {}
        ? & == nc 7 == ( nurl_str_get yt - nt 1 ) 42 { ^ F } {}
        ? & != 0 ( nurl_str_eq o `c` ) != 0 ( nurl_str_eq yt `i8*` ) { ^ T } {}
    } {}
    : i no ( nurl_str_len o )
    ? | < no 2 != ( nurl_str_get o 0 ) 118 { ^ F } {}
    : ~ i j 1
    ~ < j no { : i d ( nurl_str_get o j ) ? | < d 48 > d 57 { ^ F } {} = j + j 1 }
    ? == nw 6 { ^ T } {}
    : String on ( string_from o )
    : String xn ( string_substr on 1 - no 1 )
    : s xt ( __core_ty_at fn ( string_data xn ) )
    : i nx ( nurl_str_len xt )
    ? == nx 0 { ^ F } {}
    : i c0 ( nurl_str_get xt 0 )
    ^ & | | == c0 105 == c0 102 == c0 100 != ( nurl_str_get xt - nx 1 ) 42
}

// The type of `fn`'s variable whose number is the text `w`; empty for none.
@ __core_ty_at CoreFn fn s w → s {
    : i r ( core_var fn ?? ( core_parse_int w ) { T v → v F → -1 } )
    ^ ? < r 0 `` ( string_data . ( vec_at [CoreVar] . fn vars r ) ty )
}

@ core_nwords CoreFn fn i k → i { ^ - ( vec_at [i] . fn wstart + k 1 ) ( vec_at [i] . fn wstart k ) }

// The number of value words of statement k (`--emit-core=values`).
@ core_nvwords CoreFn fn i k → i { ^ - ( vec_at [i] . fn vstart + k 1 ) ( vec_at [i] . fn vstart k ) }

// Value word j of statement k ("" past its last).
@ core_vword CoreFn fn i k i j → s {
    ? | < j 0 >= j ( core_nvwords fn k ) { ^ `` } {}
    ^ ( string_data ( vec_at [String] . fn vwords + ( vec_at [i] . fn vstart k ) j ) )
}

// Word j of statement k ("" past its last).
@ core_word CoreFn fn i k i j → s {
    ? | < j 0 >= j ( core_nwords fn k ) { ^ `` } {}
    ^ ( string_data ( vec_at [String] . fn words + ( vec_at [i] . fn wstart k ) j ) )
}

// The position of `x` in the sorted `v`, or -1.
@ core_bsearch ( Vec i ) v i x → i {
    : ~ i lo 0
    : ~ i hi ( vec_len [i] v )
    ~ < lo hi {
        : i mid + lo / - hi lo 2
        : i y ( vec_at [i] v mid )
        ? == y x { ^ mid } {}
        ? < y x { = lo + mid 1 } { = hi mid }
    }
    ^ -1
}

// The position of variable `id` in `vids` (and `vrec`), or -1.
@ core_var_pos CoreFn fn i id → i { ^ ( core_bsearch . fn vids id ) }

// The lines that name variable `id`, in order, each once: a word of theirs is `v<id>`,
// or a part of it between slashes is (`v3/0/v5` names two), or their word 1 is `<id>`
// (`let 3 …`, `drop 3`). Which it is, and with which digits (`v03`), is for who asks to
// look at. Of an `id` that is none of `vids`: the lines that name any such.
@ core_lines CoreFn fn i id → ( Slice i ) {
    : i k ( core_var_pos fn id )
    : i q ? < k 0 ( vec_len [i] . fn vids ) k
    : i a ( vec_at [i] . fn ustart q )
    ^ ( slice_window [i] ( slice_from_vec [i] . fn uline ) a - ( vec_at [i] . fn ustart + q 1 ) a )
}

// Does a statement of head `w` open a block?
@ core_opener s w → b {
    ^ | | | | | != 0 ( nurl_str_eq w `scope` ) != 0 ( nurl_str_eq w `if` ) != 0 ( nurl_str_eq w `loop` ) != 0 ( nurl_str_eq w `match` ) != 0 ( nurl_str_eq w `foreach` ) != 0 ( nurl_str_eq w `defer` )
}

// Makes the tables core_lines and `stop`'s readers need, of the function as it is now.
// Reading a core IR does not: most of its functions are never asked. Without it every
// question ends the run (`ustart` is empty).
@ core_index inout CoreFn fn → v {
    ( vec_clear [i] . fn ustart )
    ( vec_clear [i] . fn uline )
    ( vec_clear [i] . fn stop )
    ( vec_clear [i] . fn within )
    : i nv + ( vec_len [i] . fn vids ) 1
    : i nl - ( vec_len [i] . fn wstart ) 1
    // Each name met, its variable and its line, then in the order of the variables.
    : ( Vec i ) who ( vec_new [i] )
    : ( Vec i ) on ( vec_new [i] )
    : ( Vec i ) last ( vec_zeroed [i] nv )
    : ( Vec i ) fill ( vec_zeroed [i] + nv 1 )
    // The arms open where the walk is, the innermost last.
    : ( Vec i ) arms ( vec_new [i] )
    : ~ i l 0
    ~ < l nl {
        : i w0 ( vec_at [i] . fn wstart l )
        : i nw - ( vec_at [i] . fn wstart + l 1 ) w0
        ( vec_push [i] . fn stop nl )
        : s head ( core_word fn l 0 )
        : b ends != 0 ( nurl_str_eq head `end` )
        : b next | != 0 ( nurl_str_eq head `else` ) != 0 ( nurl_str_eq head `arm` )
        ? | ends next { ?? ( vec_pop [i] arms ) { T o → { ( vec_put [i] . fn stop o l ) } F _ → {} } } {}
        : i na ( vec_len [i] arms )
        ( vec_push [i] . fn within ? > na 0 ( vec_at [i] arms - na 1 ) -1 )
        ? | next ( core_opener head ) { ( vec_push [i] arms l ) } {}
        : ~ i j 0
        ~ < j nw {
            : ( Slice u ) w ( string_bytes ( vec_at [String] . fn words + w0 j ) )
            : i n ( slice_len [u] w )
            : ~ i x 0
            ~ < x n {
                : ~ i z x
                ~ & < z n != ( slice_byte w z ) 47 { = z + z 1 }
                : b var & < x n == ( slice_byte w x ) 118
                ? | var & == j 1 == x 0 {
                    : ~ i id ( __core_id w ? var + x 1 x z )
                    // (`+1` and `1_0` are numbers as well, to who parses the word)
                    ? & & == id -1 ! var > n 1 { = id ?? ( core_parse_int ( core_word fn l j ) ) { T v → v F → -1 } } {}
                    ? != id -1 {
                        : i k ( core_var_pos fn id )
                        : i q ? < k 0 - nv 1 k
                        ? != ( vec_at [i] last q ) + l 1 {
                            ( vec_put [i] last q + l 1 )
                            ( vec_push [i] who q )
                            ( vec_push [i] on l )
                            ( vec_put [i] fill + q 1 + ( vec_at [i] fill + q 1 ) 1 )
                        } {}
                    } {}
                } {}
                = x + z 1
            }
            = j + j 1
        }
        = l + l 1
    }
    : ~ i q 1
    ~ <= q nv { ( vec_put [i] fill q + ( vec_at [i] fill q ) ( vec_at [i] fill - q 1 ) ) = q + q 1 }
    = q 0
    ~ <= q nv { ( vec_push [i] . fn ustart ( vec_at [i] fill q ) ) = q + q 1 }
    : i total ( vec_len [i] who )
    ( vec_resize_zeroed [i] . fn uline total )
    : ~ i e 0
    ~ < e total {
        = q ( vec_at [i] who e )
        ( vec_put [i] . fn uline ( vec_at [i] fill q ) ( vec_at [i] on e ) )
        ( vec_put [i] fill q + ( vec_at [i] fill q ) 1 )
        = e + e 1
    }
}

// The number that bytes [a, b) of `w` are, digits alone, as many as there are (`v003` is
// variable 3): -1 for none, and -2 for one past core_id_max, which is no variable's.
@ __core_id ( Slice u ) w i a i b → i {
    ? >= a b { ^ -1 } {}
    : ~ i v 0
    : ~ i k a
    ~ < k b {
        : i d - ( slice_byte w k ) 48
        ? | < d 0 > d 9 { ^ -1 } {}
        ? | < v 0 > v / - ( core_id_max ) d 10 { = v -2 } { = v + * v 10 d }
        = k + k 1
    }
    ^ v
}

// The record in `vars` of variable `id` (its last `v` line), or -1.
@ core_var CoreFn fn i id → i {
    : i k ( core_var_pos fn id )
    ? < k 0 { ^ -1 } {}
    ^ ( vec_at [i] . fn vrec k )
}
