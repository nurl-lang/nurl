$ `stdlib/core/vec.nu`

// a struct of 64 leaves: nurlc passes it through memory, `ptr byval(%Big)
// align 8 %m.bv` (__bsv_types)
: Big { i a0 i a1 i a2 i a3 i a4 i a5 i a6 i a7 i a8 i a9 i a10 i a11 i a12 i a13 i a14 i a15 i a16 i a17 i a18 i a19 i a20 i a21 i a22 i a23 i a24 i a25 i a26 i a27 i a28 i a29 i a30 i a31 i a32 i a33 i a34 i a35 i a36 i a37 i a38 i a39 i a40 i a41 i a42 i a43 i a44 i a45 i a46 i a47 i a48 i a49 i a50 i a51 i a52 i a53 i a54 i a55 i a56 i a57 i a58 i a59 i a60 i a61 i a62 i a63 }

// a loop over a Vec it borrows, beside such a struct: its body takes the
// control block (AGORA-1165) and the struct's memory as the wrapper's
// header has it, attributes and all
@ heavy ( Vec i ) v Big m → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k ( vec_len [i] v ) {
        = s + + s ( vec_at [i] v k ) . m a3
        = k + k 1
    }
    ^ s
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 4 )
    : Big b @ Big { 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 }
    ^ ( heavy v b )
}
