// marks.nu — the lent parameters a program's functions change in place
// (AGORA-1316, formal/A2/THRU_PARAM_DESIGN.md stage 5b).
//
// A parameter whose handle the function changes through (`vec_push` of a
// parameter) is an `inout` one in the term tolean.nu makes: the caller
// lends an owner. Some callers hold no owner to lend: jira_manager's
// `( json_arr_push arr s )` changes a part it looked up in a `Json`. Such a
// parameter is A2's `thru` one: lent, and changed through the borrow
// (`Fn.thru`, `Fn.thruPart`).
//
// Which are, is read off the finished term, each function its text (`{
// params := …, nvars := n }`), and not off the translation:
//
// - a variable is an owner, a borrow (a payload, a field, an element, the
//   result of a call whose result is not owned), or a parameter's own name;
// - a call that hands a borrow to an `inout` parameter marks it (today's
//   checker refuses every such call, so a program it accepts has no mark
//   and keeps its term);
// - a call that hands on a marked parameter marks the callee's.
//
// The marked functions are then written again (C.Elab's `markFn`, on the
// terms): the parameter is `.inp`, named in `thru` and `thruPart`, and a
// change through it is a change through a borrow.
//
// A call ends its writes by storing the parameter's handle back to its
// argument (AGORA-1528, `A2.backS`), which is a borrow then: an owner is
// lent first, in a binding of its own (`__mk_lend`, C.Elab's `lendS`).
//
// Nothing here is trusted: a mark says how the checker is to read the
// parameter, and a wrong one makes it refuse (`C.A2Call.thruCallB`).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`

// A function's header, as far as the marks ask.
: MkFn {
    // per parameter: an `inout` one the summary made (no `inout` of the
    // source, `.replace`), of a type that holds no view and no closure
    ( Vec b ) may
    // per parameter: lent
    ( Vec b ) inp
    b own
}

