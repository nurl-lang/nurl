// parse.nu — Lua's grammar: tokens into an `ast.nu` tree.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/rc.nu`
$ `value.nu`
$ `lex.nu`
$ `ast.nu`

// A function being parsed.
: FnScope {
    ( Vec VarInfo ) vars
    ( Vec i ) captured
    ( Vec UpDesc ) ups
    // What each upvalue may not be assigned for.
    ( Vec Attrib ) upattr
    // The variables in sight, innermost last.
    ( Vec i ) active
    b vararg
    i line
}

: Parser {
    Lexer lx
    ( Vec FnScope ) fns
    // How deep blocks and expressions nest.
    i depth
    // Equal strings of the chunk are one string.
    ( Rc Table ) strings
}

: | Where { WLocal i WUp i WGlobal }

: i MAX_DEPTH 200

: i MAX_VARS 200

: i MAX_UPS 255

@ parse_chunk sink String src sink String name ( Rc Table ) strings → !FuncAst String {
    : ~ Parser p @ Parser { ( lexer_new src name ) ( vec_new [FnScope] ) 0 strings }
    \ ( lex_next . p lx )
    : FnScope main ( __scope_new T 0 )
    ( vec_push [UpDesc] . main ups @ UpDesc { ( string_from `_ENV` ) T 0 } )
    ( vec_push [Attrib] . main upattr @ Attrib { Plain } )
    ( vec_push [FnScope] . p fns main )
    : Block body \ ( __block p )
    ?? . . p lx tok {
        TEof → {}
        _ → { ^ ( __expected [FuncAst] p `<eof>` ) }
    }
    ^ @ !FuncAst String { T ( __scope_done p body 0 ) }
}

@ __scope_new b vararg i line → FnScope {
    ^ @ FnScope {
        ( vec_new [VarInfo] ) ( vec_new [i] ) ( vec_new [UpDesc] ) ( vec_new [Attrib] ) ( vec_new [i] ) vararg line
    }
}

// The innermost function is complete.
@ __scope_done inout Parser p sink Block body i nparams → FuncAst {
    ?? ( vec_pop [FnScope] . p fns ) {
        T f → { ^ @ FuncAst { . f vars . f captured . f ups body nparams . f vararg . f line ? == . f line 0 . . p lx last . . p lx tline } }
        F → { ( panic `lua parser: no function` ) }
    }
    ^ @ FuncAst { ( vec_new [VarInfo] ) ( vec_new [i] ) ( vec_new [UpDesc] ) body 0 F 0 0 }
}

// ── Messages and tokens ─────────────────────────────────────────────

@ __fail [A] Parser p s msg → !A String {
    : String near ( tok_near . p lx )
    ^ @ !A String { F ( lex_error . p lx . . p lx line msg ( string_data near ) ) }
}

@ __fail_at [A] Parser p i line s msg → !A String {
    ^ @ !A String { F ( lex_error . p lx line msg `` ) }
}

@ __expected [A] Parser p s what → !A String {
    : String m ( string_from what )
    ( string_push_str m ` expected` )
    ^ ( __fail [A] p ( string_data m ) )
}

