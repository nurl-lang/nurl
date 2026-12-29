// words.nu — the core IR as Lean data (AGORA-1029, route (b) of
// docs/dev/TRANSLATION_TRUST.md).
//
// `def ir : C.Elab.IR := [ … ]`: one entry per line of the core IR, each a
// list of its words. A header line (`fn`, `v`, `ty`, `sum`) is split at its
// tabs, since a name or a type may hold spaces or be empty. A statement is
// split at spaces and tabs (`agg` writes its trailing type after a tab). Blank lines are dropped. This is the one step between the
// `.core` text and the term Lean builds (`C.Elab`) that runs outside the
// kernel. It makes no choice: `verify` splits Program.core again and
// compares.
//
// What it prints is Lean data and nothing else: the fixed text around the
// lists, and each word as a number (0.4.0): `nat_lit 0x1`, then the word's bytes
// from its last to its first, two hex digits each, so 256^k + Σ b_i·256^i
// for a word of k bytes b_0 … b_(k-1), and `0x1` for an empty word.
// `C.Elab.wordOf` reads it back into the bytes (`wordOf_encB`: for every
// list of bytes). A number cannot end the list, start a comment or hold a
// line break, and it means the same bytes whatever they are: no escaping,
// and no reading of the file as UTF-8 stands between the core IR and the
// words. The kernel holds such a number as one GMP integer; a string
// literal it builds by one `push` a byte, quadratic in its length
// (docs/dev/TRANSLATION_TRUST.md, "the words as numbers"). A core IR with a
// NUL byte has no words (`cert_words_ok`).
//
// A library function is left out whole (AGORA-1029 steps 4 and 5): the
// translator takes the functions whose file is the standard library's for
// A2's constructs, not bodies to check (tolean.nu's `__emit`), and
// `C.Elab.elabIR` drops them by the same test (`startsB file "stdlib/"`)
// before it reads anything of them but their records: what Lean's reader
// (`C.Elab.readFns`) needs to accept the IR at all. So such a function is
// left out only when the reader would accept its records: its `fn` line's
// count of parameters is a number (`natOf`) and each of its `v` lines is
// one `readVar` reads (`__wd_var_ok`). (Its flags are read of the
// program's own functions only, `C.Elab.fnUnsafe`: a library function's
// say nothing the term asks.) Otherwise its `fn`, `v` and
// `endfn` lines are printed (`__wd_records`), the reader refuses them as
// it would refuse the whole IR, and so does `elabIR`. A line is placed as
// the reader places it, by its words as printed: a line whose first word
// is `fn` opens a function, one whose first word is `endfn` closes it,
// and the function is the library's when its sixth word (the file) starts
// with `stdlib/` and no other function is open. So `elabIR` answers on
// the words as it would on every line (tools/ncore/elab_parity.sh
// compares the two over the corpus; the selftest over IRs the reader
// refuses).
//
// A library function that a function of the program's own calls (a
// `call` statement naming it, `__wd_called`) is the exception
// (AGORA-1187): the term takes it in, assumed by a stub built from its
// signature and summary (`C.Elab.progOfS`, the translator's
// `__fn_stub`), so its records are printed (`__wd_records`) and its body
// is not: the stub reads none of it. Only a conditional certificate's
// words keep them (`cert_words`'s `stubs`): with nothing assumed,
// `progOfS` leaves every library function out, and the records would
// only lengthen the words the kernel reads. And only the ones the
// translation takes in (`cert_words`'s `take`): one whose stub it cannot
// build is left out of the program as one no function of the program's
// own calls, and is left out of the words whole, the same way.
//
// A `sum` line outside every function (where Lean's reader reads it as a
// summary; inside one it is a statement of the body, which `elabIR`
// refuses, and is kept) is left out when its name (its second word) is
// none of the words of the lines kept but those `sum` lines (0.4.0).
// `elabIR` looks a summary up only by a function's own name, a callee's
// name or the function a `let … call f` calls, each a word of a kept line
// that is not such a `sum` line, and a name's summary is its last `sum`
// line, which stays.
// A `sum` line with no name is kept (`topOk` refuses it, as the reader
// does). So `elabIR` answers the same (tools/ncore/elab_parity.sh checks it
// over the corpus; translate_test 1c checks the rule against a Python
// reading of it).
//
// A `line` statement inside a function (the source line a statement
// came from) is left out: every reading of `elabIR` passes it over as it
// passes over nothing at all (`go`'s step, `takesNext`, `stubScan`, the
// marks `markLine` and the literal's holder read past; its word, a
// number, names no variable for `maskAfter` and `lineIds`), and each
// index `elabIR` takes into a body is one it found in that same body. The
// words of a program held one such line for every five to seven others,
// each one more item the kernel read in every pass over its function.
// `elabIR` answers the same (the parity test below; translate_test 1c's
// Python reading of the rule).

// A `prim` line outside every function (a runtime call's signature) is
// left out: `elabIR` reads none (its library calls are its own rules), and
// `topOk` passes every one. A `ty` line outside every function whose type
// is named `%…` or `{ … }` is left out when no printed line could name it
// (`__wd_tyrefs`): `elabIR` and the translator look a type's line up only
// by a name read from such a line (a variable's, a field's or a payload's
// type, a callee's instance name, a member of a result's or an option's
// type), and the closure of those names over the printed `ty` lines is a
// superset of what they read. The words of a program that calls into the
// library are otherwise mostly the library's types and signatures, each
// a line the kernel scans for every name it looks up (AGORA-1187: a
// conditional certificate of a networked example went from 4 s to 15 s
// and to 1.3 GB on them). `elabIR` answers the same (the parity test
// above; translate_test 1c's Python reading of the rule).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`

// A word as a number: `nat_lit 0x1`, then its bytes from the last to the
// first, two hex digits each (256^k + Σ b_i·256^i for its k bytes), which
// `C.Elab.wordOf` reads back into the bytes. (`nat_lit`: a raw literal,
// which Lean elaborates without an `OfNat` instance: a third of the cost.)
@ __wd_num ( Slice u ) t i a i z inout String o → v {
    ( string_push_str o `nat_lit 0x1` )
    : ( Slice u ) hx ( slice_of_str `0123456789abcdef` )
    : ~ i k - z 1
    ~ >= k a {
        : i c ( slice_byte t k )
        ( string_push_char o ( slice_byte hx / c 16 ) )
        ( string_push_char o ( slice_byte hx % c 16 ) )
        = k - k 1
    }
}

// A header line: `fn`, `v`, `ty` or `sum`, then a tab.
@ __wd_pre ( Slice u ) t i a i z s w → b {
    : ( Slice u ) wv ( slice_of_str w )
    : i n ( slice_len [u] wv )
    ? >= + a n z { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte t + a k ) ( slice_byte wv k ) { ^ F } {}
        = k + k 1
    }
    ^ == ( slice_byte t + a n ) 9
}

