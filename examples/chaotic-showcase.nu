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
//       expression tree (`Expr`) with `*Expr` children, differentiated
//       and simplified by recursive `??` match. No recursive enum exists
//       anywhere else in the tree.
//   (C) HIGHER-ORDER PARSER COMBINATORS — a parser is a closure
//       `(@ ?*Expr *PState)`; `p_chainl` RETURNS a closure that CAPTURES
//       two other closures + a scalar. Closures-capturing-closures is the
//       hardest case for type-dependent capture + escape analysis.
//
// The pipeline: parse a formula string into an Expr tree (C), symbolically
// differentiate + simplify it (B), then evaluate both over Vec3 math (A).
//
// Everything here is safe NURL, raw pointers and `unsafe` nowhere: the
// expression DAG is an arena, a `( Vec Expr )` whose nodes name their
// children by index, so shared subtrees stay shared and the arena owns
// every node; the parser state is a struct each parser takes `inout`,
// the arena handed beside it.
// Nothing is freed by hand.
// ============================================================

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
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
// A node names its children by their index in the arena that holds every
// node of every tree (`ar`): a tree is the index of its root, and trees
// share subtrees (they are DAGs) by naming the same index.

: | Expr {
    Num f
    Var
    Add i i
    Mul i i
    Neg i
    Sin i
    Cos i
}

// A new node, its index in the arena.
@ e_new ( Vec Expr ) ar Expr e → i {
    : i k ( vec_len [Expr] ar )
    ( vec_push [Expr] ar e )
    ^ k
}

@ e_num ( Vec Expr ) ar f x → i { ^ ( e_new ar @ Expr { Num x } ) }

@ e_var ( Vec Expr ) ar → i { ^ ( e_new ar @ Expr { Var } ) }

@ e_add ( Vec Expr ) ar i a i b → i { ^ ( e_new ar @ Expr { Add a b } ) }

@ e_mul ( Vec Expr ) ar i a i b → i { ^ ( e_new ar @ Expr { Mul a b } ) }

@ e_neg ( Vec Expr ) ar i a → i { ^ ( e_new ar @ Expr { Neg a } ) }

@ e_sin ( Vec Expr ) ar i a → i { ^ ( e_new ar @ Expr { Sin a } ) }

@ e_cos ( Vec Expr ) ar i a → i { ^ ( e_new ar @ Expr { Cos a } ) }

// Evaluate the tree at x = xv. Recursive match with 2-payload binding.
@ e_eval ( Vec Expr ) ar i p f xv → f {
    : Expr e ( vec_at [Expr] ar p )
    ?? e {
        Num c → c
        Var → xv
        Add a b → + ( e_eval ar a xv ) ( e_eval ar b xv )
        Mul a b → * ( e_eval ar a xv ) ( e_eval ar b xv )
        Neg a → - 0.0 ( e_eval ar a xv )
        Sin a → ( float_sin ( e_eval ar a xv ) )
        Cos a → ( float_cos ( e_eval ar a xv ) )
    }
}

// Symbolic differentiation d/dx — the autodiff core. Each arm rebuilds a
// fresh subtree from the recursive results.
@ e_diff ( Vec Expr ) ar i p → i {
    : Expr e ( vec_at [Expr] ar p )
    ^ ?? e {
        Num c → ( e_num ar 0.0 )
        Var → ( e_num ar 1.0 )
        Add a b → {
            : i da ( e_diff ar a )
            : i db ( e_diff ar b )
            ( e_add ar da db )
        }
        Mul a b → {
            : i da ( e_diff ar a )
            : i l ( e_mul ar da b )
            : i db ( e_diff ar b )
            : i r ( e_mul ar a db )
            ( e_add ar l r )
        }
        Neg a → {
            : i da ( e_diff ar a )
            ( e_neg ar da )
        }
        Sin a → {
            : i ca ( e_cos ar a )
            : i da ( e_diff ar a )
            ( e_mul ar ca da )
        }
        Cos a → {
            : i sa ( e_sin ar a )
            : i da ( e_diff ar a )
            : i m ( e_mul ar sa da )
            ( e_neg ar m )
        }
    }
}

// Constant-folding + identity simplification. Nested `??` inside arms —
// pattern-matching depth stress.
@ e_simplify ( Vec Expr ) ar i p → i {
    : Expr e ( vec_at [Expr] ar p )
    ^ ?? e {
        Add a b → {
            : i sa ( e_simplify ar a )
            : i sb ( e_simplify ar b )
            : Expr ea ( vec_at [Expr] ar sa )
            : Expr eb ( vec_at [Expr] ar sb )
            ?? ea {
                Num x → ?? eb {
                    Num y → ( e_num ar + x y )
                    _ → ( e_add ar sa sb )
                }
                _ → ( e_add ar sa sb )
            }
        }
        Mul a b → {
            : i sa ( e_simplify ar a )
            : i sb ( e_simplify ar b )
            : Expr ea ( vec_at [Expr] ar sa )
            : Expr eb ( vec_at [Expr] ar sb )
            ?? ea {
                Num x → ?? eb {
                    Num y → ( e_num ar * x y )
                    _ → ( e_mul ar sa sb )
                }
                _ → ( e_mul ar sa sb )
            }
        }
        _ → ( e_new ar e )
    }
}

// ── Axis C: parser combinators (closures returning closures) ────────

// The text and where the parse is; the trees it reads go to the arena
// each parser is handed beside it.
: PState { s text i len i pos }