@ __is inout Parser p Tok t → b { ^ == # i . . p lx tok # i t }

@ __accept inout Parser p Tok t → !b String {
    ? ! ( __is p t ) { ^ @ !b String { T F } } {}
    \ ( lex_next . p lx )
    ^ @ !b String { T T }
}

@ __need inout Parser p Tok t s what → !v String {
    ? ! ( __is p t ) { ^ ( __expected [v] p what ) } {}
    ^ ( lex_next . p lx )
}

// The token that closes what `open` on `line` began.
@ __close inout Parser p Tok t s what s open i line → !v String {
    ? ( __is p t ) { ^ ( lex_next . p lx ) } {}
    ? == line . . p lx line { ^ ( __expected [v] p what ) } {}
    : String m ( string_from what )
    ( string_push_str m ` expected (to close ` )
    ( string_push_str m open )
    ( string_push_str m ` at line ` )
    ( string_push_int m line )
    ( string_push_char m 41 )
    ^ ( __fail [v] p ( string_data m ) )
}

@ __name inout Parser p → !String String {
    ? ! ( __is p @ Tok { TName } ) { ^ ( __expected [String] p `<name>` ) } {}
    : String n ( string_clone . . p lx text )
    \ ( lex_next . p lx )
    ^ @ !String String { T n }
}

@ __intern Parser p String t → ( Rc LStr ) {
    : ( Rc LStr ) x ( lstr_new ( string_clone t ) )
    : Table tb ( rc_get [Table] . p strings )
    ?? ( tab_get_str tb x ) {
        Str y → { ^ ( rc_clone [LStr] y ) }
        _ → {}
    }
    ( tab_set_str tb x @ Value { Str ( rc_clone [LStr] x ) } )
    ^ x
}

@ __enter inout Parser p → !v String {
    = . p depth + . p depth 1
    ? > . p depth MAX_DEPTH { ^ ( __fail [v] p `chunk has too many syntax levels (C stack overflow)` ) } {}
    ^ @ !v String { T 0 }
}

@ __leave inout Parser p → v { = . p depth - . p depth 1 }

// ── Variables ───────────────────────────────────────────────────────

@ __fn Parser p → FnScope { ^ ( vec_at [FnScope] . p fns - ( vec_len [FnScope] . p fns ) 1 ) }

@ __limit Parser p s what i limit → String {
    : FnScope f ( __fn p )
    : String m ( string_from `too many ` )
    ( string_push_str m what )
    ( string_push_str m ` (limit is ` )
    ( string_push_int m limit )
    ( string_push_str m `) in ` )
    ? == . f line 0 { ( string_push_str m `main function` ) } {
        ( string_push_str m `function at line ` )
        ( string_push_int m . f line )
    }
    ^ m
}

// A new variable, not yet in sight.
@ __declare inout Parser p sink String name Attrib a → i {
    : FnScope f ( __fn p )
    ( vec_push [VarInfo] . f vars @ VarInfo { name a } )
    ( vec_push [i] . f captured 0 )
    ^ - ( vec_len [VarInfo] . f vars ) 1
}

@ __activate inout Parser p i id → !v String {
    : FnScope f ( __fn p )
    ? >= ( vec_len [i] . f active ) MAX_VARS {
        : String m ( __limit p `local variables` MAX_VARS )
        ^ ( __fail [v] p ( string_data m ) )
    } {}
    ( vec_push [i] . f active id )
    ^ @ !v String { T 0 }
}

@ __scope_mark Parser p → i { ^ ( vec_len [i] . ( __fn p ) active ) }

@ __scope_end inout Parser p i mark → v { ( vec_truncate [i] . ( __fn p ) active mark ) }

@ __find_up FnScope f String name → i {
    : ~ i k 0
    ~ < k ( vec_len [UpDesc] . f ups ) {
        ? ( string_eq . ( vec_at [UpDesc] . f ups k ) name name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ __add_up inout Parser p i level String name b in_stack i idx Attrib a → !Where String {
    : FnScope f ( vec_at [FnScope] . p fns level )
    ? >= ( vec_len [UpDesc] . f ups ) MAX_UPS {
        : String m ( __limit p `upvalues` MAX_UPS )
        ^ ( __fail [Where] p ( string_data m ) )
    } {}
    ( vec_push [UpDesc] . f ups @ UpDesc { ( string_clone name ) in_stack idx } )
    ( vec_push [Attrib] . f upattr a )
    ^ @ !Where String { T @ Where { WUp - ( vec_len [UpDesc] . f ups ) 1 } }
}

@ __resolve inout Parser p i level String name → !Where String {
    : FnScope f ( vec_at [FnScope] . p fns level )
    : ~ i k - ( vec_len [i] . f active ) 1
    ~ >= k 0 {
        : i id ( vec_at [i] . f active k )
        ? ( string_eq . ( vec_at [VarInfo] . f vars id ) name name ) {
            ^ @ !Where String { T @ Where { WLocal id } }
        } {}
        = k - k 1
    }
    : i u ( __find_up f name )
    ? >= u 0 { ^ @ !Where String { T @ Where { WUp u } } } {}
    ? == level 0 { ^ @ !Where String { T @ Where { WGlobal } } } {}
    ?? \ ( __resolve p - level 1 name ) {
        WLocal id → {
            : FnScope g ( vec_at [FnScope] . p fns - level 1 )
            ( vec_put [i] . g captured id 1 )
            ^ ( __add_up p level name T id . ( vec_at [VarInfo] . g vars id ) attrib )
        }
        WUp idx → {
            : Attrib a ( vec_at [Attrib] . ( vec_at [FnScope] . p fns - level 1 ) upattr idx )
            ^ ( __add_up p level name F idx a )
        }
        WGlobal → { ^ @ !Where String { T @ Where { WGlobal } } }
    }
}

@ __var_expr inout Parser p String name i line → !Expr String {
    : i level - ( vec_len [FnScope] . p fns ) 1
    ?? \ ( __resolve p level name ) {
        WLocal id → { ^ @ !Expr String { T @ Expr { ELocal id } } }
        WUp u → { ^ @ !Expr String { T @ Expr { EUp u } } }
        WGlobal → {
            : String env ( string_from `_ENV` )
            : Expr e \ ( __var_expr p env line )
            : Expr k @ Expr { EStr ( __intern p name ) }
            ^ @ !Expr String { T @ Expr { EIndex @ IndexExpr { e k line } } }
        }
    }
}

// ── Expressions ─────────────────────────────────────────────────────

@ __exprs inout Parser p → !( Vec Expr ) String {
    : ( Vec Expr ) out ( vec_new [Expr] )
    ~ T {
        ( vec_push [Expr] out \ ( __expr p ) )
        ? ! \ ( __accept p @ Tok { TComma } ) { break } {}
    }
    ^ @ !( Vec Expr ) String { T out }
}

@ __expr inout Parser p → !Expr String { ^ ( __subexpr p 0 ) }

: BinPrec { BinOp op i left i right }

@ __bin_op Tok t → ?BinPrec {
    ^ ?? t {
        TPlus → @ ?BinPrec { T @ BinPrec { @ BinOp { BAdd } 10 10 } }
        TMinus → @ ?BinPrec { T @ BinPrec { @ BinOp { BSub } 10 10 } }
        TStar → @ ?BinPrec { T @ BinPrec { @ BinOp { BMul } 11 11 } }
        TPercent → @ ?BinPrec { T @ BinPrec { @ BinOp { BMod } 11 11 } }
        TCaret → @ ?BinPrec { T @ BinPrec { @ BinOp { BPow } 14 13 } }
        TSlash → @ ?BinPrec { T @ BinPrec { @ BinOp { BDiv } 11 11 } }
        TDSlash → @ ?BinPrec { T @ BinPrec { @ BinOp { BIDiv } 11 11 } }
        TAmp → @ ?BinPrec { T @ BinPrec { @ BinOp { BBand } 6 6 } }
        TPipe → @ ?BinPrec { T @ BinPrec { @ BinOp { BBor } 4 4 } }
        TTilde → @ ?BinPrec { T @ BinPrec { @ BinOp { BBxor } 5 5 } }
        TShl → @ ?BinPrec { T @ BinPrec { @ BinOp { BShl } 7 7 } }
        TShr → @ ?BinPrec { T @ BinPrec { @ BinOp { BShr } 7 7 } }
        TConcat → @ ?BinPrec { T @ BinPrec { @ BinOp { BConcat } 9 8 } }
        TEq → @ ?BinPrec { T @ BinPrec { @ BinOp { BEq } 3 3 } }
        TNe → @ ?BinPrec { T @ BinPrec { @ BinOp { BNe } 3 3 } }
        TLt → @ ?BinPrec { T @ BinPrec { @ BinOp { BLt } 3 3 } }
        TLe → @ ?BinPrec { T @ BinPrec { @ BinOp { BLe } 3 3 } }
        TGt → @ ?BinPrec { T @ BinPrec { @ BinOp { BGt } 3 3 } }
        TGe → @ ?BinPrec { T @ BinPrec { @ BinOp { BGe } 3 3 } }
        KAnd → @ ?BinPrec { T @ BinPrec { @ BinOp { BAnd } 2 2 } }
        KOr → @ ?BinPrec { T @ BinPrec { @ BinOp { BOr } 1 1 } }
        _ → @ ?BinPrec { F }
    }
}

@ __un_op Tok t → ?UnOp {
    ^ ?? t {
        KNot → @ ?UnOp { T @ UnOp { UNot } }
        TMinus → @ ?UnOp { T @ UnOp { UNeg } }
        TTilde → @ ?UnOp { T @ UnOp { UBNot } }
        THash → @ ?UnOp { T @ UnOp { ULen } }
        _ → @ ?UnOp { F }
    }
}

: i UNARY_PREC 12

@ __subexpr inout Parser p i limit → !Expr String {
    \ ( __enter p )
    : ~ Expr left \ ( __operand p )
    ~ T {
        ?? ( __bin_op . . p lx tok ) {
            F → { break }
            T o → {
                ? <= . o left limit { break } {}
                : i line . . p lx tline
                \ ( lex_next . p lx )
                // An index is read when what follows it is known: its line
                // is the operator's.
                ?? left {
                    EIndex x → { = left @ Expr { EIndex @ IndexExpr { . x obj . x key line } } }
                    _ → {}
                }
                : Expr right \ ( __subexpr p . o right )
                = left @ Expr { EBin @ BinExpr { . o op left right line } }
            }
        }
    }
    ( __leave p )
    ^ @ !Expr String { T left }
}

@ __operand inout Parser p → !Expr String {
    ?? ( __un_op . . p lx tok ) {
        T o → {
            : i line . . p lx tline
            \ ( lex_next . p lx )
            : Expr e \ ( __subexpr p UNARY_PREC )
            ^ @ !Expr String { T @ Expr { EUn @ UnExpr { o e line } } }
        }
        F → { ^ ( __simple p ) }
    }
}

@ __simple inout Parser p → !Expr String {
    : ~ Expr e @ Expr { ENil }
    ?? . . p lx tok {
        TInt → { = e @ Expr { EInt . . p lx ival } }
        TFlt → { = e @ Expr { EFlt . . p lx fval } }
        TStr → { = e @ Expr { EStr ( __intern p . . p lx text ) } }
        KNil → {}
        KTrue → { = e @ Expr { ETrue } }
        KFalse → { = e @ Expr { EFalse } }
        TEllipsis → {
            ? ! . ( __fn p ) vararg { ^ ( __fail [Expr] p `cannot use '...' outside a vararg function` ) } {}
            = e @ Expr { EVararg }
        }
        TLBrace → { ^ ( __table p ) }
        KFunction → {
            : i line . . p lx tline
            \ ( lex_next . p lx )
            : FuncAst f \ ( __func_body p F line )
            ^ @ !Expr String { T @ Expr { EFunc f } }
        }
        _ → { ^ ( __suffixed p ) }
    }
    \ ( lex_next . p lx )
    ^ @ !Expr String { T e }
}

@ __table inout Parser p → !Expr String {
    : i line . . p lx tline
    \ ( __need p @ Tok { TLBrace } `'{'` )
    : ( Vec TableItem ) items ( vec_new [TableItem] )
    ~ ! ( __is p @ Tok { TRBrace } ) {
        ? ( __is p @ Tok { TLBracket } ) {
            \ ( lex_next . p lx )
            : Expr k \ ( __expr p )
            \ ( __need p @ Tok { TRBracket } `']'` )
            \ ( __need p @ Tok { TAssign } `'='` )
            : Expr v \ ( __expr p )
            ( vec_push [TableItem] items @ TableItem { @ ?Expr { T k } v } )
        } {
            ? & ( __is p @ Tok { TName } ) ( __next_is_assign p ) {
                : String n \ ( __name p )
                \ ( __need p @ Tok { TAssign } `'='` )
                : Expr v \ ( __expr p )
                : Expr k @ Expr { EStr ( __intern p n ) }
                ( vec_push [TableItem] items @ TableItem { @ ?Expr { T k } v } )
            } {
                : Expr v \ ( __expr p )
                ( vec_push [TableItem] items @ TableItem { @ ?Expr { F } v } )
            }
        }
        ? ! \ ( __accept p @ Tok { TComma } ) {
            ? ! \ ( __accept p @ Tok { TSemi } ) { break } {}
        } {}
    }
    \ ( __close p @ Tok { TRBrace } `'}'` `'{'` line )
    ^ @ !Expr String { T @ Expr { ETable @ TableExpr { items line } } }
}

// Whether the token after the current name is a single `=`: read it, and
// go back.
@ __next_is_assign inout Parser p → b {
    : Lexer x . p lx
    : i pos . x pos
    : i line . x line
    : i tline . x tline
    : i last . x last
    : i from . x from
    : i to . x to
    : String text ( string_clone . x text )
    : b yes ?? ( lex_next . p lx ) {
        T _x → ( __is p @ Tok { TAssign } )
        F _e → F
    }
    = . . p lx pos pos
    = . . p lx line line
    = . . p lx tline tline
    = . . p lx last last
    = . . p lx from from
    = . . p lx to to
    = . . p lx text text
    = . . p lx tok @ Tok { TName }
    ^ yes
}

@ __args inout Parser p → !( Vec Expr ) String {
    ? ( __is p @ Tok { TStr } ) {
        : ( Vec Expr ) out ( vec_new [Expr] )
        ( vec_push [Expr] out @ Expr { EStr ( __intern p . . p lx text ) } )
        \ ( lex_next . p lx )
        ^ @ !( Vec Expr ) String { T out }
    } {}
    ? ( __is p @ Tok { TLBrace } ) {
        : ( Vec Expr ) out ( vec_new [Expr] )
        ( vec_push [Expr] out \ ( __table p ) )
        ^ @ !( Vec Expr ) String { T out }
    } {}
    : i line . . p lx tline
    ? ! ( __is p @ Tok { TLParen } ) { ^ ( __fail [( Vec Expr )] p `function arguments expected` ) } {}
    \ ( lex_next . p lx )
    ? \ ( __accept p @ Tok { TRParen } ) { ^ @ !( Vec Expr ) String { T ( vec_new [Expr] ) } } {}
    : ( Vec Expr ) out \ ( __exprs p )
    \ ( __close p @ Tok { TRParen } `')'` `'('` line )
    ^ @ !( Vec Expr ) String { T out }
}

@ __primary inout Parser p → !Expr String {
    : i line . . p lx tline
    ? ( __is p @ Tok { TName } ) {
        : String n \ ( __name p )
        ^ ( __var_expr p n line )
    } {}
    ? ( __is p @ Tok { TLParen } ) {
        \ ( lex_next . p lx )
        : Expr e \ ( __expr p )
        \ ( __close p @ Tok { TRParen } `')'` `'('` line )
        ^ @ !Expr String { T @ Expr { EParen @ ParenExpr { e } } }
    } {}
    ^ ( __fail [Expr] p `unexpected symbol` )
}

@ __suffixed inout Parser p → !Expr String {
    : ~ Expr e \ ( __primary p )
    ~ T {
        ?? . . p lx tok {
            TDot → {
                \ ( lex_next . p lx )
                : i at . . p lx tline
                : String n \ ( __name p )
                : Expr k @ Expr { EStr ( __intern p n ) }
                = e @ Expr { EIndex @ IndexExpr { e k at } }
            }
            TLBracket → {
                \ ( lex_next . p lx )
                : Expr k \ ( __expr p )
                : i at . . p lx tline
                \ ( __need p @ Tok { TRBracket } `']'` )
                = e @ Expr { EIndex @ IndexExpr { e k at } }
            }
            TColon → {
                \ ( lex_next . p lx )
                : String n \ ( __name p )
                : i at . . p lx tline
                : ( Vec Expr ) args \ ( __args p )
                = e @ Expr { EMethod @ MethodExpr { e ( __intern p n ) args at } }
            }
            TLParen | TStr | TLBrace → {
                : i at . . p lx tline
                : ( Vec Expr ) args \ ( __args p )
                = e @ Expr { ECall @ CallExpr { e args at } }
            }
            _ → { break }
        }
    }
    ^ @ !Expr String { T e }
}

@ __func_body inout Parser p b method i line → !FuncAst String {
    ( vec_push [FnScope] . p fns ( __scope_new F line ) )
    : ~ i nparams 0
    ? method {
        : i id ( __declare p ( string_from `self` ) @ Attrib { Plain } )
        \ ( __activate p id )
        = nparams 1
    } {}
    \ ( __need p @ Tok { TLParen } `'('` )
    ? ! ( __is p @ Tok { TRParen } ) {
        ~ T {
            ? ( __is p @ Tok { TEllipsis } ) {
                \ ( lex_next . p lx )
                ( vec_update [FnScope] . p fns - ( vec_len [FnScope] . p fns ) 1 \ inout FnScope f → v { = . f vararg T } )
                break
            } {}
            : String n \ ( __name p )
            : i id ( __declare p n @ Attrib { Plain } )
            \ ( __activate p id )
            = nparams + nparams 1
            ? ! \ ( __accept p @ Tok { TComma } ) { break } {}
        }
    } {}
    \ ( __need p @ Tok { TRParen } `')'` )
    : Block body \ ( __block p )
    : FuncAst f ( __scope_done p body nparams )
    \ ( __close p @ Tok { KEnd } `'end'` `'function'` line )
    ^ @ !FuncAst String { T f }
}

// ── Statements ──────────────────────────────────────────────────────

@ __block_ends Parser p → b {
    ^ ?? . . p lx tok { TEof | KEnd | KElse | KElseif | KUntil → T _ → F }
}

// The statements up to a token that ends a block; their variables stay
// in sight for the caller to end (`repeat … until` reads them).
@ __stats inout Parser p → !Block String {
    : ( Vec Stat ) out ( vec_new [Stat] )
    ~ ! ( __block_ends p ) {
        ? ( __is p @ Tok { KReturn } ) {
            ( vec_push [Stat] out \ ( __return p ) )
            break
        } {}
        \ ( __enter p )
        \ ( __stat p out )
        ( __leave p )
    }
    ^ @ !Block String { T @ Block { out } }
}

@ __block inout Parser p → !Block String {
    : i mark ( __scope_mark p )
    : Block x \ ( __stats p )
    ( __scope_end p mark )
    ^ @ !Block String { T x }
}

@ __return inout Parser p → !Stat String {
    : i line . . p lx tline
    \ ( lex_next . p lx )
    : ~ ( Vec Expr ) vals ( vec_new [Expr] )
    ? ! | ( __block_ends p ) ( __is p @ Tok { TSemi } ) { = vals \ ( __exprs p ) } {}
    : b _semi \ ( __accept p @ Tok { TSemi } )
    ? ! ( __block_ends p ) { ^ ( __expected [Stat] p `<eof>` ) } {}
    ^ @ !Stat String { T @ Stat { SReturn @ ReturnStat { vals line } } }
}

@ __stat inout Parser p ( Vec Stat ) out → !v String {
    : i line . . p lx tline
    ?? . . p lx tok {
        TSemi → { ^ ( lex_next . p lx ) }
        KIf → { ( vec_push [Stat] out \ ( __if p line ) ) }
        KWhile → {
            \ ( lex_next . p lx )
            : Expr c \ ( __expr p )
            \ ( __need p @ Tok { KDo } `'do'` )
            : Block body \ ( __block p )
            : i end . . p lx tline
            \ ( __close p @ Tok { KEnd } `'end'` `'while'` line )
            ( vec_push [Stat] out @ Stat { SWhile @ WhileStat { c body line end } } )
        }
        KDo → {
            \ ( lex_next . p lx )
            : Block body \ ( __block p )
            \ ( __close p @ Tok { KEnd } `'end'` `'do'` line )
            ( vec_push [Stat] out @ Stat { SDo body } )
        }
        KFor → { ( vec_push [Stat] out \ ( __for p line ) ) }
        KRepeat → {
            \ ( lex_next . p lx )
            : i mark ( __scope_mark p )
            : Block body \ ( __stats p )
            : i end . . p lx tline
            \ ( __close p @ Tok { KUntil } `'until'` `'repeat'` line )
            : Expr c \ ( __expr p )
            ( __scope_end p mark )
            ( vec_push [Stat] out @ Stat { SRepeat @ WhileStat { c body line end } } )
        }
        KFunction → { ( vec_push [Stat] out \ ( __function p line ) ) }
        KLocal → {
            \ ( lex_next . p lx )
            ? \ ( __accept p @ Tok { KFunction } ) {
                : String n \ ( __name p )
                : i id ( __declare p n @ Attrib { Plain } )
                \ ( __activate p id )
                : FuncAst f \ ( __func_body p F line )
                ( vec_push [Stat] out @ Stat { SLocalFunc @ LocalFuncStat { id f line } } )
            } { ( vec_push [Stat] out \ ( __local p line ) ) }
        }
        TDColon → {
            \ ( lex_next . p lx )
            : String n \ ( __name p )
            \ ( __need p @ Tok { TDColon } `'::'` )
            ( vec_push [Stat] out @ Stat { SLabel @ GotoStat { n line } } )
        }
        KBreak → {
            \ ( lex_next . p lx )
            ( vec_push [Stat] out @ Stat { SBreak line } )
        }
        KGoto → {
            \ ( lex_next . p lx )
            : String n \ ( __name p )
            ( vec_push [Stat] out @ Stat { SGoto @ GotoStat { n line } } )
        }
        _ → { ( vec_push [Stat] out \ ( __expr_stat p line ) ) }
    }
    ^ @ !v String { T 0 }
}

@ __if inout Parser p i line → !Stat String {
    : ( Vec Expr ) conds ( vec_new [Expr] )
    : ( Vec Block ) blocks ( vec_new [Block] )
    : ( Vec i ) lines ( vec_new [i] )
    : ( Vec i ) thens ( vec_new [i] )
    ~ T {
        ( vec_push [i] lines . . p lx tline )
        \ ( lex_next . p lx )
        ( vec_push [Expr] conds \ ( __expr p ) )
        ( vec_push [i] thens . . p lx tline )
        \ ( __need p @ Tok { KThen } `'then'` )
        ( vec_push [Block] blocks \ ( __block p ) )
        ? ! ( __is p @ Tok { KElseif } ) { break } {}
    }
    ? \ ( __accept p @ Tok { KElse } ) { ( vec_push [Block] blocks \ ( __block p ) ) } {}
    \ ( __close p @ Tok { KEnd } `'end'` `'if'` line )
    ^ @ !Stat String { T @ Stat { SIf @ IfStat { conds blocks lines thens } } }
}

@ __for inout Parser p i line → !Stat String {
    \ ( lex_next . p lx )
    : String n1 \ ( __name p )
    ? ( __is p @ Tok { TAssign } ) {
        \ ( lex_next . p lx )
        : Expr from \ ( __expr p )
        \ ( __need p @ Tok { TComma } `','` )
        : Expr to \ ( __expr p )
        : ~ ? Expr step @ ?Expr { F }
        ? \ ( __accept p @ Tok { TComma } ) { = step @ ?Expr { T \ ( __expr p ) } } {}
        \ ( __need p @ Tok { KDo } `'do'` )
        : i mark ( __scope_mark p )
        : i id ( __declare p n1 @ Attrib { Plain } )
        \ ( __activate p id )
        : Block body \ ( __block p )
        ( __scope_end p mark )
        : i end . . p lx tline
        \ ( __close p @ Tok { KEnd } `'end'` `'for'` line )
        ^ @ !Stat String { T @ Stat { SForNum @ ForNumStat { id from to step body line end } } }
    } {}
    ? ! | ( __is p @ Tok { TComma } ) ( __is p @ Tok { KIn } ) { ^ ( __expected [Stat] p `'=' or 'in'` ) } {}
    : ( Vec i ) vars ( vec_new [i] )
    ( vec_push [i] vars ( __declare p n1 @ Attrib { Plain } ) )
    ~ \ ( __accept p @ Tok { TComma } ) {
        : String n \ ( __name p )
        ( vec_push [i] vars ( __declare p n @ Attrib { Plain } ) )
    }
    \ ( __need p @ Tok { KIn } `'in'` )
    : i vline . . p lx tline
    : ( Vec Expr ) vals \ ( __exprs p )
    \ ( __need p @ Tok { KDo } `'do'` )
    : i mark ( __scope_mark p )
    ~ id vars { \ ( __activate p id ) }
    : Block body \ ( __block p )
    ( __scope_end p mark )
    : i end . . p lx tline
    \ ( __close p @ Tok { KEnd } `'end'` `'for'` line )
    ^ @ !Stat String { T @ Stat { SForIn @ ForInStat { vars vals body vline end } } }
}

@ __function inout Parser p i line → !Stat String {
    \ ( lex_next . p lx )
    : i nline . . p lx tline
    : String n \ ( __name p )
    : ~ Expr target \ ( __var_expr p n nline )
    : ~ b method F
    ~ | ( __is p @ Tok { TDot } ) ( __is p @ Tok { TColon } ) {
        = method ( __is p @ Tok { TColon } )
        \ ( lex_next . p lx )
        : String k \ ( __name p )
        : Expr ke @ Expr { EStr ( __intern p k ) }
        = target @ Expr { EIndex @ IndexExpr { target ke line } }
        ? method { break } {}
    }
    \ ( __check_target p target )
    : FuncAst f \ ( __func_body p method line )
    : ( Vec Expr ) ts ( vec_new [Expr] )
    ( vec_push [Expr] ts target )
    : ( Vec Expr ) vs ( vec_new [Expr] )
    ( vec_push [Expr] vs @ Expr { EFunc f } )
    ^ @ !Stat String { T @ Stat { SAssign @ AssignStat { ts vs line line } } }
}

@ __local inout Parser p i line → !Stat String {
    : ( Vec i ) vars ( vec_new [i] )
    : ~ b closing F
    ~ T {
        : String n \ ( __name p )
        : ~ Attrib a @ Attrib { Plain }
        ? \ ( __accept p @ Tok { TLt } ) {
            : String w \ ( __name p )
            ? ( string_eq w ( string_from `const` ) ) { = a @ Attrib { Const } } {
                ? ( string_eq w ( string_from `close` ) ) {
                    ? closing { ^ ( __fail_at [Stat] p . . p lx line `multiple to-be-closed variables in local list` ) } {}
                    = closing T
                    = a @ Attrib { ToClose }
                } {
                    : String m ( string_from `unknown attribute '` )
                    ( string_append m w )
                    ( string_push_char m 39 )
                    ^ ( __fail_at [Stat] p . . p lx line ( string_data m ) )
                }
            }
            \ ( __need p @ Tok { TGt } `'>'` )
        } {}
        ( vec_push [i] vars ( __declare p n a ) )
        ? ! \ ( __accept p @ Tok { TComma } ) { break } {}
    }
    : ~ ( Vec Expr ) vals ( vec_new [Expr] )
    ? \ ( __accept p @ Tok { TAssign } ) { = vals \ ( __exprs p ) } {}
    ~ id vars { \ ( __activate p id ) }
    ^ @ !Stat String { T @ Stat { SLocal @ LocalStat { vars vals line } } }
}

// A target of an assignment: a variable that may change, or an index.
@ __check_target Parser p Expr e → !v String {
    : FnScope f ( __fn p )
    ?? e {
        EIndex _x → { ^ @ !v String { T 0 } }
        ELocal id → {
            : VarInfo x ( vec_at [VarInfo] . f vars id )
            ^ ( __check_const p . x attrib . x name )
        }
        EUp u → { ^ ( __check_const p ( vec_at [Attrib] . f upattr u ) . ( vec_at [UpDesc] . f ups u ) name ) }
        _ → { ^ ( __fail [v] p `syntax error` ) }
    }
}

@ __check_const Parser p Attrib a String name → !v String {
    ?? a {
        Plain → { ^ @ !v String { T 0 } }
        _ → {
            : String m ( string_from `attempt to assign to const variable '` )
            ( string_append m name )
            ( string_push_char m 39 )
            ^ ( __fail_at [v] p . . p lx line ( string_data m ) )
        }
    }
}

@ __expr_stat inout Parser p i line → !Stat String {
    : Expr e \ ( __suffixed p )
    ? ! | ( __is p @ Tok { TAssign } ) ( __is p @ Tok { TComma } ) {
        ? ! ?? e { ECall _x → T EMethod _x → T _ → F } { ^ ( __fail [Stat] p `syntax error` ) } {}
        ^ @ !Stat String { T @ Stat { SCall @ CallStat { e line } } }
    } {}
    : ( Vec Expr ) targets ( vec_new [Expr] )
    \ ( __check_target p e )
    ( vec_push [Expr] targets e )
    ~ \ ( __accept p @ Tok { TComma } ) {
        : Expr t \ ( __suffixed p )
        \ ( __check_target p t )
        ( vec_push [Expr] targets t )
        ? > + . p depth ( vec_len [Expr] targets ) MAX_DEPTH {
            ^ ( __fail [Stat] p `too many targets in an assignment (C stack overflow)` )
        } {}
    }
    \ ( __need p @ Tok { TAssign } `'='` )
    : ( Vec Expr ) vals \ ( __exprs p )
    ^ @ !Stat String { T @ Stat { SAssign @ AssignStat { targets vals line . . p lx last } } }
}
