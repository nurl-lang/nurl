// arith.nu — arithmetic and order on numbers.

$ `stdlib/std/float.nu`
$ `value.nu`
$ `code.nu`

: | NumPair {
    Ints i i
    Floats f f
    NotNums
}

@ num_pair Value a Value b → NumPair {
    ?? a {
        Int x → ?? b {
            Int y → @ NumPair { Ints x y }
            Num y → @ NumPair { Floats # f x y }
            _ → @ NumPair { NotNums }
        }
        Num x → ?? b {
            Int y → @ NumPair { Floats x # f y }
            Num y → @ NumPair { Floats x y }
            _ → @ NumPair { NotNums }
        }
        _ → @ NumPair { NotNums }
    }
}

// Floor division and its remainder; y is not 0.
@ int_div i x i y → i {
    ? == y -1 { ^ - 0 x } {}
    : i q / x y
    ? & < ^^ x y 0 != * q y x { ^ - q 1 } {}
    ^ q
}

@ int_mod i x i y → i {
    ? == y -1 { ^ 0 } {}
    : i r % x y
    ? & != r 0 < ^^ r y 0 { ^ + r y } {}
    ^ r
}

@ flt_mod f x f y → f {
    : f r % x y
    ? ? > r 0.0 < y 0.0 & < r 0.0 != y r { ? ? > r 0.0 T > y 0.0 { ^ + r y } {} } {}
    ^ r
}

// Logical; a negative count shifts the other way, 64 or more gives 0.
@ shift_left i x i n → i {
    ? <= n -64 { ^ 0 } {}
    ? >= n 64 { ^ 0 } {}
    ? >= n 0 { ^ << x n } {}
    ^ # i >> # u64 x - 0 n
}

@ shift_right i x i n → i {
    ? <= n -64 { ^ 0 } {}
    ? >= n 64 { ^ 0 } {}
    ^ ( shift_left x - 0 n )
}

@ arith_int i op i x i y → Value {
    ? == op A_ADD { ^ @ Value { Int + x y } } {}
    ? == op A_SUB { ^ @ Value { Int - x y } } {}
    ? == op A_MUL { ^ @ Value { Int * x y } } {}
    ? == op A_MOD { ^ @ Value { Int ( int_mod x y ) } } {}
    ? == op A_IDIV { ^ @ Value { Int ( int_div x y ) } } {}
    ? == op A_BAND { ^ @ Value { Int & x y } } {}
    ? == op A_BOR { ^ @ Value { Int | x y } } {}
    ? == op A_BXOR { ^ @ Value { Int ^^ x y } } {}
    ? == op A_SHL { ^ @ Value { Int ( shift_left x y ) } } {}
    ? == op A_SHR { ^ @ Value { Int ( shift_right x y ) } } {}
    ? == op A_UNM { ^ @ Value { Int - 0 x } } {}
    ? == op A_BNOT { ^ @ Value { Int ~ x } } {}
    ^ ( arith_flt op # f x # f y )
}

@ flt_pow f x f y → f { ^ ? == y 2.0 * x x ( float_pow x y ) }

@ arith_flt i op f x f y → Value {
    ? == op A_ADD { ^ @ Value { Num + x y } } {}
    ? == op A_SUB { ^ @ Value { Num - x y } } {}
    ? == op A_MUL { ^ @ Value { Num * x y } } {}
    ? == op A_DIV { ^ @ Value { Num / x y } } {}
    ? == op A_MOD { ^ @ Value { Num ( flt_mod x y ) } } {}
    ? == op A_POW { ^ @ Value { Num ( flt_pow x y ) } } {}
    ? == op A_IDIV { ^ @ Value { Num ( float_floor / x y ) } } {}
    ? == op A_UNM { ^ @ Value { Num ~ x } } {}
    ^ @ Value { Nil }
}

@ is_bitop i op → b { ^ | & >= op A_BAND <= op A_SHR == op A_BNOT }

// ── Order between an integer and a float, exactly ───────────────────

@ __int_fits i x → b { ^ & >= x -9007199254740992 <= x 9007199254740992 }

@ int_lt_flt i x f y → b {
    ? ( __int_fits x ) { ^ < # f x y } {}
    ? >= y 9223372036854775808.0 { ^ T } {}
    ? > y -9223372036854775808.0 { ^ < x # i ( float_ceil y ) } {}
    ^ F
}

@ int_le_flt i x f y → b {
    ? ( __int_fits x ) { ^ <= # f x y } {}
    ? >= y 9223372036854775808.0 { ^ T } {}
    ? >= y -9223372036854775808.0 { ^ <= x # i ( float_floor y ) } {}
    ^ F
}

@ flt_lt_int f x i y → b {
    ? ( __int_fits y ) { ^ < x # f y } {}
    ? >= x 9223372036854775808.0 { ^ F } {}
    ? >= x -9223372036854775808.0 { ^ < # i ( float_floor x ) y } {}
    // (Below every integer, or NaN.)
    ^ < x 0.0
}

@ flt_le_int f x i y → b {
    ? ( __int_fits y ) { ^ <= x # f y } {}
    ? >= x 9223372036854775808.0 { ^ F } {}
    ? > x -9223372036854775808.0 { ^ <= # i ( float_ceil x ) y } {}
    ^ < x 0.0
}
