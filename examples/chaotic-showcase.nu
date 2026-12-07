// ============================================================
// chaotic-showcase.nu — an ADVERSARIAL grammar stress test.
//
// Purpose (pre-1.0 grammar lock): the existing example/stdlib corpus is
// broad but structurally narrow — systems/byte-codec code, cellular
// automata, emulators, agents. None of it pushes three corners of the
// language at once. This single file deliberately combines all three to
// see whether Grammar v2.2 is genuinely complete or whether something
// needs to change before the v1.0 lock:
//
//   (A) FLOAT / VECTOR prefix-arithmetic DENSITY — deeply nested
//       prefix `+ * - / .` over a Vec3 type. This is the worst case for
//       fixed prefix arity with no closing token (the open A3 question).
//   (B) DEEP RECURSIVE ADT + multi-payload PATTERN MATCHING — a symbolic
//       expression tree (`Expr`) with `( Box Expr )` children,
//       differentiated and simplified by recursive `??` match.
//   (C) HIGHER-ORDER PARSER COMBINATORS — a parser is a closure
//       `(@ ?( Box Expr ) s ( Box PState ))`; `p_chainl` RETURNS a closure that CAPTURES
//       two other closures + a scalar. Closures-capturing-closures is the
//       hardest case for type-dependent capture + escape analysis.
//
// The pipeline: parse a formula string into an Expr tree (C), symbolically
// differentiate + simplify it (B), then evaluate both over Vec3 math (A).
//
// NO RAW POINTERS, EVEN HERE: every tree node is a `Box` its parent owns,
// so each tree is released with its root, and the parser state is a `Box`
// main holds — nothing is freed by hand.
// ============================================================

$ `stdlib/core/string.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/float.nu`

// ── Axis A: Vec3 + dense prefix float arithmetic ────────────────────

: Vec3 { f x f y f z }

@ v3 f x f y f z → Vec3 { ^ @ Vec3 { x y z } }

@ v3_add Vec3 a Vec3 b → Vec3 {
    ^ @ Vec3 { + . a x . b x + . a y . b y + . a z . b z }
}

@ v3_scale Vec3 a f s → Vec3 {
    ^ @ Vec3 { * . a x s * . a y s * . a z s }
}

@ v3_dot Vec3 a Vec3 b → f {
    // + (+ (ax*bx) (ay*by)) (az*bz) — fully nested, no grouping tokens.
    ^ + + * . a x . b x * . a y . b y * . a z . b z
}

@ v3_cross Vec3 a Vec3 b → Vec3 {
    ^ @ Vec3 {
        - * . a y . b z * . a z . b y
        - * . a z . b x * . a x . b z
        - * . a x . b y * . a y . b x
    }
}

@ v3_len Vec3 a → f { ^ ( float_sqrt ( v3_dot a a ) ) }

@ v3_norm Vec3 a → Vec3 { : f l ( v3_len a ) ^ ( v3_scale a / 1.0 l ) }

// ── Axis B: a recursive symbolic-expression ADT ─────────────────────
//
// Children are `( Box Expr )`: each node owns its subtrees, so a tree is
// released with its root. Where a derivative reuses a subtree of the
// original, it takes a copy of its own (box_clone): a Box has one owner.

: | Expr {
    Num f
    Var
    Add ( Box Expr ) ( Box Expr )
    Mul ( Box Expr ) ( Box Expr )
    Neg ( Box Expr )
    Sin ( Box Expr )
    Cos ( Box Expr )
}

@ ebox Expr e → ( Box Expr ) { ^ ( box_new [Expr] e ) }

@ e_num f x → ( Box Expr ) { ^ ( ebox @ Expr { Num x } ) }

@ e_var → ( Box Expr ) { ^ ( ebox @ Expr { Var } ) }

@ e_add ( Box Expr ) a ( Box Expr ) b → ( Box Expr ) { ^ ( ebox @ Expr { Add a b } ) }

@ e_mul ( Box Expr ) a ( Box Expr ) b → ( Box Expr ) { ^ ( ebox @ Expr { Mul a b } ) }

@ e_neg ( Box Expr ) a → ( Box Expr ) { ^ ( ebox @ Expr { Neg a } ) }

@ e_sin ( Box Expr ) a → ( Box Expr ) { ^ ( ebox @ Expr { Sin a } ) }

@ e_cos ( Box Expr ) a → ( Box Expr ) { ^ ( ebox @ Expr { Cos a } ) }

// A copy of the subtree `a`, owned by the caller.
@ e_copy ( Box Expr ) a → ( Box Expr ) { ^ ( box_clone [Expr] a ) }

