// shape.nu — Program.lean may only define the program.
//
// The claims in Claims.lean name `P` and `entry`, and Lean reads them in
// whatever Program.lean declared before. A Program.lean that declared an
// axiom, a notation, a macro, an instance or an `open … in` could change
// what the claims mean without a byte of Claims.lean changing. So the file
// is held to the translator's grammar, and nothing else passes:
//
//   import C.Cert
//   open A2 C
//   set_option maxRecDepth <n>          (only for a deep term: see below)
//   def fn<k> : Fn := <term>            (continuation lines indented)
//   def P : Prog := [fn0, fn1, …]
//   def entry : Stmt := .letcall 0 <k> [] .skip
//   def spawns : List Nat := [k, …]     (a threaded program only)
//   def assumed : List Nat := [k, …]    (a conditional certificate only)
//
// where a <term> is built from constructors written `.name`, numbers,
// `true`/`false`, the structure fields of `Fn`, the names `fn<k>`, and the
// punctuation `( ) [ ] { } , :=`. No other name, no comment, no string,
// no character outside ASCII. Whatever the translator emits is in that
// grammar (it is how the term is written); whatever is not, is refused.
//
// The check also reads off the slot count the claims are stated over: the
// entry is one call into slot 0, so it is 1.
//
// A2's statements nest each one over the rest of its list, so a long body
// is a deep term, and Lean's elaborator recurses once or twice per level:
// past its default bound (`maxRecDepth` 512) it stops with "maximum
// recursion depth has been reached" (AGORA-1034). Such a program's
// Program.lean says how deep Lean may go, and the line must give exactly
// the bound `cert_rec_depth` computes from the term itself, so it is a
// function of the program and nothing a bundle can choose. It is a bound
// on the elaborator's recursion, not on what the kernel checks.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `marks.nu`
$ `util.nu`

: ShapeRes {
    b ok
    i nv
    String why
    b threads
    ( Vec i ) assumed
    // (AGORA-1639) module globals set at start
    b globs
}

@ __sh_bad s why i line → ShapeRes {
    : String w ( string_from why )
    ( string_push_str w ` (line ` )
    ( string_push_int w line )
    ( string_push_str w `)` )
    ^ @ ShapeRes { F 0 w F ( vec_new [i] ) F }
}

@ __sh_is_alpha i c → b { ^ | | & >= c 65 <= c 90 & >= c 97 <= c 122 == c 95 }

@ __sh_is_digit i c → b { ^ & >= c 48 <= c 57 }

// A bare name the grammar allows.
@ __sh_name_ok ( Slice u ) t i a i z → b {
    : i n - z a
    : String w ( string_new )
    ( string_push_window w t a n )
    : s ws ( string_data w )
    ? | | | != 0 ( nurl_str_eq ws `def` ) != 0 ( nurl_str_eq ws `Fn` ) != 0 ( nurl_str_eq ws `Prog` )
    != 0 ( nurl_str_eq ws `Stmt` ) { ^ T } {}
    ? | | | != 0 ( nurl_str_eq ws `P` ) != 0 ( nurl_str_eq ws `entry` ) != 0 ( nurl_str_eq ws `true` )
    != 0 ( nurl_str_eq ws `false` ) { ^ T } {}
    ? | | | != 0 ( nurl_str_eq ws `params` ) != 0 ( nurl_str_eq ws `resTy` ) != 0 ( nurl_str_eq ws `resOwn` )
    != 0 ( nurl_str_eq ws `lends` ) { ^ T } {}
    ? | | | != 0 ( nurl_str_eq ws `rholds` ) != 0 ( nurl_str_eq ws `outHolds` ) != 0 ( nurl_str_eq ws `body` )
    != 0 ( nurl_str_eq ws `nvars` ) { ^ T } {}
    ? | != 0 ( nurl_str_eq ws `thru` ) != 0 ( nurl_str_eq ws `thruPart` ) { ^ T } {}
    // fn<digits>
    ? & > n 2 ( string_starts_with w `fn` ) {
        : ~ b all T
        : ~ i k + a 2
        ~ < k z {
            ? ! ( __sh_is_digit ( slice_byte t k ) ) { = all F } {}
            = k + k 1
        }
        ^ all
    } {}
    ^ F
}

