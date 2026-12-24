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
    EIndex IndexExpr
    ECall CallExpr
    EMethod MethodExpr
    EFunc FuncAst
    EBin BinExpr
    EUn UnExpr
    ETable TableExpr
    EParen ParenExpr
}

: IndexExpr { Expr obj Expr key i line }

: CallExpr { Expr f ( Vec Expr ) args i line }

: MethodExpr { Expr obj ( Rc LStr ) name ( Vec Expr ) args i line }

: | BinOp {
    BAdd BSub BMul BMod BPow BDiv BIDiv BBand BBor BBxor BShl BShr
    BConcat BEq BLt BLe BNe BGt BGe BAnd BOr
}

: BinExpr { BinOp op Expr l Expr r i line }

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
