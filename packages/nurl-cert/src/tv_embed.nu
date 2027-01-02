// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
//
// tv_embed.nu — each validated function's body placed in its graph
// (AGORA-1127, formal/D/EmbCert.lean).
//
// For a function whose graph Drops.lean states through a slot map, this
// reads the function's body off Program.lean's term as `D.Tie.SK.ofStmt`
// does, and looks for the positions `D.Tie.embBX` takes (`D.Tie.EAE`): where
// each binding's, scope end's, call's, assignment's and exit's emitted
// operations are in the graph read through the map, and what each position
// promises (the slots that may differ, and those whose flag is off on the
// ideal side). It also decides what the term does not say: the drop flag per
// variable (`own`: a variable an owning slot of the graph stands for), each
// call's registers (read off the graph's loads), the register an owned call
// result is made on, and the registers (`R`: the graph's slots that are no
// variable of the term, and each call's). The record (`D.Tie.FnEmb`) is checked here first by
// a mirror of `D.Tie.FnEmb.ok` that evaluates as Lean's kernel does, so a
// record goes into Drops.lean only when the kernel will accept it, at a cost
// this file bounds; a function it finds none for gets no claim, and
// Drops.lean says why.
//
// How the positions are found. A position is (block, offset) in the graph
// read through the map, always normalized (`__te_adv`): past the end of a
// block with one successor it is the successor's start. A chunk's emitted
// operations are the straight line from its start (`__te_stream`: on
// through an edge into a block with no other predecessor), as few as shadow
// its ideal operations (`D.Tie.shadowB`), then any quiet ones after them. A
// branch starts at the end of a block with two successors, its arms at
// theirs, and both end where they join. A loop's head is where it is
// entered; its promise is found by running the round until the promise
// stops growing. A block's end is where its body ends and its exits land,
// which must be one position. The body as a whole must end at the end of a
// returning block.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`

// A record's text past this many bytes is not stated: Lean's elaborator
// takes about 60 ms a kilobyte of it.
: i TE_REC_MAX 4096
// (bytes a statement's positions take in a record at least, a little under
// the shortest text `__te_eae_text` writes for them: `__te_prescan`)
: i TE_LB_SEQ 20
: i TE_LB_LET 50
: i TE_LB_CALL 70
: i TE_LB_ASSIGN 12

// A body nested deeper than this, statement in statement, gets no record:
// each level is at least one node of the positions (`D.Tie.EAE`), whose
// text is at least 9 bytes (`(.block …)`), so its record would be longer
// than `TE_REC_MAX` (4096 bytes) allows anyway. Reading, placing and
// checking a body recurse as deep as it nests; this bounds that, before any
// of it runs.
: i TE_DEPTH_MAX 456

// ── Program.lean's terms ─────────────────────────────────────────────

// A term over its text `src`, read where it is asked: a node is the byte its
// text starts at, an atom's first byte or a group's opening bracket; a
// group's parts follow its bracket, separated by blanks and commas. `src`
// is the text wrapped in one more pair of brackets, so node 0 is a group of
// the whole text; `cl` has, at each opening bracket's byte, the byte of the
// bracket that closes it; `deep` is how deep brackets nest in it.
: TeTerm {
    String src
    ( Vec i ) cl
    i deep
}

@ __te_punct i c → b {
    ^ | == c 40 | == c 41 | == c 91 | == c 93 | == c 44 | == c 32 | == c 10 | == c 13 == c 9
}

@ __te_none → TeTerm { ^ @ TeTerm { ( string_new ) ( vec_new [i] ) 0 } }

// The term in `text`'s bytes [a, z); none when the brackets do not pair.
@ __te_parse String text i a i z → ?TeTerm {
    : String body ( string_substr text a - z a )
    : String src ( string_with_cap + - z a 2 )
    ( string_push_char src 40 )
    ( string_push_str src ( string_data body ) )
    ( string_push_char src 41 )
    : ( Slice u ) t ( string_bytes src )
    : i n ( slice_len [u] t )
    // (zero where no group opens: a closing bracket is never byte 0)
    : ( Vec i ) cl ( vec_zeroed [i] n )
    : ( Vec i ) open ( vec_new [i] )
    : ~ i deep 0
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? | == c 40 == c 91 {
            ( vec_push [i] open k )
            ? > ( vec_len [i] open ) deep { = deep ( vec_len [i] open ) } {}
        } {
            ? | == c 41 == c 93 {
                ?? ( vec_pop [i] open ) {
                    T o → { ( vec_put [i] cl o k ) }
                    F → { ^ @ ?TeTerm { F } }
                }
                // (only the wrapping bracket closes the whole text)
                ? & == 0 ( vec_len [i] open ) < k - n 1 { ^ @ ?TeTerm { F } } {}
            } {}
        }
        = k + k 1
    }
    ? != 0 ( vec_len [i] open ) { ^ @ ?TeTerm { F } } {}
    ^ @ ?TeTerm { T @ TeTerm { src cl deep } }
}

// Node `n` is a group.
@ __te_isgrp TeTerm tm i n → b {
    ? < n 0 { ^ F } {}
    : i c ( slice_byte ( string_bytes . tm src ) n )
    ^ | == c 40 == c 91
}

// The byte after node `n`: past an atom's last byte, or a group's closing
// bracket.
@ __te_end TeTerm tm i n → i {
    : ( Slice u ) t ( string_bytes . tm src )
    : i len ( slice_len [u] t )
    : i c0 ( slice_byte t n )
    ? | == c0 40 == c0 91 { ^ + ( vec_at [i] . tm cl n ) 1 } {}
    : ~ i e n
    ~ & < e len ! ( __te_punct ( slice_byte t e ) ) { = e + e 1 }
    ^ e
}

