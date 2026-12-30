// diag_operand_left_over_at_the_end.nu — an operand left over behind the last
// statement of a function that returns nothing: it was taken for the value the
// body ends with, which nobody gets, and nothing was said (AGORA-2093). In the
// Game Boy emulator a status register kept bits it should have lost.
: P { i a }

unsafe @ indexed * u m → v { = . m 1 # u & # i . m 1 255 0xFC }

@ field inout P p → v { = . p a & . p a 255 7 }

@ whole i y → v { : ~ i x y = x & x 255 7 }

@ named i y i z → v { : ~ i x y = x & x 255 z }

@ call i y → v { ( whole y ) 7 }

@ alone → v { 7 }

@ in_a_closure → v {
    : ~ i n 0
    : ( @ v ) f \ → v { = n + n 1 7 }
    ( f )
}

// (The last value of a function that returns one is its result.)
@ result i y → i { ? > y 1 { 7 } { 8 } }

@ main → i { ^ 0 }