@ ps_new s input → PState {
    ^ @ PState { input ( nurl_str_len input ) 0 }
}

@ p_peek PState ps i ch → b {
    ? >= . ps pos . ps len { ^ F } {}
    ^ == ( nurl_str_get . ps text . ps pos ) ch
}

@ p_advance inout PState ps → v { = . ps pos + . ps pos 1 }

@ p_skip_ws inout PState ps → v { ~ ( p_peek ps 32 ) { ( p_advance ps ) } }

@ p_digit PState ps → b {
    ? >= . ps pos . ps len { ^ F } {}
    : i c ( nurl_str_get . ps text . ps pos )
    ^ & >= c 48 <= c 57
}

@ p_number inout PState ps ( Vec Expr ) ar → ?i {
    : ~ f val 0.0
    : ~ i any 0
    ~ ( p_digit ps ) {
        : i d - ( nurl_str_get . ps text . ps pos ) 48
        = val + * val 10.0 # f d
        ( p_advance ps )
        = any 1
    }
    ? == any 0 { ^ @ ?i { F } } {}
    ? ( p_peek ps 46 ) {
        ( p_advance ps )
        : ~ f scale 0.1
        ~ ( p_digit ps ) {
            : i d - ( nurl_str_get . ps text . ps pos ) 48
            = val + val * scale # f d
            = scale * scale 0.1
            ( p_advance ps )
        }
    } {}
    ^ @ ?i { T ( e_num ar val ) }
}

// atom := 'x' | number | '(' expr ')' | '-' atom | 's' atom | 'c' atom
@ p_atom inout PState ps ( Vec Expr ) ar → ?i {
    ( p_skip_ws ps )
    ? ( p_peek ps 120 ) { ( p_advance ps ) ^ @ ?i { T ( e_var ar ) } } {}
    ? ( p_peek ps 40 ) {
        ( p_advance ps )
        : ?i inner ( p_expr ps ar )
        ( p_skip_ws ps )
        ? ( p_peek ps 41 ) { ( p_advance ps ) } {}
        ^ inner
    } {}
    ? ( p_peek ps 45 ) {
        ( p_advance ps )
        : ?i a ( p_atom ps ar )
        ^ ?? a { T e → @ ?i { T ( e_neg ar e ) } F → @ ?i { F } }
    } {}
    ? ( p_peek ps 115 ) {
        ( p_advance ps )
        : ?i a ( p_atom ps ar )
        ^ ?? a { T e → @ ?i { T ( e_sin ar e ) } F → @ ?i { F } }
    } {}
    ? ( p_peek ps 99 ) {
        ( p_advance ps )
        : ?i a ( p_atom ps ar )
        ^ ?? a { T e → @ ?i { T ( e_cos ar e ) } F → @ ?i { F } }
    } {}
    ^ ( p_number ps ar )
}

// The combinator: left-associative chain of `sub` separated by `opch`,
// folded with `build`. RETURNS a closure that CAPTURES sub, opch, build.
@ p_chainl ( @ ?i inout PState ( Vec Expr ) ) sub i opch ( @ i ( Vec Expr ) i i ) build → ( @ ?i inout PState ( Vec Expr ) ) {
    ^ \ inout PState ps ( Vec Expr ) ar → ?i {
        : ?i first ( sub ps ar )
        ?? first {
            F → @ ?i { F }
            T lhs → {
                : ~ i acc lhs
                ( p_skip_ws ps )
                ~ ( p_peek ps opch ) {
                    ( p_advance ps )
                    : ?i r ( sub ps ar )
                    ?? r { T rhs → { = acc ( build ar acc rhs ) } F → {} }
                    ( p_skip_ws ps )
                }
                @ ?i { T acc }
            }
        }
    }
}

// term := atom (('*') atom)*   — built via the combinator.
@ p_term inout PState ps ( Vec Expr ) ar → ?i {
    : ( @ ?i inout PState ( Vec Expr ) ) mulp ( p_chainl
    \ inout PState s ( Vec Expr ) a → ?i { ( p_atom s a ) }
    42
    \ ( Vec Expr ) ar i a i b → i { ( e_mul ar a b ) } )
    ^ ( mulp ps ar )
}

// expr := term (('+') term)*   — also via the combinator.
@ p_expr inout PState ps ( Vec Expr ) ar → ?i {
    : ( @ ?i inout PState ( Vec Expr ) ) addp ( p_chainl
    \ inout PState s ( Vec Expr ) a → ?i { ( p_term s a ) }
    43
    \ ( Vec Expr ) ar i a i b → i { ( e_add ar a b ) } )
    ^ ( addp ps ar )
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
    : ~ PState ps ( ps_new formula )
    : ( Vec Expr ) ar ( vec_new [Expr] )
    : ?i parsed ( p_expr ps ar )
    ?? parsed {
        F → { ( nurl_print `parse failed\n` ) ^ 1 }
        T tree → {
            // ── Axis B: differentiate + simplify + eval ───────
            : i deriv ( e_diff ar tree )
            : i dtree ( e_simplify ar deriv )
            ( nurl_print `f(2)=` ) ( pf ( e_eval ar tree 2.0 ) ) ( nurl_print `\n` )
            ( nurl_print `f'(2)=` ) ( pf ( e_eval ar dtree 2.0 ) ) ( nurl_print `\n` )
            ( nurl_print `f(0)=` ) ( pf ( e_eval ar tree 0.0 ) ) ( nurl_print `\n` )
        }
    }
    ^ 0
}
