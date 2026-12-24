// tests/symbol.nu — the symbols of an ELF file.

$ `stdlib/core/slice.nu`

@ le ( Slice u ) f i o i n → i {
    : ~ i x 0
    : ~ i k 0
    ~ < k n { = x | x << # i ( slice_at [u] f + o k ) * k 8 = k + k 1 }
    ^ x
}

// the value of a symbol, -1 when the file has none of that name
@ symbol ( Slice u ) f s name → i {
    : i shoff ( le f 40 8 )
    : i shnum ( le f 60 2 )
    : ~ i k 0
    ~ < k shnum {
        : i sh + shoff * k 64
        = k + k 1
        ? != ( le f + sh 4 4 ) 2 { continue } {}
        : i at ( le f + sh 24 8 )
        : i size ( le f + sh 32 8 )
        : i strs ( le f + + shoff * ( le f + sh 40 4 ) 64 24 8 )
        : ~ i o at
        ~ < o + at size {
            ? ( named f + strs ( le f o 4 ) name ) { ^ ( le f + o 8 8 ) } {}
            = o + o 24
        }
    }
    ^ -1
}

@ named ( Slice u ) f i o s name → b {
    : ( Slice u ) want ( slice_of_str name )
    : i n ( slice_len [u] want )
    : ~ i k 0
    ~ < k n { ? != # i ( slice_at [u] f + o k ) ( slice_byte want k ) { ^ F } {} = k + k 1 }
    ^ == # i ( slice_at [u] f + o n ) 0
}