// The tokens of lines [a, z) of the text: names, `.name`, numbers and the
// allowed punctuation.
@ __sh_tokens ( Slice u ) t i a i z i line → ShapeRes {
    : ~ b typed F
    : ~ i k a
    : ~ i prev 32
    ~ < k z {
        : i c ( slice_byte t k )
        ? ( __sh_is_alpha c ) {
            : ~ i e k
            ~ & < e z | ( __sh_is_alpha ( slice_byte t e ) ) ( __sh_is_digit ( slice_byte t e ) ) { = e + e 1 }
            // A name glued to the one before (`A.b`) is a qualified name.
            ? == prev 46 {
                // `.name`: a constructor; the character before the dot
                // must not end a name.
            } {
                ? ! ( __sh_name_ok t k e ) { ^ ( __sh_bad `a name the program grammar does not have` line ) } {}
            }
            = prev 97
            = k e
            continue
        } {}
        ? ( __sh_is_digit c ) {
            ? == prev 97 { ^ ( __sh_bad `a number glued to a name` line ) } {}
            : ~ e k
            ~ & < e z ( __sh_is_digit ( slice_byte t e ) ) { = e + e 1 }
            = prev 48
            = k e
            continue
        } {}
        ? == c 46 {
            // A dot may only start a constructor: after a separator, and
            // before a letter.
            ? | | == prev 97 == prev 48 == prev 46 { ^ ( __sh_bad `a qualified name` line ) } {}
            ? | >= + k 1 z ! ( __sh_is_alpha ( slice_byte t + k 1 ) ) { ^ ( __sh_bad `a dot not before a constructor` line ) } {}
            = prev 46
            = k + k 1
            continue
        } {}
        ? == c 58 {
            // `:=`, or the one `:` of a definition's own type (`def fn0 :
            // Fn :=`): a type said anywhere else, `(.panic : Stmt)`, would
            // be another way to write a term, which what reads this text
            // (`cert_open`) does not know
            ? | >= + k 1 z != ( slice_byte t + k 1 ) 61 {
                ? | typed ! ( __sh_starts t a z `def ` ) { ^ ( __sh_bad `a type said of a part of a term` line ) } {}
                = typed T
            } {}
            = prev 58
            = k + k 1
            continue
        } {}
        ? == c 61 {
            ? != prev 58 { ^ ( __sh_bad `an '=' that is not ':='` line ) } {}
            = prev 61
            = k + k 1
            continue
        } {}
        ? | | | | | | | == c 40 == c 41 == c 91 == c 93 == c 123 == c 125 == c 44 == c 32 {
            = prev 32
            = k + k 1
            continue
        } {}
        ? == c 10 {
            = prev 32
            = k + k 1
            continue
        } {}
        ^ ( __sh_bad `a character the program grammar does not have` line )
    }
    ^ @ ShapeRes { T 0 ( string_new ) F ( vec_new [i] ) F }
}