// The node at or after byte `k0` in the group it is in; -1: the group ends
// first.
@ __te_next TeTerm tm i k0 → i {
    : ( Slice u ) t ( string_bytes . tm src )
    : i len ( slice_len [u] t )
    : ~ i k k0
    ~ < k len {
        : i c ( slice_byte t k )
        ? | == c 41 == c 93 { ^ -1 } {}
        ? | | == c 40 == c 91 ! ( __te_punct c ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Atom `h`'s length.
@ __te_alen TeTerm tm i h → i { ^ - ( __te_end tm h ) h }

// Node `n`'s constructor node: an atom itself, or a group's first part if
// that is an atom; -1: none.
@ __te_head TeTerm tm i n → i {
    ? < n 0 { ^ -1 } {}
    ? ! ( __te_isgrp tm n ) { ^ n } {}
    : i h ( __te_next tm + n 1 )
    ? | < h 0 ( __te_isgrp tm h ) { ^ -1 } {}
    ^ h
}

// Atom `h` is the text `w`.
@ __te_is TeTerm tm i h s w → b {
    ? < h 0 { ^ F } {}
    : ( Slice u ) v ( slice_of_str w )
    : i m ( slice_len [u] v )
    ? != m ( __te_alen tm h ) { ^ F } {}
    : ( Slice u ) t ( string_bytes . tm src )
    : ~ i j 0
    ~ & < j m == ( slice_byte t + h j ) ( slice_byte v j ) { = j + j 1 }
    ^ == j m
}

// The constructors the body is read by.
: i TC_OTHER 0
: i TC_SKIP 1
: i TC_SEQ 2
: i TC_ITE 3
: i TC_LETV 4
: i TC_WHILE 5
: i TC_BLOCK 6
: i TC_LOOP 7
: i TC_LETCALL 8
: i TC_EXIT 9
: i TC_ASSIGN 10
: i TC_NEW 11
: i TC_EXPR 12
: i TC_VAR 13
: i TC_SINK 14
: i TC_VIEW 15
: i TC_PUSH 16
: i TC_FST 17
: i TC_SND 18
: i TC_FIELD 41
: i TC_BORROW 19
: i TC_EDIT 20
: i TC_PANIC 21
: i TC_AT 22
: i TC_SAT 23
: i TC_INP 24
: i TC_GETL 25
: i TC_GETR 26
: i TC_PAIR 27
: i TC_PACK 28
: i TC_INL 29
: i TC_INR 30
: i TC_FREE 31
: i TC_LIT 32
: i TC_LOCKNEW 33
: i TC_CHANSEND 34
: i TC_CHANRECV 35
: i TC_CHANCLOSE 36
: i TC_LETD 37
: i TC_SLIT 38
: i TC_CALLC 39
: i TC_UNDEF 40

// Node `n`'s constructor, as one of `TC_*`.
@ __te_code TeTerm tm i n → i {
    : i h ( __te_head tm n )
    ? < h 0 { ^ TC_OTHER } {}
    : ( Slice u ) t ( string_bytes . tm src )
    : i a h
    : i m ( __te_alen tm h )
    ? | | < m 3 > m 10 != ( slice_byte t a ) 46 { ^ TC_OTHER } {}
    // (the candidate by length and second byte, then one comparison)
    : i c1 ( slice_byte t + a 1 )
    : i c2 ( slice_byte t + a 2 )
    : ~ i code TC_OTHER
    : ~ s w ``
    ? & == m 3 == c1 97 { = code TC_AT = w `.at` } {}
    ? == m 4 {
        ? & == c1 115 == c2 101 { = code TC_SEQ = w `.seq` } {}
        ? & == c1 115 == c2 97 { = code TC_SAT = w `.sat` } {}
        ? & == c1 115 == c2 110 { = code TC_SND = w `.snd` } {}
        ? == c1 102 { = code TC_FST = w `.fst` } {}
        ? & == c1 105 == c2 116 { = code TC_ITE = w `.ite` } {}
        ? & == c1 105 == c2 110 {
            : i c3 ( slice_byte t + a 3 )
            ? == c3 112 { = code TC_INP = w `.inp` } {}
            ? == c3 108 { = code TC_INL = w `.inl` } {}
            ? == c3 114 { = code TC_INR = w `.inr` } {}
        } {}
        ? == c1 110 { = code TC_NEW = w `.new` } {}
        ? == c1 118 { = code TC_VAR = w `.var` } {}
        ? & == c1 108 == c2 105 { = code TC_LIT = w `.lit` } {}
    } {}
    ? == m 5 {
        ? & == c1 115 == c2 107 { = code TC_SKIP = w `.skip` } {}
        ? & == c1 115 == c2 105 { = code TC_SINK = w `.sink` } {}
        ? & == c1 115 == c2 108 { = code TC_SLIT = w `.slit` } {}
        ? & == c1 108 == c2 101 {
            ? == ( slice_byte t + a 4 ) 100 { = code TC_LETD = w `.letd` } { = code TC_LETV = w `.letv` }
        } {}
        ? & == c1 108 == c2 111 { = code TC_LOOP = w `.loop` } {}
        ? & == c1 118 == c2 105 { = code TC_VIEW = w `.view` } {}
        ? & == c1 112 == c2 117 { = code TC_PUSH = w `.push` } {}
        ? & == c1 112 == c2 97 {
            : i c3 ( slice_byte t + a 3 )
            ? == c3 105 { = code TC_PAIR = w `.pair` } {}
            ? == c3 99 { = code TC_PACK = w `.pack` } {}
        } {}
        ? & == c1 102 == c2 114 { = code TC_FREE = w `.free` } {}
        ? & == c1 101 == c2 100 { = code TC_EDIT = w `.edit` } {}
        ? & == c1 103 == c2 101 {
            ? == ( slice_byte t + a 4 ) 108 { = code TC_GETL = w `.getl` } { = code TC_GETR = w `.getr` }
        } {}
        ? & == c1 101 == c2 120 {
            ? == ( slice_byte t + a 3 ) 105 { = code TC_EXIT = w `.exit` } { = code TC_EXPR = w `.expr` }
        } {}
    } {}
    ? == m 6 {
        ? & == c1 102 == c2 105 { = code TC_FIELD = w `.field` } {}
        ? == c1 119 { = code TC_WHILE = w `.while` } {}
        ? == c1 98 { = code TC_BLOCK = w `.block` } {}
        ? & == c1 112 == c2 97 { = code TC_PANIC = w `.panic` } {}
        ? & == c1 99 == c2 97 { = code TC_CALLC = w `.callc` } {}
        ? == c1 117 { = code TC_UNDEF = w `.undef` } {}
    } {}
    ? == m 7 {
        ? == c1 97 { = code TC_ASSIGN = w `.assign` } {}
        ? == c1 98 { = code TC_BORROW = w `.borrow` } {}
    } {}
    ? == m 8 {
        ? & == c1 108 == c2 101 { = code TC_LETCALL = w `.letcall` } {}
        ? & == c1 108 == c2 111 { = code TC_LOCKNEW = w `.lockNew` } {}
    } {}
    ? == m 9 {
        ? & == c1 99 == c2 104 {
            ? == ( slice_byte t + a 5 ) 83 { = code TC_CHANSEND = w `.chanSend` } { = code TC_CHANRECV = w `.chanRecv` }
        } {}
    } {}
    ? == m 10 {
        ? & == c1 99 == c2 104 { = code TC_CHANCLOSE = w `.chanClose` } {}
    } {}
    ? == code TC_OTHER { ^ TC_OTHER } {}
    ? ( __te_is tm h w ) { ^ code } {}
    ^ TC_OTHER
}

// Node `n`'s constructor's text (for a reason given), empty: none.
@ __te_ctor TeTerm tm i n → String {
    : i h ( __te_head tm n )
    ? < h 0 { ^ ( string_new ) } {}
    ^ ( string_substr . tm src h ( __te_alen tm h ) )
}

// Part `j` of group `n`; -1 when it has none.
@ __te_kid TeTerm tm i n i j → i {
    ? ! ( __te_isgrp tm n ) { ^ -1 } {}
    : ~ i c ( __te_next tm + n 1 )
    : ~ i k 0
    ~ & < k j >= c 0 {
        = c ( __te_next tm ( __te_end tm c ) )
        = k + k 1
    }
    ^ c
}

// The parts of group `n`, in order.
@ __te_kids TeTerm tm i n → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    ? ! ( __te_isgrp tm n ) { ^ o } {}
    : ~ i c ( __te_next tm + n 1 )
    ~ >= c 0 {
        ( vec_push [i] o c )
        = c ( __te_next tm ( __te_end tm c ) )
    }
    ^ o
}

// Node `n` as a number; -1 when it is no digits.
@ __te_num TeTerm tm i n → i {
    ? | < n 0 ( __te_isgrp tm n ) { ^ -1 } {}
    : i m ( __te_alen tm n )
    ? | == m 0 > m 18 { ^ -1 } {}
    : ( Slice u ) t ( string_bytes . tm src )
    : ~ i v 0
    : ~ i j 0
    ~ < j m {
        : i c ( slice_byte t + n j )
        ? ! ( ll_is_digit c ) { ^ -1 } {}
        = v + * v 10 - c 48
        = j + j 1
    }
    ^ v
}

// ── A function of the term ───────────────────────────────────────────

// What the checks read of `def fn<k>`: its body as a term, from its root
// (its parameters' modes and its result are `te_prog`'s).
: TeFn {
    b ok
    TeTerm body
    i root
    // its body has too many statements for a record to state (not parsed)
    b big
}

// The first `pat` in `text` at or after byte `a` and before `z`; -1: none.
@ __te_find String text i a i z s pat → i {
    : ( Slice u ) t ( string_bytes text )
    : ( Slice u ) w ( slice_of_str pat )
    : i m ( slice_len [u] w )
    : ~ i k a
    ~ <= + k m z {
        : ~ i j 0
        ~ & < j m == ( slice_byte t + k j ) ( slice_byte w j ) { = j + j 1 }
        ? == j m { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// The last `pat` in `text` that starts at or after byte `a` and ends at or
// before `z`; -1: none.
@ __te_rfind String text i a i z s pat → i {
    : ( Slice u ) t ( string_bytes text )
    : ( Slice u ) w ( slice_of_str pat )
    : i m ( slice_len [u] w )
    : ~ i k - z m
    ~ >= k a {
        : ~ i j 0
        ~ & < j m == ( slice_byte t + k j ) ( slice_byte w j ) { = j + j 1 }
        ? == j m { ^ k } {}
        = k - k 1
    }
    ^ -1
}

// `t` holds `w` at byte `k` (the slice of `w` made by the caller).
@ __te_word_at ( Slice u ) t i k ( Slice u ) v → b {
    : i m ( slice_len [u] v )
    ? > + k m ( slice_len [u] t ) { ^ F } {}
    : ~ i j 0
    ~ & < j m == ( slice_byte t + k j ) ( slice_byte v j ) { = j + j 1 }
    ^ == j m
}

// Whether `text`'s bytes [a, z) hold more than `lim` of the statements
// `.seq`, `.letv`, `.letcall` and `.assign` (it stops counting there).
@ __te_stmts_over String text i a i z i lim → b {
    : ( Slice u ) t ( string_bytes text )
    : ( Slice u ) w1 ( slice_of_str `.seq ` )
    : ( Slice u ) w2 ( slice_of_str `.letv ` )
    : ( Slice u ) w3 ( slice_of_str `.letcall ` )
    : ( Slice u ) w4 ( slice_of_str `.assign ` )
    : ( Slice u ) w5 ( slice_of_str `.letd ` )
    : ( Slice u ) w6 ( slice_of_str `.callc ` )
    : ~ i n 0
    : ~ i k a
    ~ < k z {
        ? == ( slice_byte t k ) 46 {
            : i c ( slice_byte t + k 1 )
            ? | | | == c 115 == c 108 == c 97 == c 99 {
                ? | | | | | ( __te_word_at t k w1 ) ( __te_word_at t k w2 ) ( __te_word_at t k w3 ) ( __te_word_at t k w4 ) ( __te_word_at t k w5 ) ( __te_word_at t k w6 ) {
                    = n + n 1
                    ? > n lim { ^ T } {}
                } {}
            } {}
        } {}
        = k + k 1
    }
    ^ F
}

// Function `k` of Program.lean `text` (offsets `offs`): its body (its
// parameters and result are `te_prog`'s).
@ te_fn String text ( Vec i ) offs i k → TeFn {
    : TeFn bad @ TeFn { F ( __te_none ) -1 F }
    ? | < k 0 >= + k 1 ( vec_len [i] offs ) { ^ bad } {}
    : i a ( vec_at [i] offs k )
    : i z ( vec_at [i] offs + k 1 )
    : i ba ( __te_find text a z `body := ` )
    ? < ba 0 { ^ bad } {}
    : i bz ( __te_rfind text ba z `, nvars := ` )
    ? < bz ba { ^ bad } {}
    // (each `.seq`, `.letv`, `.letcall` and `.assign` of the body is a node
    // of the body read, and each node one of the positions, at least 5 bytes
    // of text: past `TE_REC_MAX` / 5 of them its record cannot be stated,
    // and the body is not parsed)
    ? ( __te_stmts_over text ba bz / TE_REC_MAX 5 ) { ^ @ TeFn { T ( __te_none ) -1 T } } {}
    ?? ( __te_parse text + ba 8 bz ) {
        T btm → {
            : i r ( __te_kid btm 0 0 )
            ? < r 0 { ^ bad } {}
            ^ @ TeFn { T btm r F }
        }
        F → { ^ bad }
    }
}

// ── What rules a function out before its body is read ────────────────

// `t` holds the text `w` at byte `k`.
@ __te_at ( Slice u ) t i k s w → b {
    : ( Slice u ) v ( slice_of_str w )
    : i m ( slice_len [u] v )
    ? > + k m ( slice_len [u] t ) { ^ F } {}
    : ~ i j 0
    ~ & < j m == ( slice_byte t + k j ) ( slice_byte v j ) { = j + j 1 }
    ^ == j m
}

// What the tag of `m` bytes at byte `k` of `t` (a `.` and its name) is to
// the scan: 0 nothing it looks at; 1 a statement `SK.ofStmt` has no form
// for; 2 `.push`, a statement if two numbers follow (one: an `.edit`'s
// operation, met after its `.edit`); 3 `.letv`; 4 `.assign`; 5 `.edit`
// (`SK.edit`, its record an assignment's), `.free` (`SK.free`) too; 6
// `.letd`; 7 `.callc` (`SK.callc`, its record a call's; `.callcE`, the
// environment handed over, has no form and is 1, AGORA-1248). The
// names are A2's statements' (A2/Syntax.lean) that no other constructor a body holds
// shares (an expression's, a type's, an edit's, a mode's): `push` alone
// does, hence 2.
@ __te_tag_kind ( Slice u ) t i k i m → i {
    ? | < m 5 > m 9 { ^ 0 } {}
    : i c1 ( slice_byte t + k 1 )
    : i c2 ( slice_byte t + k 2 )
    ? == m 5 {
        ? & == c1 102 == c2 114 { ^ ? ( __te_at t k `.free` ) 5 0 } {}
        ? & == c1 112 == c2 117 { ^ ? ( __te_at t k `.push` ) 2 0 } {}
        ? & == c1 108 == c2 101 {
            ? ( __te_at t k `.letv` ) { ^ 3 } {}
            ^ ? ( __te_at t k `.letd` ) 6 0
        } {}
        ? & == c1 101 == c2 100 { ^ ? ( __te_at t k `.edit` ) 5 0 } {}
        ? & == c1 103 == c2 105 { ^ ? ( __te_at t k `.give` ) 1 0 } {}
        ^ 0
    } {}
    ? == m 6 {
        ? & == c1 115 == c2 99 { ^ ? ( __te_at t k `.scope` ) 1 0 } {}
        ? & == c1 114 == c2 98 { ^ ? ( __te_at t k `.rbind` ) 1 0 } {}
        ? & == c1 99 == c2 97 { ^ ? ( __te_at t k `.callc` ) 7 0 } {}
        ? & == c1 116 == c2 97 { ^ ? ( __te_at t k `.takeB` ) 1 0 } {}
        ^ 0
    } {}
    ? == m 7 {
        ? & == c1 97 == c2 115 { ^ ? ( __te_at t k `.assign` ) 4 0 } {}
        ? & == c1 102 == c2 114 { ^ ? ( __te_at t k `.frozen` ) 1 0 } {}
        ? & == c1 108 == c2 101 { ^ ? ( __te_at t k `.letrec` ) 1 0 } {}
        ? & == c1 99 == c2 97 { ^ ? | ( __te_at t k `.catchR` ) ( __te_at t k `.callcE` ) 1 0 } {}
        ? & == c1 117 == c2 110 { ^ ? ( __te_at t k `.unpair` ) 1 0 } {}
        ? & == c1 115 == c2 99 { ^ ? | ( __te_at t k `.scopeD` ) ( __te_at t k `.scopeL` ) 1 0 } {}
        ? & == c1 105 == c2 110 { ^ ? ( __te_at t k `.insert` ) 1 0 } {}
        ^ 0
    } {}
    ? & == m 9 & == c1 119 == c2 105 { ^ ? | ( __te_at t k `.withLock` ) ( __te_at t k `.withElem` ) 1 0 } {}
    ^ 0
}

// The number after the blanks at byte `k0` of `t`; -1: none there.
@ __te_num_at ( Slice u ) t i k0 i z → i {
    : ~ i k k0
    ~ & < k z == ( slice_byte t k ) 32 { = k + k 1 }
    : ~ i v 0
    : i d k
    ~ & < k z ( ll_is_digit ( slice_byte t k ) ) {
        = v + * v 10 - ( slice_byte t k ) 48
        = k + k 1
    }
    ? | == k d > - k d 18 { ^ -1 } {}
    ^ v
}

// Past the blanks, the number and the blanks after it from byte `k0` of
// `t`: the byte there; -1 when no number is there.
@ __te_skip_num ( Slice u ) t i k0 i z → i {
    : ~ i k k0
    ~ & < k z == ( slice_byte t k ) 32 { = k + k 1 }
    : i d k
    ~ & < k z ( ll_is_digit ( slice_byte t k ) ) { = k + k 1 }
    ? == k d { ^ -1 } {}
    ~ & < k z == ( slice_byte t k ) 32 { = k + k 1 }
    ^ k
}

// The first thing in the body in `text`'s bytes [a, z) that rules its
// record out, as its reason reads, found by one pass over the text with
// nothing built: a statement `SK.ofStmt` has no form for, or a binding's
// or an assignment's right-hand side it has none for; or, where it meets
// none of those, a binding to a
// new value of a variable no slot of the graph is tied to (`vars`: the
// slot map's variables), whose `new` no emitted operation can shadow (an
// ideal `new x` is matched only by an emitted `new x`, which the graph
// read through the map names only for a slot tied to `x`: the map has an
// entry for each slot of the graph, `tv_slot_maps`); or statements
// whose positions alone outgrow a record of `TE_REC_MAX` bytes. Each
// `.seq`, `.letv`, `.letcall`, `.assign` and statement `.push` of the body
// has its own positions in the record (`D.Tie.embBX` matches `SK.seq` with
// `EAE.seq`, a binding with `.bind` over `.scope`, a call's binding with
// `.bind` over `.scope` over `.seq .skip`, an assignment or a push with
// `.assign`), whose text
// `__te_eae_text` writes in at least 24, 55, 84 and 12 bytes; the pass
// adds up a little less (`TE_LB_*`). Empty: none found (the body is
// then read in full, which may still stop). The text
// is A2's term in prefix order, so the first such tag is the first such
// construct the read meets, and a tag of a statement name no other
// constructor shares stands for a statement wherever it is.
@ __te_prescan String text i a i z ( Vec i ) vars → String {
    : ( Slice u ) t ( string_bytes text )
    // (the first binding to a new value no slot is tied to: the reason only
    // where the read meets nothing it has no form for, which says more -
    // `chan_new`'s queue is bound so, and the `.lockNew` it goes into is no
    // form of SK.ofStmt's, AGORA-1207)
    : ~ String noslot ( string_new )
    : ~ b has_locknew F
    : ~ i lb 0
    : ~ i k a
    ~ < k z {
        ? == ( slice_byte t k ) 46 {
            : ~ i e + k 1
            ~ & < e z ! ( __te_punct ( slice_byte t e ) ) { = e + e 1 }
            : i kind ( __te_tag_kind t k - e k )
            : i w ? | == kind 3 == kind 6 TE_LB_LET ? | == kind 4 == kind 5 TE_LB_ASSIGN ? & == - e k 4 ( __te_at t k `.seq` ) TE_LB_SEQ ? & == - e k 8 ( __te_at t k `.letcall` ) TE_LB_CALL ? == kind 7 TE_LB_CALL 0
            ? > w 0 {
                = lb + lb w
                ? > lb TE_REC_MAX { ^ ( string_from `its record is too long to state` ) } {}
            } {}
            ? == kind 1 {
                : String w ( string_from `SK.ofStmt does not read its body: a statement ` )
                ( string_push_str w ( string_data ( string_substr text k - e k ) ) )
                ^ w
            } {}
            ? == kind 2 {
                // (a statement `.push x y`, `SK.push`: its record is an
                // assignment's)
                : i f ( __te_skip_num t e z )
                ? & >= f 0 & < f z ( ll_is_digit ( slice_byte t f ) ) {
                    = lb + lb TE_LB_ASSIGN
                    ? > lb TE_REC_MAX { ^ ( string_from `its record is too long to state` ) } {}
                } {}
            } {}
            ? | == kind 3 == kind 4 {
                // the right-hand side: after the variable, `(.<tag>` or `.<tag>`
                : ~ i f ( __te_skip_num t e z )
                ? & >= f 0 & < f z == ( slice_byte t f ) 40 { = f + f 1 } {}
                ? & >= f 0 & < f z == ( slice_byte t f ) 46 {
                    : ~ i g + f 1
                    ~ & < g z ! ( __te_punct ( slice_byte t g ) ) { = g + g 1 }
                    : b ok ? == kind 3 | | | | | | ( __te_at t f `.new ` ) ( __te_at t f `.undef ` ) ( __te_at t f `.expr ` ) ( __te_at t f `.var ` ) | | | | ( __te_at t f `.view ` ) ( __te_at t f `.fst ` ) ( __te_at t f `.field ` ) ( __te_at t f `.snd ` ) | | ( __te_at t f `.borrow ` ) ( __te_at t f `.at ` ) | | ( __te_at t f `.sat ` ) ( __te_at t f `.getl ` ) | ( __te_at t f `.getr ` ) ( __te_at t f `.slit ` ) | | | ( __te_at t f `.pair ` ) ( __te_at t f `.pack ` ) ( __te_at t f `.inl ` ) ( __te_at t f `.inr ` ) | | | ( __te_at t f `.lockNew ` ) ( __te_at t f `.chanSend ` ) ( __te_at t f `.chanRecv ` ) ( __te_at t f `.chanClose ` ) | ( __te_at t f `.expr ` ) ( __te_at t f `.var ` )
                    ? ! ok {
                        : String w ( string_from ? == kind 3 `SK.ofStmt does not read its body: a binding of ` `SK.ofStmt does not read its body: an assignment of ` )
                        ( string_push_str w ( string_data ( string_substr text f - g f ) ) )
                        ^ w
                    } {}
                    ? & == kind 3 ( __te_at t f `.lockNew ` ) { = has_locknew T } {}
                    ? & & == kind 3 | ( __te_at t f `.new ` ) ( __te_at t f `.undef ` ) == 0 ( string_len noslot ) {
                        : i x ( __te_num_at t e z )
                        ? & >= x 0 ! ( __te_has vars x ) {
                            = noslot ( string_from `variable ` )
                            ( string_push_int noslot x )
                            ( string_push_str noslot ` is bound to a new value no slot of the graph makes` )
                        } {}
                    } {}
                } {}
            } {}
            ? == kind 6 {
                // `.letd x f r s`: skip variable `x` and destructor fn `f`, then check `r`
                : i f0 ( __te_skip_num t e z )
                : ~ i f ? >= f0 0 ( __te_skip_num t f0 z ) -1
                ? & >= f 0 & < f z == ( slice_byte t f ) 40 { = f + f 1 } {}
                ? & >= f 0 & < f z == ( slice_byte t f ) 46 {
                    : ~ i g + f 1
                    ~ & < g z ! ( __te_punct ( slice_byte t g ) ) { = g + g 1 }
                    : b ok | | | | ( __te_at t f `.pair ` ) ( __te_at t f `.pack ` ) ( __te_at t f `.inl ` ) ( __te_at t f `.inr ` ) ( __te_at t f `.var ` )
                    ? ! ok {
                        : String w ( string_from `SK.ofStmt does not read its body: a destructor binding of ` )
                        ( string_push_str w ( string_data ( string_substr text f - g f ) ) )
                        ^ w
                    } {}
                } {}
            } {}
            = k e
        } {
            = k + k 1
        }
    }
    ? has_locknew { ^ ( string_new ) } {}
    ^ noslot
}

// Why function `p` of Program.lean `text` (definitions at `offs`, whether
// each is assumed at `stub`: `TvMaps`) gets no record, found before its
// body is read; empty: none found. An assumed function's term is a stub,
// not its body, so no embedding is stated for it.
@ __te_pre String text ( Vec i ) offs ( Vec b ) stub i p ( Vec i ) mp → String {
    ? & & >= p 0 < p ( vec_len [b] stub ) ( vec_at [b] stub p ) { ^ ( string_from `its term is a stub (def assumed)` ) } {}
    ? | < p 0 >= + p 1 ( vec_len [i] offs ) { ^ ( string_new ) } {}
    : i a ( vec_at [i] offs p )
    : i z ( vec_at [i] offs + p 1 )
    : i ba ( __te_find text a z `body := ` )
    ? < ba 0 { ^ ( string_new ) } {}
    : i bz ( __te_rfind text ba z `, nvars := ` )
    ? < bz ba { ^ ( string_new ) } {}
    // (the map: its count, then each slot's variable)
    : ( Vec i ) vars ( vec_new [i] )
    : i nm ( vec_len [i] mp )
    : ~ i j 1
    ~ < j nm {
        ( vec_push [i] vars ( vec_at [i] mp j ) )
        = j + j 1
    }
    ^ ( __te_prescan text + ba 8 bz vars )
}

// ── The body, as `D.Tie.SK.ofStmt` reads it ──────────────────────────

: i SKN_SKIP 0
: i SKN_SEQ 1
// (`SKN_LETNEW` with `y = 1`: `SK.letUndef`, an owner bound to `.undef t`)
: i SKN_LETNEW 2
: i SKN_LETEXPR 3
: i SKN_LETVAR 4
: i SKN_SCOPE 5
: i SKN_ITE 6
: i SKN_WHILE 7
: i SKN_LETCALL 8
: i SKN_BLOCK 9
: i SKN_EXIT 10
: i SKN_ASGE 11
: i SKN_ASGV 12
: i SKN_LOOP 13
// `vec_push x y` (`SK.push`): an element that owns nothing appended in place
: i SKN_PUSH 14
// a change of a `Vec`'s elements through a borrow (`SK.edit`): `x` the
// borrow, `y` the element taken in (-1: none, a truncation); the owner's
// slot keeps its block, as a push's does
: i SKN_EDIT 15
// `panic` (`SK.panic`): no run through it ends normally, so it is placed
// anywhere, as an empty body is (`EAE.skip`)
: i SKN_PANIC 16
// an `in` parameter's scope (`SK.rbind`): a borrow bound for the call; no
// exit leaves it, so its body is in the same blocks, and its end is a
// borrowing slot's
: i SKN_RBIND 17
// a heapless compound value binding (`SK.letMake`: `.pair`, `.pack`, `.inl`,
// `.inr`), operands kept in `args`: ideal chunk `put x`, `own = false` on
// result and operands (AGORA-1194)
: i SKN_LETMAKE 18
// `vec_free x` (`SK.free x r`): the `Vec` an owning slot holds is handed
// over through a register and freed, and the slot owns nothing after it
: i SKN_FREE 19
// `chan_new` (`SK.letChanNew q k p x el body`): 4-binding desugaring
// (queue `q`, flag `k`, pair `p`, lock handle `x`), `x` = handle, `y` = 1 if
// `el.isHeapless` else 0, `args` = `[q, k, p]`, `a` = 4 nested scopes (AGORA-1242)
: i SKN_LETCHANNEW 20
// `chan_send a y` (`SK.letChanSend x a y body`): `x` = result, `y` = elem, `f` = chan
: i SKN_LETCHANSEND 21
// `chan_recv` / `chan_try_recv` (`SK.letChanRecv x w a body`): `x` = result, `y` = chan
: i SKN_LETCHANRECV 22
// `chan_close a` (`SK.letChanClose x a body`): `x` = result, `y` = chan
: i SKN_LETCHANCLOSE 23
// destructor literal binding (`SK.letdMake x f mk body`): operands in `args` (AGORA-1245)
: i SKN_LETDMAKE 24
// destructor variable binding (`SK.letdVar x f y body`): `y` = source var (AGORA-1245)
: i SKN_LETDVAR 25
// call through a closure package (`SK.callc x c j σ zs rs body`, AGORA-1248):
// `y` = the package, `f` = the interface σ, `args` = zs
: i SKN_CALLC 26

// The body's nodes. A binding's body is a `scope` node of its variable (a
// call's, a scope over `seq skip k`), as `D.Tie.embBX` reads it.
: TeSk {
    ( Vec i ) kind
    ( Vec i ) x
    ( Vec i ) y
    ( Vec i ) f
    ( Vec ( Vec i ) ) args
    ( Vec i ) a
    ( Vec i ) b
    ( Vec String ) why
}

@ __te_sk_node TeSk sk i kind i x i y i f ( Vec i ) args i a i b → i {
    : i id ( vec_len [i] . sk kind )
    ( vec_push [i] . sk kind kind )
    ( vec_push [i] . sk x x )
    ( vec_push [i] . sk y y )
    ( vec_push [i] . sk f f )
    ( vec_push [( Vec i )] . sk args args )
    ( vec_push [i] . sk a a )
    ( vec_push [i] . sk b b )
    ^ id
}

@ __te_sk_fail TeSk sk String why → i {
    ? == 0 ( vec_len [String] . sk why ) { ( vec_push [String] . sk why why ) } {}
    ^ -1
}

// The variables expression node `n` reads (`A2.Expr.vars`), pushed onto
// `o`: a `.var`, `.len`, `.slen` or `.isl` names one, the rest read their
// parts'.
@ __te_evars TeTerm tm i n ( Vec i ) o → v {
    ? ! ( __te_isgrp tm n ) { ^ } {}
    : String c ( __te_ctor tm n )
    ? | | | ( string_eq c ( string_from `.var` ) ) ( string_eq c ( string_from `.len` ) )
    ( string_eq c ( string_from `.slen` ) ) ( string_eq c ( string_from `.isl` ) ) {
        ( vec_push [i] o ( __te_num tm ( __te_kid tm n 1 ) ) )
        ^
    } {}
    : ( Vec i ) ks ( __te_kids tm n )
    : i nk ( vec_len [i] ks )
    : ~ i k 1
    ~ < k nk { ( __te_evars tm ( vec_at [i] ks k ) o ) = k + k 1 }
}

// `A2.Ty.isHeapless` on type term node `n`.
@ __te_ty_heapless TeTerm tm i n → b {
    ? < n 0 { ^ F } {}
    ? ! ( __te_isgrp tm n ) {
        ^ ( __te_is tm n `.int` )
    } {}
    : String c ( __te_ctor tm n )
    ? | | | | | ( string_eq c ( string_from `.int` ) ) ( string_eq c ( string_from `.slice` ) )
    ( string_eq c ( string_from `.arc` ) ) ( string_eq c ( string_from `.lk` ) )
    ( string_eq c ( string_from `.cell` ) ) ( string_eq c ( string_from `.rguard` ) ) { ^ T } {}
    ? ( string_eq c ( string_from `.dtor` ) ) { ^ ( __te_ty_heapless tm ( __te_kid tm n 2 ) ) } {}
    ? | ( string_eq c ( string_from `.prod` ) ) ( string_eq c ( string_from `.sum` ) ) {
        ^ & ( __te_ty_heapless tm ( __te_kid tm n 1 ) ) ( __te_ty_heapless tm ( __te_kid tm n 2 ) )
    } {}
    ^ F
}

// Whether two term nodes have identical source text.
@ __te_same_term TeTerm tm i a i b → b {
    ? | < a 0 < b 0 { ^ F } {}
    : i ea ( __te_end tm a )
    : i eb ( __te_end tm b )
    ? != - ea a - eb b { ^ F } {}
    : ( Slice u ) t ( string_bytes . tm src )
    : i m - ea a
    : ~ i j 0
    ~ & < j m == ( slice_byte t + a j ) ( slice_byte t + b j ) { = j + j 1 }
    ^ == j m
}

// Statement node `n` of `tm` as a body node; -1 (`why` says what it met)
// where `SK.ofStmt` is `none`.
@ __te_sk_of TeTerm tm TeSk sk i n → i {
    : i c ( __te_code tm n )
    ? == c TC_SKIP { ^ ( __te_sk_node sk SKN_SKIP 0 0 0 ( vec_new [i] ) -1 -1 ) } {}
    ? == c TC_PANIC { ^ ( __te_sk_node sk SKN_PANIC 0 0 0 ( vec_new [i] ) -1 -1 ) } {}
    ? | == c TC_SEQ == c TC_ITE {
        : i o ? == c TC_SEQ 1 2
        : i ra ( __te_sk_of tm sk ( __te_kid tm n o ) )
        ? < ra 0 { ^ -1 } {}
        : i rb ( __te_sk_of tm sk ( __te_kid tm n + o 1 ) )
        ? < rb 0 { ^ -1 } {}
        // (a branch on a literal, `.ite (.lit k) a b`: x is k + 1, the arm
        // A2 takes alone - `EmbE.iteL`; 0 for any other condition)
        : ~ i lx 0
        ? == c TC_ITE {
            : i cn ( __te_kid tm n 1 )
            ? == ( __te_code tm cn ) TC_LIT {
                : i lv ( __te_num tm ( __te_kid tm cn 1 ) )
                ? >= lv 0 { = lx + lv 1 } {}
            } {}
        } {}
        ^ ( __te_sk_node sk ? == c TC_SEQ SKN_SEQ SKN_ITE lx 0 0 ( vec_new [i] ) ra rb )
    } {}
    ? == c TC_LETV {
        : i x ( __te_num tm ( __te_kid tm n 1 ) )
        : i r ( __te_kid tm n 2 )
        : i rc ( __te_code tm r )
        : ~ i kind -1
        : ~ i y 0
        : ( Vec i ) margs ( vec_new [i] )
        ? == rc TC_NEW {
            // Check for `chan_new`'s 4-letv desugaring (`SK.letChanNew`):
            // `.letv q (.new el) (.letv k (.expr (.lit 0)) (.letv p (.pair q k) (.letv y (.lockNew (.prod (.vec el) .int) p) s0)))`
            : i tnode ( __te_kid tm r 1 )
            : i sk1 ( __te_kid tm n 3 )
            ? & >= x 0 == ( __te_code tm sk1 ) TC_LETV {
                : i kv ( __te_num tm ( __te_kid tm sk1 1 ) )
                : i rk ( __te_kid tm sk1 2 )
                : i sp ( __te_kid tm sk1 3 )
                ? & & >= kv 0 == ( __te_code tm rk ) TC_EXPR == ( __te_code tm sp ) TC_LETV {
                    : i ek ( __te_kid tm rk 1 )
                    ? & ( string_eq ( __te_ctor tm ek ) ( string_from `.lit` ) ) == ( __te_num tm ( __te_kid tm ek 1 ) ) 0 {
                        : i pv ( __te_num tm ( __te_kid tm sp 1 ) )
                        : i rp ( __te_kid tm sp 2 )
                        : i sy ( __te_kid tm sp 3 )
                        ? & & >= pv 0 == ( __te_code tm rp ) TC_PAIR == ( __te_code tm sy ) TC_LETV {
                            : i q1 ( __te_num tm ( __te_kid tm rp 1 ) )
                            : i k1 ( __te_num tm ( __te_kid tm rp 2 ) )
                            : i yv ( __te_num tm ( __te_kid tm sy 1 ) )
                            : i ry ( __te_kid tm sy 2 )
                            : i s0 ( __te_kid tm sy 3 )
                            ? & >= yv 0 == ( __te_code tm ry ) TC_LOCKNEW {
                                : i tlk ( __te_kid tm ry 1 )
                                : i p1 ( __te_num tm ( __te_kid tm ry 2 ) )
                                ? & ( string_eq ( __te_ctor tm tlk ) ( string_from `.prod` ) )
                                & ( string_eq ( __te_ctor tm ( __te_kid tm tlk 1 ) ) ( string_from `.vec` ) )
                                ( __te_is tm ( __te_kid tm tlk 2 ) `.int` ) {
                                    : i el1 ( __te_kid tm ( __te_kid tm tlk 1 ) 1 )
                                    ? & & & == x q1 == kv k1 == pv p1 ( __te_same_term tm tnode el1 ) {
                                        ? & & & != x kv != x pv != x yv & & != kv pv != kv yv != pv yv {
                                            : i sb ( __te_sk_of tm sk s0 )
                                            ? < sb 0 { ^ -1 } {}
                                            : i sc4 ( __te_sk_node sk SKN_SCOPE yv 0 0 ( vec_new [i] ) sb -1 )
                                            : i sc3 ( __te_sk_node sk SKN_SCOPE pv 0 0 ( vec_new [i] ) sc4 -1 )
                                            : i sc2 ( __te_sk_node sk SKN_SCOPE kv 0 0 ( vec_new [i] ) sc3 -1 )
                                            : i sc1 ( __te_sk_node sk SKN_SCOPE x 0 0 ( vec_new [i] ) sc2 -1 )
                                            : ( Vec i ) cargs ( vec_new [i] )
                                            ( vec_push [i] cargs x )
                                            ( vec_push [i] cargs kv )
                                            ( vec_push [i] cargs pv )
                                            : i hlf ? ( __te_ty_heapless tm tnode ) 1 0
                                            ^ ( __te_sk_node sk SKN_LETCHANNEW yv hlf 0 cargs sc1 -1 )
                                        } {}
                                    } {}
                                } {}
                            } {}
                        } {}
                    } {}
                } {}
            } {}
            = kind SKN_LETNEW
        } {}
        // `.letv x (.undef t) s` (`SK.letUndef`): an owner declared before
        // its value; its record is the `letNew` kind's with `y = 1`, the
        // slot registered for the scope with no value made (AGORA-1280)
        ? == rc TC_UNDEF {
            = kind SKN_LETNEW
            = y 1
        } {}
        ? == rc TC_CHANSEND {
            : i ca ( __te_num tm ( __te_kid tm r 1 ) )
            : i cy ( __te_num tm ( __te_kid tm r 2 ) )
            ? & >= x 0 & >= ca 0 >= cy 0 {
                : i sb ( __te_sk_of tm sk ( __te_kid tm n 3 ) )
                ? < sb 0 { ^ -1 } {}
                : i sc ( __te_sk_node sk SKN_SCOPE x 0 0 ( vec_new [i] ) sb -1 )
                ^ ( __te_sk_node sk SKN_LETCHANSEND x cy ca ( vec_new [i] ) sc -1 )
            } {}
        } {}
        ? == rc TC_CHANRECV {
            : i ca ( __te_num tm ( __te_kid tm r 2 ) )
            ? & >= x 0 >= ca 0 {
                : i sb ( __te_sk_of tm sk ( __te_kid tm n 3 ) )
                ? < sb 0 { ^ -1 } {}
                : i sc ( __te_sk_node sk SKN_SCOPE x 0 0 ( vec_new [i] ) sb -1 )
                ^ ( __te_sk_node sk SKN_LETCHANRECV x ca 0 ( vec_new [i] ) sc -1 )
            } {}
        } {}
        ? == rc TC_CHANCLOSE {
            : i ca ( __te_num tm ( __te_kid tm r 1 ) )
            ? & >= x 0 >= ca 0 {
                : i sb ( __te_sk_of tm sk ( __te_kid tm n 3 ) )
                ? < sb 0 { ^ -1 } {}
                : i sc ( __te_sk_node sk SKN_SCOPE x 0 0 ( vec_new [i] ) sb -1 )
                ^ ( __te_sk_node sk SKN_LETCHANCLOSE x ca 0 ( vec_new [i] ) sc -1 )
            } {}
        } {}
        ? == rc TC_EXPR { = kind SKN_LETEXPR } {}
        // (a lent binding, `SK.letLend`: a view, a field read, a borrow, an
        // element (`.at`, `.sat`: out of range, a panic), a match arm's
        // payload (`.getl`, `.getr`: the other variant, a panic), a
        // literal's static text (`.slit`, AGORA-1243), is
        // checked as an expression's binding is: the same ideal chunk,
        // `put x`, and a slot that owns nothing)
        ? | | | | | | | | | == rc TC_VIEW == rc TC_FST == rc TC_FIELD == rc TC_SND == rc TC_BORROW == rc TC_AT == rc TC_SAT == rc TC_GETL == rc TC_GETR == rc TC_SLIT { = kind SKN_LETEXPR } {}
        ? == rc TC_PAIR {
            : i y1 ( __te_num tm ( __te_kid tm r 1 ) )
            : i y2 ( __te_num tm ( __te_kid tm r 2 ) )
            ? & >= y1 0 >= y2 0 {
                = kind SKN_LETMAKE
                ( vec_push [i] margs y1 )
                ( vec_push [i] margs y2 )
            } {}
        } {}
        ? == rc TC_PACK {
            : i y1 ( __te_num tm ( __te_kid tm r 4 ) )
            ? >= y1 0 {
                = kind SKN_LETMAKE
                ( vec_push [i] margs y1 )
            } {}
        } {}
        ? == rc TC_INL {
            : i y1 ( __te_num tm ( __te_kid tm r 1 ) )
            ? >= y1 0 {
                = kind SKN_LETMAKE
                ( vec_push [i] margs y1 )
            } {}
        } {}
        ? == rc TC_INR {
            : i y1 ( __te_num tm ( __te_kid tm r 2 ) )
            ? >= y1 0 {
                = kind SKN_LETMAKE
                ( vec_push [i] margs y1 )
            } {}
        } {}
        ? == rc TC_VAR {
            = kind SKN_LETVAR
            = y ( __te_num tm ( __te_kid tm r 1 ) )
        } {}
        ? | < kind 0 | < x 0 < y 0 {
            : String w ( string_from `a binding of ` )
            ( string_push_str w ( string_data ( __te_ctor tm r ) ) )
            ^ ( __te_sk_fail sk w )
        } {}
        : i s ( __te_sk_of tm sk ( __te_kid tm n 3 ) )
        ? < s 0 { ^ -1 } {}
        : i sc ( __te_sk_node sk SKN_SCOPE x 0 0 ( vec_new [i] ) s -1 )
        ^ ( __te_sk_node sk kind x y 0 margs sc -1 )
    } {}
    ? == c TC_LETD {
        : i x ( __te_num tm ( __te_kid tm n 1 ) )
        : i f ( __te_num tm ( __te_kid tm n 2 ) )
        : i r ( __te_kid tm n 3 )
        : i rc ( __te_code tm r )
        : ~ i kind -1
        : ~ i y 0
        : ( Vec i ) margs ( vec_new [i] )
        ? == rc TC_PAIR {
            : i y1 ( __te_num tm ( __te_kid tm r 1 ) )
            : i y2 ( __te_num tm ( __te_kid tm r 2 ) )
            ? & >= y1 0 >= y2 0 {
                = kind SKN_LETDMAKE
                ( vec_push [i] margs y1 )
                ( vec_push [i] margs y2 )
            } {}
        } {}
        ? == rc TC_PACK {
            : i y1 ( __te_num tm ( __te_kid tm r 4 ) )
            ? >= y1 0 {
                = kind SKN_LETDMAKE
                ( vec_push [i] margs y1 )
            } {}
        } {}
        ? == rc TC_INL {
            : i y1 ( __te_num tm ( __te_kid tm r 1 ) )
            ? >= y1 0 {
                = kind SKN_LETDMAKE
                ( vec_push [i] margs y1 )
            } {}
        } {}
        ? == rc TC_INR {
            : i y1 ( __te_num tm ( __te_kid tm r 2 ) )
            ? >= y1 0 {
                = kind SKN_LETDMAKE
                ( vec_push [i] margs y1 )
            } {}
        } {}
        ? == rc TC_VAR {
            = kind SKN_LETDVAR
            = y ( __te_num tm ( __te_kid tm r 1 ) )
        } {}
        ? | < kind 0 | < x 0 | < f 0 < y 0 {
            : String w ( string_from `a destructor binding of ` )
            ( string_push_str w ( string_data ( __te_ctor tm r ) ) )
            ^ ( __te_sk_fail sk w )
        } {}
        : i s ( __te_sk_of tm sk ( __te_kid tm n 4 ) )
        ? < s 0 { ^ -1 } {}
        : i sc ( __te_sk_node sk SKN_SCOPE x 0 0 ( vec_new [i] ) s -1 )
        ^ ( __te_sk_node sk kind x y f margs sc -1 )
    } {}
    ? | | == c TC_WHILE == c TC_BLOCK == c TC_LOOP {
        : i s ( __te_sk_of tm sk ( __te_kid tm n ? == c TC_WHILE 2 1 ) )
        ? < s 0 { ^ -1 } {}
        : i kind ? == c TC_WHILE SKN_WHILE ? == c TC_BLOCK SKN_BLOCK SKN_LOOP
        ^ ( __te_sk_node sk kind 0 0 0 ( vec_new [i] ) s -1 )
    } {}
    ? == c TC_LETCALL {
        : i x ( __te_num tm ( __te_kid tm n 1 ) )
        : i f ( __te_num tm ( __te_kid tm n 2 ) )
        : i al ( __te_kid tm n 3 )
        ? | | < x 0 < f 0 < al 0 { ^ ( __te_sk_fail sk ( string_from `a call that does not read` ) ) } {}
        : ( Vec i ) args ( vec_new [i] )
        : ( Vec i ) ak ( __te_kids tm al )
        : i na ( vec_len [i] ak )
        : ~ i j 0
        ~ < j na {
            : i v ( __te_num tm ( vec_at [i] ak j ) )
            ? < v 0 { ^ ( __te_sk_fail sk ( string_from `a call that does not read` ) ) } {}
            ( vec_push [i] args v )
            = j + j 1
        }
        : i s ( __te_sk_of tm sk ( __te_kid tm n 4 ) )
        ? < s 0 { ^ -1 } {}
        : i sk0 ( __te_sk_node sk SKN_SKIP 0 0 0 ( vec_new [i] ) -1 -1 )
        : i sq ( __te_sk_node sk SKN_SEQ 0 0 0 ( vec_new [i] ) sk0 s )
        : i sc ( __te_sk_node sk SKN_SCOPE x 0 0 ( vec_new [i] ) sq -1 )
        ^ ( __te_sk_node sk SKN_LETCALL x 0 f args sc -1 )
    } {}
    ? == c TC_CALLC {
        // `.callc x c j σ zs s`: as a call's, keyed on the interface σ
        // (AGORA-1248; `.callcE`, the environment handed over, stays unread)
        : i x ( __te_num tm ( __te_kid tm n 1 ) )
        : i pk ( __te_num tm ( __te_kid tm n 2 ) )
        : i sg ( __te_num tm ( __te_kid tm n 4 ) )
        : i al ( __te_kid tm n 5 )
        ? | | | < x 0 < pk 0 < sg 0 < al 0 { ^ ( __te_sk_fail sk ( string_from `a closure call that does not read` ) ) } {}
        : ( Vec i ) args ( vec_new [i] )
        : ( Vec i ) ak ( __te_kids tm al )
        : i na ( vec_len [i] ak )
        : ~ i j 0
        ~ < j na {
            : i v ( __te_num tm ( vec_at [i] ak j ) )
            ? < v 0 { ^ ( __te_sk_fail sk ( string_from `a closure call that does not read` ) ) } {}
            ( vec_push [i] args v )
            = j + j 1
        }
        : i s ( __te_sk_of tm sk ( __te_kid tm n 6 ) )
        ? < s 0 { ^ -1 } {}
        : i sk0 ( __te_sk_node sk SKN_SKIP 0 0 0 ( vec_new [i] ) -1 -1 )
        : i sq ( __te_sk_node sk SKN_SEQ 0 0 0 ( vec_new [i] ) sk0 s )
        : i sc ( __te_sk_node sk SKN_SCOPE x 0 0 ( vec_new [i] ) sq -1 )
        ^ ( __te_sk_node sk SKN_CALLC x pk sg args sc -1 )
    } {}
    ? == c TC_EXIT {
        : i k ( __te_num tm ( __te_kid tm n 1 ) )
        ? < k 0 { ^ ( __te_sk_fail sk ( string_from `an exit that does not read` ) ) } {}
        ^ ( __te_sk_node sk SKN_EXIT k 0 0 ( vec_new [i] ) -1 -1 )
    } {}
    ? == c TC_ASSIGN {
        : i x ( __te_num tm ( __te_kid tm n 1 ) )
        : i r ( __te_kid tm n 2 )
        : i rc ( __te_code tm r )
        ? & >= x 0 == rc TC_EXPR { ^ ( __te_sk_node sk SKN_ASGE x 0 0 ( vec_new [i] ) -1 -1 ) } {}
        ? & >= x 0 == rc TC_VAR {
            : i y ( __te_num tm ( __te_kid tm r 1 ) )
            ? >= y 0 { ^ ( __te_sk_node sk SKN_ASGV x y 0 ( vec_new [i] ) -1 -1 ) } {}
        } {}
        : String w ( string_from `an assignment of ` )
        ( string_push_str w ( string_data ( __te_ctor tm r ) ) )
        ^ ( __te_sk_fail sk w )
    } {}
    ? == c TC_PUSH {
        : i x ( __te_num tm ( __te_kid tm n 1 ) )
        : i y ( __te_num tm ( __te_kid tm n 2 ) )
        ? | < x 0 < y 0 { ^ ( __te_sk_fail sk ( string_from `a push that does not read` ) ) } {}
        ^ ( __te_sk_node sk SKN_PUSH x y 0 ( vec_new [i] ) -1 -1 )
    } {}
    ? == c TC_FREE {
        : i x ( __te_num tm ( __te_kid tm n 1 ) )
        ? < x 0 { ^ ( __te_sk_fail sk ( string_from `a free that does not read` ) ) } {}
        ^ ( __te_sk_node sk SKN_FREE x -1 0 ( vec_new [i] ) -1 -1 )
    } {}
    ? == c TC_EDIT {
        // `.edit b x e`: `e` is `.push y`, `.trunc i` or `.set i y`
        : i x ( __te_num tm ( __te_kid tm n 2 ) )
        : i en ( __te_kid tm n 3 )
        : String ec ( __te_ctor tm en )
        : ~ i y -1
        : ~ b ok F
        ? ( string_eq ec ( string_from `.push` ) ) { = y ( __te_num tm ( __te_kid tm en 1 ) ) = ok >= y 0 } {}
        ? ( string_eq ec ( string_from `.set` ) ) { = y ( __te_num tm ( __te_kid tm en 2 ) ) = ok >= y 0 } {}
        ? ( string_eq ec ( string_from `.trunc` ) ) { = ok T } {}
        ? | < x 0 ! ok { ^ ( __te_sk_fail sk ( string_from `an edit that does not read` ) ) } {}
        // (the variables its index reads, `Edit.vars`, kept as its `args`)
        : ( Vec i ) iv ( vec_new [i] )
        ? ! ( string_eq ec ( string_from `.push` ) ) { ( __te_evars tm ( __te_kid tm en 1 ) iv ) } {}
        ^ ( __te_sk_node sk SKN_EDIT x y 0 iv -1 -1 )
    } {}
    : String w ( string_from `a statement ` )
    ( string_push_str w ( string_data ( __te_ctor tm n ) ) )
    ^ ( __te_sk_fail sk w )
}

// `D.Tie.SK.noNormal`.
@ __te_no_normal TeSk sk i n → b {
    : i k ( vec_at [i] . sk kind n )
    ? | | == k SKN_EXIT == k SKN_LOOP == k SKN_PANIC { ^ T } {}
    ? == k SKN_SEQ { ^ | ( __te_no_normal sk ( vec_at [i] . sk a n ) ) ( __te_no_normal sk ( vec_at [i] . sk b n ) ) } {}
    ? == k SKN_ITE { ^ & ( __te_no_normal sk ( vec_at [i] . sk a n ) ) ( __te_no_normal sk ( vec_at [i] . sk b n ) ) } {}
    ? | | | | | | | | | | | == k SKN_SCOPE == k SKN_LETNEW == k SKN_LETEXPR == k SKN_LETMAKE == k SKN_LETVAR | == k SKN_LETCALL == k SKN_CALLC == k SKN_LETCHANNEW == k SKN_LETCHANSEND == k SKN_LETCHANRECV == k SKN_LETCHANCLOSE == k SKN_LETDMAKE == k SKN_LETDVAR {
        ^ ( __te_no_normal sk ( vec_at [i] . sk a n ) )
    } {}
    ^ F
}

// ── Small sets of slots ──────────────────────────────────────────────

@ __te_has ( Vec i ) v i x → b {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n { ? == ( vec_at [i] v k ) x { ^ T } {} = k + k 1 }
    ^ F
}

@ __te_copy ( Vec i ) v → ( Vec i ) { ^ ( vec_clone [i] v ) }

// `v` with `x`, as a set.
@ __te_add ( Vec i ) v i x → ( Vec i ) {
    : ( Vec i ) o ( __te_copy v )
    ? ! ( __te_has o x ) { ( vec_push [i] o x ) } {}
    ^ o
}

// `v` with `x` added (a set: order is not kept), in place.
@ __te_add_in ( Vec i ) v i x → v {
    ? ! ( __te_has v x ) { ( vec_push [i] v x ) } {}
}

// `v` without `x`, in place, the others in the order they had (so an
// ascending set stays one, and `__te_sorted` has nothing to move).
@ __te_del_in ( Vec i ) v i x → v {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? == ( vec_at [i] v k ) x {
            : ~ i q + k 1
            ~ < q n {
                ( vec_put [i] v - q 1 ( vec_at [i] v q ) )
                = q + q 1
            }
            ?? ( vec_pop [i] v ) { T _ → {} F → {} }
            ^
        } {}
        = k + k 1
    }
}

// Every element of `a` is one of `b`'s.
@ __te_sub ( Vec i ) a ( Vec i ) b → b {
    : i n ( vec_len [i] a )
    : ~ i k 0
    ~ < k n { ? ! ( __te_has b ( vec_at [i] a k ) ) { ^ F } {} = k + k 1 }
    ^ T
}

// The set `v`, ascending: each element put in from the end, which costs one
// step where `v` is ascending already, as most sets here are.
@ __te_sorted ( Vec i ) v → ( Vec i ) {
    : i n ( vec_len [i] v )
    : ( Vec i ) o ( vec_with_cap [i] n )
    : ~ i k 0
    ~ < k n {
        : i x ( vec_at [i] v k )
        : i no ( vec_len [i] o )
        : ~ i j no
        ~ & > j 0 > ( vec_at [i] o - j 1 ) x { = j - j 1 }
        ? | == j 0 != ( vec_at [i] o - j 1 ) x {
            ( vec_push [i] o x )
            : ~ i q no
            ~ > q j {
                ( vec_put [i] o q ( vec_at [i] o - q 1 ) )
                = q - q 1
            }
            ( vec_put [i] o j x )
        } {}
        = k + k 1
    }
    ^ o
}

// `v` itself where it is ascending already, as nearly all are here; else
// the set in a buffer of its own.
@ __te_sorted_own sink ( Vec i ) v → ( Vec i ) {
    : i n ( vec_len [i] v )
    : ~ i k 1
    : ~ b asc T
    {
        : ( Slice i ) s ( slice_from_vec [i] v )
        ~ & asc < k n {
            = asc < ( slice_at [i] s - k 1 ) ( slice_at [i] s k )
            = k + k 1
        }
    }
    ? asc { ^ v } {}
    ^ ( __te_sorted v )
}

@ __te_union ( Vec i ) a ( Vec i ) b → ( Vec i ) {
    : ( Vec i ) o ( __te_copy a )
    : i n ( vec_len [i] b )
    : ~ i k 0
    ~ < k n { ( vec_push [i] o ( vec_at [i] b k ) ) = k + k 1 }
    ^ ( __te_sorted o )
}

@ __te_inter ( Vec i ) a ( Vec i ) b → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    : i n ( vec_len [i] a )
    : ~ i k 0
    ~ < k n { ? ( __te_has b ( vec_at [i] a k ) ) { ( vec_push [i] o ( vec_at [i] a k ) ) } {} = k + k 1 }
    ^ ( __te_sorted o )
}

@ __te_same ( Vec i ) a ( Vec i ) b → b { ^ & ( __te_sub a b ) ( __te_sub b a ) }

// ── The ideal operations (formal/D/ShadowEmb.lean, HandOver.lean) ─────

@ __te_op i kind i a i b → TvOp { ^ @ TvOp { kind a b } }

// Two operations are the same `D.JOp`: `b` counts for `copy` and `jpush` only.
@ __te_op_eq TvOp o TvOp p → b {
    ? != . o kind . p kind { ^ F } {}
    ? != . o a . p a { ^ & == . o kind OP_PANICPT T } {}
    ? | == . o kind OP_COPY == . o kind OP_JPUSH { ^ == . o b . p b } {}
    ^ T
}

@ __te_end_ops ( Vec i ) own i x → ( Vec TvOp ) {
    : ( Vec TvOp ) o ( vec_new [TvOp] )
    ? ( __te_has own x ) { ( vec_push [TvOp] o ( __te_op OP_JFORGET x 0 ) ) } {}
    ( vec_push [TvOp] o ( __te_op OP_DROP x 0 ) )
    ( vec_push [TvOp] o ( __te_op OP_OFF x 0 ) )
    ^ o
}

@ __te_var_ops ( Vec i ) own i x i y → ( Vec TvOp ) {
    : ( Vec TvOp ) o ( vec_new [TvOp] )
    ( vec_push [TvOp] o ( __te_op OP_COPY x y ) )
    ( vec_push [TvOp] o ( __te_op OP_OFF y 0 ) )
    ? ( __te_has own x ) { ( vec_push [TvOp] o ( __te_op OP_JPUSH x x ) ) } {}
    ^ o
}

@ __te_asg_ops ( Vec i ) own i x i y → ( Vec TvOp ) {
    : ( Vec TvOp ) o ( vec_new [TvOp] )
    ? ( __te_has own x ) {
        ( vec_push [TvOp] o ( __te_op OP_DROP x 0 ) )
        ( vec_push [TvOp] o ( __te_op OP_OFF x 0 ) )
        ( vec_push [TvOp] o ( __te_op OP_COPY x y ) )
        ( vec_push [TvOp] o ( __te_op OP_OFF y 0 ) )
    } {}
    ^ o
}

// Forget the calls' and frees' registers recorded past the first `mcall`
// and `mfree`: what an attempt that failed found.
@ __te_regs_undo TeCtx c i mcall i mfree → v {
    ( vec_truncate [i] . c call_x mcall )
    ( vec_truncate [( Vec i )] . c call_rs mcall )
    ( vec_truncate [i] . c call_rv mcall )
    ( vec_truncate [i] . c free_x mfree )
    ( vec_truncate [i] . c free_r mfree )
}

// The register a free of `x` hands its block over through, -1 if none is
// recorded (`D.Tie.fregOf`).
@ __te_free_reg TeCtx c i x → i {
    : i nf ( vec_len [i] . c free_x )
    : ~ i k 0
    ~ < k nf { ? == ( vec_at [i] . c free_x k ) x { ^ ( vec_at [i] . c free_r k ) } {} = k + k 1 }
    ^ -1
}

// The operations a free's emitted ones shadow (`D.Tie.freeOps x r`): its
// register read off the emitted line from (ai, ak), the first copy of `x`
// into a register that is then sunk, recorded the first time; one record
// per slot, so a slot freed through two registers fails the shadow.
@ __te_free_ops TeCtx c i x i ai i ak → ( Vec TvOp ) {
    : ~ i r ( __te_free_reg c x )
    ? < r 0 {
        : TeStream st ( __te_stream c ai ak )
        : i ns ( vec_len [TvOp] . st ops )
        : ~ i t 0
        ~ & < t ns < r 0 {
            : TvOp o ( vec_at [TvOp] . st ops t )
            ? & & == . o kind OP_COPY == . o b x ( __te_handover_at c . st ops t ) { = r . o a } {}
            = t + t 1
        }
        ? < r 0 {
            = r ( vec_at [i] . c ctr 2 )
            ( vec_put [i] . c ctr 2 + r 1 )
        } {}
        ( vec_push [i] . c free_x x )
        ( vec_push [i] . c free_r r )
    } {}
    : ( Vec TvOp ) o ( vec_new [TvOp] )
    ( vec_push [TvOp] o ( __te_op OP_READ x 0 ) )
    ( vec_push [TvOp] o ( __te_op OP_COPY r x ) )
    ( vec_push [TvOp] o ( __te_op OP_OFF x 0 ) )
    ( vec_push [TvOp] o ( __te_op OP_SINK r 0 ) )
    ( vec_push [TvOp] o ( __te_op OP_OFF r 0 ) )
    ^ o
}

// `D.Tie.callOps rv fn x args rs`: the loads and sinks of the `sink`
// arguments through their registers, the panic point, the result's
// operations (on the binding, or through the register `rv`, -1 for none)
// and its registration.
@ __te_call_ops ( Vec b ) sink b res_own i rv i x ( Vec i ) args ( Vec i ) rs → ( Vec TvOp ) {
    : ( Vec TvOp ) o ( vec_new [TvOp] )
    : i n ( vec_len [b] sink )
    : ~ i m n
    ? < ( vec_len [i] args ) m { = m ( vec_len [i] args ) } {}
    ? < ( vec_len [i] rs ) m { = m ( vec_len [i] rs ) } {}
    : ~ i k 0
    ~ < k m {
        ? ( vec_at [b] sink k ) {
            : i a ( vec_at [i] args k )
            : i r ( vec_at [i] rs k )
            ( vec_push [TvOp] o ( __te_op OP_READ a 0 ) )
            ( vec_push [TvOp] o ( __te_op OP_COPY r a ) )
            ( vec_push [TvOp] o ( __te_op OP_OFF a 0 ) )
        } {}
        = k + k 1
    }
    = k 0
    ~ < k m {
        ? ( vec_at [b] sink k ) {
            : i r ( vec_at [i] rs k )
            ( vec_push [TvOp] o ( __te_op OP_SINK r 0 ) )
            ( vec_push [TvOp] o ( __te_op OP_OFF r 0 ) )
        } {}
        = k + k 1
    }
    ( vec_push [TvOp] o ( __te_op OP_PANICPT 0 0 ) )
    ? res_own {
        ? >= rv 0 {
            ( vec_push [TvOp] o ( __te_op OP_NEW rv 0 ) )
            ( vec_push [TvOp] o ( __te_op OP_COPY x rv ) )
            ( vec_push [TvOp] o ( __te_op OP_OFF rv 0 ) )
        } {
            ( vec_push [TvOp] o ( __te_op OP_NEW x 0 ) )
        }
        ( vec_push [TvOp] o ( __te_op OP_JPUSH x x ) )
    } {}
    ^ o
}

// ── `D.Tie.shadowB`, evaluated as the kernel does ─────────────────────

: TeSh {
    b ok
    i steps
    ( Vec i ) k
    ( Vec i ) z
}

@ __te_quiet b j TvOp o → b {
    : i k . o kind
    ? | | | | == k OP_COPY == k OP_OFF == k OP_PUT == k OP_READ == k OP_PANICPT { ^ T } {}
    ? | == k OP_JPUSH == k OP_JFORGET { ^ ! j } {}
    ^ F
}

// The slot an operation reads (`JOp.rd`), -1: none.
@ __te_rd TvOp o → i {
    : i k . o kind
    ? | | | == k OP_CLR == k OP_SINK == k OP_DROP == k OP_DROPFORCE { ^ . o a } {}
    ? == k OP_COPY { ^ . o b } {}
    ^ -1
}

// `JOp.made`, -1: none.
@ __te_made TvOp o → i {
    : i k . o kind
    ? | | | == k OP_NEW == k OP_PUT == k OP_LENT == k OP_COPY { ^ . o a } {}
    ^ -1
}

// `JOp.wr`, -1: none.
@ __te_wr TvOp o → i {
    : i k . o kind
    ? | | == k OP_COPY == k OP_OFF == k OP_PUT { ^ . o a } {}
    ^ -1
}

@ __te_jfree TvOp o → b {
    : i k . o kind
    ^ ! | | == k OP_JPUSH == k OP_JFORGET == k OP_PANICPT
}

// `JOp.zs` and `JOp.taint` on sets, in place (`__te_shadow`).
@ __te_zs_in TvOp o ( Vec i ) z → v {
    : i k . o kind
    ? == k OP_NEW { ( __te_del_in z . o a ) ^ } {}
    ? | | | == k OP_PUT == k OP_LENT == k OP_OFF == k OP_CLR { ( __te_add_in z . o a ) ^ } {}
    ? == k OP_COPY {
        ? ( __te_has z . o b ) { ( __te_add_in z . o a ) } { ( __te_del_in z . o a ) }
    } {}
}

@ __te_taint_in TvOp o ( Vec i ) k → v {
    : i d ( __te_wr o )
    ? >= d 0 { ( __te_add_in k d ) } {}
}

// `shadowB j fuel k z p q`: the slots that may differ and those off at the
// end (as sets), and the steps it took; not ok where it refuses or the fuel
// ends.
@ __te_shadow b j i fuel ( Vec i ) k0 ( Vec i ) z0 ( Vec TvOp ) p0 ( Vec TvOp ) q → TeSh {
    : ( Vec TvOp ) p ( vec_clone [TvOp] p0 )
    : i np ( vec_len [TvOp] p0 )
    : i nq ( vec_len [TvOp] q )
    : ~ ( Vec i ) k ( __te_copy k0 )
    : ~ ( Vec i ) z ( __te_copy z0 )
    : ~ i pi 0
    : ~ i qi 0
    : ~ i n fuel
    : ~ i steps 0
    ~ T {
        : b pe >= pi np
        : b qe >= qi nq
        ? & pe qe { ^ @ TeSh { T steps k z } } {}
        ? == n 0 { ^ @ TeSh { F steps k z } } {}
        = n - n 1
        = steps + steps 1
        ? & ! pe ! qe {
            : TvOp o ( vec_at [TvOp] p pi )
            : TvOp o2 ( vec_at [TvOp] q qi )
            : i r ( __te_rd o )
            ? & ( __te_op_eq o o2 ) | < r 0 ! ( __te_has k r ) {
                : i d ( __te_made o )
                ? >= d 0 { ( __te_del_in k d ) } {}
                ( __te_zs_in o z )
                = pi + pi 1
                = qi + qi 1
            } {
                ? & & & == . o kind OP_DROP == . o2 kind OP_DROPFORCE == . o a . o2 a ! ( __te_has k . o a ) {
                    = pi + pi 1
                    = qi + qi 1
                } {
                    ? ( __te_quiet j o2 ) {
                        ( __te_taint_in o2 k )
                        = qi + qi 1
                    } {
                        ? & == . o kind OP_DROP ( __te_has z . o a ) {
                            = pi + pi 1
                        } {
                            ? ( __te_quiet j o ) {
                                ( __te_taint_in o k )
                                ( __te_zs_in o z )
                                = pi + pi 1
                            } {
                                ? & & < + pi 1 np == . ( vec_at [TvOp] p + pi 1 ) kind OP_JPUSH ( __te_jfree o ) {
                                    ( vec_put [TvOp] p pi ( vec_at [TvOp] p + pi 1 ) )
                                    ( vec_put [TvOp] p + pi 1 o )
                                } {
                                    ^ @ TeSh { F steps k z }
                                }
                            }
                        }
                    }
                }
            }
        } {
            ? ! qe {
                : TvOp o2 ( vec_at [TvOp] q qi )
                ? ! ( __te_quiet j o2 ) { ^ @ TeSh { F steps k z } } {}
                ( __te_taint_in o2 k )
                = qi + qi 1
            } {
                : TvOp o ( vec_at [TvOp] p pi )
                ? & == . o kind OP_DROP ( __te_has z . o a ) {
                    = pi + pi 1
                } {
                    ? ! ( __te_quiet j o ) { ^ @ TeSh { F steps k z } } {}
                    ( __te_taint_in o k )
                    ( __te_zs_in o z )
                    = pi + pi 1
                }
            }
        }
    }
    ^ @ TeSh { F steps k z }
}

// `__te_shadow_all`'s answer, per prefix of the line: whether its shadow
// is ok, the steps it took, and where asked (`chk`) whether its sets at the
// end keep the promise (w1, w2). No prefix keeps sets: N prefixes of a line
// that touches N slots would hold N^2 of them.
: TeShs {
    ( Vec b ) ok
    ( Vec i ) steps
    ( Vec b ) kept
}

// `__te_add_in` and `__te_del_in`, where they change the set putting on
// `jr` the set (0: k, 1: z), the slot and whether it was there.
@ __te_add_jr ( Vec i ) v i s i x ( Vec i ) jr → v {
    ? ! ( __te_has v x ) {
        ( vec_push [i] v x )
        ( vec_push [i] jr s )
        ( vec_push [i] jr x )
        ( vec_push [i] jr 0 )
    } {}
}

@ __te_del_jr ( Vec i ) v i s i x ( Vec i ) jr → v {
    ? ( __te_has v x ) {
        ( __te_del_in v x )
        ( vec_push [i] jr s )
        ( vec_push [i] jr x )
        ( vec_push [i] jr 1 )
    } {}
}

// `__te_zs_in` and `__te_taint_in`, journaled on `jr`.
@ __te_zs_jr TvOp o ( Vec i ) z ( Vec i ) jr → v {
    : i k . o kind
    ? == k OP_NEW { ( __te_del_jr z 1 . o a jr ) ^ } {}
    ? | | | == k OP_PUT == k OP_LENT == k OP_OFF == k OP_CLR { ( __te_add_jr z 1 . o a jr ) ^ } {}
    ? == k OP_COPY {
        ? ( __te_has z . o b ) { ( __te_add_jr z 1 . o a jr ) } { ( __te_del_jr z 1 . o a jr ) }
    } {}
}

@ __te_taint_jr TvOp o ( Vec i ) k ( Vec i ) jr → v {
    : i d ( __te_wr o )
    ? >= d 0 { ( __te_add_jr k 0 d jr ) } {}
}

// Puts `k` and `z` back as they were before the changes on `jr`, the last
// first.
@ __te_undo ( Vec i ) k ( Vec i ) z ( Vec i ) jr → v {
    : ~ i t ( vec_len [i] jr )
    ~ > t 0 {
        = t - t 3
        : i x ( vec_at [i] jr + t 1 )
        : b had == 1 ( vec_at [i] jr + t 2 )
        ? == 0 ( vec_at [i] jr t ) {
            ? had { ( __te_add_in k x ) } { ( __te_del_in k x ) }
        } {
            ? had { ( __te_add_in z x ) } { ( __te_del_in z x ) }
        }
    }
}

// `__te_shadow`'s walk from (pi, k, z), the fuel `n` left and `steps`
// taken, once `q` has ended: the rest of `p` alone, each operation a drop
// of a slot that is off or quiet. Its answer goes on `out`. It changes `k`
// and `z` in place and puts them back as they were, so it costs its own
// steps and no copy of the sets.
@ __te_sh_tail b j i n0 i steps0 ( Vec i ) k ( Vec i ) z ( Vec TvOp ) p i pi0 b ck ( Vec i ) w1 ( Vec i ) w2 TeShs out → v {
    : i np ( vec_len [TvOp] p )
    : ( Vec i ) jr ( vec_new [i] )
    : ~ i pi pi0
    : ~ i n n0
    : ~ i steps steps0
    : ~ b ok F
    : ~ b go T
    ~ go {
        ? >= pi np {
            = ok T
            = go F
        } {
            ? == n 0 { = go F } {
                = n - n 1
                = steps + steps 1
                : TvOp o ( vec_at [TvOp] p pi )
                ? & == . o kind OP_DROP ( __te_has z . o a ) { = pi + pi 1 } {
                    ? ! ( __te_quiet j o ) { = go F } {
                        ( __te_taint_jr o k jr )
                        ( __te_zs_jr o z jr )
                        = pi + pi 1
                    }
                }
            }
        }
    }
    : ~ b kept F
    ? & ok ck { = kept & ( __te_sub k w1 ) ( __te_sub w2 z ) } {}
    ( vec_push [b] . out ok ok )
    ( vec_push [i] . out steps steps )
    ( vec_push [b] . out kept kept )
    ( __te_undo k z jr )
}

// Is prefix `m`'s promise asked about (`chk`, empty where none is)?
@ __te_chk ( Vec b ) chk i m → b { ^ & < m ( vec_len [b] chk ) ( vec_at [b] chk m ) }

// Does the chunk `p` copy a register or a slot?
@ __te_copies ( Vec TvOp ) p → b {
    : i n ( vec_len [TvOp] p )
    : ~ i t 0
    ~ < t n { ? == . ( vec_at [TvOp] p t ) kind OP_COPY { ^ T } {} = t + t 1 }
    ^ F
}

// `__te_shadow j fuel k0 z0 p0 q'` for `q'` each prefix of `q`, the first
// `m` operations for every `m` from 0 to `q`'s length (element m), in one
// walk over `q`. The walks over `q`'s prefixes are the
// same walk until the m-th finds its `q` ended, which is the first time
// the walk is about to read `q`'s operation m; from there the m-th goes on
// over `p` alone (`__te_sh_tail`), and where the walk stops short of m,
// the m-th stops there too. So a chunk's search costs one walk and a tail
// per prefix, not a walk per prefix, and keeps no prefix's sets: where
// `chk` holds for m (one element per prefix, or none), the m-th tells whether its
// sets keep (w1, w2), and `__te_shadow` gives the sets of the one prefix
// the search takes.
@ __te_shadow_all b j i fuel ( Vec i ) k0 ( Vec i ) z0 ( Vec TvOp ) p0 ( Vec TvOp ) q ( Vec b ) chk ( Vec i ) w1 ( Vec i ) w2 → TeShs {
    : TeShs out @ TeShs { ( vec_new [b] ) ( vec_new [i] ) ( vec_new [b] ) }
    : ( Vec TvOp ) p ( vec_clone [TvOp] p0 )
    : i np ( vec_len [TvOp] p0 )
    : i nq ( vec_len [TvOp] q )
    : ~ ( Vec i ) k ( __te_copy k0 )
    : ~ ( Vec i ) z ( __te_copy z0 )
    : ~ i pi 0
    : ~ i qi 0
    : ~ i n fuel
    : ~ i steps 0
    : ~ b failed F
    ~ ! failed {
        ? == qi ( vec_len [b] . out ok ) {
            ( __te_sh_tail j n steps k z p pi ( __te_chk chk qi ) w1 w2 out )
            ? == qi nq { ^ out } {}
        } {}
        // (here qi < nq: the walk over the whole of q, which has not ended)
        : b pe >= pi np
        ? == n 0 { = failed T } {
            = n - n 1
            = steps + steps 1
            ? ! pe {
                : TvOp o ( vec_at [TvOp] p pi )
                : TvOp o2 ( vec_at [TvOp] q qi )
                : i r ( __te_rd o )
                ? & ( __te_op_eq o o2 ) | < r 0 ! ( __te_has k r ) {
                    : i d ( __te_made o )
                    ? >= d 0 { ( __te_del_in k d ) } {}
                    ( __te_zs_in o z )
                    = pi + pi 1
                    = qi + qi 1
                } {
                    ? & & & == . o kind OP_DROP == . o2 kind OP_DROPFORCE == . o a . o2 a ! ( __te_has k . o a ) {
                        = pi + pi 1
                        = qi + qi 1
                    } {
                        ? ( __te_quiet j o2 ) {
                            ( __te_taint_in o2 k )
                            = qi + qi 1
                        } {
                            ? & == . o kind OP_DROP ( __te_has z . o a ) {
                                = pi + pi 1
                            } {
                                ? ( __te_quiet j o ) {
                                    ( __te_taint_in o k )
                                    ( __te_zs_in o z )
                                    = pi + pi 1
                                } {
                                    ? & & < + pi 1 np == . ( vec_at [TvOp] p + pi 1 ) kind OP_JPUSH ( __te_jfree o ) {
                                        ( vec_put [TvOp] p pi ( vec_at [TvOp] p + pi 1 ) )
                                        ( vec_put [TvOp] p + pi 1 o )
                                    } {
                                        = failed T
                                    }
                                }
                            }
                        }
                    }
                }
            } {
                : TvOp o2 ( vec_at [TvOp] q qi )
                ? ! ( __te_quiet j o2 ) { = failed T } {
                    ( __te_taint_in o2 k )
                    = qi + qi 1
                }
            }
        }
    }
    // (the walk stopped before q's operation m: so does every walk past it)
    ~ <= ( vec_len [b] . out ok ) nq {
        ( vec_push [b] . out ok F )
        ( vec_push [i] . out steps steps )
        ( vec_push [b] . out kept F )
    }
    ^ out
}

// ── `D.Tie.shadowAl`: the shadow through register aliases (AGORA-1196) ──

// `JOp.wrs`: the slot whose value or flag an operation changes, -1: none.
@ __te_wrs TvOp o → i {
    : i k . o kind
    ? | | | | | == k OP_NEW == k OP_PUT == k OP_LENT == k OP_CLR == k OP_OFF == k OP_COPY { ^ . o a } {}
    ^ -1
}

// `alStep o L` in place, the aliases as two vectors of the same length
// (register, source): those `o` leaves alone, and the one a copy makes.
@ __te_al_step TvOp o ( Vec i ) ar ( Vec i ) ay → v {
    : i w ( __te_wrs o )
    ? >= w 0 {
        : ~ i t 0
        ~ < t ( vec_len [i] ar ) {
            ? | == ( vec_at [i] ar t ) w == ( vec_at [i] ay t ) w {
                : i n ( vec_len [i] ar )
                ( vec_put [i] ar t ( vec_at [i] ar - n 1 ) )
                ( vec_put [i] ay t ( vec_at [i] ay - n 1 ) )
                ?? ( vec_pop [i] ar ) { T _ → {} F → {} }
                ?? ( vec_pop [i] ay ) { T _ → {} F → {} }
            } { = t + t 1 }
        }
    } {}
    ? == . o kind OP_COPY {
        ( vec_push [i] ar . o a )
        ( vec_push [i] ay . o b )
    } {}
}

@ __te_al_has ( Vec i ) ar ( Vec i ) ay i r i y → b {
    : i n ( vec_len [i] ar )
    : ~ i t 0
    ~ < t n { ? & == ( vec_at [i] ar t ) r == ( vec_at [i] ay t ) y { ^ T } {} = t + t 1 }
    ^ F
}

// `shadowAl j fuel k z [] p q`, as `__te_shadow` is `shadowB`: the same
// moves, a copy through a register (`viaB`), and the ideal run's quiet
// operations ahead of the emitted run's, but for a copy, which lets the
// emitted run's go first: they may load the register it goes through.
@ __te_shadow_al b j i fuel ( Vec i ) k0 ( Vec i ) z0 ( Vec TvOp ) p0 ( Vec TvOp ) q → TeSh {
    : ( Vec TvOp ) p ( vec_clone [TvOp] p0 )
    : i np ( vec_len [TvOp] p0 )
    : i nq ( vec_len [TvOp] q )
    : ~ ( Vec i ) k ( __te_copy k0 )
    : ~ ( Vec i ) z ( __te_copy z0 )
    : ( Vec i ) ar ( vec_new [i] )
    : ( Vec i ) ay ( vec_new [i] )
    : ~ i pi 0
    : ~ i qi 0
    : ~ i n fuel
    : ~ i steps 0
    ~ T {
        : b pe >= pi np
        : b qe >= qi nq
        ? & pe qe { ^ @ TeSh { T steps k z } } {}
        ? == n 0 { ^ @ TeSh { F steps k z } } {}
        = n - n 1
        = steps + steps 1
        ? & ! pe ! qe {
            : TvOp o ( vec_at [TvOp] p pi )
            : TvOp o2 ( vec_at [TvOp] q qi )
            : i r ( __te_rd o )
            ? & ( __te_op_eq o o2 ) | < r 0 ! ( __te_has k r ) {
                : i d ( __te_made o )
                ? >= d 0 { ( __te_del_in k d ) } {}
                ( __te_zs_in o z )
                ( __te_al_step o ar ay )
                = pi + pi 1
                = qi + qi 1
            } {
                ? & & & == . o kind OP_DROP == . o2 kind OP_DROPFORCE == . o a . o2 a ! ( __te_has k . o a ) {
                    = pi + pi 1
                    = qi + qi 1
                } {
                    ? & & & & == . o kind OP_COPY == . o2 kind OP_COPY == . o a . o2 a ( __te_al_has ar ay . o2 b . o b ) ! ( __te_has k . o b ) {
                        ( __te_del_in k . o a )
                        ( __te_zs_in o z )
                        ( __te_al_step o2 ar ay )
                        = pi + pi 1
                        = qi + qi 1
                    } {
                        ? & == . o kind OP_DROP ( __te_has z . o a ) {
                            = pi + pi 1
                        } {
                            ? & ( __te_quiet j o ) ! & == . o kind OP_COPY ( __te_quiet j o2 ) {
                                ( __te_taint_in o k )
                                ( __te_zs_in o z )
                                = pi + pi 1
                            } {
                                ? ( __te_quiet j o2 ) {
                                    ( __te_taint_in o2 k )
                                    ( __te_al_step o2 ar ay )
                                    = qi + qi 1
                                } {
                                    ? & & < + pi 1 np == . ( vec_at [TvOp] p + pi 1 ) kind OP_JPUSH ( __te_jfree o ) {
                                        ( vec_put [TvOp] p pi ( vec_at [TvOp] p + pi 1 ) )
                                        ( vec_put [TvOp] p + pi 1 o )
                                    } {
                                        ^ @ TeSh { F steps k z }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } {
            ? ! qe {
                : TvOp o2 ( vec_at [TvOp] q qi )
                ? ! ( __te_quiet j o2 ) { ^ @ TeSh { F steps k z } } {}
                ( __te_taint_in o2 k )
                ( __te_al_step o2 ar ay )
                = qi + qi 1
            } {
                : TvOp o ( vec_at [TvOp] p pi )
                ? & == . o kind OP_DROP ( __te_has z . o a ) {
                    = pi + pi 1
                } {
                    ? ! ( __te_quiet j o ) { ^ @ TeSh { F steps k z } } {}
                    ( __te_taint_in o k )
                    ( __te_zs_in o z )
                    = pi + pi 1
                }
            }
        }
    }
    ^ @ TeSh { F steps k z }
}

// `__te_shadow_all`'s answer through `__te_shadow_al`, one walk per prefix
// of `q`. Only a chunk whose ideal operations copy can pair a copy through
// a register, so for any other the answer is that no prefix shadows it.
@ __te_shadow_al_all b j i fuel ( Vec i ) k0 ( Vec i ) z0 ( Vec TvOp ) p ( Vec TvOp ) q ( Vec b ) chk ( Vec i ) w1 ( Vec i ) w2 → TeShs {
    : TeShs out @ TeShs { ( vec_new [b] ) ( vec_new [i] ) ( vec_new [b] ) }
    : i nq ( vec_len [TvOp] q )
    : b copies ( __te_copies p )
    : ( Vec TvOp ) qq ( vec_new [TvOp] )
    : ~ i m 0
    ~ <= m nq {
        ? copies {
            : TeSh sh ( __te_shadow_al j fuel k0 z0 p qq )
            ( vec_push [b] . out ok . sh ok )
            ( vec_push [i] . out steps . sh steps )
            ( vec_push [b] . out kept & & . sh ok ( __te_chk chk m ) & ( __te_sub . sh k w1 ) ( __te_sub w2 . sh z ) )
        } {
            ( vec_push [b] . out ok F )
            ( vec_push [i] . out steps 0 )
            ( vec_push [b] . out kept F )
        }
        ? < m nq { ( vec_push [TvOp] qq ( vec_at [TvOp] q m ) ) } {}
        = m + m 1
    }
    ^ out
}

// ── The embedding's state ────────────────────────────────────────────

: i EAN_SKIP 0
: i EAN_SEQ 1
: i EAN_BIND 2
: i EAN_SCOPE 3
: i EAN_ITE 4
: i EAN_WHILE 5
: i EAN_BLOCK 6
: i EAN_EXIT 7
: i EAN_ASSIGN 8
: i EAN_ITEP 9
: i EAN_ITEL 10

// The graph (in the term's variables), what the checks decide, the
// positions' nodes (`D.Tie.EAE`), the blocks' landings while their end is
// sought, and counters: [0] the fuel the checks need, [1] the work done,
// [2] the next number for an argument with no register.
: TeCtx {
    ( Vec TvBlock ) cfg
    ( Vec i ) preds
    // whether a returning block is reachable from each block (`__te_succ_on`)
    ( Vec b ) live
    b j
    ( Vec i ) own
    i nvars
    // the program's functions: their parameters' `sink`/`in` and their results
    ( Vec ( Vec b ) ) fsink
    ( Vec ( Vec b ) ) finp
    ( Vec b ) fres
    // (AGORA-1255) whether each function's result type is heapless
    ( Vec b ) fhl
    // per call: its result binding, its registers, its result's register
    ( Vec i ) call_x
    ( Vec ( Vec i ) ) call_rs
    ( Vec i ) call_rv
    // per free: the slot it frees, the register it hands the block over through
    ( Vec i ) free_x
    ( Vec i ) free_r
    // EAE nodes
    ( Vec i ) e_kind
    ( Vec i ) e_bi
    ( Vec i ) e_bk
    ( Vec ( Vec i ) ) e_k1
    ( Vec ( Vec i ) ) e_k2
    ( Vec ( Vec TvOp ) ) e_q
    ( Vec i ) e_a
    ( Vec i ) e_b
    ( Vec i ) e_a1i
    ( Vec i ) e_a1k
    ( Vec i ) e_a2i
    ( Vec i ) e_a2k
    // a block's landings: its key, position and promise
    ( Vec i ) r_key
    ( Vec i ) r_pi
    ( Vec i ) r_pk
    ( Vec ( Vec i ) ) r_k1
    ( Vec ( Vec i ) ) r_k2
    ( Vec i ) ctr
    ( Vec String ) why
    // (AGORA-1259) the result's slot where the function hands an owned
    // result over (`D.Tie.finB`), else -1
    i resv
}

// The blocks around a point, innermost first: a block's end and promise
// (`known` F while it is sought: its exits are recorded under `key`), and
// the scopes opened inside it, innermost first.
: TeXt {
    b known
    i pi
    i pk
    ( Vec i ) k1
    ( Vec i ) k2
    ( Vec i ) scopes
    i key
}

// What a placed body gives: its end, the end's promise and its EAE node.
: TeR {
    b ok
    i ci
    i ck
    ( Vec i ) k1
    ( Vec i ) k2
    i e
}

// The work allowed for one function's positions, in chunks tried.
: i TE_WORK 20000

@ __te_bad TeCtx c s why → TeR {
    ? == 0 ( vec_len [String] . c why ) { ( vec_push [String] . c why ( string_from why ) ) } {}
    ^ @ TeR { F 0 0 ( vec_new [i] ) ( vec_new [i] ) -1 }
}

@ __te_need TeCtx c i n → v {
    ? > n ( vec_at [i] . c ctr 0 ) { ( vec_put [i] . c ctr 0 n ) } {}
}

@ __te_node TeCtx c i kind i bi i bk ( Vec i ) k1 ( Vec i ) k2 ( Vec TvOp ) q i a i b → i {
    : i id ( vec_len [i] . c e_kind )
    ( vec_push [i] . c e_kind kind )
    ( vec_push [i] . c e_bi bi )
    ( vec_push [i] . c e_bk bk )
    ( vec_push [( Vec i )] . c e_k1 k1 )
    ( vec_push [( Vec i )] . c e_k2 k2 )
    ( vec_push [( Vec TvOp )] . c e_q q )
    ( vec_push [i] . c e_a a )
    ( vec_push [i] . c e_b b )
    ( vec_push [i] . c e_a1i 0 )
    ( vec_push [i] . c e_a1k 0 )
    ( vec_push [i] . c e_a2i 0 )
    ( vec_push [i] . c e_a2k 0 )
    ^ id
}

// Position (bi, bk) normalized: past the end of a block with one successor,
// that successor's start; the edges crossed are counted in `ne`.
: TePos {
    i bi
    i bk
    i ne
}

@ __te_adv TeCtx c i bi0 i bk0 → TePos {
    : ~ i bi bi0
    : ~ i bk bk0
    : ~ i ne 0
    : i nb ( vec_len [TvBlock] . c cfg )
    ~ < ne nb {
        : TvBlock blk ( vec_at [TvBlock] . c cfg bi )
        ? != bk ( vec_len [TvOp] . blk ops ) { ^ @ TePos { bi bk ne } } {}
        : i j ( __te_succ_on c blk )
        ? | < j 0 >= j nb { ^ @ TePos { bi bk ne } } {}
        = bi j
        = bk 0
        = ne + ne 1
    }
    ^ @ TePos { bi bk ne }
}

// The block a straight line goes on into from the end of `blk`: its one
// successor, or of two or more the one alone from which a returning block
// is reachable (the others end in a panic: a division's or a bound's check,
// whose ways the body's never takes); -1: none.
@ __te_succ_on TeCtx c TvBlock blk → i {
    : i ns ( vec_len [i] . blk succs )
    : i nb ( vec_len [TvBlock] . c cfg )
    ? == ns 1 { ^ ( vec_at [i] . blk succs 0 ) } {}
    : ~ i r -1
    : ~ i nlive 0
    : ~ b diam T
    : ~ i dm -1
    : ~ i u 0
    ~ < u ns {
        : i s ( vec_at [i] . blk succs u )
        ? | < s 0 >= s nb { ^ -1 } {}
        ? ( vec_at [b] . c live s ) {
            ? < r 0 { = r s } {}
            = nlive + nlive 1
            : TvBlock sb ( vec_at [TvBlock] . c cfg s )
            ? & == 0 ( vec_len [TvOp] . sb ops ) == 1 ( vec_len [i] . sb succs ) {
                : i sm ( vec_at [i] . sb succs 0 )
                ? < dm 0 { = dm sm } { ? != dm sm { = diam F } {} }
            } { = diam F }
        } {}
        = u + u 1
    }
    ? == nlive 1 { ^ r } {}
    ? & & > nlive 1 diam >= dm 0 { ^ r } {}
    ^ -1
}

// The straight line of operations from (bi, bk): each with the position
// after it and the edges crossed so far; on through an edge (`__te_succ_on`)
// only into a block with no other predecessor.
: TeStream {
    ( Vec TvOp ) ops
    ( Vec i ) pi
    ( Vec i ) pk
    ( Vec i ) ne
}

@ __te_stream TeCtx c i bi0 i bk0 → TeStream {
    : TeStream s @ TeStream { ( vec_new [TvOp] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
    : ~ i bi bi0
    : ~ i bk bk0
    : ~ i ne 0
    : i nb ( vec_len [TvBlock] . c cfg )
    ~ T {
        : TvBlock blk ( vec_at [TvBlock] . c cfg bi )
        : i no ( vec_len [TvOp] . blk ops )
        ? < bk no {
            ( vec_push [TvOp] . s ops ( vec_at [TvOp] . blk ops bk ) )
            = bk + bk 1
            ( vec_push [i] . s pi bi )
            ( vec_push [i] . s pk bk )
            ( vec_push [i] . s ne ne )
        } {
            : i nx ( __te_succ_on c blk )
            ? | | < nx 0 >= ne nb != 1 ( vec_at [i] . c preds nx ) { ^ s } {}
            = bi nx
            = bk 0
            = ne + ne 1
        }
    }
    ^ s
}

// ── Chunks ───────────────────────────────────────────────────────────

// A chunk placed: its emitted operations and where it ends.
: TeCh {
    b ok
    ( Vec TvOp ) q
    i bi
    i bk
    ( Vec i ) k1
    ( Vec i ) k2
}

@ __te_ch_bad → TeCh { ^ @ TeCh { F ( vec_new [TvOp] ) 0 0 ( vec_new [i] ) ( vec_new [i] ) } }

// Where the line's first `cur` operations leave the graph: the position
// after them, moved on over the blocks' ends (`__te_adv`).
@ __te_ch_pos TeCtx c TeStream st i ai i ak i cur → TePos {
    ? == cur 0 { ^ ( __te_adv c ai ak ) } {}
    ^ ( __te_adv c ( vec_at [i] . st pi - cur 1 ) ( vec_at [i] . st pk - cur 1 ) )
}

// Whether operation `t` of the line starts a hand-over: the load
// (`read s; copy r s`, or the copy alone) of a register past the body's
// variables that an operation after it sinks. Only a call's or a free's
// chunk sinks (`D.Tie.sinksR`, `D.Tie.freeOps`), and it needs the load
// itself: a chunk before it that took the load would leave the register
// differing where it is sunk.
@ __te_handover_at TeCtx c ( Vec TvOp ) ops i t → b {
    : i n ( vec_len [TvOp] ops )
    : TvOp o ( vec_at [TvOp] ops t )
    : ~ i u t
    ? & == . o kind OP_READ < + t 1 n { = u + t 1 } {}
    : TvOp l ( vec_at [TvOp] ops u )
    ? ! & & == . l kind OP_COPY >= . l a . c nvars | == u t == . l b . o a { ^ F } {}
    : ~ i k + u 1
    ~ < k n {
        : TvOp s ( vec_at [TvOp] ops k )
        ? & == . s kind OP_SINK == . s a . l a { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The ideal operations `p` from (ai, ak) promising (k1, k2): the fewest
// emitted operations that shadow them and the quiet ones after, short of
// a hand-over's load (`__te_handover_at`), ending where the line is
// normalized. With `want` the end is (wi, wk) and, with
// `wantk`, the promise there is (w1, w2), which the shadow must keep.
@ __te_chunk TeCtx c i ai i ak ( Vec i ) k1 ( Vec i ) k2 ( Vec TvOp ) p b want i wi i wk b wantk ( Vec i ) w1 ( Vec i ) w2 → TeCh {
    ( vec_put [i] . c ctr 1 + ( vec_at [i] . c ctr 1 ) 1 )
    ? > ( vec_at [i] . c ctr 1 ) TE_WORK {
        ? == 0 ( vec_len [String] . c why ) { ( vec_push [String] . c why ( string_from `the positions take too long to find` ) ) } {}
        ^ ( __te_ch_bad )
    } {}
    : TeStream st ( __te_stream c ai ak )
    : i ns ( vec_len [TvOp] . st ops )
    : i big 1000000000
    // (with `wantk`, the prefixes that end at (wi, wk), whose sets must
    // keep the promise; none asked for without it)
    : ( Vec b ) chk ( vec_new [b] )
    ? wantk {
        : ~ i t0 0
        ~ <= t0 ns {
            : TePos e0 ( __te_ch_pos c st ai ak t0 )
            ( vec_push [b] chk | & == . e0 bi wi == . e0 bk wk & == 1 ( vec_at [i] . c ctr 4 ) ( __te_ret_eq c wi wk . e0 bi . e0 bk ) )
            = t0 + t0 1
        }
    } {}
    // (the shadow over each prefix of the line, from one walk)
    : TeShs shs ( __te_shadow_all . c j big k1 k2 p . st ops chk w1 w2 )
    : TeCh r ( __te_chunk_pick c st ai ak k1 k2 p want wi wk wantk w1 w2 shs F )
    // (…or through register aliases, as `chunkB` falls back to
    // `shadowAlM`: where the plain shadow finds none, or, with no end
    // sought, where the aliases leave fewer slots that may differ. A
    // register a statement's value goes through differs at its end, the
    // value's slot does not: taken for the plain shadow's, that slot
    // differed from there on, and a loop's head promise grew to hold
    // every owner the loop moves - owners_rotated_in_a_loop, AGORA-1196.)
    ? & . r ok | want wantk { ^ r } {}
    // (a chunk that copies nothing has no alias to walk through)
    ? & . r ok ! ( __te_copies p ) { ^ r } {}
    : TeShs sha ( __te_shadow_al_all . c j big k1 k2 p . st ops chk w1 w2 )
    : TeCh r2 ( __te_chunk_pick c st ai ak k1 k2 p want wi wk wantk w1 w2 sha T )
    ? . r2 ok {
        ? ! . r ok { ^ r2 } {}
        ? < ( vec_len [i] . r2 k1 ) ( vec_len [i] . r k1 ) { ^ r2 } {}
    } {}
    ? . r ok { ^ r } {}
    ? == 0 ( vec_len [String] . c why ) {
        // (the first attempt's reason, `bi` of a failed pick)
        ? == . r bi 1 {
            : String w ( string_from `no emitted operations shadow ` )
            ( __te_ops_text w p )
            ( vec_push [String] . c why w )
        } {
            ? == . r bi 2 { ( vec_push [String] . c why ( string_from `a chunk's shadow differs from its prefix's` ) ) } {
                ( vec_push [String] . c why ( string_from ? want `a chunk's emitted operations do not reach where the body goes on` `a chunk's emitted operations do not shadow it` ) )
            }
        }
    } {}
    ^ ( __te_ch_bad )
}

// (AGORA-1263) A call's result made on its register and moved into a
// binding's slot (`new t` then `copy y t`, `y` a variable's) that the chunk
// `p` itself does not make: the move is the next chunk's, the binding's.
@ __te_var_copy TeCtx c ( Vec TvOp ) p TvOp prev TvOp o → b {
    ? ! & == . o kind OP_COPY < . o a . c nvars { ^ F } {}
    ? ! & == . prev kind OP_NEW == . prev a . o b { ^ F } {}
    : i n ( vec_len [TvOp] p )
    : ~ i k 0
    ~ < k n {
        : TvOp q ( vec_at [TvOp] p k )
        ? & & == . q kind OP_COPY == . q a . o a == . q b . o b { ^ F } {}
        = k + k 1
    }
    ^ T
}

// (AGORA-1259) The move of the returned value into the result's slot
// (`copy RES v`) that the chunk `p` itself does not make: the move is the
// assignment's, the next chunk's, so the result's slot does not differ
// where the body ends and its hand-over begins (`D.Tie.finB`, `endB`).
@ __te_res_copy TeCtx c ( Vec TvOp ) p TvOp o → b {
    ? | < . c resv 0 ! & == . o kind OP_COPY == . o a . c resv { ^ F } {}
    : i n ( vec_len [TvOp] p )
    : ~ i k 0
    ~ < k n {
        : TvOp q ( vec_at [TvOp] p k )
        ? & == . q kind OP_COPY == . q a . c resv { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A failed pick, its reason in `bi`: 1 no prefix shadows the chunk, 2 the
// sets of the one taken differ from its prefix's, 3 no prefix ends where
// the body goes on, or keeps its promise there.
@ __te_ch_why i r → TeCh { ^ @ TeCh { F ( vec_new [TvOp] ) r 0 ( vec_new [i] ) ( vec_new [i] ) } }

// `__te_chunk`'s choice among the prefixes `shs` answers for: the fewest
// emitted operations that shadow `p` and the quiet ones after, short of a
// hand-over's load. With `al` the sets at the end are those of the walk
// through register aliases (`__te_shadow_al`).
@ __te_chunk_pick TeCtx c TeStream st i ai i ak ( Vec i ) k1 ( Vec i ) k2 ( Vec TvOp ) p b want i wi i wk b wantk ( Vec i ) w1 ( Vec i ) w2 TeShs shs b al → TeCh {
    : i ns ( vec_len [TvOp] . st ops )
    : i big 1000000000
    // the fewest
    : ~ i m0 -1
    : ~ i m 0
    ~ & < m0 0 <= m ns {
        ? ( vec_at [b] . shs ok m ) { = m0 m } { = m + m 1 }
    }
    ? < m0 0 { ^ ( __te_ch_why 1 ) } {}
    : ~ i m2 m0
    // (AGORA-1263: nor past the move of a value just made into a
    // variable's slot, which the next chunk's own `copy` shadows: a call's
    // result bound to a temporary and moved into its binding)
    ~ & & & & < m2 ns ( __te_quiet . c j ( vec_at [TvOp] . st ops m2 ) ) ! ( __te_handover_at c . st ops m2 ) ! & > m2 0 ( __te_var_copy c p ( vec_at [TvOp] . st ops - m2 1 ) ( vec_at [TvOp] . st ops m2 ) ) ! ( __te_res_copy c p ( vec_at [TvOp] . st ops m2 ) ) { = m2 + m2 1 }
    // try from the longest down (from the fewest up for a given end)
    : ~ TeCh best ( __te_ch_why 3 )
    : ~ i cur ? want m0 m2
    ~ ? want <= cur ns >= cur m0 {
        ? ( vec_at [b] . shs ok cur ) {
            : ~ i ne 0
            ? > cur 0 { = ne ( vec_at [i] . st ne - cur 1 ) } {}
            : TePos e ( __te_ch_pos c st ai ak cur )
            : b at0 & == . e bi wi == . e bk wk
            : b ateq & == 1 ( vec_at [i] . c ctr 4 ) ( __te_ret_eq c wi wk . e bi . e bk )
            : b at | ! want | at0 ateq
            : b kept | ! wantk ( vec_at [b] . shs kept cur )
            ? & at kept {
                : ( Vec TvOp ) qq ( vec_new [TvOp] )
                : ~ i t 0
                ~ < t cur { ( vec_push [TvOp] qq ( vec_at [TvOp] . st ops t ) ) = t + t 1 }
                ( __te_need c + ( vec_at [i] . shs steps cur ) 1 )
                ( __te_need c + + + cur ne . e ne 1 )
                ? wantk { ^ @ TeCh { T qq . e bi . e bk ( __te_copy w1 ) ( __te_copy w2 ) } } {}
                // (the sets at its end: the walk over this prefix alone)
                : TeSh sh ? al ( __te_shadow_al . c j big k1 k2 p qq ) ( __te_shadow . c j big k1 k2 p qq )
                ? ! . sh ok { ^ ( __te_ch_why 2 ) } {}
                ? | want ! al { ^ @ TeCh { T qq . e bi . e bk ( __te_sorted_own . sh k ) ( __te_sorted_own . sh z ) } } {}
                // (through aliases, with no end sought: the shortest prefix
                // whose shadow leaves the fewest slots that may differ. A
                // longer one takes in the loads of the statements after,
                // whose registers then differ at its end and its value's
                // slot with them; and an alias lives within its chunk, so
                // the load of a register the next statement copies through
                // is that statement's.)
                ? | ! . best ok <= ( vec_len [i] . sh k ) ( vec_len [i] . best k1 ) { = best @ TeCh { T qq . e bi . e bk ( __te_sorted_own . sh k ) ( __te_sorted_own . sh z ) } } {}
            } {}
        } {}
        = cur ? want + cur 1 - cur 1
    }
    ? . best ok { ^ best } {}
    ^ ( __te_ch_why 3 )
}

// ── Placing the body ─────────────────────────────────────────────────

@ __te_push_scope ( Vec TeXt ) g i x → ( Vec TeXt ) {
    : ( Vec TeXt ) o ( vec_new [TeXt] )
    : i n ( vec_len [TeXt] g )
    : ~ i k 0
    ~ < k n {
        : TeXt t ( vec_at [TeXt] g k )
        ? == k 0 {
            : ( Vec i ) sc ( vec_new [i] )
            ( vec_push [i] sc x )
            : i ns ( vec_len [i] . t scopes )
            : ~ i j 0
            ~ < j ns { ( vec_push [i] sc ( vec_at [i] . t scopes j ) ) = j + j 1 }
            ( vec_push [TeXt] o @ TeXt { . t known . t pi . t pk ( __te_copy . t k1 ) ( __te_copy . t k2 ) sc . t key } )
        } {
            ( vec_push [TeXt] o t )
        }
        = k + k 1
    }
    ^ o
}

@ __te_push_block ( Vec TeXt ) g b known i pi i pk ( Vec i ) k1 ( Vec i ) k2 i key → ( Vec TeXt ) {
    : ( Vec TeXt ) o ( vec_new [TeXt] )
    ( vec_push [TeXt] o @ TeXt { known pi pk ( __te_copy k1 ) ( __te_copy k2 ) ( vec_new [i] ) key } )
    : i n ( vec_len [TeXt] g )
    : ~ i k 0
    ~ < k n { ( vec_push [TeXt] o ( vec_at [TeXt] g k ) ) = k + k 1 }
    ^ o
}

// `D.Tie.exitOps own g n`.
@ __te_exit_ops ( Vec i ) own ( Vec TeXt ) g i n → ( Vec TvOp ) {
    : ( Vec TvOp ) o ( vec_new [TvOp] )
    : i ng ( vec_len [TeXt] g )
    : ~ i k 0
    ~ & < k ng <= k n {
        : ( Vec i ) sc . ( vec_at [TeXt] g k ) scopes
        : i ns ( vec_len [i] sc )
        : ~ i j 0
        ~ < j ns {
            : ( Vec TvOp ) e ( __te_end_ops own ( vec_at [i] sc j ) )
            : i ne ( vec_len [TvOp] e )
            : ~ i t 0
            ~ < t ne { ( vec_push [TvOp] o ( vec_at [TvOp] e t ) ) = t + t 1 }
            = j + j 1
        }
        = k + k 1
    }
    ^ o
}

// The call of binding `x`: its index among the calls, -1: none yet.
// `D.Tie.SK.hlVars`: variables bound to heapless-element channels in subtree `n`.
@ __te_sk_hl_vars TeSk sk i n ( Vec i ) out → v {
    ? < n 0 { ^ } {}
    : i k ( vec_at [i] . sk kind n )
    ? & == k SKN_LETCHANNEW == ( vec_at [i] . sk y n ) 1 {
        ( __te_add_in out ( vec_at [i] . sk x n ) )
    } {}
    : i a ( vec_at [i] . sk a n )
    : i bb ( vec_at [i] . sk b n )
    ? >= a 0 { ( __te_sk_hl_vars sk a out ) } {}
    ? >= bb 0 { ( __te_sk_hl_vars sk bb out ) } {}
}

// A call node's parameters' flags from the program's table `tab`: its
// callee's, or, for a call through a closure package (`SKN_CALLC`), its
// interface's after the receiver (`sig.params.tail`, AGORA-1248).
@ __te_psig ( Vec ( Vec b ) ) tab i kind i f → ( Vec b ) {
    : ( Vec b ) o ( vec_new [b] )
    ? | < f 0 >= f ( vec_len [( Vec b )] tab ) { ^ o } {}
    : ( Vec b ) v ( vec_at [( Vec b )] tab f )
    : i n ( vec_len [b] v )
    : ~ i k ? == kind SKN_CALLC 1 0
    ~ < k n { ( vec_push [b] o ( vec_at [b] v k ) ) = k + k 1 }
    ^ o
}

// Whether `v` is in `D.Tie.SK.vars` of subtree `n`.
@ __te_sk_has_var TeSk sk i n i v → b {
    ? < n 0 { ^ F } {}
    : i k ( vec_at [i] . sk kind n )
    ? ! | | | | | | | == k SKN_PANIC == k SKN_SKIP == k SKN_SEQ == k SKN_ITE == k SKN_WHILE == k SKN_BLOCK == k SKN_LOOP == k SKN_EXIT {
        ? == ( vec_at [i] . sk x n ) v { ^ T } {}
    } {}
    ? & | | | | | | | == k SKN_LETVAR == k SKN_ASGV == k SKN_PUSH == k SKN_EDIT == k SKN_LETCHANSEND == k SKN_LETCHANRECV == k SKN_LETCHANCLOSE == k SKN_LETDVAR == ( vec_at [i] . sk y n ) v { ^ T } {}
    ? & == k SKN_LETCHANSEND == ( vec_at [i] . sk f n ) v { ^ T } {}
    ? & == k SKN_CALLC == ( vec_at [i] . sk y n ) v { ^ T } {}
    ? | | | | | == k SKN_LETCALL == k SKN_CALLC == k SKN_EDIT == k SKN_LETMAKE == k SKN_LETCHANNEW == k SKN_LETDMAKE {
        ? ( __te_has ( vec_at [( Vec i )] . sk args n ) v ) { ^ T } {}
    } {}
    : i a ( vec_at [i] . sk a n )
    : i bb ( vec_at [i] . sk b n )
    ? & >= a 0 ( __te_sk_has_var sk a v ) { ^ T } {}
    ? & >= bb 0 ( __te_sk_has_var sk bb v ) { ^ T } {}
    ^ F
}

// `D.Tie.SK.callsHlB`, mirrored over the body's nodes from `n` with `hl`
// tracking variables bound to heapless-element channels.
@ __te_calls_hl_ok TeCtx c TeSk sk i n ( Vec i ) rr ( Vec i ) hl → b {
    ? < n 0 { ^ T } {}
    : i k ( vec_at [i] . sk kind n )
    : i x ( vec_at [i] . sk x n )
    : i y ( vec_at [i] . sk y n )
    : i a ( vec_at [i] . sk a n )
    : i bb ( vec_at [i] . sk b n )
    ? == k SKN_LETNEW {
        ? | ! ( __te_has . c own x ) ( __te_has hl x ) { ^ F } {}
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_LETEXPR {
        ? | ( __te_has . c own x ) ( __te_has hl x ) { ^ F } {}
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_LETMAKE {
        ? | ( __te_has . c own x ) ( __te_has hl x ) { ^ F } {}
        : ( Vec i ) ma ( vec_at [( Vec i )] . sk args n )
        : i nma ( vec_len [i] ma )
        : ~ i u 0
        ~ < u nma {
            ? ( __te_has . c own ( vec_at [i] ma u ) ) { ^ F } {}
            = u + u 1
        }
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_LETVAR {
        ? | != ( __te_has . c own x ) ( __te_has . c own y ) ( __te_has hl x ) { ^ F } {}
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_ASGE {
        ^ & ! ( __te_has . c own x ) ! ( __te_has hl x )
    } {}
    ? == k SKN_ASGV {
        ^ & & != x y == ( __te_has . c own x ) ( __te_has . c own y ) ! ( __te_has hl x )
    } {}
    ? | == k SKN_PUSH == k SKN_EDIT {
        ? & >= y 0 ( __te_has . c own y ) { ^ F } {}
        ^ T
    } {}
    ? == k SKN_FREE {
        ^ & ( __te_has . c own x ) ( __te_has rr ( __te_free_reg c x ) )
    } {}
    ? == k SKN_LETCHANNEW {
        : ( Vec i ) qkp ( vec_at [( Vec i )] . sk args n )
        ? != ( vec_len [i] qkp ) 3 { ^ F } {}
        : i qv ( vec_at [i] qkp 0 )
        : i kv ( vec_at [i] qkp 1 )
        : i pv ( vec_at [i] qkp 2 )
        ? | | | == qv kv == qv pv == qv x | | == kv pv == kv x == pv x { ^ F } {}
        ? | | | ( __te_has hl qv ) ( __te_has hl kv ) ( __te_has hl pv ) ( __te_has hl x ) { ^ F } {}
        ? | | | ( __te_has . c own qv ) ( __te_has . c own kv ) ( __te_has . c own pv ) ! ( __te_has . c own x ) { ^ F } {}
        ? == y 1 {
            : ( Vec i ) hl2 ( __te_add hl x )
            ^ ( __te_calls_hl_ok c sk a rr hl2 )
        } {}
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_LETCHANSEND {
        ? | | ( __te_has . c own x ) ( __te_has . c own y ) ( __te_has hl x ) { ^ F } {}
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_LETCHANRECV {
        ? | ! | ( __te_has . c own x ) ( __te_has hl y ) ( __te_has hl x ) { ^ F } {}
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_LETCHANCLOSE {
        ? | ( __te_has . c own x ) ( __te_has hl x ) { ^ F } {}
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_LETDMAKE {
        ? ( __te_has hl x ) { ^ F } {}
        : ( Vec i ) ma ( vec_at [( Vec i )] . sk args n )
        : i nma ( vec_len [i] ma )
        : ~ i u 0
        ~ < u nma {
            ? ( __te_has . c own ( vec_at [i] ma u ) ) { ^ F } {}
            = u + u 1
        }
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_LETDVAR {
        ? | & ( __te_has . c own y ) ! ( __te_has . c own x ) ( __te_has hl x ) { ^ F } {}
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? | == k SKN_LETCALL == k SKN_CALLC {
        ? ( __te_has hl x ) { ^ F } {}
        : i f ( vec_at [i] . sk f n )
        ? | < f 0 >= f ( vec_len [b] . c fres ) { ^ F } {}
        // (`SK.CallsHl`: `own x = fn.resOwn`, or - a direct call, AGORA-1255 -
        // an unflagged result of a heapless type, which the binary gives no
        // slot: `own x = false ∧ fn.resTy.isHeapless`)
        : b hlres & & == k SKN_LETCALL ! ( __te_has . c own x ) & < f ( vec_len [b] . c fhl ) ( vec_at [b] . c fhl f )
        ? & != ( __te_has . c own x ) ( vec_at [b] . c fres f ) ! hlres { ^ F } {}
        : ( Vec i ) cargs ( vec_at [( Vec i )] . sk args n )
        : ( Vec b ) csink ( __te_psig . c fsink k f )
        : ( Vec b ) cinp ( __te_psig . c finp k f )
        : i nca ( vec_len [i] cargs )
        : ~ i p0 0
        ~ & < p0 nca < p0 ( vec_len [b] csink ) {
            : i av0 ( vec_at [i] cargs p0 )
            ? ( vec_at [b] csink p0 ) {
                ? ! ( __te_has . c own av0 ) { ^ F } {}
            } {
                ? ! ( vec_at [b] cinp p0 ) {
                    ? ( __te_has hl av0 ) { ^ F } {}
                    ? & ( __te_ovar sk . c fsink av0 ) ! ( __te_has . c own av0 ) { ^ F } {}
                } {}
            }
            = p0 + p0 1
        }
        : i ci ( __te_call_ix c x )
        : ( Vec i ) rs ? >= ci 0 ( vec_at [( Vec i )] . c call_rs ci ) ( vec_new [i] )
        : i nr ( vec_len [i] rs )
        ? != nr nca { ^ F } {}
        : ~ i u 0
        ~ < u nr {
            : i r ( vec_at [i] rs u )
            ? ! ( __te_has rr r ) { ^ F } {}
            : ~ i w + u 1
            ~ < w nr { ? == ( vec_at [i] rs w ) r { ^ F } {} = w + w 1 }
            = u + u 1
        }
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? == k SKN_SEQ {
        : ( Vec i ) ah ( vec_new [i] )
        ( __te_sk_hl_vars sk a ah )
        : i nah ( vec_len [i] ah )
        : ~ i u 0
        ~ < u nah {
            ? ( __te_sk_has_var sk bb ( vec_at [i] ah u ) ) { ^ F } {}
            = u + u 1
        }
        ? ! ( __te_calls_hl_ok c sk a rr hl ) { ^ F } {}
        ^ ( __te_calls_hl_ok c sk bb rr hl )
    } {}
    ? | == k SKN_WHILE == k SKN_LOOP {
        // Heapless channels created inside a loop body are rejected to match
        // `D.Tie.SK.callsHlB` (which requires `s.hlVars` disjoint from `s.vars`).
        : ( Vec i ) sh ( vec_new [i] )
        ( __te_sk_hl_vars sk a sh )
        : i nsh ( vec_len [i] sh )
        : ~ i u 0
        ~ < u nsh {
            ? ( __te_sk_has_var sk a ( vec_at [i] sh u ) ) { ^ F } {}
            = u + u 1
        }
        ^ ( __te_calls_hl_ok c sk a rr hl )
    } {}
    ? >= a 0 {
        ? ! ( __te_calls_hl_ok c sk a rr hl ) { ^ F } {}
    } {}
    ? >= bb 0 {
        ? ! ( __te_calls_hl_ok c sk bb rr hl ) { ^ F } {}
    } {}
    ^ T
}

@ __te_calls_ok TeCtx c TeSk sk i root ( Vec i ) rr → b {
    ^ ( __te_calls_hl_ok c sk root rr ( vec_new [i] ) )
}

@ __te_call_ix TeCtx c i x → i {
    : i n ( vec_len [i] . c call_x )
    : ~ i k 0
    ~ < k n { ? == ( vec_at [i] . c call_x k ) x { ^ k } {} = k + k 1 }
    ^ -1
}

// The ideal operations of binding node `n` (a call's: its registers read
// off the emitted line from (ai, ak), recorded the first time).
@ __te_bind_ops TeCtx c TeSk sk i n i ai i ak → ( Vec TvOp ) {
    : i kind ( vec_at [i] . sk kind n )
    : i x ( vec_at [i] . sk x n )
    ? == kind SKN_LETNEW {
        : ( Vec TvOp ) o ( vec_new [TvOp] )
        // (`y = 1`: `SK.letUndef`, no value made, only the registration)
        ? == ( vec_at [i] . sk y n ) 0 { ( vec_push [TvOp] o ( __te_op OP_NEW x 0 ) ) } {}
        ( vec_push [TvOp] o ( __te_op OP_JPUSH x x ) )
        ^ o
    } {}
    ? == kind SKN_LETCHANNEW {
        : ( Vec i ) qkp ( vec_at [( Vec i )] . sk args n )
        : ( Vec TvOp ) o ( vec_new [TvOp] )
        ( vec_push [TvOp] o ( __te_op OP_PUT ( vec_at [i] qkp 0 ) 0 ) )
        ( vec_push [TvOp] o ( __te_op OP_PUT ( vec_at [i] qkp 1 ) 0 ) )
        ( vec_push [TvOp] o ( __te_op OP_PUT ( vec_at [i] qkp 2 ) 0 ) )
        ( vec_push [TvOp] o ( __te_op OP_NEW x 0 ) )
        ( vec_push [TvOp] o ( __te_op OP_JPUSH x x ) )
        ^ o
    } {}
    ? | == kind SKN_LETCHANRECV == kind SKN_LETDMAKE {
        : ( Vec TvOp ) o ( vec_new [TvOp] )
        ? ( __te_has . c own x ) {
            ( vec_push [TvOp] o ( __te_op OP_NEW x 0 ) )
            ( vec_push [TvOp] o ( __te_op OP_JPUSH x x ) )
        } {
            ( vec_push [TvOp] o ( __te_op OP_PUT x 0 ) )
        }
        ^ o
    } {}
    ? | | | == kind SKN_LETEXPR == kind SKN_LETMAKE == kind SKN_LETCHANSEND == kind SKN_LETCHANCLOSE {
        : ( Vec TvOp ) o ( vec_new [TvOp] )
        ( vec_push [TvOp] o ( __te_op OP_PUT x 0 ) )
        ^ o
    } {}
    ? == kind SKN_LETVAR { ^ ( __te_var_ops . c own x ( vec_at [i] . sk y n ) ) } {}
    ? == kind SKN_LETDVAR {
        : i y ( vec_at [i] . sk y n )
        ? & ( __te_has . c own x ) ! ( __te_has . c own y ) {
            : ( Vec TvOp ) o ( vec_new [TvOp] )
            ( vec_push [TvOp] o ( __te_op OP_NEW x 0 ) )
            ( vec_push [TvOp] o ( __te_op OP_JPUSH x x ) )
            ^ o
        } {}
        ^ ( __te_var_ops . c own x y )
    } {}
    // a call
    : i f ( vec_at [i] . sk f n )
    : ( Vec b ) sink ( __te_psig . c fsink kind f )
    // (AGORA-1255) the result's operations follow the binding's own bit
    // (`LowK.letcall`: `resOpsO rv (own x) x ++ resJ (own x) x`), which is
    // the callee's `resOwn` but for an unflagged heapless result
    : b res_own ? == ( vec_at [i] . sk kind n ) SKN_LETCALL ( __te_has . c own x ) ( vec_at [b] . c fres f )
    : ( Vec i ) args ( vec_at [( Vec i )] . sk args n )
    : ~ i ci ( __te_call_ix c x )
    ? < ci 0 {
        : TeStream st ( __te_stream c ai ak )
        : i ns ( vec_len [TvOp] . st ops )
        : ( Vec i ) rs ( vec_new [i] )
        : i na ( vec_len [i] args )
        : ~ i k 0
        ~ < k na {
            : i a ( vec_at [i] args k )
            : ~ i r -1
            : ~ i t 0
            ~ & < t ns < r 0 {
                : TvOp o ( vec_at [TvOp] . st ops t )
                ? & & & == . o kind OP_COPY == . o b a >= . o a . c nvars ! ( __te_has rs . o a ) { = r . o a } {}
                = t + t 1
            }
            ? < r 0 {
                = r ( vec_at [i] . c ctr 2 )
                ( vec_put [i] . c ctr 2 + r 1 )
            } {}
            ( vec_push [i] rs r )
            = k + k 1
        }
        : ~ i rv -1
        ? res_own {
            : ~ i t 0
            ~ & < + t 1 ns < rv 0 {
                : TvOp o ( vec_at [TvOp] . st ops t )
                : TvOp o2 ( vec_at [TvOp] . st ops + t 1 )
                ? & & & & == . o kind OP_NEW >= . o a . c nvars == . o2 kind OP_COPY == . o2 a x == . o2 b . o a { = rv . o a } {}
                = t + t 1
            }
        } {}
        = ci ( vec_len [i] . c call_x )
        ( vec_push [i] . c call_x x )
        ( vec_push [( Vec i )] . c call_rs rs )
        ( vec_push [i] . c call_rv rv )
    } {}
    ^ ( __te_call_ops sink res_own ( vec_at [i] . c call_rv ci ) x args ( vec_at [( Vec i )] . c call_rs ci ) )
}

// Body node `n`, inside the blocks `g`, from (ai, ak) promising (k1, k2).
// With `want` it ends at (wi, wk), and with `wantk` promising (w1, w2).
@ __te_emb TeCtx c TeSk sk ( Vec TeXt ) g i n i ai i ak ( Vec i ) k1 ( Vec i ) k2 b want i wi i wk b wantk ( Vec i ) w1 ( Vec i ) w2 → TeR {
    : i kind ( vec_at [i] . sk kind n )
    : ( Vec TvOp ) none ( vec_new [TvOp] )
    ? == kind SKN_SKIP {
        ? want {
            ? | != wi ai != wk ak { ^ ( __te_bad c `an empty arm or body that does not reach where the body goes on` ) } {}
            ? wantk {
                ? ! & ( __te_sub k1 w1 ) ( __te_sub w2 k2 ) { ^ ( __te_bad c `an empty arm or body that cannot keep the promise where it ends` ) } {}
                ^ @ TeR { T ai ak ( __te_copy w1 ) ( __te_copy w2 ) ( __te_node c EAN_SKIP 0 0 ( vec_new [i] ) ( vec_new [i] ) none -1 -1 ) }
            } {}
        } {}
        ^ @ TeR { T ai ak ( __te_copy k1 ) ( __te_copy k2 ) ( __te_node c EAN_SKIP 0 0 ( vec_new [i] ) ( vec_new [i] ) none -1 -1 ) }
    } {}
    ? == kind SKN_PANIC {
        // (no run through it ends normally: it ends where it is wanted to)
        : i ci ? want wi ai
        : i ck ? want wk ak
        ? wantk { ^ @ TeR { T ci ck ( __te_copy w1 ) ( __te_copy w2 ) ( __te_node c EAN_SKIP 0 0 ( vec_new [i] ) ( vec_new [i] ) none -1 -1 ) } } {}
        ^ @ TeR { T ci ck ( __te_copy k1 ) ( __te_copy k2 ) ( __te_node c EAN_SKIP 0 0 ( vec_new [i] ) ( vec_new [i] ) none -1 -1 ) }
    } {}
    ? == kind SKN_SEQ {
        : TeR ra ( __te_emb c sk g ( vec_at [i] . sk a n ) ai ak k1 k2 F 0 0 F ( vec_new [i] ) ( vec_new [i] ) )
        ? ! . ra ok { ^ ra } {}
        : TeR rb ( __te_emb c sk g ( vec_at [i] . sk b n ) . ra ci . ra ck . ra k1 . ra k2 want wi wk wantk w1 w2 )
        ? ! . rb ok { ^ rb } {}
        ^ @ TeR { T . rb ci . rb ck . rb k1 . rb k2 ( __te_node c EAN_SEQ . ra ci . ra ck . ra k1 . ra k2 none . ra e . rb e ) }
    } {}
    ? | | | | | == kind SKN_LETNEW == kind SKN_LETEXPR == kind SKN_LETMAKE == kind SKN_LETVAR | == kind SKN_LETCALL == kind SKN_CALLC | | | | | == kind SKN_LETCHANNEW == kind SKN_LETCHANSEND == kind SKN_LETCHANRECV == kind SKN_LETCHANCLOSE == kind SKN_LETDMAKE == kind SKN_LETDVAR {
        : ( Vec TvOp ) p ( __te_bind_ops c sk n ai ak )
        : TeCh ch ( __te_chunk c ai ak k1 k2 p F 0 0 F ( vec_new [i] ) ( vec_new [i] ) )
        ? ! . ch ok { ^ ( __te_bad c `` ) } {}
        : TeR rs ( __te_emb c sk g ( vec_at [i] . sk a n ) . ch bi . ch bk . ch k1 . ch k2 want wi wk wantk w1 w2 )
        ? & ! . rs ok & want | != . ch bi wi != . ch bk wk {
            : TeCh ch0 ( __te_chunk c ai ak k1 k2 p T wi wk F ( vec_new [i] ) ( vec_new [i] ) )
            ? . ch0 ok {
                : TeR rs0 ( __te_emb c sk g ( vec_at [i] . sk a n ) . ch0 bi . ch0 bk . ch0 k1 . ch0 k2 want wi wk wantk w1 w2 )
                ? . rs0 ok {
                    ^ @ TeR { T . rs0 ci . rs0 ck . rs0 k1 . rs0 k2 ( __te_node c EAN_BIND . ch0 bi . ch0 bk . ch0 k1 . ch0 k2 . ch0 q . rs0 e -1 ) }
                } {}
            } {}
        } {}
        ? ! . rs ok { ^ rs } {}
        ^ @ TeR { T . rs ci . rs ck . rs k1 . rs k2 ( __te_node c EAN_BIND . ch bi . ch bk . ch k1 . ch k2 . ch q . rs e -1 ) }
    } {}
    ? == kind SKN_SCOPE {
        : i x ( vec_at [i] . sk x n )
        : i body ( vec_at [i] . sk a n )
        : TeR rb ( __te_emb c sk ( __te_push_scope g x ) body ai ak k1 k2 F 0 0 F ( vec_new [i] ) ( vec_new [i] ) )
        ? ! . rb ok { ^ rb } {}
        ? ( __te_no_normal sk body ) {
            : i e ( __te_node c EAN_SCOPE . rb ci . rb ck ( __te_copy . rb k1 ) ( __te_copy . rb k2 ) none . rb e -1 )
            ? & want wantk { ^ @ TeR { T wi wk ( __te_copy w1 ) ( __te_copy w2 ) e } } {}
            ^ @ TeR { T . rb ci . rb ck . rb k1 . rb k2 e }
        } {}
        : TeCh ch ( __te_chunk c . rb ci . rb ck . rb k1 . rb k2 ( __te_end_ops . c own x ) want wi wk wantk w1 w2 )
        ? & ! . ch ok & want | != . rb ci wi != . rb ck wk {
            : TeR rb0 ( __te_emb c sk ( __te_push_scope g x ) body ai ak k1 k2 T wi wk F ( vec_new [i] ) ( vec_new [i] ) )
            ? . rb0 ok {
                : TeCh ch0 ( __te_chunk c . rb0 ci . rb0 ck . rb0 k1 . rb0 k2 ( __te_end_ops . c own x ) want wi wk wantk w1 w2 )
                ? . ch0 ok {
                    ^ @ TeR { T . ch0 bi . ch0 bk . ch0 k1 . ch0 k2 ( __te_node c EAN_SCOPE . rb0 ci . rb0 ck . rb0 k1 . rb0 k2 . ch0 q . rb0 e -1 ) }
                } {}
            } {}
        } {}
        ? ! . ch ok { ^ ( __te_bad c `` ) } {}
        ^ @ TeR { T . ch bi . ch bk . ch k1 . ch k2 ( __te_node c EAN_SCOPE . rb ci . rb ck . rb k1 . rb k2 . ch q . rb e -1 ) }
    } {}
    ? == kind SKN_RBIND {
        // (in the same blocks: no exit leaves it; its end always has a chunk)
        : i x ( vec_at [i] . sk x n )
        : TeR rb ( __te_emb c sk g ( vec_at [i] . sk a n ) ai ak k1 k2 F 0 0 F ( vec_new [i] ) ( vec_new [i] ) )
        ? ! . rb ok { ^ rb } {}
        : TeCh ch ( __te_chunk c . rb ci . rb ck . rb k1 . rb k2 ( __te_end_ops . c own x ) want wi wk wantk w1 w2 )
        ? ! . ch ok { ^ ( __te_bad c `` ) } {}
        ^ @ TeR { T . ch bi . ch bk . ch k1 . ch k2 ( __te_node c EAN_SCOPE . rb ci . rb ck . rb k1 . rb k2 . ch q . rb e -1 ) }
    } {}
    ? == kind SKN_ITE {
        // (a branch on a literal: A2 takes one arm alone, and the compiled
        // code, which folds the branch, runs it: that arm from here,
        // `EmbE.iteL` / `iteL0`)
        : i lx ( vec_at [i] . sk x n )
        ? > lx 0 {
            : i arm ? == lx 1 ( vec_at [i] . sk b n ) ( vec_at [i] . sk a n )
            : TeR rl ( __te_emb c sk g arm ai ak k1 k2 want wi wk wantk w1 w2 )
            ? ! . rl ok { ^ rl } {}
            ^ @ TeR { T . rl ci . rl ck . rl k1 . rl k2 ( __te_node c EAN_ITEL 0 0 ( vec_new [i] ) ( vec_new [i] ) none . rl e -1 ) }
        } {}
        : TvBlock blk ( vec_at [TvBlock] . c cfg ai )
        : b atend & == ak ( vec_len [TvOp] . blk ops ) == ( vec_len [i] . blk succs ) 2
        // (a branch whose second arm panics, a bounds check the graph makes
        // inside a call: its first arm from here, `EmbE.iteP`; tried first
        // even at a block's end, where the graph's branch may be the next
        // statement's, and if it fails there, as a branch of the graph)
        ? == ( vec_at [i] . sk kind ( vec_at [i] . sk b n ) ) SKN_PANIC {
            : TeR ra ( __te_emb c sk g ( vec_at [i] . sk a n ) ai ak k1 k2 want wi wk wantk w1 w2 )
            ? . ra ok {
                ^ @ TeR { T . ra ci . ra ck . ra k1 . ra k2 ( __te_node c EAN_ITEP 0 0 ( vec_new [i] ) ( vec_new [i] ) none . ra e -1 ) }
            } {}
            ? ! atend { ^ ra } {}
        } {}
        : i na ( vec_at [i] . sk a n )
        : i nb ( vec_at [i] . sk b n )
        ? ! atend {
            // (AGORA-1263) a branch the graph does not make here: both arms
            // placed from this point (`EmbE.ite` with walks of no step), as
            // a branch whose arms make no drop operation compiles to an
            // empty diamond, which the positions pass straight through
            ? & ! ( __te_no_normal sk na ) ! ( __te_no_normal sk nb ) {
                : i mcall0 ( vec_len [i] . c call_x )
                : i mfree0 ( vec_len [i] . c free_x )
                : i nwhy0 ( vec_len [String] . c why )
                : TeR r1 ( __te_emb c sk g na ai ak k1 k2 want wi wk F ( vec_new [i] ) ( vec_new [i] ) )
                ? . r1 ok {
                    : TeR r2 ( __te_emb c sk g nb ai ak k1 k2 T . r1 ci . r1 ck F ( vec_new [i] ) ( vec_new [i] ) )
                    ? & . r2 ok & == . r2 ci . r1 ci == . r2 ck . r1 ck {
                        : ( Vec i ) c1 ( __te_union . r1 k1 . r2 k1 )
                        : ( Vec i ) c2 ( __te_inter . r1 k2 . r2 k2 )
                        : TeR f1 ( __te_emb c sk g na ai ak k1 k2 T . r1 ci . r1 ck T c1 c2 )
                        ? . f1 ok {
                            : TeR f2 ( __te_emb c sk g nb ai ak k1 k2 T . r1 ci . r1 ck T c1 c2 )
                            ? . f2 ok {
                                : i e ( __te_node c EAN_ITE 0 0 ( vec_new [i] ) ( vec_new [i] ) none . f1 e . f2 e )
                                ( vec_put [i] . c e_a1i e ai )
                                ( vec_put [i] . c e_a1k e ak )
                                ( vec_put [i] . c e_a2i e ai )
                                ( vec_put [i] . c e_a2k e ak )
                                ^ @ TeR { T . r1 ci . r1 ck ( __te_copy c1 ) ( __te_copy c2 ) e }
                            } {}
                        } {}
                    } {}
                } {}
                ( __te_regs_undo c mcall0 mfree0 )
                : b _tw ( vec_truncate [String] . c why nwhy0 )
            } {}
            ^ ( __te_bad c `a branch that is not at the end of a block with two successors` )
        } {}
        : b n1 ( __te_no_normal sk na )
        : b n2 ( __te_no_normal sk nb )
        : ~ i ord 0
        ~ < ord 2 {
            // (each ordering starts from the calls' and frees' registers as
            // found before it: a failed one's records would name registers
            // the other ordering's lines do not load)
            : i mcall ( vec_len [i] . c call_x )
            : i mfree ( vec_len [i] . c free_x )
            : i s1 ( vec_at [i] . blk succs ord )
            : i s2 ( vec_at [i] . blk succs - 1 ord )
            : TePos p1 ( __te_adv c s1 0 )
            : TePos p2 ( __te_adv c s2 0 )
            ( __te_need c + . p1 ne 2 )
            ( __te_need c + . p2 ne 2 )
            : ~ b ok T
            : ~ i ci wi
            : ~ i ck wk
            : ~ ( Vec i ) c1 ( __te_copy w1 )
            : ~ ( Vec i ) c2 ( __te_copy w2 )
            ? ! & want wantk {
                // the arms where they end by themselves: their join
                : TeR r1 ( __te_emb c sk g na . p1 bi . p1 bk k1 k2 want wi wk F ( vec_new [i] ) ( vec_new [i] ) )
                : TeR r2 ( __te_emb c sk g nb . p2 bi . p2 bk k1 k2 want wi wk F ( vec_new [i] ) ( vec_new [i] ) )
                ? | ! . r1 ok ! . r2 ok { = ok F } {
                    ? & ! n1 ! n2 {
                        ? | != . r1 ci . r2 ci != . r1 ck . r2 ck {
                            // One arm may have stopped early before an empty diamond;
                            // try asking the other arm to reach its partner's endpoint.
                            : TeR r2b ( __te_emb c sk g nb . p2 bi . p2 bk k1 k2 T . r1 ci . r1 ck F ( vec_new [i] ) ( vec_new [i] ) )
                            ? & . r2b ok & == . r2b ci . r1 ci == . r2b ck . r1 ck {
                                = ci . r1 ci
                                = ck . r1 ck
                                = c1 ( __te_union . r1 k1 . r2b k1 )
                                = c2 ( __te_inter . r1 k2 . r2b k2 )
                            } {
                                : TeR r1b ( __te_emb c sk g na . p1 bi . p1 bk k1 k2 T . r2 ci . r2 ck F ( vec_new [i] ) ( vec_new [i] ) )
                                ? & . r1b ok & == . r1b ci . r2 ci == . r1b ck . r2 ck {
                                    = ci . r2 ci
                                    = ck . r2 ck
                                    = c1 ( __te_union . r1b k1 . r2 k1 )
                                    = c2 ( __te_inter . r1b k2 . r2 k2 )
                                } {
                                    = ok F
                                    ? == 0 ( vec_len [String] . c why ) { ( vec_push [String] . c why ( string_from `a branch whose arms end at different points` ) ) } {}
                                }
                            }
                        } {
                            = ci . r1 ci
                            = ck . r1 ck
                            = c1 ( __te_union . r1 k1 . r2 k1 )
                            = c2 ( __te_inter . r1 k2 . r2 k2 )
                        }
                    } {
                        ? ! n1 {
                            = ci . r1 ci
                            = ck . r1 ck
                            = c1 . r1 k1
                            = c2 . r1 k2
                        } {
                            ? ! n2 {
                                = ci . r2 ci
                                = ck . r2 ck
                                = c1 . r2 k1
                                = c2 . r2 k2
                            } {
                                = ci ai
                                = ck ak
                                = c1 k1
                                = c2 k2
                            }
                        }
                    }
                }
            } {}
            ? ok {
                : TeR f1 ( __te_emb c sk g na . p1 bi . p1 bk k1 k2 T ci ck T c1 c2 )
                ? . f1 ok {
                    : TeR f2 ( __te_emb c sk g nb . p2 bi . p2 bk k1 k2 T ci ck T c1 c2 )
                    ? . f2 ok {
                        : i e ( __te_node c EAN_ITE 0 0 ( vec_new [i] ) ( vec_new [i] ) none . f1 e . f2 e )
                        ( vec_put [i] . c e_a1i e . p1 bi )
                        ( vec_put [i] . c e_a1k e . p1 bk )
                        ( vec_put [i] . c e_a2i e . p2 bi )
                        ( vec_put [i] . c e_a2k e . p2 bk )
                        ^ @ TeR { T ci ck ( __te_copy c1 ) ( __te_copy c2 ) e }
                    } {}
                } {}
            } {}
            ? > ( vec_at [i] . c ctr 1 ) TE_WORK { ^ ( __te_bad c `` ) } {}
            ( __te_regs_undo c mcall mfree )
            = ord + ord 1
        }
        ^ ( __te_bad c `a branch whose arms do not embed` )
    } {}
    ? == kind SKN_LOOP {
        : i body ( vec_at [i] . sk a n )
        : ~ ( Vec i ) h1 ( __te_copy k1 )
        : ~ ( Vec i ) h2 ( __te_copy k2 )
        : ~ i it 0
        : ~ b fixed F
        ~ & < it 16 ! fixed {
            : TeR r ( __te_emb c sk g body ai ak h1 h2 T ai ak F ( vec_new [i] ) ( vec_new [i] ) )
            ? ! . r ok { ^ r } {}
            : ( Vec i ) n1 ( __te_union h1 . r k1 )
            : ( Vec i ) n2 ( __te_inter h2 . r k2 )
            ? & ( __te_same n1 h1 ) ( __te_same n2 h2 ) { = fixed T } {
                = h1 n1
                = h2 n2
            }
            = it + it 1
        }
        ? ! fixed { ^ ( __te_bad c `a loop whose head promise does not settle` ) } {}
        : TeR rf ( __te_emb c sk g body ai ak h1 h2 T ai ak T h1 h2 )
        ? ! . rf ok { ^ rf } {}
        : i e ( __te_node c EAN_WHILE ai ak ( __te_copy h1 ) ( __te_copy h2 ) none . rf e -1 )
        ? want {
            ? wantk { ^ @ TeR { T wi wk ( __te_copy w1 ) ( __te_copy w2 ) e } } {}
            ^ @ TeR { T wi wk ( __te_copy h1 ) ( __te_copy h2 ) e }
        } {}
        ^ @ TeR { T ai ak ( __te_copy h1 ) ( __te_copy h2 ) e }
    } {}
    ? == kind SKN_BLOCK {
        : i body ( vec_at [i] . sk a n )
        : ~ i ci wi
        : ~ i ck wk
        : ~ ( Vec i ) c1 ( __te_copy w1 )
        : ~ ( Vec i ) c2 ( __te_copy w2 )
        ? ! & want wantk {
            // its end sought: where its body ends and its exits land
            : i key ( vec_len [i] . c r_key )
            : i r0 ( vec_len [i] . c r_key )
            ( vec_push [i] . c r_key -2 )
            ( vec_push [i] . c r_pi 0 )
            ( vec_push [i] . c r_pk 0 )
            ( vec_push [( Vec i )] . c r_k1 ( vec_new [i] ) )
            ( vec_push [( Vec i )] . c r_k2 ( vec_new [i] ) )
            : TeR rp ( __te_emb c sk ( __te_push_block g F 0 0 ( vec_new [i] ) ( vec_new [i] ) key ) body ai ak k1 k2 want wi wk F ( vec_new [i] ) ( vec_new [i] ) )
            ? ! . rp ok { ^ rp } {}
            : ~ b any F
            ? ! ( __te_no_normal sk body ) {
                = any T
                = ci . rp ci
                = ck . rp ck
                = c1 . rp k1
                = c2 . rp k2
            } {}
            : i nr ( vec_len [i] . c r_key )
            : ~ i t r0
            ~ < t nr {
                ? == ( vec_at [i] . c r_key t ) key {
                    : i li ( vec_at [i] . c r_pi t )
                    : i lk ( vec_at [i] . c r_pk t )
                    ? any {
                        ? ! ( __te_at_eq c ci ck li lk ) {
                            ^ ( __te_bad c ? == 0 ( vec_len [TeXt] g ) `an early return: the function's exits end in different blocks` `a block whose exits land at different points` )
                        } {}
                        = c1 ( __te_union c1 ( vec_at [( Vec i )] . c r_k1 t ) )
                        = c2 ( __te_inter c2 ( vec_at [( Vec i )] . c r_k2 t ) )
                    } {
                        = any T
                        = ci li
                        = ck lk
                        = c1 ( __te_copy ( vec_at [( Vec i )] . c r_k1 t ) )
                        = c2 ( __te_copy ( vec_at [( Vec i )] . c r_k2 t ) )
                    }
                } {}
                = t + t 1
            }
            ? ! any { ^ ( __te_bad c `a block that is never left` ) } {}
        } {}
        : TeR rf ( __te_emb c sk ( __te_push_block g T ci ck c1 c2 -1 ) body ai ak k1 k2 T ci ck T c1 c2 )
        ? ! . rf ok { ^ rf } {}
        ^ @ TeR { T ci ck ( __te_copy c1 ) ( __te_copy c2 ) ( __te_node c EAN_BLOCK 0 0 ( vec_new [i] ) ( vec_new [i] ) none . rf e -1 ) }
    } {}
    ? == kind SKN_EXIT {
        : i k ( vec_at [i] . sk x n )
        ? >= k ( vec_len [TeXt] g ) { ^ ( __te_bad c `an exit with no block around it` ) } {}
        : TeXt t ( vec_at [TeXt] g k )
        : ( Vec TvOp ) p ( __te_exit_ops . c own g k )
        ? ! . t known {
            : TeCh ch ( __te_chunk c ai ak k1 k2 p F 0 0 F ( vec_new [i] ) ( vec_new [i] ) )
            ? ! . ch ok { ^ ( __te_bad c `` ) } {}
            ( vec_push [i] . c r_key . t key )
            ( vec_push [i] . c r_pi . ch bi )
            ( vec_push [i] . c r_pk . ch bk )
            ( vec_push [( Vec i )] . c r_k1 . ch k1 )
            ( vec_push [( Vec i )] . c r_k2 . ch k2 )
            : i e ( __te_node c EAN_EXIT 0 0 ( vec_new [i] ) ( vec_new [i] ) . ch q -1 -1 )
            ^ @ TeR { T . ch bi . ch bk . ch k1 . ch k2 e }
        } {}
        ( vec_put [i] . c ctr 4 1 )
        : TeCh ch ( __te_chunk c ai ak k1 k2 p T . t pi . t pk T . t k1 . t k2 )
        ( vec_put [i] . c ctr 4 0 )
        ? ! . ch ok { ^ ( __te_bad c `` ) } {}
        // (its landing, when it is not its target but a point alike)
        : i alike ? & == . ch bi . t pi == . ch bk . t pk -1 1
        : i e ( __te_node c EAN_EXIT . ch bi . ch bk ( vec_new [i] ) ( vec_new [i] ) . ch q alike -1 )
        ? & want wantk { ^ @ TeR { T wi wk ( __te_copy w1 ) ( __te_copy w2 ) e } } {}
        ^ @ TeR { T . t pi . t pk ( __te_copy . t k1 ) ( __te_copy . t k2 ) e }
    } {}
    ? & == kind SKN_PUSH ( __te_has . c own ( vec_at [i] . sk y n ) ) { ^ ( __te_bad c `a push of an element that owns` ) } {}
    ? & == kind SKN_EDIT ( __te_has . c own ( vec_at [i] . sk y n ) ) { ^ ( __te_bad c `an edit taking in an element that owns` ) } {}
    ? & == kind SKN_FREE ! ( __te_has . c own ( vec_at [i] . sk x n ) ) { ^ ( __te_bad c `a free of a slot that does not own` ) } {}
    ? | | | | == kind SKN_ASGE == kind SKN_ASGV == kind SKN_PUSH == kind SKN_EDIT == kind SKN_FREE {
        : ( Vec TvOp ) p ? == kind SKN_ASGV ( __te_asg_ops . c own ( vec_at [i] . sk x n ) ( vec_at [i] . sk y n ) ) ? == kind SKN_FREE ( __te_free_ops c ( vec_at [i] . sk x n ) ai ak ) ( vec_new [TvOp] )
        : TeCh ch ( __te_chunk c ai ak k1 k2 p want wi wk wantk w1 w2 )
        ? ! . ch ok { ^ ( __te_bad c `` ) } {}
        ^ @ TeR { T . ch bi . ch bk . ch k1 . ch k2 ( __te_node c EAN_ASSIGN 0 0 ( vec_new [i] ) ( vec_new [i] ) . ch q -1 -1 ) }
    } {}
    ^ ( __te_bad c `a loop with a condition` )
}

// `D.Tie.RetEq cfg (ai, ak) (bi, bk)`: both in blocks with no successor,
// both returning or both not, each at a point no further than its block's
// end, with the same operations
// left: a run ends at either alike (an early return's copy of the end).
@ __te_ret_eq TeCtx c i ai i ak i bi i bk → b {
    : i nb ( vec_len [TvBlock] . c cfg )
    ? | | < ai 0 >= ai nb | < bi 0 >= bi nb { ^ F } {}
    : TvBlock a ( vec_at [TvBlock] . c cfg ai )
    : TvBlock b2 ( vec_at [TvBlock] . c cfg bi )
    ? | != 0 ( vec_len [i] . a succs ) != 0 ( vec_len [i] . b2 succs ) { ^ F } {}
    ? != . a is_ret . b2 is_ret { ^ F } {}
    : i na ( vec_len [TvOp] . a ops )
    : i nb2 ( vec_len [TvOp] . b2 ops )
    ? | | | < ak 0 < bk 0 > ak na > bk nb2 { ^ F } {}
    ? != - na ak - nb2 bk { ^ F } {}
    : ~ i t 0
    ~ < t - na ak {
        ? ! ( __te_op_eq ( vec_at [TvOp] . a ops + ak t ) ( vec_at [TvOp] . b2 ops + bk t ) ) { ^ F } {}
        = t + t 1
    }
    ^ T
}

@ __te_at_eq TeCtx c i ai i ak i bi i bk → b {
    ? & == ai bi == ak bk { ^ T } {}
    ^ ( __te_ret_eq c ai ak bi bk )
}

// ── `D.Tie.FnEmb.ok`, evaluated as the kernel does ───────────────────

// `D.Tie.wk cfg n (bi, bk) os[oi..] (ti, tk)`, counting its calls in ctr[3].
@ __te_wk TeCtx c i n i bi i bk ( Vec TvOp ) os i oi i ti i tk → b {
    ( vec_put [i] . c ctr 3 + ( vec_at [i] . c ctr 3 ) 1 )
    : b empty >= oi ( vec_len [TvOp] os )
    ? == n 0 { ^ & empty & == bi ti == bk tk } {}
    ? & empty & == bi ti == bk tk { ^ T } {}
    ? | < bi 0 >= bi ( vec_len [TvBlock] . c cfg ) { ^ F } {}
    : TvBlock blk ( vec_at [TvBlock] . c cfg bi )
    : i no ( vec_len [TvOp] . blk ops )
    ? < bk no {
        ? empty { ^ F } {}
        ? ! ( __te_op_eq ( vec_at [TvOp] . blk ops bk ) ( vec_at [TvOp] os oi ) ) { ^ F } {}
        ^ ( __te_wk c - n 1 bi + bk 1 os + oi 1 ti tk )
    } {}
    ? != bk no { ^ F } {}
    : i ns ( vec_len [i] . blk succs )
    : ~ i s 0
    ~ < s ns {
        : i j ( vec_at [i] . blk succs s )
        ? & & >= j 0 < j ( vec_len [TvBlock] . c cfg ) ( __te_wk c - n 1 j 0 os oi ti tk ) { ^ T } {}
        ? > ( vec_at [i] . c ctr 3 ) 2000000 { ^ F } {}
        = s + s 1
    }
    ^ F
}

@ __te_chunk_ok TeCtx c i n i ai i ak ( Vec i ) k1 ( Vec i ) k2 ( Vec TvOp ) p ( Vec TvOp ) q i bi i bk ( Vec i ) b1 ( Vec i ) b2 → b {
    ? ! ( __te_wk c n ai ak q 0 bi bk ) { ^ F } {}
    : TeSh sh ( __te_shadow . c j n k1 k2 p q )
    ( vec_put [i] . c ctr 3 + ( vec_at [i] . c ctr 3 ) . sh steps )
    ? & . sh ok & ( __te_sub . sh k b1 ) ( __te_sub b2 . sh z ) { ^ T } {}
    // (…or through register aliases, as `chunkB` falls back to `shadowAlM`)
    : TeSh sa ( __te_shadow_al . c j n k1 k2 p q )
    ( vec_put [i] . c ctr 3 + ( vec_at [i] . c ctr 3 ) . sa steps )
    ^ & . sa ok & ( __te_sub . sa k b1 ) ( __te_sub b2 . sa z )
}

@ __te_le ( Vec i ) a1 ( Vec i ) a2 ( Vec i ) b1 ( Vec i ) b2 → b { ^ & ( __te_sub a1 b1 ) ( __te_sub b2 a2 ) }

// `D.Tie.embBX` on body node `n` and EAE node `e`.
@ __te_check TeCtx c TeSk sk i n ( Vec TeXt ) g i e i ai i ak ( Vec i ) k1 ( Vec i ) k2 i ci i ck ( Vec i ) c1 ( Vec i ) c2 → b {
    : i fuel ( vec_at [i] . c ctr 0 )
    : i ek ( vec_at [i] . c e_kind e )
    : i kind ( vec_at [i] . sk kind n )
    : i bi ( vec_at [i] . c e_bi e )
    : i bk ( vec_at [i] . c e_bk e )
    : ( Vec i ) b1 ( vec_at [( Vec i )] . c e_k1 e )
    : ( Vec i ) b2 ( vec_at [( Vec i )] . c e_k2 e )
    : ( Vec TvOp ) q ( vec_at [( Vec TvOp )] . c e_q e )
    : i ea ( vec_at [i] . c e_a e )
    : i eb ( vec_at [i] . c e_b e )
    ? == ek EAN_SKIP {
        // (a panic ends nowhere: any end, any promise)
        ? == kind SKN_PANIC { ^ T } {}
        ^ & == kind SKN_SKIP & & == ai ci == ak ck ( __te_le k1 k2 c1 c2 )
    } {}
    ? == ek EAN_SEQ {
        ? != kind SKN_SEQ { ^ F } {}
        ^ & ( __te_check c sk ( vec_at [i] . sk a n ) g ea ai ak k1 k2 bi bk b1 b2 ) ( __te_check c sk ( vec_at [i] . sk b n ) g eb bi bk b1 b2 ci ck c1 c2 )
    } {}
    ? == ek EAN_BIND {
        ? ! | | | | | == kind SKN_LETNEW == kind SKN_LETEXPR == kind SKN_LETMAKE == kind SKN_LETVAR | == kind SKN_LETCALL == kind SKN_CALLC | | | | | == kind SKN_LETCHANNEW == kind SKN_LETCHANSEND == kind SKN_LETCHANRECV == kind SKN_LETCHANCLOSE == kind SKN_LETDMAKE == kind SKN_LETDVAR { ^ F } {}
        ? & | == kind SKN_LETCALL == kind SKN_CALLC >= ( vec_at [i] . sk f n ) ( vec_len [b] . c fres ) { ^ F } {}
        : ( Vec TvOp ) p ( __te_bind_ops c sk n ai ak )
        ^ & ( __te_chunk_ok c fuel ai ak k1 k2 p q bi bk b1 b2 ) ( __te_check c sk ( vec_at [i] . sk a n ) g ea bi bk b1 b2 ci ck c1 c2 )
    } {}
    ? == ek EAN_SCOPE {
        ? == kind SKN_RBIND {
            : b inr ( __te_check c sk ( vec_at [i] . sk a n ) g ea ai ak k1 k2 bi bk b1 b2 )
            ^ & inr ( __te_chunk_ok c fuel bi bk b1 b2 ( __te_end_ops . c own ( vec_at [i] . sk x n ) ) q ci ck c1 c2 )
        } {}
        ? != kind SKN_SCOPE { ^ F } {}
        : i x ( vec_at [i] . sk x n )
        : i body ( vec_at [i] . sk a n )
        : b inner ( __te_check c sk body ( __te_push_scope g x ) ea ai ak k1 k2 bi bk b1 b2 )
        ? ( __te_no_normal sk body ) { ^ inner } {}
        ^ & inner ( __te_chunk_ok c fuel bi bk b1 b2 ( __te_end_ops . c own x ) q ci ck c1 c2 )
    } {}
    ? == ek EAN_ITEP {
        ? != kind SKN_ITE { ^ F } {}
        ? != ( vec_at [i] . sk kind ( vec_at [i] . sk b n ) ) SKN_PANIC { ^ F } {}
        ^ ( __te_check c sk ( vec_at [i] . sk a n ) g ea ai ak k1 k2 ci ck c1 c2 )
    } {}
    ? == ek EAN_ITEL {
        ? != kind SKN_ITE { ^ F } {}
        : i lx ( vec_at [i] . sk x n )
        ? == lx 0 { ^ F } {}
        : i arm ? == lx 1 ( vec_at [i] . sk b n ) ( vec_at [i] . sk a n )
        ^ ( __te_check c sk arm g ea ai ak k1 k2 ci ck c1 c2 )
    } {}
    ? == ek EAN_ITE {
        ? != kind SKN_ITE { ^ F } {}
        : ( Vec TvOp ) none ( vec_new [TvOp] )
        : i a1i ( vec_at [i] . c e_a1i e )
        : i a1k ( vec_at [i] . c e_a1k e )
        : i a2i ( vec_at [i] . c e_a2i e )
        : i a2k ( vec_at [i] . c e_a2k e )
        ? ! ( __te_wk c fuel ai ak none 0 a1i a1k ) { ^ F } {}
        ? ! ( __te_check c sk ( vec_at [i] . sk a n ) g ea a1i a1k k1 k2 ci ck c1 c2 ) { ^ F } {}
        ? ! ( __te_wk c fuel ai ak none 0 a2i a2k ) { ^ F } {}
        ^ ( __te_check c sk ( vec_at [i] . sk b n ) g eb a2i a2k k1 k2 ci ck c1 c2 )
    } {}
    ? == ek EAN_WHILE {
        ? != kind SKN_LOOP { ^ F } {}
        : ( Vec TvOp ) none ( vec_new [TvOp] )
        ? ! ( __te_le k1 k2 b1 b2 ) { ^ F } {}
        ? ! ( __te_wk c fuel ai ak none 0 bi bk ) { ^ F } {}
        ^ ( __te_check c sk ( vec_at [i] . sk a n ) g ea bi bk b1 b2 ai ak b1 b2 )
    } {}
    ? == ek EAN_BLOCK {
        ? != kind SKN_BLOCK { ^ F } {}
        ^ ( __te_check c sk ( vec_at [i] . sk a n ) ( __te_push_block g T ci ck c1 c2 -1 ) ea ai ak k1 k2 ci ck c1 c2 )
    } {}
    ? == ek EAN_EXIT {
        ? != kind SKN_EXIT { ^ F } {}
        : i k ( vec_at [i] . sk x n )
        ? >= k ( vec_len [TeXt] g ) { ^ F } {}
        : TeXt t ( vec_at [TeXt] g k )
        ? == ea 1 {
            ? ! ( __te_at_eq c . t pi . t pk bi bk ) { ^ F } {}
            ^ ( __te_chunk_ok c fuel ai ak k1 k2 ( __te_exit_ops . c own g k ) q bi bk . t k1 . t k2 )
        } {}
        ^ ( __te_chunk_ok c fuel ai ak k1 k2 ( __te_exit_ops . c own g k ) q . t pi . t pk . t k1 . t k2 )
    } {}
    ? == ek EAN_ASSIGN {
        ? | | == kind SKN_ASGE == kind SKN_PUSH == kind SKN_EDIT { ^ ( __te_chunk_ok c fuel ai ak k1 k2 ( vec_new [TvOp] ) q ci ck c1 c2 ) } {}
        ? == kind SKN_ASGV { ^ ( __te_chunk_ok c fuel ai ak k1 k2 ( __te_asg_ops . c own ( vec_at [i] . sk x n ) ( vec_at [i] . sk y n ) ) q ci ck c1 c2 ) } {}
        ? == kind SKN_FREE { ^ ( __te_chunk_ok c fuel ai ak k1 k2 ( __te_free_ops c ( vec_at [i] . sk x n ) ai ak ) q ci ck c1 c2 ) } {}
        ^ F
    } {}
    ^ F
}

// ── Lean text ────────────────────────────────────────────────────────

@ __te_ints String o ( Vec i ) v → v {
    ( string_push_char o 91 )
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? > k 0 { ( string_push_str o `, ` ) } {}
        ( string_push_int o ( vec_at [i] v k ) )
        = k + k 1
    }
    ( string_push_char o 93 )
}

@ __te_pos String o i a i b → v {
    ( string_push_char o 40 )
    ( string_push_int o a )
    ( string_push_str o `, ` )
    ( string_push_int o b )
    ( string_push_char o 41 )
}

// A set of slots as its mask, `nat_lit 0x..`: bit `s` for slot `s`, one
// numeral for Lean to read where a list is one per slot. Slots are not
// negative (a slot map's); a repeated one sets its bit once.
@ __te_mask String o ( Vec i ) v → v {
    : i n ( vec_len [i] v )
    : ~ i top 0
    : ~ i k 0
    ~ < k n { ? > ( vec_at [i] v k ) top { = top ( vec_at [i] v k ) } {} = k + k 1 }
    // the hex digits, lowest first
    : i nd + / top 4 1
    : ( Vec i ) dg ( vec_with_cap [i] nd )
    = k 0
    ~ < k nd { ( vec_push [i] dg 0 ) = k + k 1 }
    = k 0
    ~ < k n {
        : i x ( vec_at [i] v k )
        ? >= x 0 {
            : i r % x 4
            : i bv ? == r 0 1 ? == r 1 2 ? == r 2 4 8
            : i d ( vec_at [i] dg / x 4 )
            ? == % / d bv 2 0 { ( vec_put [i] dg / x 4 + d bv ) } {}
        } {}
        = k + k 1
    }
    ( string_push_str o `nat_lit 0x` )
    : ( Slice u ) hx ( slice_of_str `0123456789abcdef` )
    = k - nd 1
    ~ >= k 0 { ( string_push_char o ( slice_byte hx ( vec_at [i] dg k ) ) ) = k - k 1 }
}

// A set of slots as a list: ascending, `D.Tie.ofMask (nat_lit 0x..)` (bit
// `s` for slot `s`, `__te_mask`); empty or not ascending, the list.
@ __te_set String o ( Vec i ) v → v {
    : i n ( vec_len [i] v )
    : ~ b asc > n 0
    : ~ i k 0
    ~ & asc < k n {
        ? | < ( vec_at [i] v k ) 0 & > k 0 <= ( vec_at [i] v k ) ( vec_at [i] v - k 1 ) { = asc F } {}
        = k + k 1
    }
    ? ! asc { ( __te_ints o v ) ^ } {}
    ( string_push_str o `D.Tie.ofMask (` )
    ( __te_mask o v )
    ( string_push_char o 41 )
}

// A position's promise in a record's positions (`D.Tie.SM`): the two sets
// as masks.
@ __te_sz String o ( Vec i ) k1 ( Vec i ) k2 → v {
    ( string_push_char o 40 )
    ( __te_mask o k1 )
    ( string_push_str o `, ` )
    ( __te_mask o k2 )
    ( string_push_char o 41 )
}

// The end's promise (`D.Tie.SZ`): the two sets as lists (`__te_set`).
@ __te_szl String o ( Vec i ) k1 ( Vec i ) k2 → v {
    ( string_push_char o 40 )
    ( __te_set o k1 )
    ( string_push_str o `, ` )
    ( __te_set o k2 )
    ( string_push_char o 41 )
}

@ __te_ops_text String o ( Vec TvOp ) q → v {
    ( string_push_char o 91 )
    : i n ( vec_len [TvOp] q )
    : ~ i k 0
    ~ < k n {
        ? > k 0 { ( string_push_str o `, ` ) } {}
        ( _tv_emit_op o ( vec_at [TvOp] q k ) )
        = k + k 1
    }
    ( string_push_char o 93 )
}

@ __te_eae_text TeCtx c String o i e → v {
    : i ek ( vec_at [i] . c e_kind e )
    ? == ek EAN_SKIP { ( string_push_str o `.skip` ) ^ } {}
    ( string_push_char o 40 )
    : i bi ( vec_at [i] . c e_bi e )
    : i bk ( vec_at [i] . c e_bk e )
    : ( Vec i ) b1 ( vec_at [( Vec i )] . c e_k1 e )
    : ( Vec i ) b2 ( vec_at [( Vec i )] . c e_k2 e )
    : ( Vec TvOp ) q ( vec_at [( Vec TvOp )] . c e_q e )
    : i ea ( vec_at [i] . c e_a e )
    : i eb ( vec_at [i] . c e_b e )
    ? == ek EAN_SEQ {
        ( string_push_str o `.seq ` )
        ( __te_pos o bi bk )
        ( string_push_char o 32 )
        ( __te_sz o b1 b2 )
        ( string_push_char o 32 )
        ( __te_eae_text c o ea )
        ( string_push_char o 32 )
        ( __te_eae_text c o eb )
    } {}
    ? == ek EAN_BIND {
        ( string_push_str o `.bind ` )
        ( __te_ops_text o q )
        ( string_push_char o 32 )
        ( __te_pos o bi bk )
        ( string_push_char o 32 )
        ( __te_sz o b1 b2 )
        ( string_push_char o 32 )
        ( __te_eae_text c o ea )
    } {}
    ? == ek EAN_SCOPE {
        ( string_push_str o `.scope ` )
        ( __te_pos o bi bk )
        ( string_push_char o 32 )
        ( __te_sz o b1 b2 )
        ( string_push_char o 32 )
        ( __te_ops_text o q )
        ( string_push_char o 32 )
        ( __te_eae_text c o ea )
    } {}
    ? == ek EAN_ITEP {
        ( string_push_str o `.iteP ` )
        ( __te_eae_text c o ea )
    } {}
    ? == ek EAN_ITEL {
        ( string_push_str o `.iteL ` )
        ( __te_eae_text c o ea )
    } {}
    ? == ek EAN_ITE {
        ( string_push_str o `.ite ` )
        ( __te_pos o ( vec_at [i] . c e_a1i e ) ( vec_at [i] . c e_a1k e ) )
        ( string_push_char o 32 )
        ( __te_pos o ( vec_at [i] . c e_a2i e ) ( vec_at [i] . c e_a2k e ) )
        ( string_push_char o 32 )
        ( __te_eae_text c o ea )
        ( string_push_char o 32 )
        ( __te_eae_text c o eb )
    } {}
    ? == ek EAN_WHILE {
        ( string_push_str o `.while ` )
        ( __te_pos o bi bk )
        ( string_push_char o 32 )
        ( __te_sz o b1 b2 )
        ( string_push_char o 32 )
        ( __te_eae_text c o ea )
    } {}
    ? == ek EAN_BLOCK {
        ( string_push_str o `.block ` )
        ( __te_eae_text c o ea )
    } {}
    ? == ek EAN_EXIT {
        ? == ea 1 {
            ( string_push_str o `.exitAt ` )
            ( __te_ops_text o q )
            ( string_push_char o 32 )
            ( __te_pos o bi bk )
        } {
            ( string_push_str o `.exit ` )
            ( __te_ops_text o q )
        }
    } {}
    ? == ek EAN_ASSIGN {
        ( string_push_str o `.assign ` )
        ( __te_ops_text o q )
    } {}
    ( string_push_char o 41 )
}

// ── One function ─────────────────────────────────────────────────────

// A function's embedding: `ok` with its record's Lean text (a structure
// instance of `D.Tie.FnEmb`), else why it has none.
: TeEmb {
    b ok
    String rec
    String why
}

// The fuel the kernel's check is allowed to spend on one function, in the
// mirror's calls and steps: past it, the function gets no claim.
: i TE_COST 400000

@ __te_no s why → TeEmb { ^ @ TeEmb { F ( string_new ) ( string_from why ) } }

// The program's functions' parameters and results, read once.
: TeProg {
    ( Vec ( Vec b ) ) sink
    ( Vec b ) res
    // per parameter, whether it is an `in` one (the others are `sink` or `inout`)
    ( Vec ( Vec b ) ) inp
    // (AGORA-1255) per function, whether its result's type is heapless
    // (`A2.Ty.isHeapless` of `resTy`): a call's result binding of such a
    // type may be unflagged (`own x = false`, `SK.CallsHl`)
    ( Vec b ) hl
}

@ te_prog String ptext ( Vec i ) offs → TeProg {
    : TeProg o @ TeProg { ( vec_new [( Vec b )] ) ( vec_new [b] ) ( vec_new [( Vec b )] ) ( vec_new [b] ) }
    : i nf - ( vec_len [i] offs ) 1
    : ~ i k 0
    ~ < k nf {
        : i a ( vec_at [i] offs k )
        : i z ( vec_at [i] offs + k 1 )
        : i pa ( __te_find ptext a z `params := ` )
        : i pz ( __te_find ptext a z `, resTy := ` )
        : i ro ( __te_find ptext a z `resOwn := ` )
        : ( Vec b ) sink ( vec_new [b] )
        : ( Vec b ) inp ( vec_new [b] )
        ? & & >= pa 0 > pz pa >= ro 0 {
            ?? ( __te_parse ptext + pa 10 pz ) {
                T ptm → {
                    : i lst ( __te_kid ptm 0 0 )
                    ? >= lst 0 {
                        : ( Vec i ) ps ( __te_kids ptm lst )
                        : i np ( vec_len [i] ps )
                        : ~ i j 0
                        ~ < j np {
                            : i md ( __te_kid ptm ( vec_at [i] ps j ) 0 )
                            : i mc ( __te_code ptm md )
                            ( vec_push [b] sink == mc TC_SINK )
                            ( vec_push [b] inp == mc TC_INP )
                            = j + j 1
                        }
                    } {}
                }
                F → {}
            }
        } {}
        ( vec_push [( Vec b )] . o sink sink )
        ( vec_push [( Vec b )] . o inp inp )
        ( vec_push [b] . o res & >= ro 0 == ( __te_find ptext ro z `resOwn := true` ) ro )
        // (AGORA-1255) the result type's heaplessness, from `resTy := …, resOwn`
        : ~ b rhl F
        ? & >= pz 0 > ro pz {
            ?? ( __te_parse ptext + pz 11 - ro 2 ) {
                T rtm → { = rhl ( __te_ty_heapless rtm ( __te_kid rtm 0 0 ) ) }
                F → {}
            }
        } {}
        ( vec_push [b] . o hl rhl )
        = k + k 1
    }
    ^ o
}

// How deep statement `n` of `tm` nests statements, as `__te_sk_of` descends
// (a body it would stop in counts as deep as it goes), walked with a stack
// of its own.
@ __te_depth TeTerm tm i n0 → i {
    : ( Vec i ) st ( vec_new [i] )
    : ( Vec i ) dp ( vec_new [i] )
    ( vec_push [i] st n0 )
    ( vec_push [i] dp 1 )
    : ~ i best 0
    ~ > ( vec_len [i] st ) 0 {
        : i n ( vec_at [i] st - ( vec_len [i] st ) 1 )
        : i d ( vec_at [i] dp - ( vec_len [i] dp ) 1 )
        : ?i _a ( vec_pop [i] st )
        : ?i _b ( vec_pop [i] dp )
        ? > d best { = best d } {}
        ? >= n 0 {
            : i c ( __te_code tm n )
            : ( Vec i ) ks ( vec_new [i] )
            ? == c TC_SEQ { ( vec_push [i] ks 1 ) ( vec_push [i] ks 2 ) } {}
            ? == c TC_ITE { ( vec_push [i] ks 2 ) ( vec_push [i] ks 3 ) } {}
            ? == c TC_LETV { ( vec_push [i] ks 3 ) } {}
            ? == c TC_LETD { ( vec_push [i] ks 4 ) } {}
            ? == c TC_WHILE { ( vec_push [i] ks 2 ) } {}
            ? | == c TC_BLOCK == c TC_LOOP { ( vec_push [i] ks 1 ) } {}
            ? == c TC_LETCALL { ( vec_push [i] ks 4 ) } {}
            ? == c TC_CALLC { ( vec_push [i] ks 6 ) } {}
            : i nk ( vec_len [i] ks )
            : ~ i k 0
            ~ < k nk {
                ( vec_push [i] st ( __te_kid tm n ( vec_at [i] ks k ) ) )
                ( vec_push [i] dp + d 1 )
                = k + k 1
            }
        } {}
    }
    ^ best
}

// Function `p` of the term (Program.lean `ptext`, its definitions at `offs`,
// its functions' signatures `pr`), whose graph is `blocks` read through the
// map `mp` (its count first, then each slot's variable).
// Variable `v` is a parameter whose flag in `ps` is set (an `in` one, or a
// `sink` one, by which list is given).
@ __te_par ( Vec b ) ps i v → b {
    ? | < v 0 >= v ( vec_len [b] ps ) { ^ F } {}
    ^ ( vec_at [b] ps v )
}

// How many operations open the entry block `b0` as the parameters' arrival
// (`D.Tie.FnEmb.k0`): an `in` parameter's borrow, `lent p`; a `sink` one's
// value made in a register (a slot past the term's `nv` variables) and
// moved in, `new r; copy p r; off r`.
@ __te_k0 TvBlock b0 ( Vec b ) pinp ( Vec b ) psink i nv → i {
    : i nb ( vec_len [TvOp] . b0 ops )
    : ~ i k 0
    ~ < k nb {
        : TvOp o0 ( vec_at [TvOp] . b0 ops k )
        ? & == . o0 kind OP_LENT ( __te_par pinp . o0 a ) {
            = k + k 1
        } {
            ? | | != . o0 kind OP_NEW < . o0 a nv >= + k 2 nb { ^ k } {}
            : TvOp o1 ( vec_at [TvOp] . b0 ops + k 1 )
            : TvOp o2 ( vec_at [TvOp] . b0 ops + k 2 )
            ? ! & & & & == . o1 kind OP_COPY == . o1 b . o0 a == . o2 kind OP_OFF == . o2 a . o0 a ( __te_par psink . o1 a ) { ^ k } {}
            = k + k 3
        }
    }
    ^ k
}

// Whether `v` is one of the slots the body's frame holds (`D.Tie.SK.ovars`):
// a variable of the body but a call's argument other than a `sink` one and
// a push's target, which the steps that name them leave as they are.
@ __te_ovar TeSk sk ( Vec ( Vec b ) ) psink i v → b {
    : i n ( vec_len [i] . sk kind )
    : ~ i t 0
    ~ < t n {
        : i kd ( vec_at [i] . sk kind t )
        ? & | | | | | | | | | | == kd SKN_LETNEW == kd SKN_LETEXPR == kd SKN_LETMAKE == kd SKN_LETVAR | == kd SKN_LETCALL == kd SKN_CALLC == kd SKN_SCOPE == kd SKN_ASGE == kd SKN_ASGV == kd SKN_EDIT == kd SKN_RBIND | | | | | | == kd SKN_FREE == kd SKN_LETCHANNEW == kd SKN_LETCHANSEND == kd SKN_LETCHANRECV == kd SKN_LETCHANCLOSE == kd SKN_LETDMAKE == kd SKN_LETDVAR == ( vec_at [i] . sk x t ) v { ^ T } {}
        ? & | | | | | | | == kd SKN_LETVAR == kd SKN_ASGV == kd SKN_PUSH == kd SKN_EDIT == kd SKN_LETCHANSEND == kd SKN_LETCHANRECV == kd SKN_LETCHANCLOSE == kd SKN_LETDVAR == ( vec_at [i] . sk y t ) v { ^ T } {}
        ? & == kd SKN_LETCHANSEND == ( vec_at [i] . sk f t ) v { ^ T } {}
        ? | | == kd SKN_LETMAKE == kd SKN_LETCHANNEW == kd SKN_LETDMAKE {
            : ( Vec i ) ma ( vec_at [( Vec i )] . sk args t )
            ? ( __te_has ma v ) { ^ T } {}
        } {}
        ? | == kd SKN_LETCALL == kd SKN_CALLC {
            : ( Vec i ) av ( vec_at [( Vec i )] . sk args t )
            : ( Vec b ) ps ( __te_psig psink kd ( vec_at [i] . sk f t ) )
            : i na ( vec_len [i] av )
            : ~ i u 0
            ~ & < u na < u ( vec_len [b] ps ) {
                ? & ( vec_at [b] ps u ) == ( vec_at [i] av u ) v { ^ T } {}
                = u + u 1
            }
        } {}
        = t + t 1
    }
    ^ F
}

@ te_embed String ptext ( Vec i ) offs TeProg pr i p ( Vec TvBlock ) blocks ( Vec i ) mp → TeEmb {
    : TeFn fn ( te_fn ptext offs p )
    ? ! . fn ok { ^ ( __te_no `its term does not read` ) } {}
    ? . fn big { ^ ( __te_no `its record is too long to state` ) } {}
    ? & > . . fn body deep TE_DEPTH_MAX > ( __te_depth . fn body . fn root ) TE_DEPTH_MAX { ^ ( __te_no `its body nests too deep for a record to state` ) } {}
    : TeSk sk @ TeSk { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [String] ) }
    : i root0 ( __te_sk_of . fn body sk . fn root )
    ? < root0 0 {
        : String w ( string_from `SK.ofStmt does not read its body: ` )
        ( string_push_str w ? > ( vec_len [String] . sk why ) 0 ( string_data ( vec_at [String] . sk why 0 ) ) `` )
        ^ @ TeEmb { F ( string_new ) w }
    } {}
    // what a call runs of it (`D.Tie.fnRun`): the body inside its
    // parameters' scopes, the first outermost; a `sink` parameter's is a
    // scope, an `in` one's an `rbind`, an `inout` one has none
    ? | >= p ( vec_len [( Vec b )] . pr sink ) >= p ( vec_len [( Vec b )] . pr inp ) { ^ ( __te_no `its parameters do not read` ) } {}
    : ( Vec b ) psink ( vec_at [( Vec b )] . pr sink p )
    : ( Vec b ) pinp ( vec_at [( Vec b )] . pr inp p )
    : ~ i root root0
    : ~ i pj - ( vec_len [b] psink ) 1
    ~ >= pj 0 {
        ? ( vec_at [b] psink pj ) { = root ( __te_sk_node sk SKN_SCOPE pj 0 0 ( vec_new [i] ) root -1 ) } {}
        ? ( vec_at [b] pinp pj ) { = root ( __te_sk_node sk SKN_RBIND pj 0 0 ( vec_new [i] ) root -1 ) } {}
        = pj - pj 1
    }
    // (each node of the body read is one node of the positions, whose text is
    // at least 5 bytes, `.skip`: past `TE_REC_MAX` / 5 nodes the record would
    // be too long to state, so the search is not run)
    ? > * 5 ( vec_len [i] . sk kind ) TE_REC_MAX { ^ ( __te_no `its record is too long to state` ) } {}
    // (the term's variables, `nvars`, which the slot maps count: the body
    // names none past them, and a record writes a set of numbers below n
    // as a mask of n / 4 hex digits (`__te_mask`), so past 4 * TE_REC_MAX
    // a record is too long to state. Checked before any set is made: a
    // number in Program.lean has no bound of its own.)
    : i nv ( vec_at [i] mp 0 )
    ? >= nv * 4 TE_REC_MAX { ^ ( __te_no `its record is too long to state` ) } {}
    : i nsk0 ( vec_len [i] . sk kind )
    : ~ i t0 0
    ~ < t0 nsk0 {
        : i kd ( vec_at [i] . sk kind t0 )
        : ~ i bad -1
        ? ! | | | | | | | == kd SKN_PANIC == kd SKN_SKIP == kd SKN_SEQ == kd SKN_ITE == kd SKN_WHILE == kd SKN_BLOCK == kd SKN_LOOP == kd SKN_EXIT {
            ? >= ( vec_at [i] . sk x t0 ) nv { = bad ( vec_at [i] . sk x t0 ) } {}
        } {}
        ? & | | | | | | | == kd SKN_LETVAR == kd SKN_ASGV == kd SKN_PUSH == kd SKN_EDIT == kd SKN_LETCHANSEND == kd SKN_LETCHANRECV == kd SKN_LETCHANCLOSE == kd SKN_LETDVAR >= ( vec_at [i] . sk y t0 ) nv { = bad ( vec_at [i] . sk y t0 ) } {}
        ? & == kd SKN_LETCHANSEND >= ( vec_at [i] . sk f t0 ) nv { = bad ( vec_at [i] . sk f t0 ) } {}
        ? & == kd SKN_CALLC >= ( vec_at [i] . sk y t0 ) nv { = bad ( vec_at [i] . sk y t0 ) } {}
        ? | | | | | == kd SKN_LETCALL == kd SKN_CALLC == kd SKN_EDIT == kd SKN_LETMAKE == kd SKN_LETCHANNEW == kd SKN_LETDMAKE {
            : ( Vec i ) av ( vec_at [( Vec i )] . sk args t0 )
            : i na ( vec_len [i] av )
            : ~ i u 0
            ~ < u na {
                ? | < ( vec_at [i] av u ) 0 >= ( vec_at [i] av u ) nv { = bad ( vec_at [i] av u ) } {}
                = u + u 1
            }
        } {}
        ? >= bad 0 {
            : String w ( string_from `variable ` )
            ( string_push_int w bad )
            ( string_push_str w ` of its body is past the term's nvars` )
            ^ @ TeEmb { F ( string_new ) w }
        } {}
        = t0 + t0 1
    }
    // the graph in the term's variables (`D.SlotMap.φ`)
    : i nm - ( vec_len [i] mp ) 1
    : ~ i mx 0
    : ~ i t 1
    ~ <= t nm { ? > ( vec_at [i] mp t ) mx { = mx ( vec_at [i] mp t ) } {} = t + t 1 }
    : ( Vec TvBlock ) cfg ( vec_new [TvBlock] )
    : ( Vec i ) preds ( vec_new [i] )
    : i nb ( vec_len [TvBlock] blocks )
    = t 0
    ~ < t nb { ( vec_push [i] preds 0 ) = t + t 1 }
    ? > nb 0 { ( vec_put [i] preds 0 1 ) } {}
    : ~ b j F
    : ( Vec i ) slots ( vec_new [i] )
    = t 0
    ~ < t nb {
        : TvBlock blk ( vec_at [TvBlock] blocks t )
        : ( Vec TvOp ) ops ( vec_new [TvOp] )
        : i no ( vec_len [TvOp] . blk ops )
        : ~ i u 0
        ~ < u no {
            : TvOp o ( vec_at [TvOp] . blk ops u )
            : i a ? < . o a nm ( vec_at [i] mp + . o a 1 ) + + mx 1 . o a
            : b two | == . o kind OP_COPY == . o kind OP_JPUSH
            : i bb ? two ? < . o b nm ( vec_at [i] mp + . o b 1 ) + + mx 1 . o b 0
            ? == . o kind OP_JPUSH { = j T } {}
            ? != . o kind OP_PANICPT {
                ? ! ( __te_has slots a ) { ( vec_push [i] slots a ) } {}
                ? & two ! ( __te_has slots bb ) { ( vec_push [i] slots bb ) } {}
            } {}
            ( vec_push [TvOp] ops @ TvOp { . o kind ? == . o kind OP_PANICPT 0 a bb } )
            = u + u 1
        }
        : i ns ( vec_len [i] . blk succs )
        = u 0
        ~ < u ns {
            : i s ( vec_at [i] . blk succs u )
            ? & >= s 0 < s nb { ( vec_put [i] preds s + ( vec_at [i] preds s ) 1 ) } {}
            = u + u 1
        }
        ( vec_push [TvBlock] cfg @ TvBlock { ops . blk succs . blk is_ret } )
        = t + t 1
    }
    ? == nb 0 { ^ ( __te_no `its graph has no block` ) } {}
    // owning slots: the variables the map gives a slot of the graph, but an
    // `in` parameter's, a borrow (`SK.rbind`'s end is a borrowing slot's)
    : ( Vec i ) own ( vec_new [i] )
    = t 1
    ~ <= t nm {
        : i v ( vec_at [i] mp t )
        ? & < v nv ! ( __te_par pinp v ) { ( vec_push [i] own v ) } {}
        = t + t 1
    }
    : ( Vec i ) own_s ( __te_sorted own )
    // the slots promised off at the entry: the body's variables and the graph's slots
    : ~ ( Vec i ) z0 ( __te_copy slots )
    : i nsk ( vec_len [i] . sk kind )
    = t 0
    ~ < t nsk {
        : i kd ( vec_at [i] . sk kind t )
        ? | | | | | | | | == kd SKN_LETNEW == kd SKN_LETEXPR == kd SKN_LETMAKE == kd SKN_LETVAR | == kd SKN_LETCALL == kd SKN_CALLC == kd SKN_SCOPE == kd SKN_ASGE == kd SKN_ASGV | | | | | | | | | == kd SKN_PUSH == kd SKN_EDIT == kd SKN_RBIND == kd SKN_FREE == kd SKN_LETCHANNEW == kd SKN_LETCHANSEND == kd SKN_LETCHANRECV == kd SKN_LETCHANCLOSE == kd SKN_LETDMAKE == kd SKN_LETDVAR {
            = z0 ( __te_add z0 ( vec_at [i] . sk x t ) )
        } {}
        ? | | == kd SKN_LETMAKE == kd SKN_LETCHANNEW == kd SKN_LETDMAKE {
            : ( Vec i ) ma ( vec_at [( Vec i )] . sk args t )
            : i nma ( vec_len [i] ma )
            : ~ i u 0
            ~ < u nma { = z0 ( __te_add z0 ( vec_at [i] ma u ) ) = u + u 1 }
        } {}
        ? | | | | | | == kd SKN_LETVAR == kd SKN_ASGV == kd SKN_PUSH == kd SKN_LETCHANSEND == kd SKN_LETCHANRECV == kd SKN_LETCHANCLOSE == kd SKN_LETDVAR { = z0 ( __te_add z0 ( vec_at [i] . sk y t ) ) } {}
        ? == kd SKN_LETCHANSEND { = z0 ( __te_add z0 ( vec_at [i] . sk f t ) ) } {}
        ? & == kd SKN_EDIT >= ( vec_at [i] . sk y t ) 0 { = z0 ( __te_add z0 ( vec_at [i] . sk y t ) ) } {}
        = t + t 1
    }
    // where the body starts: past the parameters' arrival, whose slots left
    // with their flag set are not promised off there (`D.Tie.preB`)
    : TvBlock eb0 ( vec_at [TvBlock] cfg 0 )
    : i k0 ( __te_k0 eb0 pinp psink nv )
    : ( Vec i ) on ( vec_new [i] )
    = t 0
    ~ < t k0 {
        : TvOp o ( vec_at [TvOp] . eb0 ops t )
        ? == . o kind OP_NEW { ( __te_add_in on . o a ) } {}
        ? | == . o kind OP_LENT == . o kind OP_OFF { ( __te_del_in on . o a ) } {}
        ? == . o kind OP_COPY { ? ( __te_has on . o b ) { ( __te_add_in on . o a ) } { ( __te_del_in on . o a ) } } {}
        = t + t 1
    }
    = t 0
    : i non ( vec_len [i] on )
    ~ < t non { ( __te_del_in z0 ( vec_at [i] on t ) ) = t + t 1 }
    = z0 ( __te_sorted z0 )
    : ~ i fresh nv
    = t 0
    : i nsl ( vec_len [i] slots )
    ~ < t nsl { ? >= ( vec_at [i] slots t ) fresh { = fresh + ( vec_at [i] slots t ) 1 } {} = t + t 1 }
    = t 0
    : i nz ( vec_len [i] z0 )
    ~ < t nz { ? >= ( vec_at [i] z0 t ) fresh { = fresh + ( vec_at [i] z0 t ) 1 } {} = t + t 1 }
    // (the slots' numbers too: a mask of n / 4 hex digits, as above)
    ? >= fresh * 4 TE_REC_MAX { ^ ( __te_no `its record is too long to state` ) } {}
    : ( Vec i ) ctr ( vec_new [i] )
    ( vec_push [i] ctr 1 )
    ( vec_push [i] ctr 0 )
    ( vec_push [i] ctr fresh )
    ( vec_push [i] ctr 0 )
    // (1 while an exit's chunk may land at a point its target's block ends
    // at alike, `D.Tie.AtEq`)
    ( vec_push [i] ctr 0 )
    // (a block is live when a returning block is reachable from it: the
    // passes run backwards, as blocks mostly come in order, until none
    // changes)
    : ( Vec b ) live ( vec_new [b] )
    = t 0
    // (returning: no successor and `isRet`, as `D.PathIn.ret` ends a path)
    ~ < t nb {
        : TvBlock bt ( vec_at [TvBlock] blocks t )
        ( vec_push [b] live & . bt is_ret == 0 ( vec_len [i] . bt succs ) )
        = t + t 1
    }
    : ~ b moved T
    ~ moved {
        = moved F
        = t - nb 1
        ~ >= t 0 {
            ? ! ( vec_at [b] live t ) {
                : TvBlock blk ( vec_at [TvBlock] blocks t )
                : i ns ( vec_len [i] . blk succs )
                : ~ i u 0
                ~ < u ns {
                    : i s ( vec_at [i] . blk succs u )
                    ? & & >= s 0 < s nb ( vec_at [b] live s ) {
                        ( vec_put [b] live t T )
                        = moved T
                        = u ns
                    } {}
                    = u + u 1
                }
            } {}
            = t - t 1
        }
    }
    : i nps ( vec_len [b] psink )
    : i rsv ? & & ! j ( vec_at [b] . pr res p ) ( __te_has own_s nps ) nps -1
    : TeCtx c @ TeCtx { cfg preds live j own_s nv . pr sink . pr inp . pr res . pr hl ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [( Vec i )] ) ( vec_new [( Vec TvOp )] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [( Vec i )] ) ( vec_new [( Vec i )] ) ctr ( vec_new [String] ) rsv }
    // every call's callee is a function of the program
    = t 0
    ~ < t nsk {
        ? & | == ( vec_at [i] . sk kind t ) SKN_LETCALL == ( vec_at [i] . sk kind t ) SKN_CALLC >= ( vec_at [i] . sk f t ) ( vec_len [b] . pr res ) {
            ^ ( __te_no `a call of a function the program does not define` )
        } {}
        = t + t 1
    }
    : ( Vec i ) none ( vec_new [i] )
    : TeR r ( __te_emb c sk ( vec_new [TeXt] ) root 0 k0 none z0 F 0 0 F none none )
    ? ! . r ok {
        : String w ( string_from `no positions: ` )
        ( string_push_str w ? > ( vec_len [String] . c why ) 0 ( string_data ( vec_at [String] . c why 0 ) ) `` )
        ^ @ TeEmb { F ( string_new ) w }
    } {}
    // the end: a returning block's end (`retAtB`: no successor, `isRet`),
    // or (AGORA-1259) a point of it the result's hand-over follows
    // (`D.Tie.finB`, checked below): the rest of the block is then `fin`
    : TvBlock eb ( vec_at [TvBlock] . c cfg . r ci )
    ? | ! . eb is_ret > ( vec_len [i] . eb succs ) 0 { ^ ( __te_no `the body does not end where the function returns` ) } {}
    : i neb ( vec_len [TvOp] . eb ops )
    : b fin != . r ck neb
    : i resv ( vec_len [b] psink )
    ? fin {
        // (an owned result, owning, where no journal is compared, handed
        // over first: `sink res`)
        ? | | | j ! ( vec_at [b] . pr res p ) ! ( __te_has . c own resv ) ! ( __te_ovar sk . pr sink resv ) { ^ ( __te_no `the body does not end where the function returns` ) } {}
        : TvOp h0 ( vec_at [TvOp] . eb ops . r ck )
        ? | != . h0 kind OP_SINK != . h0 a resv { ^ ( __te_no `the body does not end where the function returns` ) } {}
    } {}
    // the registers: the graph's slots that are no variable of the term
    : ( Vec i ) regs ( vec_new [i] )
    = t 0
    ~ < t nsl { ? >= ( vec_at [i] slots t ) nv { ( vec_push [i] regs ( vec_at [i] slots t ) ) } {} = t + t 1 }
    // and each call's, a fresh one included where an argument is passed
    // with no copy (`D.Tie.SK.Calls`: a call's registers are registers)
    = t 0
    : i ncr ( vec_len [( Vec i )] . c call_rs )
    ~ < t ncr {
        : ( Vec i ) crs ( vec_at [( Vec i )] . c call_rs t )
        : ~ i u 0
        ~ < u ( vec_len [i] crs ) {
            ? ! ( __te_has regs ( vec_at [i] crs u ) ) { ( vec_push [i] regs ( vec_at [i] crs u ) ) } {}
            = u + u 1
        }
        = t + t 1
    }
    // and each free's (`D.Tie.SK.Calls`: a free's register is a register)
    = t 0
    : i nfr ( vec_len [i] . c free_r )
    ~ < t nfr {
        ? ! ( __te_has regs ( vec_at [i] . c free_r t ) ) { ( vec_push [i] regs ( vec_at [i] . c free_r t ) ) } {}
        = t + t 1
    }
    : ( Vec i ) rr ( __te_sorted regs )
    // (AGORA-1259, `D.Tie.finB`) the hand-over: after `sink res`, only
    // `off`s, of the result's slot or a register (`handB`), and every slot
    // the body's frame holds but the result's promised off at its end, so
    // the block `sink res` hands over is the result's
    ? fin {
        : ~ i u + . r ck 1
        ~ < u neb {
            : TvOp ho ( vec_at [TvOp] . eb ops u )
            ? | != . ho kind OP_OFF ! | == . ho a resv ( __te_has rr . ho a ) { ^ ( __te_no `the result's hand-over is not a sink of it and offs of it or of registers` ) } {}
            = u + u 1
        }
        = t 0
        ~ < t nv {
            ? & & != t resv ( __te_ovar sk . pr sink t ) ! ( __te_has . r k2 t ) { ^ ( __te_no `a slot of the body's frame other than the result's is not promised off where it is handed over` ) } {}
            = t + t 1
        }
    } {}
    // (`D.Tie.endB`, of the result's slot too where it is handed over)
    : i nk ( vec_len [i] . r k1 )
    = t 0
    ~ < t nk {
        : i x ( vec_at [i] . r k1 t )
        ? ! | | ( __te_has rr x ) ( __te_has . r k2 x ) & fin == x resv { ^ ( __te_no `a slot that may differ at the end is neither a register nor off` ) } {}
        = t + t 1
    }
    // (no register is a variable of the body: each is past `nvars`, which
    // the body's variables are below, checked above)
    = t 0
    : i nrr ( vec_len [i] rr )
    ~ < t nrr {
        ? < ( vec_at [i] rr t ) nv { ^ ( __te_no `a register is a variable of the body` ) } {}
        = t + t 1
    }
    // (`D.Tie.arrB`: the arrival `__te_k0` read, each parameter once, a
    // moved-in one's register a register, and none moved in where the
    // journal is compared; each is a parameter, so a variable of the body)
    : ( Vec i ) aps ( vec_new [i] )
    : ( Vec i ) amv ( vec_new [i] )
    : TvBlock eba ( vec_at [TvBlock] . c cfg 0 )
    = t 0
    ~ < t k0 {
        : TvOp ao ( vec_at [TvOp] . eba ops t )
        : ~ i ap . ao a
        ? == . ao kind OP_NEW {
            = ap . ( vec_at [TvOp] . eba ops + t 1 ) a
            ? ! ( __te_has rr . ao a ) { ^ ( __te_no `a moved-in parameter's register is no register` ) } {}
            ? j { ^ ( __te_no `a parameter is moved in where the journal is compared` ) } {}
            ( vec_push [i] amv ap )
            = t + t 3
        } {
            = t + t 1
        }
        ? ( __te_has aps ap ) { ^ ( __te_no `a parameter arrives twice` ) } {}
        ( vec_push [i] aps ap )
    }
    // (`D.Tie.startB`: the parameters moved in are the `sink` ones, which
    // own; an `in` one owns nothing, an `inout` one, the caller's slot, is
    // none of the body's frame; the result slot, where the frame holds it,
    // owns as the function's result does, which the compared journal does
    // not)
    : i npar ( vec_len [b] psink )
    = t 0
    ~ < t npar {
        ? ( vec_at [b] psink t ) {
            ? ! & ( __te_has amv t ) ( __te_has . c own t ) { ^ ( __te_no `a sink parameter is not moved in owning` ) } {}
        } {
            ? ( __te_has amv t ) { ^ ( __te_no `a parameter that is no sink one is moved in` ) } {}
            ? ( vec_at [b] pinp t ) {
                ? ( __te_has . c own t ) { ^ ( __te_no `an in parameter owns` ) } {}
            } {
                ? ( __te_ovar sk . pr sink t ) { ^ ( __te_no `an inout parameter is a slot of the body's frame` ) } {}
            }
        }
        = t + t 1
    }
    : b resown ( vec_at [b] . pr res p )
    : b own_res ( __te_has . c own npar )
    ? & ( __te_ovar sk . pr sink npar ) & own_res ! resown { ^ ( __te_no `the result slot owns when the result does not` ) } {}
    ? & j own_res { ^ ( __te_no `an owned result where the journal is compared` ) } {}
    // (`D.Tie.SK.callsB`, and each owned call result made on a register)
    ? ! ( __te_calls_ok c sk root rr ) { ^ ( __te_no `a call or a binding is not as SK.Calls asks` ) } {}
    = t 0
    : i nrv ( vec_len [i] . c call_rv )
    ~ < t nrv {
        : i v ( vec_at [i] . c call_rv t )
        ? & >= v 0 ! ( __te_has rr v ) { ^ ( __te_no `an owned call result is made on no register` ) } {}
        = t + t 1
    }
    // the kernel's check, mirrored, within its cost
    ( vec_put [i] . c ctr 3 0 )
    : b okm ( __te_check c sk root ( vec_new [TeXt] ) . r e 0 k0 none z0 . r ci . r ck . r k1 . r k2 )
    ? > ( vec_at [i] . c ctr 3 ) TE_COST { ^ ( __te_no `the kernel's check would cost too much` ) } {}
    ? ! okm { ^ ( __te_no `the positions found do not check` ) } {}
    // the record
    : String o ( string_with_cap 1024 )
    ( string_push_str o `  { J := ` )
    ( string_push_str o ? j `true` `false` )
    ( string_push_str o `, own := ` )
    ( __te_ints o . c own )
    ( string_push_str o `, rv := [` )
    : i ncall ( vec_len [i] . c call_x )
    : ~ b first T
    = t 0
    ~ < t ncall {
        ? >= ( vec_at [i] . c call_rv t ) 0 {
            ? ! first { ( string_push_str o `, ` ) } {}
            = first F
            ( __te_pos o ( vec_at [i] . c call_x t ) ( vec_at [i] . c call_rv t ) )
        } {}
        = t + t 1
    }
    ( string_push_str o `], regs := [` )
    = t 0
    ~ < t ncall {
        ? > t 0 { ( string_push_str o `, ` ) } {}
        ( string_push_char o 40 )
        ( string_push_int o ( vec_at [i] . c call_x t ) )
        ( string_push_str o `, ` )
        ( __te_ints o ( vec_at [( Vec i )] . c call_rs t ) )
        ( string_push_char o 41 )
        = t + t 1
    }
    ( string_push_str o `], n := ` )
    ( string_push_int o ( vec_at [i] . c ctr 0 ) )
    ( string_push_str o `,\n    e := ` )
    ( __te_eae_text c o . r e )
    ( string_push_str o `,\n    z0 := ` )
    ( __te_set o z0 )
    ( string_push_str o `, C := ` )
    ( __te_pos o . r ci . r ck )
    ( string_push_str o `, KC := ` )
    ( __te_szl o . r k1 . r k2 )
    ( string_push_str o `, R := ` )
    ( __te_set o rr )
    ? > k0 0 {
        ( string_push_str o `, k0 := ` )
        ( string_push_int o k0 )
    } {}
    : i nfx ( vec_len [i] . c free_x )
    ? > nfx 0 {
        ( string_push_str o `, fregs := [` )
        = t 0
        ~ < t nfx {
            ? > t 0 { ( string_push_str o `, ` ) } {}
            ( __te_pos o ( vec_at [i] . c free_x t ) ( vec_at [i] . c free_r t ) )
            = t + t 1
        }
        ( string_push_char o 93 )
    } {}
    // (AGORA-1259) the result's hand-over, the rest of the returning block
    ? fin {
        : ( Vec TvOp ) fq ( vec_new [TvOp] )
        = t . r ck
        ~ < t neb { ( vec_push [TvOp] fq ( vec_at [TvOp] . eb ops t ) ) = t + t 1 }
        ( string_push_str o `,\n    fin := some (` )
        ( __te_ops_text o fq )
        ( string_push_str o `, ` )
        ( __te_pos o . r ci neb )
        ( string_push_char o 41 )
    } {}
    ( string_push_str o ` }` )
    ^ @ TeEmb { T o ( string_new ) }
}

// ── Drops.lean's part ────────────────────────────────────────────────

// `w` on one line: a line break becomes a space.
@ __te_line String o String w → v {
    : ( Slice u ) t ( string_bytes w )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ & < k n & != ( slice_byte t k ) 10 != ( slice_byte t k ) 13 { = k + k 1 }
    ? == k n {
        ( string_push_str o ( string_data w ) )
        ^
    } {}
    = k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ( string_push_char o ? | == c 10 == c 13 32 c )
        = k + k 1
    }
}

// Drops.lean's part on the embeddings: its text, the functions embedded
// and those given none.
: TeLean {
    String text
    i n_emb
    i n_none
}

// The embeddings of `fns`' validated functions (Drops.lean's `dropCFGs`, in
// order), through `tm`'s maps, against Program.lean `ptext0`: per function
// a record and its check (`D.Tie.FnEmb.ok`, one `decide +kernel` each, or
// `native_decide` in the fast profile), a comment for each function with
// none and why, and `drops_embedded`, what the checks give
// (`D.Tie.FnEmb.ok_sound`). A validated function with no map gets no record,
// its reason listed like any other's (Drops.lean then states its graph's map
// as one with no slot, which no record reads, and no `drops_lowered`).
@ te_emit_lean ( Vec TvFnRes ) fns TvMaps tm s ptext0 b fast → TeLean {
    : String o ( string_with_cap 4096 )
    : i nf ( vec_len [TvFnRes] fns )
    ? | != ( vec_len [( Vec i )] . tm maps ) nf != ( vec_len [i] . tm prog ) nf { ^ @ TeLean { o 0 0 } } {}
    : String ptext ( string_from ptext0 )
    : ( Vec i ) offs . tm offs
    // (the signatures are read once a function is past the scan)
    : ~ TeProg pr @ TeProg { ( vec_new [( Vec b )] ) ( vec_new [b] ) ( vec_new [( Vec b )] ) ( vec_new [b] ) }
    : ~ b have_pr F
    : String claim ( string_new )
    : String proof ( string_new )
    : String defs ( string_new )
    : ~ i nemb 0
    : ~ i nno 0
    : ~ i ix 0
    ( string_push_str o `-- Each validated function's body placed in its graph (AGORA-1127):\n` )
    ( string_push_str o `-- D.Tie.FnEmb.ok decided per function; drops_embedded is what it gives.\n` )
    ( string_push_str o `-- A function with no record gets no claim; the reason is listed.\n` )
    : ~ i fi 0
    ~ < fi nf {
        : TvFnRes r ( vec_at [TvFnRes] fns fi )
        ? == . r status 0 {
            : ( Vec i ) mp ( vec_at [( Vec i )] . tm maps fi )
            : i p ( vec_at [i] . tm prog fi )
            : ~ TeEmb em ( __te_no `` )
            ? | == 0 ( vec_len [i] mp ) < p 0 {
                = em ( __te_no `its graph has no slot map` )
            } {
                : String pre ( __te_pre ptext offs . tm stub p mp )
                ? > ( string_len pre ) 0 {
                    = em @ TeEmb { F ( string_new ) pre }
                } {
                    ? ! have_pr {
                        = pr ( te_prog ptext offs )
                        = have_pr T
                    } {}
                    = em ( te_embed ptext offs pr p . r cfg mp )
                }
            }
            : ~ b ok . em ok
            : ~ String why ( string_clone . em why )
            ? & ok > ( string_len . em rec ) TE_REC_MAX {
                = ok F
                = why ( string_from `its record is too long to state` )
            } {}
            ? ok {
                = nemb + nemb 1
                ( string_push_str o `-- embedded: ` )
                ( string_push_str o ( string_data . r name ) )
                ( string_push_str o ` (fn` )
                ( string_push_int o p )
                ( string_push_str o `, graph ` )
                ( string_push_int o ix )
                ( string_push_str o `)\n` )
                : i depth ( _tv_drops_depth . em rec )
                ? > depth 0 {
                    ( string_push_str defs `set_option maxRecDepth ` )
                    ( string_push_int defs depth )
                    ( string_push_str defs ` in\n` )
                } {}
                // (the kernel reads a record; only `native_decide` runs code
                // of it, so elsewhere Lean does not compile it)
                ( string_push_str defs ? fast `private def emb` `private noncomputable def emb` )
                ( string_push_int defs ix )
                ( string_push_str defs ` : D.Tie.FnEmb :=\n` )
                ( string_push_str defs ( string_data . em rec ) )
                ( string_push_str defs `\n\nprivate theorem emb` )
                ( string_push_int defs ix )
                ( string_push_str defs `_ok : emb` )
                ( string_push_int defs ix )
                ( string_push_str defs `.ok P dropCFGs dropMaps ` )
                ( string_push_int defs ix )
                ( string_push_str defs ` fn` )
                ( string_push_int defs p )
                ( string_push_str defs ? fast ` = true := by\n  native_decide\n\n` ` = true := by\n  decide +kernel\n\n` )
                ? > nemb 1 {
                    ( string_push_str claim ` ∧\n` )
                    ( string_push_str proof `, ` )
                } {}
                ( string_push_str claim `    emb` )
                ( string_push_int claim ix )
                ( string_push_str claim `.Holds P dropCFGs dropMaps ` )
                ( string_push_int claim ix )
                ( string_push_str claim ` fn` )
                ( string_push_int claim p )
                ( string_push_str proof `D.Tie.FnEmb.ok_sound emb` )
                ( string_push_int proof ix )
                ( string_push_str proof `_ok` )
            } {
                = nno + nno 1
                ( string_push_str o `-- not embedded: ` )
                ( string_push_str o ( string_data . r name ) )
                ( string_push_str o `: ` )
                ( __te_line o why )
                ( string_push_char o 10 )
            }
            = ix + ix 1
        } {}
        = fi + fi 1
    }
    ( string_push_char o 10 )
    ? == nemb 0 { ^ @ TeLean { o 0 nno } } {}
    ( string_push_str o ( string_data defs ) )
    ( string_push_str o `theorem drops_embedded :\n` )
    ( string_push_str o ( string_data claim ) )
    ( string_push_str o ` :=\n  ` )
    ? > nemb 1 { ( string_push_str o `⟨` ) } {}
    ( string_push_str o ( string_data proof ) )
    ? > nemb 1 { ( string_push_str o `⟩` ) } {}
    ( string_push_str o `\n\n#print axioms drops_embedded\n\n` )
    ^ @ TeLean { o nemb nno }
}