@ __wd_header ( Slice u ) t i a i z → b {
    ^ | | | ( __wd_pre t a z `fn` ) ( __wd_pre t a z `v` ) ( __wd_pre t a z `ty` ) ( __wd_pre t a z `sum` )
}

// Is t[a, e) the text `w`?
@ __wd_is ( Slice u ) t i a i e s w → b {
    : ( Slice u ) wv ( slice_of_str w )
    : i n ( slice_len [u] wv )
    ? != - e a n { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte t + a k ) ( slice_byte wv k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The word `j` of the line t[a, z) as it is printed (split as in
// `cert_words`), as its start and end; [-1, -1] past its last.
@ __wd_word ( Slice u ) t i a i z b header i j ( Vec i ) se → v {
    : ~ i k a
    : ~ i c 0
    ~ <= k z {
        : ~ i e k
        ? header {
            ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
        } {
            ~ & & < e z != ( slice_byte t e ) 32 != ( slice_byte t e ) 9 { = e + e 1 }
        }
        ? | header > e k {
            ? == c j {
                ( vec_push [i] se k )
                ( vec_push [i] se e )
                ^
            } {}
            = c + c 1
        } {}
        = k + e 1
    }
    ( vec_push [i] se -1 )
    ( vec_push [i] se -1 )
}

// Is t[a, e) a number as `C.Elab.natOf` reads one: one digit at least,
// nothing else? (`small`: and at most 3, as `readVar` wants of a kind)
@ __wd_nat ( Slice u ) t i a i e b small → b {
    ? <= e a { ^ F } {}
    : ~ i k a
    ~ < k e {
        : i c ( slice_byte t k )
        ? | < c 48 > c 57 { ^ F } {}
        = k + k 1
    }
    ? ! small { ^ T } {}
    // the value, leading zeros aside, is one digit 0–3 or none
    : ~ i j a
    ~ & < j e == ( slice_byte t j ) 48 { = j + j 1 }
    ^ | == j e & == - e j 1 <= ( slice_byte t j ) 51
}

// Would `C.Elab.readVar` read the line t[a, z) (its words as printed)?
// `v id kind depth flags …`: id, kind and flags numbers, the kind at most
// 3, and one word at least after the flags.
@ __wd_var_ok ( Slice u ) t i a i z b header → b {
    : ( Vec i ) w ( vec_new [i] )
    : ~ i j 1
    ~ <= j 5 {
        ( __wd_word t a z header j w )
        = j + j 1
    }
    ? < ( vec_at [i] w 8 ) 0 { ^ F } {}
    ^ & & ( __wd_nat t ( vec_at [i] w 0 ) ( vec_at [i] w 1 ) F ) ( __wd_nat t ( vec_at [i] w 2 ) ( vec_at [i] w 3 ) T ) ( __wd_nat t ( vec_at [i] w 6 ) ( vec_at [i] w 7 ) F )
}

// The line t[a, z) as one entry of the list, its words as numbers.
@ __wd_line ( Slice u ) t i a i z b header inout String o inout b first → v {
    ( string_push_str o ? first `\n  [` `,\n  [` )
    = first F
    : ~ i k a
    : ~ b fw T
    ~ <= k z {
        // a word: up to the next separator (a tab in a header line, a
        // space or a tab in a statement); a statement's empty words are
        // dropped (runs of spaces), a header's are kept (an empty name)
        : ~ i e k
        ? header {
            ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
        } {
            ~ & & < e z != ( slice_byte t e ) 32 != ( slice_byte t e ) 9 { = e + e 1 }
        }
        ? | header > e k {
            ? ! fw { ( string_push_str o `, ` ) } {}
            = fw F
            ( __wd_num t k e o )
        } {}
        = k + e 1
    }
    ( string_push_char o 93 )
}

// The end of the line that starts at `a`.
@ __wd_eol ( Slice u ) t i a i n → i {
    : ~ i z a
    ~ & < z n != ( slice_byte t z ) 10 { = z + z 1 }
    ^ z
}

// Is the line t[a, z) blank (spaces only)?
@ __wd_blank ( Slice u ) t i a i z → b {
    : ~ i q a
    ~ < q z {
        ? != ( slice_byte t q ) 32 { ^ F } {}
        = q + q 1
    }
    ^ T
}

// A `line` statement whose operand is a line number alone (`line 42`, as
// nurlc prints it): it names no variable (`v<k>`, C.Elab's `lineIds`).
@ __wd_line_num ( Slice u ) t i a i z b header → b {
    ? ! ( __wd_first t a z header `line` ) { ^ F } {}
    : ( Vec i ) w1 ( vec_new [i] )
    ( __wd_word t a z header 1 w1 )
    ? < ( vec_at [i] w1 0 ) 0 { ^ T } {}
    ? ! ( __wd_nat t ( vec_at [i] w1 0 ) ( vec_at [i] w1 1 ) F ) { ^ F } {}
    : ( Vec i ) w2 ( vec_new [i] )
    ( __wd_word t a z header 2 w2 )
    ^ < ( vec_at [i] w2 0 ) 0
}

// The first word of the line t[a, z) as printed: is it `w`?
@ __wd_first ( Slice u ) t i a i z b header s w → b {
    : ( Vec i ) w0 ( vec_new [i] )
    ( __wd_word t a z header 0 w0 )
    : i s0 ( vec_at [i] w0 0 )
    ^ & >= s0 0 ( __wd_is t s0 ( vec_at [i] w0 1 ) w )
}

// The value of the number t[a, e) (`__wd_nat`'s), -1 for none.
@ __wd_natv ( Slice u ) t i a i e → i {
    ? ! ( __wd_nat t a e F ) { ^ -1 } {}
    : ~ i x 0
    : ~ i k a
    ~ < k e {
        ? > x 100000000 { ^ -1 } {}
        = x + * x 10 - ( slice_byte t k ) 48
        = k + k 1
    }
    ^ x
}

// (AGORA-1187) A top-level `ty` line the kernel reads as it is and asks
// nothing more of: C.Elab's `tyOk` (`ty`, name, class, drops and base, none
// of them `F`; then `A n` and `n` type arguments, none `F`, or nothing; then
// `F n` and `n` name–type pairs; then nothing, or `V n` and `n` variants,
// each a name, a count `k` and `k` types; nothing after), with drops that
// say neither `d` (`dOnlyOf`) nor `k` (a hooked handle, `setupOf`). Only
// such a line may be left out when nothing names its type.
@ __wd_ty_quiet ( Slice u ) t i a i z → b {
    // the line's words, tab separated, each [start, end), read in one
    // pass (as `__wd_word` splits a header line: every tab ends a word, an
    // empty one too)
    : ( Vec i ) ws ( vec_new [i] )
    : ~ i k a
    ~ <= k z {
        : ~ i e k
        ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
        ( vec_push [i] ws k ) ( vec_push [i] ws e )
        = k + e 1
    }
    : i n / ( vec_len [i] ws ) 2
    ? < n 5 { ^ F } {}
    ? ! ( __wd_is t ( vec_at [i] ws 0 ) ( vec_at [i] ws 1 ) `ty` ) { ^ F } {}
    // (a `%` name of bytes the reference scan reads whole, [A-Za-z0-9_.],
    // at least one: `__wd_tyrefs` could not recover one of any other, `%A-B`
    // or `%` alone, from a line naming it, so its line is kept)
    : i na ( vec_at [i] ws 2 )
    : i nz ( vec_at [i] ws 3 )
    // (a `{ … }` name the reference scan reads whole: the `}` closing its
    // first `{` its last byte, as the scan takes a text from a `{` to the
    // `}` that closes it; a name of any other shape, `{ i1, %X{ }`, it
    // could not recover from a line naming it, so its line is kept)
    ? & > nz na == ( slice_byte t na ) 123 {
        : ~ i bd 0
        : ~ i c2 na
        ~ < c2 nz {
            : i b2 ( slice_byte t c2 )
            ? == b2 123 { = bd + bd 1 } {}
            ? == b2 125 { = bd - bd 1 } {}
            ? & == bd 0 < + c2 1 nz { ^ F } {}
            ? < bd 0 { ^ F } {}
            = c2 + c2 1
        }
        ? != bd 0 { ^ F } {}
    } {}
    ? & > nz na == ( slice_byte t na ) 37 {
        ? == nz + na 1 { ^ F } {}
        : ~ i c1 + na 1
        ~ < c1 nz {
            : i b ( slice_byte t c1 )
            ? ! | | | & >= b 65 <= b 90 & >= b 97 <= b 122 & >= b 48 <= b 57 | == b 95 == b 46 { ^ F } {}
            = c1 + c1 1
        }
    } {}
    : ~ i q 1
    ~ < q 5 {
        ? ( __wd_is t ( vec_at [i] ws * q 2 ) ( vec_at [i] ws + * q 2 1 ) `F` ) { ^ F } {}
        = q + q 1
    }
    // drops: neither `d` nor `k`
    : ~ i c ( vec_at [i] ws 6 )
    ~ < c ( vec_at [i] ws 7 ) {
        ? | == ( slice_byte t c ) 100 == ( slice_byte t c ) 107 { ^ F } {}
        = c + c 1
    }
    : ~ i p 5
    ? & < p n ( __wd_is t ( vec_at [i] ws * p 2 ) ( vec_at [i] ws + * p 2 1 ) `A` ) {
        ? >= + p 1 n { ^ F } {}
        : i na ( __wd_natv t ( vec_at [i] ws * + p 1 2 ) ( vec_at [i] ws + * + p 1 2 1 ) )
        ? | < na 0 > + + p 2 na n { ^ F } {}
        = q + p 2
        ~ < q + + p 2 na {
            ? ( __wd_is t ( vec_at [i] ws * q 2 ) ( vec_at [i] ws + * q 2 1 ) `F` ) { ^ F } {}
            = q + q 1
        }
        = p + + p 2 na
    } {}
    // the fields
    ? >= + p 1 n { ^ F } {}
    ? ! ( __wd_is t ( vec_at [i] ws * p 2 ) ( vec_at [i] ws + * p 2 1 ) `F` ) { ^ F } {}
    : i nf ( __wd_natv t ( vec_at [i] ws * + p 1 2 ) ( vec_at [i] ws + * + p 1 2 1 ) )
    ? < nf 0 { ^ F } {}
    = p + + p 2 * 2 nf
    ? > p n { ^ F } {}
    ? == p n { ^ T } {}
    // the variants
    ? >= + p 1 n { ^ F } {}
    ? ! ( __wd_is t ( vec_at [i] ws * p 2 ) ( vec_at [i] ws + * p 2 1 ) `V` ) { ^ F } {}
    : i nv ( __wd_natv t ( vec_at [i] ws * + p 1 2 ) ( vec_at [i] ws + * + p 1 2 1 ) )
    ? < nv 0 { ^ F } {}
    = p + p 2
    : ~ i v 0
    ~ < v nv {
        ? >= + p 1 n { ^ F } {}
        : i k ( __wd_natv t ( vec_at [i] ws * + p 1 2 ) ( vec_at [i] ws + * + p 1 2 1 ) )
        ? < k 0 { ^ F } {}
        = p + + p 2 k
        ? > p n { ^ F } {}
        = v + v 1
    }
    ^ == p n
}

// (AGORA-1187) A top-level `ty` line of a plain scalar (`ty i64 1
// 0------- <base> A 0 F 0 V 0`): a name of neither `%` nor `{` nor `*`,
// no fields, no variants, and drops that say neither `d` nor `k`. The
// translator and `elabIR` never look such a type up by its name (a number
// is one before any `ty` line is read; a pointer type, whose line has the
// field `*`, is not one), and the line is one every reader accepts
// (`tyOk`), so leaving it out changes no answer. (Only the one line of
// its name: the kernel reads a type off the last line of its name,
// `C.Elab.lastTyLine`, so leaving out a later one would answer from an
// earlier one; `__wd_ty_count`.)
@ __wd_scalar_ty ( Slice u ) t i a i z → b {
    : ( Vec i ) w ( vec_new [i] )
    : ~ i j 0
    ~ < j 12 { ( __wd_word t a z T j w ) = j + j 1 }
    // words 0 to 10 there, no word 11
    ? | < ( vec_at [i] w 20 ) 0 >= ( vec_at [i] w 22 ) 0 { ^ F } {}
    ? ! ( __wd_is t ( vec_at [i] w 0 ) ( vec_at [i] w 1 ) `ty` ) { ^ F } {}
    : i n0 ( vec_at [i] w 2 )
    : i n1 ( vec_at [i] w 3 )
    ? <= n1 n0 { ^ F } {}
    : u c0 ( slice_byte t n0 )
    ? | == c0 37 == c0 123 { ^ F } {}
    : ~ i k n0
    ~ < k n1 { ? == ( slice_byte t k ) 42 { ^ F } {} = k + k 1 }
    // name, class, drops and base: none is `F`
    = k 1
    ~ < k 5 { ? ( __wd_is t ( vec_at [i] w * 2 k ) ( vec_at [i] w + * 2 k 1 ) `F` ) { ^ F } {} = k + k 1 }
    = k ( vec_at [i] w 6 )
    ~ < k ( vec_at [i] w 7 ) {
        : u c ( slice_byte t k )
        ? | == c 100 == c 107 { ^ F } {}
        = k + k 1
    }
    ^ & & & & & ( __wd_is t ( vec_at [i] w 10 ) ( vec_at [i] w 11 ) `A` ) ( __wd_is t ( vec_at [i] w 12 ) ( vec_at [i] w 13 ) `0` )
    ( __wd_is t ( vec_at [i] w 14 ) ( vec_at [i] w 15 ) `F` ) ( __wd_is t ( vec_at [i] w 16 ) ( vec_at [i] w 17 ) `0` )
    ( __wd_is t ( vec_at [i] w 18 ) ( vec_at [i] w 19 ) `V` ) ( __wd_is t ( vec_at [i] w 20 ) ( vec_at [i] w 21 ) `0` )
}

// A line kept for the words: its start and end, and whether it is outside
// every function (`top`: where Lean's reader reads a `sum` line as a
// summary; inside a function one is a statement of its body).
@ __wd_keep ( Vec i ) kept i a i z b top → v {
    ( vec_push [i] kept a )
    ( vec_push [i] kept z )
    ( vec_push [i] kept ? top 1 0 )
}

// (AGORA-1187) How many top-level `ty` lines `tyn` counts of the name of
// the `ty` line t[a, z) (its second word as printed, `__wd_word`).
@ __wd_ty_count ( Slice u ) t i a i z b header ( HashMap String i ) tyn → i {
    : ( Vec i ) wn ( vec_new [i] )
    ( __wd_word t a z header 1 wn )
    : i n0 ( vec_at [i] wn 0 )
    ? < n0 0 { ^ 0 } {}
    : String nm ( string_new )
    ( string_push_window nm t n0 - ( vec_at [i] wn 1 ) n0 )
    ^ ?? ( map_get_with [String i s] tyn ( string_data nm ) \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
        T c → c
        F → 0
    }
}

// The words of the line t[a, z) as printed (split as in `__wd_line`, in
// one pass), each put in `seen`.
@ __wd_see ( Slice u ) t i a i z b header ( HashMap String i ) seen → v {
    : ~ i k a
    ~ <= k z {
        : ~ i e k
        ? header {
            ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
        } {
            ~ & & < e z != ( slice_byte t e ) 32 != ( slice_byte t e ) 9 { = e + e 1 }
        }
        ? | header > e k {
            : String w ( string_new )
            ( string_push_window w t k - e k )
            : ?i _o ( map_set [String i] seen w 1 \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String x String y → b { ^ ( eq_string ( string_data x ) ( string_data y ) ) } )
        } {}
        = k + e 1
    }
}

// Is t[s, e) a word in `seen`?
@ __wd_seen ( Slice u ) t i s i e ( HashMap String i ) seen → b {
    : String k ( string_new )
    ( string_push_window k t s - e s )
    ^ ?? ( map_get_with [String i s] seen ( string_data k ) \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
        T _ → T
        F → F
    }
}

// A library function that Lean's reader would refuse, from its `fn` line
// at `a` to `b`: printed as step 4 printed it, its `fn`, `v` and `endfn`
// lines (the ones the reader reads as records), so that `elabIR` refuses
// it as it would on every line. With `calls`, a function a stub may stand
// for, each statement with a `call` word too: `C.Elab.progOfS` reads its
// callees, and its stub names the ones of the program (`libCallsBody`), as
// it does on every line (AGORA-1187). A statement is any line but those
// records, a header-shaped one (`sum\tcall\tf`) too, split as the reader
// splits it.
@ __wd_records ( Slice u ) t i a i b b calls ( Vec i ) kept → v {
    : i n ( slice_len [u] t )
    : ~ i p a
    ~ < p b {
        : i q ( __wd_eol t p n )
        ? ! ( __wd_blank t p q ) {
            : b h ( __wd_header t p q )
            ? | | | ( __wd_first t p q h `fn` ) ( __wd_first t p q h `v` ) ( __wd_first t p q h `endfn` ) & calls ( __wd_has_call t p q h ) { ( __wd_keep kept p q F ) } {}
        } {}
        = p + q 1
    }
}

// Is a word of the statement t[a, z) `call`? Split as `__wd_word` splits
// it: a header-shaped line at tabs, any other at spaces and tabs.
@ __wd_has_call ( Slice u ) t i a i z b header → b {
    : ~ i k a
    ~ < k z {
        : ~ i e k
        ? header {
            ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
        } {
            ~ & & < e z != ( slice_byte t e ) 32 != ( slice_byte t e ) 9 { = e + e 1 }
        }
        ? & > e k ( __wd_is t k e `call` ) { ^ T } {}
        = k + e 1
    }
    ^ F
}

// A byte of a name: a letter, a digit, `_` or `.`.
@ __wd_idch i c → b {
    ^ | | | | & >= c 48 <= c 57 & >= c 65 <= c 90 & >= c 97 <= c 122 == c 95 == c 46
}

// Every name the line t[a, z) could name a type by, put in `m` with a `%`
// before it: each maximal run of name bytes, and each part of the run
// between separators (`__`, `.`, read from the left), joined as the run
// spells them: `vec_push__Foo` gives `%vec_push`, `%Foo` and the whole;
// `%Vec__Bar` gives `%Vec`, `%Bar` and the whole. A superset of the names
// the translator and `elabIR` look a type's line up by, which they read
// from the line (a variable's type, a field's, a callee's instance name).
// Also each text from a `{` to the `}` that closes it, as is: a result's,
// an option's or a closure's type, which they look up by its text, the
// types inside it included. Whether any name was new.
@ __wd_tyrefs ( Slice u ) t i a i z ( HashMap String i ) m ( Vec String ) fresh → b {
    : ~ b added F
    // (braces nested more than 32 deep, which no core IR nurlc writes
    // has, would make each nested text a name, scanned from its `{`: a
    // cost the square of the depth. The line names `%*` instead, which
    // keeps every `ty` line printed)
    : ~ i bd 0
    : ~ i bm 0
    : ~ i k a
    ~ < k z {
        : i c0 ( slice_byte t k )
        ? == c0 123 { = bd + bd 1 ? > bd bm { = bm bd } {} } {}
        // (a `}` with none open is not a level below the first: the
        // depth stays at 0, so unmatched closing braces hide no nesting
        // after them)
        ? & == c0 125 > bd 0 { = bd - bd 1 } {}
        = k + k 1
    }
    ? > bm 32 {
        // (a name new to `m` goes into `fresh` too: the walk of the
        // caller takes each once, AGORA-1187)
        : b herewas0 ?? ( map_get_with [String i s] m `%*` \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
            T _ → T
            F → F
        }
        ? ! herewas0 {
            ( vec_push [String] fresh ( string_from `%*` ) )
            : ?i _owas0 ( map_set [String i] m ( string_from `%*` ) 1 \ String a → i { ^ ( hash_string ( string_data a ) ) } \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
            = added T
        } {}
    } {}
    = k ? > bm 32 z a
    ~ < k z {
        ? == ( slice_byte t k ) 123 {
            : ~ i d 0
            : ~ i q k
            : ~ i close -1
            ~ & < q z < close 0 {
                : i c ( slice_byte t q )
                ? == c 123 { = d + d 1 } {}
                ? == c 125 {
                    = d - d 1
                    ? == d 0 { = close q } {}
                } {}
                = q + q 1
            }
            ? >= close 0 {
                : String w ( string_new )
                ( string_push_window w t k + - close k 1 )
                // (a name new to `m` goes into `fresh` too: the walk of the
                // caller takes each once, AGORA-1187)
                : b herewas ?? ( map_get_with [String i s] m ( string_data w ) \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
                    T _ → T
                    F → F
                }
                ? ! herewas {
                    ( vec_push [String] fresh ( string_clone w ) )
                    : ?i _owas ( map_set [String i] m w 1 \ String a → i { ^ ( hash_string ( string_data a ) ) } \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
                    = added T
                } {}
            } {}
        } {}
        = k + k 1
    }
    = k a
    ~ < k z {
        ? ( __wd_idch ( slice_byte t k ) ) {
            : ~ i e k
            ~ & < e z ( __wd_idch ( slice_byte t e ) ) { = e + e 1 }
            // the parts: [starts[i], ends[i])
            : ( Vec i ) starts ( vec_new [i] )
            : ( Vec i ) ends ( vec_new [i] )
            ( vec_push [i] starts k )
            : ~ i q k
            ~ < q e {
                : i c ( slice_byte t q )
                ? == c 46 {
                    ( vec_push [i] ends q )
                    ( vec_push [i] starts + q 1 )
                    = q + q 1
                } {
                    ? & & == c 95 < + q 1 e == ( slice_byte t + q 1 ) 95 {
                        ( vec_push [i] ends q )
                        ( vec_push [i] starts + q 2 )
                        = q + q 2
                    } { = q + q 1 }
                }
            }
            ( vec_push [i] ends e )
            : i np ( vec_len [i] starts )
            // (a run of more than 32 parts, which no core IR nurlc writes
            // has, would make one name per span of them, a number of names
            // the square of its parts: it names `%*`, which keeps every
            // `ty` line printed instead, `__wd_all_named`)
            : ~ i x ? > np 32 np 0
            ? > np 32 {
                // (a name new to `m` goes into `fresh` too: the walk of the
                // caller takes each once, AGORA-1187)
                : b herewas ?? ( map_get_with [String i s] m `%*` \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
                    T _ → T
                    F → F
                }
                ? ! herewas {
                    ( vec_push [String] fresh ( string_from `%*` ) )
                    : ?i _owas ( map_set [String i] m ( string_from `%*` ) 1 \ String a → i { ^ ( hash_string ( string_data a ) ) } \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
                    = added T
                } {}
            } {}
            ~ < x np {
                : ~ i y x
                ~ < y np {
                    : i ps ( vec_at [i] starts x )
                    : i pe ( vec_at [i] ends y )
                    : String w ( string_from `%` )
                    ? > pe ps { ( string_push_window w t ps - pe ps ) } {}
                    // (a name new to `m` goes into `fresh` too: the walk of the
                    // caller takes each once, AGORA-1187)
                    : b herewas ?? ( map_get_with [String i s] m ( string_data w ) \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
                        T _ → T
                        F → F
                    }
                    ? ! herewas {
                        ( vec_push [String] fresh ( string_clone w ) )
                        : ?i _owas ( map_set [String i] m w 1 \ String a → i { ^ ( hash_string ( string_data a ) ) } \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
                        = added T
                    } {}
                    = y + y 1
                }
                = x + x 1
            }
            = k e
        } { = k + k 1 }
    }
    ^ added
}

// (AGORA-1187) The words after each `call` word of the statement t[a, z),
// each put in `m`, as `C.Elab.callNames` reads them: split as `__wd_word`
// splits it, a header-shaped line at tabs (an empty word is one), any
// other at spaces and tabs.
@ __wd_calls ( Slice u ) t i a i z b header ( HashMap String i ) m → v {
    : ~ b after F
    : ~ i k a
    ~ <= k z {
        : ~ i e k
        ? header {
            ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
        } {
            ~ & & < e z != ( slice_byte t e ) 32 != ( slice_byte t e ) 9 { = e + e 1 }
        }
        ? | header > e k {
            ? after {
                : String w ( string_new )
                ( string_push_window w t k - e k )
                : ?i _o ( map_set [String i] m w 1 \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String x String y → b { ^ ( eq_string ( string_data x ) ( string_data y ) ) } )
                = after F
            } { = after ( __wd_is t k e `call` ) }
        } {}
        = k + e 1
    }
}

// (AGORA-1187) The names the program's own functions call: the word after
// each `call` word of a statement of a function whose file is not the
// standard library's, read where Lean's reader places the lines. A library
// function of such a name is printed as its records (`fn`, `v`, `endfn`),
// not its statements: `C.Elab.progOfS` takes the ones a stub stands for, and
// leaves every library function's statements out.
@ __wd_called ( Slice u ) t i n → ( HashMap String i ) {
    : ( HashMap String i ) m ( map_new [String i] )
    : ~ b own F
    : ~ i depth 0
    : ~ i a 0
    ~ < a n {
        : i z ( __wd_eol t a n )
        ? ! ( __wd_blank t a z ) {
            : b header ( __wd_header t a z )
            ? ( __wd_first t a z header `fn` ) {
                ? == depth 0 {
                    : ( Vec i ) w5 ( vec_new [i] )
                    ( __wd_word t a z header 5 w5 )
                    : i s5 ( vec_at [i] w5 0 )
                    = own ! & >= s5 0 & >= - ( vec_at [i] w5 1 ) s5 7 ( __wd_is t s5 + s5 7 `stdlib/` )
                } { = own F }
                = depth + depth 1
            } {
                ? ( __wd_first t a z header `endfn` ) {
                    ? > depth 0 { = depth - depth 1 } {}
                    = own F
                } {
                    // every line of the function but its `v` lines is a
                    // statement to Lean's reader (`readIn`), a header-shaped
                    // `sum` or `ty` line too
                    ? & own ! ( __wd_first t a z header `v` ) { ( __wd_calls t a z header m ) } {}
                    // (AGORA-1639) …and the function an `init` line has the
                    // entry call before `main`
                    ? & == depth 0 ( __wd_first t a z header `init` ) {
                        : ( Vec i ) w2 ( vec_new [i] )
                        ( __wd_word t a z header 2 w2 )
                        : i s2 ( vec_at [i] w2 0 )
                        ? >= s2 0 {
                            : String nm ( string_new )
                            ( string_push_window nm t s2 - ( vec_at [i] w2 1 ) s2 )
                            : ?i _i ( map_set [String i] m nm 1 \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String x String y → b { ^ ( eq_string ( string_data x ) ( string_data y ) ) } )
                        } {}
                    } {}
                }
            }
        } {}
        = a + z 1
    }
    ^ m
}

// The Lean source of `core` as words. `stubs`: the term takes the called
// library functions in as stubs (a conditional certificate, `elabIRCond`),
// so their records are printed; otherwise (`elabIR`, whose `progOfS` with
// nothing assumed leaves every library function out) they are left out
// with the rest of the library's, which the term never reads.
// `only`: and of those, only the ones named in `take`, the translation's
// stubs (`cert_lib_names`); a called library function the translation
// leaves out (its stub cannot be built: `__emit`'s first pass, `elabLTA`'s)
// is left out whole, as one no function of the program's own calls. The
// term reads nothing of it but its records either way: `progOfS` leaves it
// out of the program, so a translated call of it is refused (`callS` finds
// no such function) and a stub's call of it is read off its summary
// (`stubRv`), as of any library function outside the program, and
// `elabLTA`'s first pass, finding every library function it reads
// stubbable, makes the program once (AGORA-1187: the networked examples'
// words were mostly such functions' records, and their first pass the
// half of the kernel's time).
// `bodies` (AGORA-1305): the term reads the bodies of the library functions
// it takes in (one with nothing assumed, C.Elab's `bw`), so one whose body
// the IR holds whole is printed whole.
@ cert_words s core b stubs b only ( Vec String ) take b bodies → String {
    : ( Slice u ) t ( slice_of_str core )
    : i n ( slice_len [u] t )
    : ~ String o ( string_with_cap + n / n 2 )
    ( string_push_str o `def ir : C.Elab.IR := [` )
    : ~ b first T
    // inside a function, as Lean's reader places the lines; inside one of
    // the library's (opened at `lib_a`, outside any other function): it is
    // left out whole, if the reader would read it (`lib_ok`)
    : ~ b in_fn F
    : ~ b in_lib F
    : ~ b lib_ok F
    // (AGORA-1187) the open library function is one the program's own call
    : ~ b lib_call F
    : ( HashMap String i ) called ? stubs ( __wd_called t n ) ( map_new [String i] )
    : ( HashMap String i ) taken ( map_new [String i] )
    : ~ i tk 0
    ~ < tk ( vec_len [String] take ) {
        : ?i _o ( map_set [String i] taken ( string_clone ( vec_at [String] take tk ) ) 1 \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String x String y → b { ^ ( eq_string ( string_data x ) ( string_data y ) ) } )
        = tk + tk 1
    }
    : ~ i lib_a 0
    // how many functions are open, as Lean's reader counts them: a line
    // read at depth 0 is outside every function
    : ~ i depth 0
    : ( Vec i ) kept ( vec_new [i] )
    : ~ i a 0
    ~ < a n {
        : i z ( __wd_eol t a n )
        ? ! ( __wd_blank t a z ) {
            : b header ( __wd_header t a z )
            : b is_fn ( __wd_first t a z header `fn` )
            : b is_end ( __wd_first t a z header `endfn` )
            : b top == depth 0
            ? is_fn { = depth + depth 1 } { ? & is_end > depth 0 { = depth - depth 1 } {} }
            : ~ b keep T
            ? & in_lib is_fn {
                // a function opened inside the library's: the reader refuses
                ( __wd_records t lib_a a F kept )
                = in_lib F
            } {}
            ? in_lib {
                = keep F
                ? is_end {
                    ? | ! lib_ok lib_call { ( __wd_records t lib_a + z 1 & lib_ok lib_call kept ) } {}
                    = in_fn F
                    = in_lib F
                } {
                    ? & ( __wd_first t a z header `v` ) ! ( __wd_var_ok t a z header ) { = lib_ok F } {}
                }
            } {
                ? is_fn {
                    : ( Vec i ) w5 ( vec_new [i] )
                    ( __wd_word t a z header 5 w5 )
                    : i s5 ( vec_at [i] w5 0 )
                    : i e5 ( vec_at [i] w5 1 )
                    ? & & ! in_fn >= s5 0 & >= - e5 s5 7 ( __wd_is t s5 + s5 7 `stdlib/` ) {
                        : ( Vec i ) w3 ( vec_new [i] )
                        ( __wd_word t a z header 3 w3 )
                        = in_lib T
                        = lib_ok ( __wd_nat t ( vec_at [i] w3 0 ) ( vec_at [i] w3 1 ) F )
                        : ( Vec i ) w1 ( vec_new [i] )
                        ( __wd_word t a z header 1 w1 )
                        = lib_call & & stubs >= ( vec_at [i] w1 0 ) 0 ( __wd_seen t ( vec_at [i] w1 0 ) ( vec_at [i] w1 1 ) called )
                        // (AGORA-1305: with `only`, exactly the ones the term
                        // takes in; reading library bodies, also those only a
                        // library function it takes in calls)
                        ? & & & stubs only >= ( vec_at [i] w1 0 ) 0 | bodies lib_call { = lib_call ( __wd_seen t ( vec_at [i] w1 0 ) ( vec_at [i] w1 1 ) taken ) } {}
                        = lib_a a
                        = keep F
                        // (AGORA-1305) one the term takes in whose body the IR
                        // holds whole (its flags do not say raw memory, 2:
                        // `__lib_body_whole`) is printed as the program's own
                        // are, its statements too: the term may translate it
                        // (C.Elab's `bodyWholeB`). (AGORA-1307: one that calls
                        // a foreign function, 4, too: whether each is one of
                        // numbers alone is C.Elab's to read in the body, so
                        // it is never cut where C.Elab may take it whole. The
                        // term takes one in so only where the translator
                        // found it whole, `__emit`.)
                        ? & & & bodies only lib_call lib_ok {
                            : ( Vec i ) w6 ( vec_new [i] )
                            ( __wd_word t a z header 6 w6 )
                            : i fl ( __wd_natv t ( vec_at [i] w6 0 ) ( vec_at [i] w6 1 ) )
                            : i rawbits ? < fl 0 2 & fl 2
                            ? == rawbits 0 {
                                = in_lib F
                                = keep T
                            } {}
                        } {}
                    } {}
                    = in_fn T
                } {
                    ? is_end { = in_fn F } {}
                }
            }
            // (a `line` statement inside a function whose operand is a line
            // number, as nurlc prints it: every reading of `elabIR` passes
            // it over, see the header. One whose operand is anything else
            // is kept: the check after a drop reads every word of the lines
            // after it for a variable, `lineIds`, and refuses on one)
            ? & & keep ! top ( __wd_line_num t a z header ) { = keep F } {}
            ? keep { ( __wd_keep kept a z top ) } {}
        } {}
        = a + z 1
    }
    // a library function left open: the reader refuses
    ? in_lib { ( __wd_records t lib_a n F kept ) } {}
    // The words of every kept line but the top-level `sum` lines: the only
    // names `elabIR` looks a summary up by (a function's own, its callees',
    // a `let`'s called one). A top-level `sum` line whose name is none of
    // them is left out; one with no name is kept (`topOk` refuses it), and
    // so is a `sum` line inside a function (a statement of its body, which
    // the reader refuses).
    : ( HashMap String i ) seen ( map_new [String i] )
    : i nk ( vec_len [i] kept )
    : ~ i r 0
    ~ < r nk {
        : i ka ( vec_at [i] kept r )
        : i kz ( vec_at [i] kept + r 1 )
        : b h ( __wd_header t ka kz )
        // (nor a top-level `prim` line, which is not printed)
        ? ! & == ( vec_at [i] kept + r 2 ) 1 | ( __wd_first t ka kz h `sum` ) ( __wd_first t ka kz h `prim` ) { ( __wd_see t ka kz h seen ) } {}
        = r + r 3
    }
    // A top-level `ty` line of a type named `%…` or `{ … }` is printed
    // only when a printed line could name it (`__wd_tyrefs`): one of the
    // other printed lines, or the line of a type printed so far, until
    // none is added.
    // The translator and `elabIR` read a type's line only by a name they
    // read on such a line, so a line none names is one neither reads: the
    // words of a program that calls into the library are mostly the
    // library's types otherwise, each a scan the kernel makes for every
    // type it looks up. (`tym`: 0 for a line printed as before, 1 for such
    // a `ty` line not yet named, 2 for one named, 3 for a plain scalar's,
    // `__wd_scalar_ty`, never printed.)
    : ( HashMap String i ) tyref ( map_new [String i] )
    : ( Vec i ) tym ( vec_new [i] )
    // (AGORA-1187) the names new to `tyref`, in the order they came, each
    // once; and the `ty` lines that may be left out, by their name: the
    // first of a name in `byname`, the next of it in `tnext`
    : ( Vec String ) fresh ( vec_new [String] )
    : ( HashMap String i ) byname ( map_new [String i] )
    : ( Vec i ) tnext ( vec_new [i] )
    : i nk0 ( vec_len [i] kept )
    // (the top-level `ty` lines of each name, counted: a plain scalar's line
    // is left out only where it is the one line of its name)
    : ( HashMap String i ) tyn ( map_new [String i] )
    : ~ i rc 0
    ~ < rc nk0 {
        : i ca ( vec_at [i] kept rc )
        : i cz ( vec_at [i] kept + rc 1 )
        : b ch ( __wd_header t ca cz )
        ? & == ( vec_at [i] kept + rc 2 ) 1 ( __wd_first t ca cz ch `ty` ) {
            : ( Vec i ) wc ( vec_new [i] )
            ( __wd_word t ca cz ch 1 wc )
            : i sc ( vec_at [i] wc 0 )
            ? >= sc 0 {
                : i c0 ( __wd_ty_count t ca cz ch tyn )
                : String cn ( string_new )
                ( string_push_window cn t sc - ( vec_at [i] wc 1 ) sc )
                : ?i _oc ( map_set [String i] tyn cn + c0 1 \ String a → i { ^ ( hash_string ( string_data a ) ) } \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
            } {}
        } {}
        = rc + rc 3
    }
    : ~ i r0 0
    ~ < r0 nk0 {
        : i ka ( vec_at [i] kept r0 )
        : i kz ( vec_at [i] kept + r0 1 )
        : b h ( __wd_header t ka kz )
        : ~ i mk 0
        ? & == ( vec_at [i] kept + r0 2 ) 1 ( __wd_first t ka kz h `ty` ) {
            : ( Vec i ) w1 ( vec_new [i] )
            ( __wd_word t ka kz h 1 w1 )
            : i s1 ( vec_at [i] w1 0 )
            // (only a line the kernel reads as it is: `tyOk`'s shape, and
            // drops that say neither `d` nor `k`, which `dOnlyOf` and the
            // hooked handles' check read on every line, named or not. A line
            // the kernel refuses stays, so its refusal does)
            ? & & >= s1 0 & > ( vec_at [i] w1 1 ) s1 | == ( slice_byte t s1 ) 37 == ( slice_byte t s1 ) 123 ( __wd_ty_quiet t ka kz ) { = mk 1 } {}
            ? & ( __wd_scalar_ty t ka kz ) == ( __wd_ty_count t ka kz h tyn ) 1 { = mk 3 } {}
        } {}
        ( vec_push [i] tym mk )
        ( vec_push [i] tnext -1 )
        ? == mk 1 {
            : ( Vec i ) wn ( vec_new [i] )
            ( __wd_word t ka kz h 1 wn )
            : String nm ( string_new )
            ( string_push_window nm t ( vec_at [i] wn 0 ) - ( vec_at [i] wn 1 ) ( vec_at [i] wn 0 ) )
            : i q0 / r0 3
            ?? ( map_get_with [String i s] byname ( string_data nm ) \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
                T h0 → { ( vec_put [i] tnext q0 h0 ) }
                F → {}
            }
            : ?i _ob ( map_set [String i] byname nm q0 \ String a → i { ^ ( hash_string ( string_data a ) ) } \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
        } {}
        // (only the lines printed name a type: not a top-level `prim`
        // line, nor a top-level `sum` line left out, below)
        : ~ b seed == mk 0
        ? == ( vec_at [i] kept + r0 2 ) 1 {
            ? ( __wd_first t ka kz h `prim` ) { = seed F } {}
            ? ( __wd_first t ka kz h `sum` ) {
                : ( Vec i ) ws1 ( vec_new [i] )
                ( __wd_word t ka kz h 1 ws1 )
                : i ss1 ( vec_at [i] ws1 0 )
                ? & >= ss1 0 ! ( __wd_seen t ss1 ( vec_at [i] ws1 1 ) seen ) { = seed F } {}
            } {}
        } {}
        ? seed { : b _a ( __wd_tyrefs t ka kz tyref fresh ) } {}
        = r0 + r0 3
    }
    // (each name new to `tyref` once, in turn: the lines of that name not
    // yet named are named, and the names they print go on the list. Each
    // name is looked up once, not each line once a pass: a chain of `ty`
    // lines each naming the one before costs its length, not its square)
    : ~ i fi 0
    ~ < fi ( vec_len [String] fresh ) {
        : ~ i q ?? ( map_get_with [String i s] byname ( string_data ( vec_at [String] fresh fi ) ) \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
            T h0 → h0
            F → -1
        }
        ~ >= q 0 {
            ? == ( vec_at [i] tym q ) 1 {
                ( vec_put [i] tym q 2 )
                : b _g ( __wd_tyrefs t ( vec_at [i] kept * q 3 ) ( vec_at [i] kept + * q 3 1 ) tyref fresh )
            } {}
            = q ( vec_at [i] tnext q )
        }
        = fi + fi 1
    }
    // (a run too long to name each span of names every type, `%*`)
    : b all_named ?? ( map_get_with [String i s] tyref `%*` \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) {
        T _ → T
        F → F
    }
    = r 0
    ~ < r nk {
        : i ka ( vec_at [i] kept r )
        : i kz ( vec_at [i] kept + r 1 )
        : b h ( __wd_header t ka kz )
        : ~ b out T
        ? & == ( vec_at [i] kept + r 2 ) 1 ( __wd_first t ka kz h `sum` ) {
            : ( Vec i ) w1 ( vec_new [i] )
            ( __wd_word t ka kz h 1 w1 )
            : i s1 ( vec_at [i] w1 0 )
            ? & >= s1 0 ! ( __wd_seen t s1 ( vec_at [i] w1 1 ) seen ) { = out F } {}
        } {}
        ? | & == ( vec_at [i] tym / r 3 ) 1 ! all_named == ( vec_at [i] tym / r 3 ) 3 { = out F } {}
        ? & == ( vec_at [i] kept + r 2 ) 1 ( __wd_first t ka kz h `prim` ) { = out F } {}
        ? out { ( __wd_line t ka kz h o first ) } {}
        = r + r 3
    }
    ( string_push_str o `]\n` )
    ^ o
}

// Whether `core` has words: no NUL byte. The words are made from the text
// up to its first NUL (`string_data`), and the bundle hashes the whole
// file, so a NUL would leave the words short of Program.core; no core IR
// holds one. Any other byte is printed as its value: the words are numbers,
// which Lean reads as numbers whatever the bytes (before 0.4.0 they were
// string literals, and a byte that is not UTF-8 read back as U+FFFD, so
// such a core IR had no words).
@ cert_words_ok String core → b {
    : ( Slice u ) t ( string_bytes core )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ < k n {
        ? == ( slice_byte t k ) 0 { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The words `w` (`cert_words`'s text) as a bundle's Elab.lean has them
// (AGORA-1407): each line by the function of its length (`K.l3 a b c` is
// `[a, b, c]`, formal/K/Words.lean), 32 lines a definition, the last ones
// first, `ir` the whole. The same list; written with brackets, Lean spent as
// long again on a term and a type for every word as on the numbers.
@ cert_words_blocks String w → String {
    : ( Slice u ) t ( slice_of_str ( string_data w ) )
    : i n ( slice_len [u] t )
    : String o ( string_with_cap + n 1024 )
    ( string_push_str o `/-! Program.core as words (nurl-cert words), 32 lines a definition and the last\n` )
    ( string_push_str o `    ones first; l3 a b c is [a, b, c] (formal/K/Words.lean). -/\n` )
    // the lines of `w`, each the text between its brackets
    : ( Vec i ) rows ( vec_new [i] )
    : ~ i k ( nurl_str_find ( string_data w ) `:= [` )
    = k + k 4
    ~ < k n {
        ? == ( slice_byte t k ) 91 {
            : ~ i e + k 1
            ~ != ( slice_byte t e ) 93 { = e + e 1 }
            ( vec_push [i] rows + k 1 )
            ( vec_push [i] rows e )
            = k e
        } {}
        = k + k 1
    }
    : i nr / ( vec_len [i] rows ) 2
    // (one definition at least)
    : ~ i b ? == nr 0 0 / - nr 1 32
    ~ >= b 0 {
        ( string_push_str o `noncomputable def ir` )
        ? > b 0 { ( string_push_int o b ) } {}
        ( string_push_str o ` : C.Elab.IR := ` )
        : i from * b 32
        : i to ? < + from 32 nr + from 32 nr
        : b whole == - to from 32
        ( string_push_str o ? whole `K.b32` `[` )
        : ~ i r from
        ~ < r to {
            ? whole { ( string_push_str o `\n  (` ) } { ( string_push_str o ? > r from `,\n  ` `\n  ` ) }
            ( __wd_block_line t ( vec_at [i] rows * r 2 ) ( vec_at [i] rows + * r 2 1 ) o )
            ? whole { ( string_push_char o 41 ) } {}
            = r + r 1
        }
        ? whole {
            ? == to nr { ( string_push_str o ` []` ) } {
                ( string_push_str o ` ir` )
                ( string_push_int o + b 1 )
            }
        } { ( string_push_char o 93 ) }
        ( string_push_str o `\n` )
        = b - b 1
    }
    ( string_push_char o 10 )
    ^ o
}

// The words t[a, z) of one line (`nat_lit 0x1…, nat_lit 0x1…`) as the
// function of their number, eight at a time.
@ __wd_block_line ( Slice u ) t i a i z String o → v {
    // (a word is `nat_lit ` and its digits, two characters between two)
    : ( Vec i ) ws ( vec_new [i] )
    : ~ i k a
    ~ < k z {
        : ~ i e k
        ~ & < e z != ( slice_byte t e ) 44 { = e + e 1 }
        ( vec_push [i] ws k )
        ( vec_push [i] ws e )
        = k + e 2
    }
    : i n / ( vec_len [i] ws ) 2
    ? == n 0 { ( string_push_str o `[]` ) ^ } {}
    : ~ i open 0
    : ~ i i0 0
    ~ < i0 n {
        : i left - n i0
        : i m ? > left 8 8 left
        ? > i0 0 {
            ( string_push_str o ` (` )
            = open + open 1
        } {}
        ( string_push_str o `K.l` )
        ( string_push_int o ? > left 8 9 left )
        : ~ i j i0
        ~ < j + i0 m {
            ( string_push_str o ` (` )
            : i p ( vec_at [i] ws * j 2 )
            ( string_push_window o t p - ( vec_at [i] ws + * j 2 1 ) p )
            ( string_push_char o 41 )
            = j + j 1
        }
        = i0 + i0 m
    }
    ~ > open 0 { ( string_push_char o 41 ) = open - open 1 }
}