// Does line [a, z) start with `pre`?
@ __sh_starts ( Slice u ) t i a i z s pre → b {
    : ( Slice u ) pv ( slice_of_str pre )
    : i n ( slice_len [u] pv )
    ? > + a n z { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte t + a k ) ( slice_byte pv k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __sh_line_is ( Slice u ) t i a i z s want → b {
    ^ & == - z a ( nurl_str_len want ) ( __sh_starts t a z want )
}

// `[` already read: non-empty `<digits>(, <digits>)*]` up to the line's end,
// parsed into `out` (rejecting duplicates).
@ __sh_nat_list_parse ( Slice u ) t i a i z ( Vec i ) out → b {
    : ~ i k a
    ~ < k z {
        : i d0 k
        : ~ i v 0
        ~ & < k z ( __sh_is_digit ( slice_byte t k ) ) {
            = v + * v 10 - ( slice_byte t k ) 48
            = k + k 1
        }
        ? == k d0 { ^ F } {}
        ? >= k z { ^ F } {}
        // reject duplicate indices
        : i no ( vec_len [i] out )
        : ~ i j 0
        ~ < j no {
            ? == ( vec_at [i] out j ) v { ^ F } {}
            = j + j 1
        }
        ( vec_push [i] out v )
        ? == ( slice_byte t k ) 93 { ^ == + k 1 z } {}
        ? | >= + k 1 z | != ( slice_byte t k ) 44 != ( slice_byte t + k 1 ) 32 { ^ F } {}
        = k + k 2
    }
    ^ F
}

@ __sh_nat_list ( Slice u ) t i a i z → b {
    ? & == - z a 1 == ( slice_byte t a ) 93 { ^ T } {}
    : ~ i k a
    ~ < k z {
        : i d0 k
        ~ & < k z ( __sh_is_digit ( slice_byte t k ) ) { = k + k 1 }
        ? == k d0 { ^ F } {}
        ? >= k z { ^ F } {}
        ? == ( slice_byte t k ) 93 { ^ == + k 1 z } {}
        ? | >= + k 1 z | != ( slice_byte t k ) 44 != ( slice_byte t + k 1 ) 32 { ^ F } {}
        = k + k 2
    }
    ^ F
}

// (AGORA-1639) `[(<f>, <type>), …]` over `[a, z)`, each type's brackets
// closed inside it.
@ __sh_globals ( Slice u ) t i a i z → b {
    ? | >= a z != ( slice_byte t a ) 91 { ^ F } {}
    : ~ i k + a 1
    ~ < k z {
        ? != ( slice_byte t k ) 40 { ^ F } {}
        = k + k 1
        : i d0 k
        ~ & < k z ( __sh_is_digit ( slice_byte t k ) ) { = k + k 1 }
        ? | == k d0 ! ( __sh_starts t k z `, ` ) { ^ F } {}
        = k + k 2
        : i ty0 k
        : ~ i d 0
        ~ & < k z | > d 0 != ( slice_byte t k ) 41 {
            : i c ( slice_byte t k )
            ? | == c 40 == c 91 { = d + d 1 } {}
            ? | == c 41 == c 93 { = d - d 1 } {}
            // (a comma of the list's own ends no type)
            ? | < d 0 & == d 0 == c 44 { ^ F } {}
            = k + k 1
        }
        ? | >= + k 1 z == k ty0 { ^ F } {}
        = k + k 1
        ? == ( slice_byte t k ) 93 { ^ == + k 1 z } {}
        ? ! ( __sh_starts t k z `, ` ) { ^ F } {}
        = k + k 2
    }
    ^ F
}

// The check. `text` is the whole of Program.lean.
// (`text` as a String, read to its own length: a NUL byte is a byte the
// grammar refuses, not the end of the file Lean goes on reading)
// The `maxRecDepth` a term needs, from its deepest nesting of parentheses
// d: about 2 per level on short A2 statement chains (depth 202, 402 and 802
// needed 422, 824 and 1611), but more on long ones (AGORA-1052: depth 6008
// needed 15180, a 3000-statement body; depth 6998 needed 18757, the same with
// an `if … else` chain 330 deep), and more again on a chain of calls with
// literal arguments, each a `letcall` under the bindings of its untracked
// numbers (AGORA-1075: depth 3006, a body of 1000 calls, needed between
// 14000 and 15200, 5 a level; a chain of `letcall`s alone, depth 1007, was
// within 4 a level), so 8d + 128, which leaves room above all of them. It
// bounds the elaborator's recursion, not the kernel's work: a bound above
// what a term needs costs nothing.
// 0 when Lean's default, 512, covers it, and the file has no `set_option`
// line.
// (AGORA-1644) Lean also makes code of each definition, and that recurses once
// a binding, however shallow it is: a function of 2,004 bindings, 190 deep,
// needed 10456, one of 1,740 needed 9436, 5.4 a binding. So the bound is 8 a
// binding of the definition that has most, where that is more.
@ cert_rec_depth String text → i {
    : i deep ( __sh_deep_bound text )
    : i need * 8 ( __sh_most_bindings text )
    ^ ? & > need deep > need 512 need deep
}

// The bound that Program.lean `text` sets itself: what its term asks for, or
// what 0.24.0 and before took it to (the nesting alone), of a bundle one of
// them made; -1 for any other.
@ cert_rec_depth_set String text → i {
    : i need ( cert_rec_depth text )
    : i deep ( __sh_deep_bound text )
    ? ( __sh_sets text need ) { ^ need } {}
    ^ ? ( __sh_sets text deep ) deep -1
}

// Is the third line of `text` the one that sets the bound `need` (0: no line
// that sets one)?
@ __sh_sets String text i need → b {
    : ( Slice u ) t ( string_bytes text )
    : i n ( slice_len [u] t )
    : ~ i a 0
    : ~ i line 1
    ~ & < a n < line 3 {
        ? == ( slice_byte t a ) 10 { = line + line 1 } {}
        = a + a 1
    }
    : ~ i z a
    ~ & < z n != ( slice_byte t z ) 10 { = z + z 1 }
    ? == need 0 { ^ ! ( __sh_starts t a z `set_option maxRecDepth ` ) } {}
    : String want ( string_from `set_option maxRecDepth ` )
    ( string_push_int want need )
    ^ ( __sh_line_is t a z ( string_data want ) )
}

// The most `.letv` and `.letcall` of a definition (its lines up to the next
// line that starts with `def `).
@ __sh_most_bindings String text → i {
    : ( Slice u ) t ( string_bytes text )
    : i n ( slice_len [u] t )
    : ~ i m 0
    : ~ i c 0
    : ~ i k 0
    ~ < k n {
        : i ch ( slice_byte t k )
        ? & == ch 46 ( __sh_starts t k n `.let` ) {
            = c + c 1
            ? > c m { = m c } {}
        } {
            ? & == ch 10 ( __sh_starts t + k 1 n `def ` ) { = c 0 } {}
        }
        = k + k 1
    }
    ^ m
}

@ __sh_deep_bound String text → i {
    : ( Slice u ) t ( string_bytes text )
    : i n ( slice_len [u] t )
    : ~ i d 0
    : ~ i m 0
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? == c 40 {
            = d + d 1
            ? > d m { = m d } {}
        } {
            ? == c 41 { = d - d 1 } {}
        }
        = k + k 1
    }
    : i need + * 8 m 128
    ? <= need 512 { ^ 0 } {}
    ^ need
}

@ cert_shape String text → ShapeRes {
    : ( Slice u ) t ( string_bytes text )
    : i n ( slice_len [u] t )
    : ~ i a 0
    : ~ i line 1
    : ~ b have_p F
    : ~ b have_entry F
    : ~ b have_spawns F
    : ~ b have_globs F
    : ~ b have_holes F
    // (a program with globals names its spawns also where it has none)
    : ~ b some_spawns F
    : ~ b have_assumed F
    : ( Vec i ) assumed ( vec_new [i] )
    : ~ b in_def F
    : i need ( cert_rec_depth_set text )
    : ~ b have_depth F
    ~ < a n {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 10 { = z + z 1 }
        ? == line 1 {
            ? ! ( __sh_line_is t a z `import C.Cert` ) { ^ ( __sh_bad `the first line is not 'import C.Cert'` line ) } {}
        } {
            ? == line 2 {
                ? ! ( __sh_line_is t a z `open A2 C` ) { ^ ( __sh_bad `the second line is not 'open A2 C'` line ) } {}
            } {
                // the deep term's bound, exactly the one its depth asks for:
                // the line compared byte for byte with the one `need` makes, so
                // no literal is parsed (a number past 64 bits would wrap to
                // `need`, and Lean would read the big one)
                ? & == line 3 ( __sh_starts t a z `set_option maxRecDepth ` ) {
                    : String want ( string_from `set_option maxRecDepth ` )
                    ( string_push_int want need )
                    ? | == need 0 ! ( __sh_line_is t a z ( string_data want ) ) {
                        ^ ( __sh_bad `set_option maxRecDepth is not the bound the term's depth asks for` line )
                    } {}
                    = have_depth T
                    = a + z 1
                    = line + line 1
                    continue
                } {}
                ? == a z {
                    = in_def F
                } {
                    : i c0 ( slice_byte t a )
                    ? == c0 32 {
                        // A continuation of a `def fn<k>`.
                        ? ! in_def { ^ ( __sh_bad `an indented line outside a definition` line ) } {}
                    } {
                        ? ( __sh_starts t a z `def fn` ) {
                            ? | have_p have_entry { ^ ( __sh_bad `a function after P or entry` line ) } {}
                            = in_def T
                        } {
                            ? ( __sh_starts t a z `def P : Prog := [` ) {
                                ? have_p { ^ ( __sh_bad `P defined twice` line ) } {}
                                = have_p T
                                = in_def F
                            } {
                                ? ( __sh_starts t a z `def globals : List (Nat × Ty) := [(` ) {
                                    // (AGORA-1639) module globals set at start: `(<f>, <type>)`
                                    // each, on one line right after entry (the tokens read
                                    // as a term's)
                                    ? | | | have_globs have_spawns have_assumed ! have_entry { ^ ( __sh_bad `globals not right after entry` line ) } {}
                                    ? ! ( __sh_globals t + a 34 z ) { ^ ( __sh_bad `globals is not a list of functions and types` line ) } {}
                                    : ShapeRes gr ( __sh_tokens t + a 34 z line )
                                    ? ! . gr ok { ^ gr } {}
                                    = have_globs T
                                    = in_def F
                                    = a + z 1
                                    = line + line 1
                                    continue
                                } {}
                                ? ( __sh_starts t a z `def holes : List Nat := [` ) {
                                    // (AGORA-1644) the places among them of the globals
                                    // the term has nothing of: numbers, right after globals
                                    ? | | | have_holes have_spawns have_assumed ! have_globs { ^ ( __sh_bad `holes not right after globals` line ) } {}
                                    : ( Vec i ) hs ( vec_new [i] )
                                    ? ! ( __sh_nat_list_parse t + a 25 z hs ) { ^ ( __sh_bad `holes is not a non-empty list of distinct numbers` line ) } {}
                                    = have_holes T
                                    = in_def F
                                    = a + z 1
                                    = line + line 1
                                    continue
                                } {}
                                ? ( __sh_starts t a z `def spawns : List Nat := [` ) {
                                    // A threaded program: the functions it spawns (A3),
                                    // a list of numbers and nothing else, right after entry.
                                    ? | | have_spawns have_assumed ! have_entry { ^ ( __sh_bad `spawns not right after entry` line ) } {}
                                    ? ! ( __sh_nat_list t + a 26 z ) { ^ ( __sh_bad `spawns is not a list of function numbers` line ) } {}
                                    = have_spawns T
                                    = some_spawns != ( slice_byte t + a 26 ) 93
                                    = in_def F
                                    = a + z 1
                                    = line + line 1
                                    continue
                                } {}
                                ? ( __sh_starts t a z `def assumed : List Nat := [` ) {
                                    // A conditional certificate: the assumed functions' indices
                                    // (formal/C/Complete.lean), non-empty list of numbers right after
                                    // entry (or after spawns for a threaded program, AGORA-1035).
                                    ? | have_assumed ! have_entry { ^ ( __sh_bad `assumed not after entry` line ) } {}
                                    ? ! ( __sh_nat_list_parse t + a 27 z assumed ) { ^ ( __sh_bad `assumed is not a non-empty list of distinct function numbers` line ) } {}
                                    = have_assumed T
                                    = in_def F
                                    = a + z 1
                                    = line + line 1
                                    continue
                                } {}
                                ? ( __sh_starts t a z `def entry : Stmt := .letcall 0 ` ) {
                                    ? | | | have_entry have_spawns have_assumed ! have_p { ^ ( __sh_bad `entry not right after P` line ) } {}
                                    // the rest: <digits> [] .skip
                                    : ~ i k + a 31
                                    : i d0 k
                                    ~ & < k z ( __sh_is_digit ( slice_byte t k ) ) { = k + k 1 }
                                    ? | == k d0 ! ( __sh_line_is t k z ` [] .skip` ) {
                                        ^ ( __sh_bad `entry is not one call of a function with no arguments` line )
                                    } {}
                                    = have_entry T
                                    = in_def F
                                } {
                                    ^ ( __sh_bad `a line that defines something other than the program` line )
                                }
                            }
                        }
                    }
                    : ShapeRes r ( __sh_tokens t a z line )
                    ? ! . r ok { ^ r } {}
                }
            }
        }
        = a + z 1
        = line + line 1
    }
    ? ! & have_p have_entry { ^ ( __sh_bad `P or entry is missing` line ) } {}
    ? & have_globs ! have_spawns { ^ ( __sh_bad `globals without spawns` line ) } {}
    ? & != need 0 ! have_depth { ^ ( __sh_bad `a term this deep has no set_option maxRecDepth line` 3 ) } {}
    // (AGORA-1644: with an open `main`, the code past the program's own may
    // spawn whatever the term does, and the claims are over all of it)
    ^ @ ShapeRes { T 1 ( string_new ) & have_spawns | | some_spawns ! have_globs ( cert_open text ) assumed have_globs }
}

: StubRead {
    b ok
    String sig
    ( Vec i ) callees
    b has_thru
}

// Read stub `fn<idx>` from a shape-checked Program.lean: its signature
// (`params := … , lends := […]`), its callees (every `.letcall 0 <g> [] .skip`),
// and whether its body contains `.edit true`. Used by `verify` to check
// `assumed-fn:*` ledger rows against Program.lean itself.
@ cert_stub_read String text i idx → StubRead {
    : String hdr ( string_from `def fn` )
    ( string_push_int hdr idx )
    ( string_push_str hdr ` : Fn :=` )
    : ( Slice u ) t ( string_bytes text )
    : i n ( slice_len [u] t )
    : ~ i a 0
    : ~ b found F
    : ~ String l1 ( string_new )
    : ~ String l2 ( string_new )
    ~ < a n {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 10 { = z + z 1 }
        ? ! found {
            ? ( __sh_line_is t a z ( string_data hdr ) ) { = found T } {}
        } {
            ? == ( string_len l1 ) 0 {
                ( string_push_window l1 t a - z a )
            } {
                ( string_push_window l2 t a - z a )
                break
            }
        }
        = a + z 1
    }
    ? | ! found | == ( string_len l1 ) 0 == ( string_len l2 ) 0 {
        ^ @ StubRead { F ( string_new ) ( vec_new [i] ) F }
    } {}
    // l1: `  { params := [...], resTy := ..., resOwn := ..., lends := [...], rholds := [...],`
    : String both ( string_clone l1 )
    ( string_push_str both ( string_data l2 ) )
    : String sig ( cert_stub_sig ( string_bytes both ) )
    ? == 0 ( string_len sig ) { ^ @ StubRead { F ( string_new ) ( vec_new [i] ) F } } {}
    // l2: `    outHolds := [], body := (.seq ... .panic), nvars := 0 }`
    : b has_thru ( string_contains l2 `.edit true` )
    : ( Vec i ) callees ( vec_new [i] )
    : ( Slice u ) b2 ( string_bytes l2 )
    : i n2 ( slice_len [u] b2 )
    : s pat `.letcall 0 `
    : i pn ( nurl_str_len pat )
    : ~ i k 0
    ~ < k n2 {
        ? ( __sh_starts b2 k n2 pat ) {
            : ~ i p + k pn
            : i d0 p
            : ~ i g 0
            ~ & < p n2 ( __sh_is_digit ( slice_byte b2 p ) ) {
                = g + * g 10 - ( slice_byte b2 p ) 48
                = p + p 1
            }
            ? > p d0 { ( vec_push [i] callees g ) } {}
            = k p
        } { = k + k 1 }
    }
    ^ @ StubRead { T sig callees has_thru }
}

// (AGORA-1127) What Drops.lean's slot maps read off Program.lean: each
// `def fn<k>`'s `nvars`, at k (-1 where its count does not read), whether
// function k is assumed (`def assumed`: its term a stub), and where its
// `def fn<k>` line starts, at k, and last where the last of them ends: the
// text's end, or the first definition out of order.
: FnVars {
    ( Vec i ) nvars
    ( Vec b ) stub
    ( Vec i ) offs
}

// The digits [a, z) of `t` as a number; -1 where they are none, not all
// digits, or more than 18 (past every count a term has).
@ __sh_num ( Slice u ) t i a i z → i {
    ? | >= a z > - z a 18 { ^ -1 } {}
    : ~ i v 0
    : ~ i k a
    ~ < k z {
        : i c ( slice_byte t k )
        ? ! ( __sh_is_digit c ) { ^ -1 } {}
        = v + * v 10 - c 48
        = k + k 1
    }
    ^ v
}

// Program.lean `text`'s FnVars: a definition is its `def fn<k> : Fn :=`
// line and the lines after it, the last of them ending `, nvars := <n> }`
// (tolean.nu's `__lean`, `__fn_stub` and the interfaces `__emit` adds).
// The translation numbers its definitions in order: from a k that is not
// the next one on, no definition is read (its functions get no maps, and
// the work is in proportion to the definitions, never to an index; the
// capabilities refuse such a file, caps.nu's `cert_runs`). An assumed
// function no definition read names is a file the translation did not
// make: none read at all.
@ cert_fn_nvars s text → FnVars {
    : ( Vec i ) nv ( vec_new [i] )
    : ( Vec b ) st ( vec_new [b] )
    : ( Vec i ) of ( vec_new [i] )
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : ~ i a 0
    : ~ i cur -1
    : ~ b ordered T
    ~ < a n {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 10 { = z + z 1 }
        ? ( __sh_starts t a z `def fn` ) {
            : ~ i q + a 6
            ~ & < q z ( __sh_is_digit ( slice_byte t q ) ) { = q + q 1 }
            = cur -1
            ? & ordered ( __sh_line_is t q z ` : Fn :=` ) { = cur ( __sh_num t + a 6 q ) } {}
            ? & ordered == cur ( vec_len [i] nv ) {
                ( vec_push [i] nv -1 )
                ( vec_push [b] st F )
                ( vec_push [i] of a )
            } {
                // (the first definition out of order ends the last in order)
                ? ordered { ( vec_push [i] of a ) } {}
                = ordered F
                = cur -1
            }
        } {
            ? ( __sh_starts t a z `def assumed : List Nat := [` ) {
                : ( Vec i ) ks ( vec_new [i] )
                ? ( __sh_nat_list_parse t + a 27 z ks ) {
                    : i nk ( vec_len [i] ks )
                    : ~ i j 0
                    ~ < j nk {
                        : i k ( vec_at [i] ks j )
                        ? >= k ( vec_len [b] st ) { ^ @ FnVars { ( vec_new [i] ) ( vec_new [b] ) ( vec_new [i] ) } } {}
                        ( vec_put [b] st k T )
                        = j + j 1
                    }
                } {}
            } {}
            ? & >= cur 0 & >= - z a 2 ( __sh_line_is t - z 2 z ` }` ) {
                : i e - z 2
                : ~ i q e
                ~ & > q a ( __sh_is_digit ( slice_byte t - q 1 ) ) { = q - q 1 }
                : i v ( __sh_num t q e )
                ? & >= v 0 & >= - q a 11 ( __sh_line_is t - q 11 q `, nvars := ` ) { ( vec_put [i] nv cur v ) } {}
                = cur -1
            } {}
        }
        = a + z 1
    }
    ? ordered { ( vec_push [i] of n ) } {}
    ^ @ FnVars { nv st of }
}