// Evaluate the tree at x = xv. Recursive match with 2-payload binding.
@ e_eval ( Box Expr ) p f xv → f {
    ?? ( box_get [Expr] p ) {
        Num c → c
        Var → xv
        Add a b → + ( e_eval a xv ) ( e_eval b xv )
        Mul a b → * ( e_eval a xv ) ( e_eval b xv )
        Neg a → - 0.0 ( e_eval a xv )
        Sin a → ( float_sin ( e_eval a xv ) )
        Cos a → ( float_cos ( e_eval a xv ) )
    }
}

// Symbolic differentiation d/dx — the autodiff core. Each arm rebuilds a
// fresh subtree from the recursive results.
@ e_diff ( Box Expr ) p → ( Box Expr ) {
    ?? ( box_get [Expr] p ) {
        Num c → ( e_num 0.0 )
        Var → ( e_num 1.0 )
        Add a b → ( e_add ( e_diff a ) ( e_diff b ) )
        Mul a b → ( e_add ( e_mul ( e_diff a ) ( e_copy b ) ) ( e_mul ( e_copy a ) ( e_diff b ) ) )
        Neg a → ( e_neg ( e_diff a ) )
        Sin a → ( e_mul ( e_cos ( e_copy a ) ) ( e_diff a ) )
        Cos a → ( e_neg ( e_mul ( e_sin ( e_copy a ) ) ( e_diff a ) ) )
    }
}

// Constant-folding + identity simplification. Nested `??` inside arms —
// pattern-matching depth stress.
@ e_simplify ( Box Expr ) p → ( Box Expr ) {
    ?? ( box_get [Expr] p ) {
        Add a b → {
            : ( Box Expr ) sa ( e_simplify a )
            : ( Box Expr ) sb ( e_simplify b )
            ?? ( box_get [Expr] sa ) {
                Num x → ?? ( box_get [Expr] sb ) {
                    Num y → ( e_num + x y )
                    _ → ( e_add sa sb )
                }
                _ → ( e_add sa sb )
            }
        }
        Mul a b → {
            : ( Box Expr ) sa ( e_simplify a )
            : ( Box Expr ) sb ( e_simplify b )
            ?? ( box_get [Expr] sa ) {
                Num x → ?? ( box_get [Expr] sb ) {
                    Num y → ( e_num * x y )
                    _ → ( e_mul sa sb )
                }
                _ → ( e_mul sa sb )
            }
        }
        _ → ( e_copy p )
    }
}

// ── Axis C: parser combinators (closures returning closures) ────────

// The parser's cursor lives in a Box: every copy of the handle — the one
// main holds, the ones the combinator closures are handed — is the same
// slot, so the position a sub-parser advances is the one its caller sees.
// The text it walks travels beside it, read-only.
: PState { i len i pos }

@ ps_new s input → ( Box PState ) {
    ^ ( box_new [PState] @ PState { ( nurl_str_len input ) 0 } )
}

// The character under the cursor, or -1 at the end of the input.
@ p_cur s src ( Box PState ) ps → i {
    : PState st ( box_get [PState] ps )
    ? >= . st pos . st len { ^ - 0 1 } {}
    ^ ( nurl_str_get src . st pos )
}

@ p_peek s src ( Box PState ) ps i ch → b { ^ == ( p_cur src ps ) ch }

@ p_advance ( Box PState ) ps → v {
    : PState st ( box_get [PState] ps )
    ( box_set [PState] ps @ PState { . st len + . st pos 1 } )
}

@ p_skip_ws s src ( Box PState ) ps → v { ~ ( p_peek src ps 32 ) { ( p_advance ps ) } }

@ p_digit s src ( Box PState ) ps → b {
    : i c ( p_cur src ps )
    ^ & >= c 48 <= c 57
}

@ p_number s src ( Box PState ) ps → ?( Box Expr ) {
    : ~ f val 0.0
    : ~ i any 0
    ~ ( p_digit src ps ) {
        : i d - ( p_cur src ps ) 48
        = val + * val 10.0 # f d
        ( p_advance ps )
        = any 1
    }
    ? == any 0 { ^ @ ?( Box Expr ) { F } } {}
    ? ( p_peek src ps 46 ) {
        ( p_advance ps )
        : ~ f scale 0.1
        ~ ( p_digit src ps ) {
            : i d - ( p_cur src ps ) 48
            = val + val * scale # f d
            = scale * scale 0.1
            ( p_advance ps )
        }
    } {}
    ^ @ ?( Box Expr ) { T ( e_num val ) }
}

