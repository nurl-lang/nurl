// Constant folding, as the reference does it: an operation of two numbers is
// their result as soon as it is read. Done here and not when code is made, a
// chain of n operations asks n times whether an operand is a number, and not
// each operation for all that stands left of it.

$ `value.nu`
$ `code.nu`
$ `ast.nu`
$ `arith.nu`

// `l op r`, folded when both are numbers and the result is one that a program
// may keep as a constant.
@ expr_bin BinOp op sink Expr l sink Expr r i line → Expr {
    : i a ( arith_of op )
    ? >= a 0 {
        ?? ( __number r ) {
            T y → {
                ?? ( __number l ) {
                    T x → { ?? ( __constant ( __fold a x y ) ) { T e → { ^ e } F → {} } }
                    F → {}
                }
            }
            F → {}
        }
    } {}
    ^ ( expr_link l @ Link { LBin @ BinLink { op r line } } )
}

@ expr_un UnOp op sink Expr e i line → Expr {
    ?? ( __number e ) {
        T x → {
            : Value v ?? op {
                UNeg → ?? x { Int n → @ Value { Int - 0 n } Num y → ? != y 0.0 @ Value { Num ~ y } @ Value { Nil } _ → @ Value { Nil } }
                UBNot → ?? x { Int n → @ Value { Int ~ n } _ → @ Value { Nil } }
                _ → @ Value { Nil }
            }
            ?? ( __constant v ) { T k → { ^ k } F → {} }
        }
        F → {}
    }
    ^ @ Expr { EUn @ UnExpr { op e line } }
}

@ __number Expr e → ?Value {
    ^ ?? e {
        EInt n → @ ?Value { T @ Value { Int n } }
        EFlt x → @ ?Value { T @ Value { Num x } }
        _ → @ ?Value { F }
    }
}

@ __constant Value v → ?Expr {
    ^ ?? v {
        Int n → @ ?Expr { T @ Expr { EInt n } }
        Num x → @ ?Expr { T @ Expr { EFlt x } }
        _ → @ ?Expr { F }
    }
}

// Two numerals' result, nil where only the program may compute it.
@ __fold i op Value a Value c → Value {
    ?? ( num_pair a c ) {
        Ints x y → {
            ? & == y 0 | == op A_MOD == op A_IDIV { ^ @ Value { Nil } } {}
            : Value r ( arith_int op x y )
            ?? r { Num z → { ? | ( float_is_nan z ) == z 0.0 { ^ @ Value { Nil } } {} } _ → {} }
            ^ r
        }
        Floats x y → {
            ? ( is_bitop op ) { ^ @ Value { Nil } } {}
            : Value r ( arith_flt op x y )
            ?? r { Num z → { ? | ( float_is_nan z ) == z 0.0 { ^ @ Value { Nil } } {} } _ → {} }
            ^ r
        }
        NotNums → { ^ @ Value { Nil } }
    }
}

@ arith_of BinOp op → i {
    ^ ?? op {
        BAdd → A_ADD
        BSub → A_SUB
        BMul → A_MUL
        BMod → A_MOD
        BPow → A_POW
        BDiv → A_DIV
        BIDiv → A_IDIV
        BBand → A_BAND
        BBor → A_BOR
        BBxor → A_BXOR
        BShl → A_SHL
        BShr → A_SHR
        _ → -1
    }
}
