// ast.nu — a parsed Lua function. Names are resolved while parsing: a
// variable is a number in its function's table of variables, and one that
// an inner function uses is marked captured there.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `value.nu`

: | Expr {
    ENil
    ETrue
    EFalse
    EVararg
    EInt i
    EFlt f
    EStr ( Rc LStr )
    ELocal i
    EUp i
    EChain ChainExpr
    EFunc FuncAst
    EUn UnExpr
    ETable TableExpr
    EParen ParenExpr
}

// What leans to the left: `a.b[c](d):e()` and `a + b - c and d`. Each link takes
// the value of all before it, so that link k's value is the base's and that of
// links 1 to k. As a tree this would be as deep as a program's longest chain,
// which nothing bounds, and so would be every walk of it, its release too; what
// leans to the right and what stands in parentheses is a tree, whose depth the
// parser bounds (MAX_DEPTH).
: ChainExpr { Expr base ( Vec Link ) links }

: | Link {
    LIndex IndexLink
    LCall CallLink
    LMethod MethodLink
    LBin BinLink
}

: IndexLink { Expr key i line }

: CallLink { ( Vec Expr ) args i line }

: MethodLink { ( Rc LStr ) name ( Vec Expr ) args i line }

: | BinOp {
    BAdd BSub BMul BMod BPow BDiv BIDiv BBand BBor BBxor BShl BShr
    BConcat BEq BLt BLe BNe BGt BGe BAnd BOr
}

: BinLink { BinOp op Expr r i line }

: | UnOp { UNeg UBNot UNot ULen }

: UnExpr { UnOp op Expr e i line }

// An item has no key, a field has one.
: TableItem { ? Expr key Expr val }

: TableExpr { ( Vec TableItem ) items i line }

// ( e ): one value of a call or `...`.
: ParenExpr { Expr e }

: Block { ( Vec Stat ) stats }

: | Stat {
    SLocal LocalStat
    SAssign AssignStat
    SCall CallStat
    SDo Block
    SWhile WhileStat
    SRepeat WhileStat
    SIf IfStat
    SForNum ForNumStat
    SForIn ForInStat
    SLocalFunc LocalFuncStat
    SReturn ReturnStat
    SBreak i
    SGoto GotoStat
    SLabel GotoStat
}

: LocalStat { ( Vec i ) vars ( Vec Expr ) vals i line }

// `end` is the line of the last token: the one a store is on.
: AssignStat { ( Vec Expr ) targets ( Vec Expr ) vals i line i end }

: CallStat { Expr call i line }

: WhileStat { Expr cond Block body i line i end_line }

// One block for each condition, and one more for `else`.
// `thens` are the lines of the `then`s.
: IfStat { ( Vec Expr ) conds ( Vec Block ) blocks ( Vec i ) lines ( Vec i ) thens }

: ForNumStat { i var Expr from Expr to ? Expr step Block body i line i end_line }

: ForInStat { ( Vec i ) vars ( Vec Expr ) vals Block body i line i end_line }

: LocalFuncStat { i var FuncAst f i line }

: ReturnStat { ( Vec Expr ) vals i line }

: GotoStat { String name i line }

: | Attrib { Plain Const ToClose }

: VarInfo {
    String name
    Attrib attrib
}

: FuncAst {
    ( Vec VarInfo ) vars
    // For each variable, 1 when an inner function uses it.
    ( Vec i ) captured
    // The upvalues; `idx` is a variable of the function around, or one of
    // its upvalues.
    ( Vec UpDesc ) ups
    Block body
    i nparams
    b vararg
    i line
    i last_line
}

// `e` with one more link.
@ expr_link sink Expr e sink Link l → Expr {
    ?? e {
        EChain x → {
            ( vec_push [Link] . x links l )
            ^ e
        }
        _ → {}
    }
    // (most have one link or two)
    : ( Vec Link ) links ( vec_with_cap_packed [Link] 2 )
    ( vec_push [Link] links l )
    ^ @ Expr { EChain @ ChainExpr { e links } }
}

// Whether the last link of a chain is a call, or an index.
@ expr_is_call Expr e → b {
    ^ ?? e {
        EChain x → ?? ( vec_at [Link] . x links - ( vec_len [Link] . x links ) 1 ) { LCall _l → T LMethod _l → T _ → F }
        _ → F
    }
}

@ expr_is_index Expr e → b {
    ^ ?? e {
        EChain x → ?? ( vec_at [Link] . x links - ( vec_len [Link] . x links ) 1 ) { LIndex _l → T _ → F }
        _ → F
    }
}