// atom := 'x' | number | '(' expr ')' | '-' atom | 's' atom | 'c' atom
@ p_atom s src ( Box PState ) ps → ?( Box Expr ) {
    ( p_skip_ws src ps )
    ? ( p_peek src ps 120 ) { ( p_advance ps ) ^ @ ?( Box Expr ) { T ( e_var ) } } {}
    ? ( p_peek src ps 40 ) {
        ( p_advance ps )
        : ?( Box Expr ) inner ( p_expr src ps )
        ( p_skip_ws src ps )
        ? ( p_peek src ps 41 ) { ( p_advance ps ) } {}
        ^ inner
    } {}
    ? ( p_peek src ps 45 ) {
        ( p_advance ps )
        : ?( Box Expr ) a ( p_atom src ps )
        ^ ?? a { T e → @ ?( Box Expr ) { T ( e_neg e ) } F → @ ?( Box Expr ) { F } }
    } {}
    ? ( p_peek src ps 115 ) {
        ( p_advance ps )
        : ?( Box Expr ) a ( p_atom src ps )
        ^ ?? a { T e → @ ?( Box Expr ) { T ( e_sin e ) } F → @ ?( Box Expr ) { F } }
    } {}
    ? ( p_peek src ps 99 ) {
        ( p_advance ps )
        : ?( Box Expr ) a ( p_atom src ps )
        ^ ?? a { T e → @ ?( Box Expr ) { T ( e_cos e ) } F → @ ?( Box Expr ) { F } }
    } {}
    ^ ( p_number src ps )
}

// The combinator: left-associative chain of `sub` separated by `opch`,
// folded with `build`. RETURNS a closure that CAPTURES sub, opch, build.
@ p_chainl ( @ ?( Box Expr ) s ( Box PState ) ) sub i opch ( @ ( Box Expr ) ( Box Expr ) ( Box Expr ) ) build → ( @ ?( Box Expr ) s ( Box PState ) ) {
    ^ \ s src ( Box PState ) ps → ?( Box Expr ) {
        : ?( Box Expr ) first ( sub src ps )
        ?? first {
            F → @ ?( Box Expr ) { F }
            T lhs → {
                : ~ ( Box Expr ) acc lhs
                ( p_skip_ws src ps )
                ~ ( p_peek src ps opch ) {
                    ( p_advance ps )
                    : ?( Box Expr ) r ( sub src ps )
                    ?? r { T rhs → { = acc ( build acc rhs ) } F → {} }
                    ( p_skip_ws src ps )
                }
                @ ?( Box Expr ) { T acc }
            }
        }
    }
}

// term := atom (('*') atom)*   — built via the combinator.
@ p_term s src ( Box PState ) ps → ?( Box Expr ) {
    : ( @ ?( Box Expr ) s ( Box PState ) ) mulp ( p_chainl
    \ s src ( Box PState ) ps → ?( Box Expr ) { ( p_atom src ps ) }
    42
    \ ( Box Expr ) a ( Box Expr ) b → ( Box Expr ) { ( e_mul a b ) } )
    ^ ( mulp src ps )
}

// expr := term (('+') term)*   — also via the combinator.
@ p_expr s src ( Box PState ) ps → ?( Box Expr ) {
    : ( @ ?( Box Expr ) s ( Box PState ) ) addp ( p_chainl
    \ s src ( Box PState ) ps → ?( Box Expr ) { ( p_term src ps ) }
    43
    \ ( Box Expr ) a ( Box Expr ) b → ( Box Expr ) { ( e_add a b ) } )
    ^ ( addp src ps )
}

@ pf f x → v { ( nurl_print ( float_to_string x ) ) }

@ main → i {
    // ── Axis A: dense vector math ──────────────────────────────
    : Vec3 a ( v3 1.0 2.0 3.0 )
    : Vec3 b ( v3 4.0 5.0 6.0 )
    ( nurl_print `dot=` ) ( pf ( v3_dot a b ) ) ( nurl_print `\n` )
    ( nurl_print `len=` ) ( pf ( v3_len a ) ) ( nurl_print `\n` )
    : Vec3 c ( v3_cross a b )
    ( nurl_print `cross=` ) ( pf . c x ) ( nurl_print ` ` ) ( pf . c y ) ( nurl_print ` ` ) ( pf . c z ) ( nurl_print `\n` )
    : Vec3 d ( v3_add a ( v3_scale b 2.0 ) )
    ( nurl_print `a+2b.x=` ) ( pf . d x ) ( nurl_print `\n` )

    // ── Axis C: parse a formula ───────────────────────────────
    : s formula `x*x + 3.0*x + s(x)`
    : ( Box PState ) ps ( ps_new formula )
    : ?( Box Expr ) parsed ( p_expr formula ps )
    ?? parsed {
        F → { ( nurl_print `parse failed\n` ) ^ 1 }
        T tree → {
            // ── Axis B: differentiate + simplify + eval ───────
            : ( Box Expr ) deriv ( e_diff tree )
            : ( Box Expr ) dtree ( e_simplify deriv )
            ( nurl_print `f(2)=` ) ( pf ( e_eval tree 2.0 ) ) ( nurl_print `\n` )
            ( nurl_print `f'(2)=` ) ( pf ( e_eval dtree 2.0 ) ) ( nurl_print `\n` )
            ( nurl_print `f(0)=` ) ( pf ( e_eval tree 0.0 ) ) ( nurl_print `\n` )
        }
    }
    ^ 0
}
