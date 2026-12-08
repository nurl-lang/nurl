// field_mixed_signedness_binop.nu — an operator on fields of an `i8` and a
// `u8` computes as the binary does, in the core IR too.
//
// NURL lets the two signednesses meet in one operator: both lower to `i8`,
// and the operator takes the unsigned family (`icmp u*`, `udiv`, `lshr`)
// when either operand is unsigned (docs/spec.md §4.1). So `== . x a . x b`
// with `a: i8 = -1` and `b: u8 = 255` compares two equal bytes: T.
//
// The values core IR (`nurlc --emit-core=values`) binds an operand of
// another integer type through a `conv` to the type the operator computes
// at, so nurl-cert's interpreter and the Lean model, which read both
// operands at one type, compute what the binary does. That was done for
// operands that are whole variables only: a field path (`v5/a`), at any
// depth, kept its own type, and the interpreter compared -1 with 255 (F),
// ordered them signed and shifted and divided signed. nurl-cert's
// interpreter now refuses such an IR rather than run it. tools/ncore/interp.sh
// runs this program through the interpreter and compares it with this
// golden.

: P { i8 a u8 b }
: W { P p i8 c }

@ show s name b v → v {
    ( nurl_print name )
    ? v { ( nurl_print `=T\n` ) } { ( nurl_print `=F\n` ) }
}

@ showi s name i v → v {
    ( nurl_print name ) ( nurl_print `=` ) ( nurl_print ( nurl_str_int v ) ) ( nurl_print `\n` )
}

@ main → i {
    : P x @ P { # i8 -1 # u8 255 }
    : W w @ W { @ P { # i8 -1 # u8 255 } # i8 3 }
    : i8 va # i8 -1
    : u8 vb # u8 255
    // (whole variables: converted before this fix too)
    ( show `var eq` == va vb )
    ( show `var lt` < va vb )
    // (fields of one struct)
    ( show `fld eq` == . x a . x b )
    ( show `fld ne` != . x a . x b )
    ( show `fld lt` < . x a . x b )
    ( show `fld gt` > . x b . x a )
    // (a field beside a whole variable, either side)
    ( show `fld var eq` == . x a vb )
    ( show `var fld eq` == va . x b )
    // (nested fields)
    ( show `nest eq` == . . w p a . . w p b )
    ( show `nest lt` < . . w p a . . w p b )
    // (a shift, a division and an addition: the unsigned family)
    ( showi `fld shr` # i >> . x a # u8 4 )
    ( showi `nest shr` # i >> . . w p a . w c )
    ( showi `fld shr u8` # i >> . x b . w c )
    ( showi `fld div` # i / . x a . x b )
    ( showi `fld add` # i + . x a . x b )
    // (a bitwise operator computes at its result's type, the operands'
    // signedness joined: an `i8` and a `u8` give a `u8`)
    ( showi `fld and` # i & . x a . x b )
    ( showi `fld or` # i | . x b . w c )
    ^ 0
}