@ __mk_at ( Slice u ) t i k s w → b {
    : ( Slice u ) ws ( slice_of_str w )
    : i m ( slice_len [u] ws )
    ? > + k m ( slice_len [u] t ) { ^ F } {}
    : ~ i j 0
    ~ < j m {
        ? != ( slice_byte t + k j ) ( slice_byte ws j ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// The first place at or after `k` where `w` stands, or the text's length.
@ __mk_find ( Slice u ) t i k s w → i {
    : i n ( slice_len [u] t )
    : ~ i j k
    ~ & < j n ! ( __mk_at t j w ) { = j + j 1 }
    ^ j
}

// Past the term at `k`: a word, or a parenthesised or bracketed one.
@ __mk_skip ( Slice u ) t i k → i {
    : i n ( slice_len [u] t )
    : ~ i j k
    : ~ i d 0
    ~ < j n {
        : i c ( slice_byte t j )
        ? | == c 40 == c 91 { = d + d 1 } {
            ? | == c 41 == c 93 {
                ? == d 0 { ^ j } {}
                = d - d 1
                ? == d 0 { ^ + j 1 } {}
            } {
                ? & == d 0 | == c 32 == c 44 { ^ j } {}
            }
        }
        = j + j 1
    }
    ^ n
}

// The number at `k`, `k` left past it; -1 if none stands there.
@ __mk_num ( Slice u ) t inout i k → i {
    : i n ( slice_len [u] t )
    ~ & < k n == ( slice_byte t k ) 32 { = k + k 1 }
    : i a k
    : ~ i v 0
    ~ & < k n & >= ( slice_byte t k ) 48 <= ( slice_byte t k ) 57 {
        = v + * v 10 - ( slice_byte t k ) 48
        = k + k 1
    }
    ^ ? == k a -1 v
}

// Does the type written at `[a, z)` hold a view (A2's `Ty.holdsView`: a
// slice, or a closure of class `any` or `lent`; an `Arc`'s payload is
// behind its share), or, `clo`, a closure at all?
@ __mk_ty_holds ( Slice u ) t i a i z b clo → b {
    : ~ i k a
    ~ < k z {
        ? == ( slice_byte t k ) 40 {
            ? & ! clo ( __mk_at t k `(.arc ` ) { = k ( __mk_skip t k ) } {
                ? ( __mk_at t k `(.slice ` ) { ^ T } {}
                ? ( __mk_at t k `(.fn ` ) {
                    ? clo { ^ T } {}
                    : i e ( __mk_skip t k )
                    ? | ( __mk_at t - e 5 `.any)` ) ( __mk_at t - e 6 `.lent)` ) { ^ T } {}
                    = k e
                } { = k + k 1 }
            }
        } { = k + k 1 }
    }
    ^ F
}

// Does the type `t`, written out, hold a view?
@ cert_ty_holds_view ( Slice u ) t → b { ^ ( __mk_ty_holds t 0 ( slice_len [u] t ) F ) }

@ __mk_header ( Slice u ) t → MkFn {
    : ( Vec b ) may ( vec_new [b] )
    : ( Vec b ) inp ( vec_new [b] )
    : i n ( slice_len [u] t )
    : ~ i k + ( __mk_find t 0 `params := [` ) 11
    ~ & < k n == ( slice_byte t k ) 40 {
        : i e ( __mk_skip t k )
        : i mode + k 1
        : i me ( __mk_skip t mode )
        : i ty + me 2
        : b chg & ( __mk_at t mode `(.inout ` ) ! ( __mk_at t mode `(.inout .replace)` )
        ( vec_push [b] may & & chg ! ( __mk_ty_holds t ty - e 1 F ) ! ( __mk_ty_holds t ty - e 1 T ) )
        ( vec_push [b] inp ( __mk_at t mode `.inp` ) )
        = k e
        ? ( __mk_at t k `, ` ) { = k + k 2 } {}
    }
    : i ro ( __mk_find t k `resOwn := ` )
    ^ @ MkFn { may inp ( __mk_at t + ro 10 `true` ) }
}

// What a variable is, in a function's body: an owner (or no value a call
// is asked about), a borrow, or, from 0, the parameter it names.
@ __mk_own → i { ^ -2 }

@ __mk_bor → i { ^ -1 }

// (By its number, only where it is no owner: a number may be far past the
// function's others, and costs no more for it.)
@ __mk_cls ( HashMap i i ) cls i x → i {
    ^ ?? ( map_get [i i] cls x \ i k → i { ^ k } \ i a i b → b { ^ == a b } ) { T c → c F _ → ( __mk_own ) }
}

@ __mk_set ( HashMap i i ) cls i x i c → v {
    ? & == c ( __mk_own ) == ( __mk_cls cls x ) c { ^ } {}
    : ?i _old ( map_set [i i] cls x c \ i k → i { ^ k } \ i a i b → b { ^ == a b } )
}

// The class of what `(.letv x RHS …)` binds, its right-hand side at `k`.
@ __mk_rhs ( Slice u ) t i k ( HashMap i i ) cls → i {
    ? ( __mk_at t k `(.var ` ) {
        : ~ i q + k 6
        ^ ( __mk_cls cls ( __mk_num t q ) )
    } {}
    ? | | ( __mk_at t k `(.getl ` ) ( __mk_at t k `(.getr ` ) ( __mk_at t k `(.fst ` ) { ^ ( __mk_bor ) } {}
    ? | | ( __mk_at t k `(.snd ` ) ( __mk_at t k `(.at ` ) ( __mk_at t k `(.sat ` ) { ^ ( __mk_bor ) } {}
    ? | ( __mk_at t k `(.borrow ` ) ( __mk_at t k `(.field ` ) { ^ ( __mk_bor ) } {}
    ^ ( __mk_own )
}

// The calls of function `f`'s text `t` that hand a borrow or a parameter
// of `f` to a parameter that may be marked: a mark at once (`marks`), or an
// edge `from`, `to` between two parameters (each numbered from its
// function's `base`).
@ __mk_calls ( Slice u ) t i f ( Vec MkFn ) hs ( Vec i ) base ( Vec b ) marks ( Vec i ) edges → v {
    : ( HashMap i i ) cls ( map_new [i i] )
    : MkFn h ( vec_at [MkFn] hs f )
    : i np ( vec_len [b] . h may )
    : ~ i p 0
    ~ < p np {
        ( __mk_set cls p ? ( vec_at [b] . h may p ) p ? ( vec_at [b] . h inp p ) ( __mk_bor ) ( __mk_own ) )
        = p + p 1
    }
    : i n ( slice_len [u] t )
    : ~ i k ( __mk_find t 0 `body := ` )
    ~ < k n {
        ? == ( slice_byte t k ) 40 {
            ? ( __mk_at t k `(.letv ` ) {
                : ~ i q + k 7
                : i x ( __mk_num t q )
                ( __mk_set cls x ( __mk_rhs t + q 1 cls ) )
            } {}
            ? ( __mk_at t k `(.letcall ` ) {
                : ~ i q + k 10
                : i x ( __mk_num t q )
                : i g ( __mk_num t q )
                ? & & >= g 0 < g ( vec_len [MkFn] hs ) ( __mk_at t q ` [` ) {
                    : MkFn gh ( vec_at [MkFn] hs g )
                    = q + q 2
                    : ~ i a 0
                    : ~ i y ( __mk_num t q )
                    ~ >= y 0 {
                        ? & < a ( vec_len [b] . gh may ) ( vec_at [b] . gh may a ) {
                            : i c ( __mk_cls cls y )
                            : i to + ( vec_at [i] base g ) a
                            ? == c ( __mk_bor ) { ( vec_put [b] marks to T ) } {}
                            ? >= c 0 {
                                ( vec_push [i] edges + ( vec_at [i] base f ) c )
                                ( vec_push [i] edges to )
                            } {}
                        } {}
                        = a + a 1
                        ? ( __mk_at t q `, ` ) { = q + q 2 = y ( __mk_num t q ) } { = y -1 }
                    }
                    ( __mk_set cls x ? . gh own ( __mk_own ) ( __mk_bor ) )
                } {}
            } {}
        } {}
        = k + k 1
    }
}

@ __mk_list ( Vec i ) ps → String {
    : String o ( string_from `[` )
    : ~ i j 0
    ~ < j ( vec_len [i] ps ) {
        ? > j 0 { ( string_push_str o `, ` ) } {}
        ( string_push_int o ( vec_at [i] ps j ) )
        = j + j 1
    }
    ( string_push_str o `]` )
    ^ o
}

@ __mk_has ( Vec i ) ps i p → b {
    : ~ i j 0
    ~ < j ( vec_len [i] ps ) {
        ? == ( vec_at [i] ps j ) p { ^ T } {}
        = j + j 1
    }
    ^ F
}

// What a stub's record says of the function it stands for, off its term's
// text `t`: its parameters, its result and what that lends, what its
// `inout` parameters are left holding and which it changes through a
// borrow, where there are any. (The assumption's ledger row, which `verify`
// reads off Program.lean again.)
@ cert_stub_sig ( Slice u ) t → String {
    : i n ( slice_len [u] t )
    : i a ( __mk_find t 0 `params := ` )
    : i z ( __mk_find t a `, rholds := ` )
    : String o ( string_new )
    ? >= z n { ^ o } {}
    ( string_push_window o t a - z a )
    : i oh + ( __mk_find t z `outHolds := ` ) 12
    ? & < oh n ! ( __mk_at t oh `[]` ) {
        ( string_push_str o `, outHolds := ` )
        ( string_push_window o t oh - ( __mk_skip t oh ) oh )
    } {}
    : i th ( __mk_find t z `, thru := ` )
    ? < th n { ( string_push_window o t th - ( __mk_skip t + th 10 ) th ) } {}
    ^ o
}

// The function `t`, its parameters `ps` marked, or none (C.Elab's `markFn`).
@ __mk_write ( Slice u ) t ( Vec i ) ps → String {
    : i n ( slice_len [u] t )
    : String o ( string_with_cap + n 64 )
    // the parameters
    : ~ i k + ( __mk_find t 0 `params := [` ) 11
    ( string_push_window o t 0 k )
    : ~ i p 0
    ~ & < k n == ( slice_byte t k ) 40 {
        : i e ( __mk_skip t k )
        ? ( __mk_has ps p ) {
            : i me ( __mk_skip t + k 1 )
            ( string_push_str o `(.inp` )
            ( string_push_window o t me - e me )
        } { ( string_push_window o t k - e k ) }
        = k e
        ? ( __mk_at t k `, ` ) { ( string_push_str o `, ` ) = k + k 2 } {}
        = p + p 1
    }
    : i bd ( __mk_find t k `body := ` )
    ( string_push_window o t k - bd k )
    = k bd
    ? == 0 ( vec_len [i] ps ) {
        ( string_push_window o t k - n k )
        ^ o
    } {}
    : String l ( __mk_list ps )
    ( string_push_str o `thru := ` )
    ( string_push_str o ( string_data l ) )
    ( string_push_str o `, thruPart := ` )
    ( string_push_str o ( string_data l ) )
    ( string_push_str o `, ` )
    // the body: a change through a marked parameter is one through a
    // borrow, in one step. A stub's body, its statements left out, says so
    // of the first (`(.seq S .panic)`, `S` its calls)
    : i se ( __mk_skip t + k 14 )
    : b stub & ( __mk_at t k `body := (.seq ` ) ( __mk_at t se ` .panic)` )
    ? & stub >= ( __mk_find t k `(.edit true ` ) n {
        : b none ( __mk_at t + k 14 `.skip ` )
        ( string_push_str o ? none `body := (.seq ` `body := (.seq (.seq ` )
        ? ! none { ( string_push_window o t + k 14 - se + k 14 ) ( string_push_str o ` ` ) } {}
        ( string_push_str o `(.edit true ` )
        ( string_push_int o ( vec_at [i] ps 0 ) )
        ( string_push_str o ? none ` (.trunc (.lit 0)))` ` (.trunc (.lit 0))))` )
        ( string_push_window o t se - n se )
        ^ o
    } {}
    ~ < k n {
        : ~ b done F
        ? == ( slice_byte t k ) 40 {
            ? ( __mk_at t k `(.letv ` ) {
                // `(.letv b (.borrow p) (.edit _ b OP))`
                : ~ i q + k 7
                : i b1 ( __mk_num t q )
                ? ( __mk_at t q ` (.borrow ` ) {
                    = q + q 10
                    : i y ( __mk_num t q )
                    ? & ( __mk_has ps y ) ( __mk_at t q `) (.edit ` ) {
                        = q ( __mk_skip t + q 9 )
                        : i b2 ( __mk_num t q )
                        ? == b1 b2 {
                            : i op + q 1
                            : i oe ( __mk_skip t op )
                            ( string_push_str o `(.edit true ` )
                            ( string_push_int o y )
                            ( string_push_str o ` ` )
                            ( string_push_window o t op - oe op )
                            ( string_push_str o `)` )
                            = k + oe 2
                            = done T
                        } {}
                    } {}
                } {}
            } {
                // `(.push p y)`, the change of an owner; an edit's own
                // operation `(.push y)` has the one operand
                ? ( __mk_at t k `(.push ` ) {
                    : ~ i q + k 7
                    : i y ( __mk_num t q )
                    : i v ( __mk_num t q )
                    ? & >= v 0 ( __mk_has ps y ) {
                        ( string_push_str o `(.edit true ` )
                        ( string_push_int o y )
                        ( string_push_str o ` (.push ` )
                        ( string_push_int o v )
                        ( string_push_str o `))` )
                        = k + q 1
                        = done T
                    } {}
                } {}
            }
        } {}
        ? ! done {
            ( string_push_char o ( slice_byte t k ) )
            = k + k 1
        } {}
    }
    ^ o
}

// The function `t` with every owner it hands to a marked parameter lent for
// the call, `(.letv b (.borrow a) (.letcall …))`, `b` a new variable; or no
// text, where it hands none (C.Elab's `lendFn`).
@ __mk_lend ( Slice u ) t ( Vec MkFn ) hs ( Vec i ) base ( Vec b ) marks → ?String {
    : ( HashMap i i ) cls ( map_new [i i] )
    : MkFn h ( __mk_header t )
    : i np ( vec_len [b] . h inp )
    : ~ i p 0
    ~ < p np {
        ( __mk_set cls p ? ( vec_at [b] . h inp p ) ( __mk_bor ) ( __mk_own ) )
        = p + p 1
    }
    : i n ( slice_len [u] t )
    : i nvw ( __mk_find t 0 `, nvars := ` )
    : ~ i nvq + nvw 11
    : i nv0 ( __mk_num t nvq )
    : ~ i nv nv0
    : String o ( string_with_cap + n 64 )
    // where each call with lent arguments ends, and how many it has
    : ( Vec i ) ends ( vec_new [i] )
    : ~ i k ( __mk_find t 0 `body := ` )
    ( string_push_window o t 0 k )
    ~ < k n {
        ~ & > ( vec_len [i] ends ) 0 == ( vec_at [i] ends - ( vec_len [i] ends ) 1 ) k {
            ( vec_truncate [i] ends - ( vec_len [i] ends ) 1 )
            ( string_push_char o 41 )
        }
        : ~ b done F
        ? == ( slice_byte t k ) 40 {
            ? ( __mk_at t k `(.letv ` ) {
                : ~ i q + k 7
                : i x ( __mk_num t q )
                ( __mk_set cls x ( __mk_rhs t + q 1 cls ) )
            } {}
            ? ( __mk_at t k `(.letcall ` ) {
                : ~ i q + k 10
                : i x ( __mk_num t q )
                : i g ( __mk_num t q )
                ? & & >= g 0 < g ( vec_len [MkFn] hs ) ( __mk_at t q ` [` ) {
                    : MkFn gh ( vec_at [MkFn] hs g )
                    : i call q
                    : String as ( string_new )
                    : i nv1 nv
                    : i ng ( vec_len [b] . gh may )
                    = q + q 2
                    : ~ i a 0
                    : ~ i y ( __mk_num t q )
                    ~ >= y 0 {
                        ? > a 0 { ( string_push_str as `, ` ) } {}
                        ? & & < a ng ( vec_at [b] marks + ( vec_at [i] base g ) a ) != ( __mk_cls cls y ) ( __mk_bor ) {
                            ( string_push_str o `(.letv ` )
                            ( string_push_int o nv )
                            ( string_push_str o ` (.borrow ` )
                            ( string_push_int o y )
                            ( string_push_str o `) ` )
                            ( string_push_int as nv )
                            = nv + nv 1
                        } { ( string_push_int as y ) }
                        = a + a 1
                        ? ( __mk_at t q `, ` ) { = q + q 2 = y ( __mk_num t q ) } { = y -1 }
                    }
                    ? > nv nv1 {
                        : i e ( __mk_skip t k )
                        : ~ i j nv1
                        ~ < j nv { ( vec_push [i] ends e ) = j + j 1 }
                        ( string_push_window o t k - call k )
                        ( string_push_str o ` [` )
                        ( string_push_str o ( string_data as ) )
                        = k q
                        = done T
                    } {}
                    ( __mk_set cls x ? . gh own ( __mk_own ) ( __mk_bor ) )
                } {}
            } {}
        } {}
        ? ! done {
            ? & > nv nv0 == k nvw {
                ( string_push_str o `, nvars := ` )
                ( string_push_int o nv )
                = k nvq
            } {
                ( string_push_char o ( slice_byte t k ) )
                = k + k 1
            }
        } {}
    }
    ? == nv nv0 { ^ @ ?String { F } } {}
    ^ @ ?String { T o }
}

// (AGORA-2103) The function `t`, its parameter `j` taken `inout .drop` where
// it is taken `inout .dropIn`.
@ cert_raise_param ( Slice u ) t i j → String {
    : i n ( slice_len [u] t )
    : String o ( string_with_cap n )
    : ~ i k + ( __mk_find t 0 `params := [` ) 11
    : ~ i p 0
    ~ & < p j & < k n == ( slice_byte t k ) 40 {
        = k ( __mk_skip t k )
        ? ( __mk_at t k `, ` ) { = k + k 2 } {}
        = p + p 1
    }
    ? ( __mk_at t k `((.inout .dropIn), ` ) {
        ( string_push_window o t 0 + k 14 )
        ( string_push_window o t + k 16 - n + k 16 )
    } { ( string_push_window o t 0 n ) }
    ^ o
}

// Does a function's text name a `thru` parameter?
@ cert_marked s text → b { ^ >= ( nurl_str_find text `, thru := [` ) 0 }

// The program's functions `fns`, each its term's text, written again with
// the parameters they change through a borrow marked. Without one, `fns`
// is left as it is.
@ cert_mark_params ( Vec String ) fns → v {
    : i nf ( vec_len [String] fns )
    : ( Vec MkFn ) hs ( vec_new [MkFn] )
    : ( Vec i ) base ( vec_new [i] )
    : ( Vec b ) marks ( vec_new [b] )
    : ~ i f 0
    ~ < f nf {
        : MkFn h ( __mk_header ( string_bytes ( vec_at [String] fns f ) ) )
        ( vec_push [i] base ( vec_len [b] marks ) )
        : ~ i p 0
        ~ < p ( vec_len [b] . h may ) { ( vec_push [b] marks F ) = p + p 1 }
        ( vec_push [MkFn] hs h )
        = f + f 1
    }
    : ( Vec i ) edges ( vec_new [i] )
    = f 0
    ~ < f nf {
        ( __mk_calls ( string_bytes ( vec_at [String] fns f ) ) f hs base marks edges )
        = f + f 1
    }
    // closed over the parameters handed on
    : ~ b any F
    : ~ i j 0
    ~ < j ( vec_len [b] marks ) { ? ( vec_at [b] marks j ) { = any T } {} = j + j 1 }
    ? ! any { ^ } {}
    : ~ b grew T
    ~ grew {
        = grew F
        = j 0
        ~ < j ( vec_len [i] edges ) {
            : i to ( vec_at [i] edges + j 1 )
            ? & ( vec_at [b] marks ( vec_at [i] edges j ) ) ! ( vec_at [b] marks to ) {
                ( vec_put [b] marks to T )
                = grew T
            } {}
            = j + j 2
        }
    }
    = f 0
    ~ < f nf {
        : ( Vec i ) ps ( vec_new [i] )
        : i b0 ( vec_at [i] base f )
        : ~ i p 0
        ~ < p ( vec_len [b] . ( vec_at [MkFn] hs f ) may ) {
            ? ( vec_at [b] marks + b0 p ) { ( vec_push [i] ps p ) } {}
            = p + p 1
        }
        : String w ( __mk_write ( string_bytes ( vec_at [String] fns f ) ) ps )
        ?? ( __mk_lend ( string_bytes w ) hs base marks ) {
            T l → { ( vec_set [String] fns f l ) }
            F → { ( vec_set [String] fns f w ) }
        }
        = f + f 1
    }
    ( __mk_raise fns )
}

// (AGORA-2101) What raising asks of a function's header: which parameters may
// have more changed than an element's inside (`thru`, or `inout .drop`),
// which are `inout .dropIn`, and the parameters its result borrows from.
: MkUp {
    ( Vec b ) up
    ( Vec b ) din
    ( Vec i ) lends
}

// The numbers of the list written at `k` (`[0, 2]`, or of pairs the first of
// each, `[(0, .view), (2, .self)]`).
@ __mk_nums ( Slice u ) t i k → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i z ( __mk_skip t k )
    : ~ i q + k 1
    ~ < q - z 1 {
        : b pair == ( slice_byte t q ) 40
        : i e ( __mk_skip t q )
        ? pair { = q + q 1 } {}
        : i v ( __mk_num t q )
        ? & >= v 0 ! ( __mk_has out v ) { ( vec_push [i] out v ) } {}
        = q e
        ~ & < q z | == ( slice_byte t q ) 44 == ( slice_byte t q ) 32 { = q + q 1 }
    }
    ^ out
}

@ __mk_up ( Slice u ) t → MkUp {
    : ( Vec b ) up ( vec_new [b] )
    : ( Vec b ) din ( vec_new [b] )
    : i n ( slice_len [u] t )
    : i bd ( __mk_find t 0 `body := ` )
    : i th ( __mk_find t 0 `thru := ` )
    : ( Vec i ) thru ? < th bd ( __mk_nums t + th 8 ) ( vec_new [i] )
    : ~ i k + ( __mk_find t 0 `params := [` ) 11
    : ~ i p 0
    ~ & < k n == ( slice_byte t k ) 40 {
        ( vec_push [b] up | ( __mk_has thru p ) ( __mk_at t + k 1 `(.inout .drop)` ) )
        ( vec_push [b] din ( __mk_at t + k 1 `(.inout .dropIn)` ) )
        = k ( __mk_skip t k )
        ? ( __mk_at t k `, ` ) { = k + k 2 } {}
        = p + p 1
    }
    : i ro ( __mk_find t k `resOwn := ` )
    : ( Vec i ) lends ? ( __mk_at t + ro 10 `true` ) ( vec_new [i] ) ( __mk_nums t + ( __mk_find t ro `lends := ` ) 9 )
    ^ @ MkUp { up din lends }
}

// The parameters (`np` of them) a variable reaches through borrows, by its
// number.
@ __mk_reach ( HashMap i ( Vec i ) ) B i x → ( Vec i ) {
    ^ ?? ( map_get [i ( Vec i )] B x \ i k → i { ^ k } \ i a i b → b { ^ == a b } ) { T c → ( vec_clone [i] c ) F _ → ( vec_new [i] ) }
}

@ __mk_reaches ( HashMap i ( Vec i ) ) B i x ( Vec i ) r → v {
    : ?( Vec i ) _old ( map_set [i ( Vec i )] B x r \ i k → i { ^ k } \ i a i b → b { ^ == a b } )
}

// Which parameters of the function `t` its body hands on to one that may
// change more than an element's inside, whole or a part of them (C.Elab's
// `handsUp`)?
@ __mk_hands ( Slice u ) t i np ( Vec MkUp ) us → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( HashMap i ( Vec i ) ) B ( map_new [i ( Vec i )] )
    : ~ i p 0
    ~ < p np {
        : ( Vec i ) me ( vec_new [i] )
        ( vec_push [i] me p )
        ( __mk_reaches B p me )
        = p + p 1
    }
    : i n ( slice_len [u] t )
    : ~ i k ( __mk_find t 0 `body := ` )
    ~ < k n {
        ? == ( slice_byte t k ) 40 {
            ? | ( __mk_at t k `(.letv ` ) ( __mk_at t k `(.letd ` ) {
                : ~ i q + k 7
                : i x ( __mk_num t q )
                : ~ ( Vec i ) r ( vec_new [i] )
                ? ( __mk_at t k `(.letv ` ) {
                    : i a + q 1
                    : ~ i y 0
                    ? | | ( __mk_at t a `(.var ` ) ( __mk_at t a `(.fst ` ) ( __mk_at t a `(.snd ` ) { = y + a 6 } {}
                    ? | ( __mk_at t a `(.getl ` ) ( __mk_at t a `(.getr ` ) { = y + a 7 } {}
                    ? ( __mk_at t a `(.at ` ) { = y + a 5 } {}
                    ? ( __mk_at t a `(.sat ` ) { = y + a 6 } {}
                    ? ( __mk_at t a `(.borrow ` ) { = y + a 9 } {}
                    // (AGORA-2256: `(.field [true, false] 3)`, the variable after the path)
                    ? ( __mk_at t a `(.field ` ) { = y + 2 ( __mk_find t a `] ` ) } {}
                    ? > y 0 { = r ( __mk_reach B ( __mk_num t y ) ) } {}
                } {}
                ( __mk_reaches B x r )
            } {}
            ? ( __mk_at t k `(.letcall ` ) {
                : ~ i q + k 10
                : i x ( __mk_num t q )
                : i g ( __mk_num t q )
                : ( Vec i ) r ( vec_new [i] )
                ? & & >= g 0 < g ( vec_len [MkUp] us ) ( __mk_at t q ` [` ) {
                    : MkUp gu ( vec_at [MkUp] us g )
                    = q + q 2
                    : ~ i a 0
                    : ~ i y ( __mk_num t q )
                    ~ >= y 0 {
                        : ( Vec i ) ys ( __mk_reach B y )
                        : b hit & < a ( vec_len [b] . gu up ) ( vec_at [b] . gu up a )
                        : b len ( __mk_has . gu lends a )
                        : ~ i j 0
                        ~ < j ( vec_len [i] ys ) {
                            : i v ( vec_at [i] ys j )
                            ? & hit ! ( __mk_has out v ) { ( vec_push [i] out v ) } {}
                            ? & len ! ( __mk_has r v ) { ( vec_push [i] r v ) } {}
                            = j + j 1
                        }
                        = a + a 1
                        ? ( __mk_at t q `, ` ) { = q + q 2 = y ( __mk_num t q ) } { = y -1 }
                    }
                } {}
                ( __mk_reaches B x r )
            } {}
        } {}
        = k + k 1
    }
    ^ out
}

// (AGORA-2101) The program's functions, each parameter taken `inout .dropIn`
// that a function hands on to one that may change more, whole or a part of
// it, taken `inout .drop`: the checker asks that much of it at the call. Not
// a closure's code, whose modes are its interface's. Round by round until
// one raises none. (C.Elab's raiseFix.)
@ __mk_raise ( Vec String ) fns → v {
    : i nf ( vec_len [String] fns )
    : ( Vec i ) pk ( vec_new [i] )
    : ~ b din F
    : ~ i f 0
    ~ < f nf {
        ? ( string_contains ( vec_at [String] fns f ) `((.inout .dropIn), ` ) { = din T } {}
        = f + f 1
    }
    ? ! din { ^ } {}
    = f 0
    ~ < f nf {
        : ( Slice u ) t ( string_bytes ( vec_at [String] fns f ) )
        : i n ( slice_len [u] t )
        : ~ i k ( __mk_find t 0 `(.pack [` )
        ~ < k n {
            : ( Vec i ) cs ( __mk_nums t + k 7 )
            : ~ i j 0
            ~ < j ( vec_len [i] cs ) { ( vec_push [i] pk ( vec_at [i] cs j ) ) = j + j 1 }
            = k ( __mk_find t + k 7 `(.pack [` )
        }
        = f + f 1
    }
    : ~ b more T
    ~ more {
        = more F
        : ( Vec MkUp ) us ( vec_new [MkUp] )
        = f 0
        ~ < f nf { ( vec_push [MkUp] us ( __mk_up ( string_bytes ( vec_at [String] fns f ) ) ) ) = f + f 1 }
        = f 0
        ~ < f nf {
            : MkUp u ( vec_at [MkUp] us f )
            : i np ( vec_len [b] . u din )
            : ~ b any F
            : ~ i p 0
            ~ < p np { ? ( vec_at [b] . u din p ) { = any T } {} = p + p 1 }
            ? & any ! ( __mk_has pk f ) {
                : ( Vec i ) hs ( __mk_hands ( string_bytes ( vec_at [String] fns f ) ) np us )
                = p 0
                ~ < p np {
                    ? & ( vec_at [b] . u din p ) ( __mk_has hs p ) {
                        ( vec_set [String] fns f ( cert_raise_param ( string_bytes ( vec_at [String] fns f ) ) p ) )
                        = more T
                    } {}
                    = p + p 1
                }
            } {}
            = f + f 1
        }
    }
}
