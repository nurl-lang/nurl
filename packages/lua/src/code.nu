// code.nu — the register bytecode: its instructions and the compiled
// function that holds them.
//
// R is a register of the running function, K one of its constants, U one
// of its upvalues. A register whose variable a closure captured holds a
// box (`Ref`), which GetRef and SetRef go through.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `value.nu`

: | Op {
    Move  // R[a] = R[b]
    LoadK  // R[a] = K[b]
    LoadI  // R[a] = integer b
    LoadNil  // R[a] … R[a + b - 1] = nil
    LoadBool  // R[a] = b
    MkRef  // R[a] = a new box holding R[a]
    GetRef  // R[a] = box R[b]
    SetRef  // box R[a] = R[b]
    GetUp  // R[a] = U[b]
    SetUp  // U[a] = R[b]
    GetTabUp  // R[a] = U[b][K[c]], K[c] a string
    SetTabUp  // U[a][K[b]] = R[c]
    GetTab  // R[a] = R[b][R[c]]
    GetField  // R[a] = R[b][K[c]], K[c] a string
    GetInt  // R[a] = R[b][integer c]
    SetTab  // R[a][R[b]] = R[c]
    SetField  // R[a][K[b]] = R[c]
    SetInt  // R[a][integer b] = R[c]
    NewTab  // R[a] = {}, room for b array items and c fields
    SelfOp  // R[a + 1] = R[b]; R[a] = R[b][K[c]]
    SetList  // R[a][c + k] = R[a + k], k = 1 … b (b < 0: up to the top)
    Arith  // R[a] = R[b] op R[c], op in d
    ArithK  // R[a] = R[b] op K[c], op in d
    Add Sub Mul Div Mod IDiv  // R[a] = R[b] op R[c]
    AddK SubK MulK DivK ModK IDivK  // R[a] = R[b] op K[c]; d: K[c] op R[b]
    Unm Not Len BNot  // R[a] = op R[b]
    Concat  // R[a] = R[b] .. … .. R[b + c - 1]
    Jmp  // to d, as every jump
    Test  // if truthy(R[a]) == b, jump
    TestSet  // if truthy(R[b]) == c { R[a] = R[b]; jump }
    Eq Lt Le  // if (R[a] op R[b]) == c, jump
    EqK  // if (R[a] == K[b]) == c, jump
    LtK LeK GtK GeK  // if (R[a] op K[b]) == c, jump; K[b] a number
    Call  // R[a] … = R[a](R[a + 1] … b of them), c results; < 0: to the top
    TailCall  // return R[a](R[a + 1] … b of them)
    Return  // return R[a] … b of them; c: variables to close
    Return0 Return1
    ForPrep  // R[a] … R[a + 2] = start, limit, step; jump when it runs 0 times
    ForLoop  // step the loop, jump while it goes on
    TForCall  // R[a + 4] … = R[a](R[a + 1], R[a + 2]), b results
    TForLoop  // if R[a + 4] != nil { R[a + 2] = R[a + 4]; jump }
    MkClosure  // R[a] = function P[b]
    Vararg  // R[a] … = ..., b of them; < 0: all
    Tbc  // R[a] is a variable to close
    Close  // close the variables from R[a] on
}

: Ins {
    Op op
    i a
    i b
    i c
    i d
}

: UpDesc {
    String name
    // T: register `idx` of the function around, F: its upvalue `idx`.
    b in_stack
    i idx
}

// The register a local variable is in, from instruction `from` up to
// `to`, for messages and `debug`.
: LocVar {
    String name
    i reg
    i from
    i to
}

: Proto {
    ( Vec Ins ) code
    ( Vec Value ) ks
    ( Vec ( Rc Proto ) ) protos
    ( Vec UpDesc ) ups
    ( Vec i ) lines
    ( Vec LocVar ) locs
    // The chunk's name as it was given, and as messages show it.
    ( Rc LStr ) source
    ( Rc LStr ) short
    i nparams
    b vararg
    i nregs
    i line
    i last_line
}

// The arithmetic operations, as `Arith` numbers them.
: i A_ADD 0
: i A_SUB 1
: i A_MUL 2
: i A_MOD 3
: i A_POW 4
: i A_DIV 5
: i A_IDIV 6
: i A_BAND 7
: i A_BOR 8
: i A_BXOR 9
: i A_SHL 10
: i A_SHR 11
: i A_UNM 12
: i A_BNOT 13

// The instruction a number names (`# i op` is its number).
@ op_at i k → Op {
    : [Op all [Op |
    @ Op { Move } @ Op { LoadK } @ Op { LoadI } @ Op { LoadNil }
    @ Op { LoadBool } @ Op { MkRef } @ Op { GetRef } @ Op { SetRef }
    @ Op { GetUp } @ Op { SetUp } @ Op { GetTabUp } @ Op { SetTabUp }
    @ Op { GetTab } @ Op { GetField } @ Op { GetInt } @ Op { SetTab }
    @ Op { SetField } @ Op { SetInt } @ Op { NewTab } @ Op { SelfOp }
    @ Op { SetList } @ Op { Arith } @ Op { ArithK } @ Op { Add }
    @ Op { Sub } @ Op { Mul } @ Op { Div } @ Op { Mod }
    @ Op { IDiv } @ Op { AddK } @ Op { SubK } @ Op { MulK }
    @ Op { DivK } @ Op { ModK } @ Op { IDivK } @ Op { Unm }
    @ Op { Not } @ Op { Len } @ Op { BNot } @ Op { Concat }
    @ Op { Jmp } @ Op { Test } @ Op { TestSet } @ Op { Eq }
    @ Op { Lt } @ Op { Le } @ Op { EqK } @ Op { LtK }
    @ Op { LeK } @ Op { GtK } @ Op { GeK } @ Op { Call }
    @ Op { TailCall } @ Op { Return } @ Op { Return0 } @ Op { Return1 }
    @ Op { ForPrep } @ Op { ForLoop } @ Op { TForCall } @ Op { TForLoop }
    @ Op { MkClosure } @ Op { Vararg } @ Op { Tbc } @ Op { Close }
    ]
    ? & >= k 0 < k . all length { ^ . all k } {}
    ^ @ Op { Return0 }
}
