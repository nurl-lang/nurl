// Test: a variable of 64 bits that a mask keeps below 2^32 is one of 32 in the
// compiled code (__mask_lower), and says the same numbers: also one that only
// looks like it, by a value that is too large, negative, or not known, on one of
// its ways, or because its address goes somewhere. mask_low_bits_ir.sh counts the
// narrow ones against the line above each function.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ out s what i x → v {
    ( nurl_print what )
    ( nurl_print ` ` )
    ( nurl_println ( nurl_str_int x ) )
}

// Kept below 2^32 by every step.
// narrow: 1
@ lcg u64 seed i n → u64 {
    : ~ u64 s & seed 0xffffffff
    : ~ i k 0
    ~ < k n { = s & + * s 1664525 1013904223 0xffffffff = k + k 1 }
    ^ s
}

// Signed: the same.
// narrow: 1
@ lcg_i i seed i n → i {
    : ~ i s & seed 0xffffffff
    : ~ i k 0
    ~ < k n { = s & + * s 1664525 1013904223 0xffffffff = k + k 1 }
    ^ s
}

// The first value is whatever is handed in.
// narrow: 0
@ from_outside i seed i n → i {
    : ~ i s seed
    : ~ i k 0
    ~ < k n { = s & + * s 3 1 0xffffffff = k + k 1 }
    ^ s
}

// One way gives it a bit more.
// narrow: 0
@ now_and_then i n → i {
    : ~ i s 1
    : ~ i most 0
    : ~ i k 0
    ~ < k n {
        = s & + * s 1664525 1013904223 0xffffffff
        ? == 0 % k 5 { = s + s 4294967296 } {}
        ? > s most { = most s } {}
        = k + k 1
    }
    ^ ^^ s most
}

// …or a negative number.
// narrow: 0
@ below_zero i n → i {
    : ~ i s 7
    : ~ i sum 0
    : ~ i k 0
    ~ < k n {
        = s & * s 48271 0x7fffffff
        ? == 0 % k 3 { = s -5 } {}
        = sum + sum s
        = k + k 1
    }
    ^ sum
}

// …or 2^32 itself.
// narrow: 0
@ the_edge i n → i {
    : ~ i s 0xffffffff
    : ~ i k 0
    ~ < k n {
        = s & + s 1 0xffffffff
        ? == s 0 { = s 0x100000000 } {}
        = k + k 1
    }
    ^ s
}

// From one variable to the next, round in a circle; two of them may grow, and
// the one that is masked does not.
// narrow: 1
@ round_about i n b large → i {
    : ~ i a 1
    : ~ i c 2
    : ~ i e 3
    : ~ i k 0
    ~ < k n {
        : i was a
        = a & + * c 5 1 0xffffffff
        = c e
        = e ? large + was 0x1000000000 was
        = k + k 1
    }
    ^ ^^ a ^^ << c 1 << e 2
}

// Halves, joined and shifted: each below 2^32.
// narrow: 2
@ halves u64 x i n → u64 {
    : ~ u64 hi >> x 32
    : ~ u64 lo & + x 0 0xffffffff
    : ~ i k 0
    ~ < k n {
        : u64 was hi
        = hi & + * hi 0x9e3779b9 lo 0xffffffff
        = lo ^^ | was 1 >> lo 3
        = k + k 1
    }
    ^ | << hi 32 lo
}

// Its address goes elsewhere: another function changes it.
@ bump inout i x → v { = x + x 0x100000000 }

// narrow: 0
@ changed_elsewhere i n → i {
    : ~ i s 1
    : ~ i k 0
    ~ < k n {
        = s & + * s 17 3 0xffffffff
        ? == k - n 1 { ( bump s ) } {}
        = k + k 1
    }
    ^ s
}

// Captured by a closure.
// narrow: 0
@ captured i n → i {
    : ~ i s 1
    : ( @ i i ) step \ i by → i { = s & + * s 69069 by 0xffffffff ^ s }
    : ~ i last 0
    : ~ i k 0
    ~ < k n { = last ( step k ) = k + k 1 }
    ^ last
}

// A signed comparison, a division and a shift of what it is.
// narrow: 1
@ used i n → i {
    : ~ i s 0xdeadbeef
    : ~ i t 0
    : ~ i k 0
    ~ < k n {
        = s & - * s 5 9 0xffffffff
        = t + t ? > s 0x7fffffff / s 3 - 0 s
        = t ^^ t << s 7
        = k + k 1
    }
    ^ t
}

// A mask that keeps more than 32 bits, and one that keeps the upper ones.
// narrow: 0
@ other_masks i n → i {
    : ~ i a 1
    : ~ i c 1
    : ~ i k 0
    ~ < k n {
        = a & + * a 0x10001 7 0x1ffffffff
        = c & + * c 0x10001 7 0xffffffff00000000
        = c | c 1
        = k + k 1
    }
    ^ ^^ a c
}

@ main → i {
    ( out `lcg` # i ( lcg 123456789 100 ) )
    ( out `lcg from above` # i ( lcg 0xfedcba9876543210 100 ) )
    ( out `lcg_i` ( lcg_i -1 100 ) )
    ( out `from_outside, no step` ( from_outside -3 0 ) )
    ( out `from_outside, no step, large` ( from_outside 0x7fffffffffffffff 0 ) )
    ( out `from_outside` ( from_outside -3 9 ) )
    ( out `now_and_then` ( now_and_then 100 ) )
    ( out `below_zero` ( below_zero 100 ) )
    ( out `the_edge` ( the_edge 1 ) )
    ( out `the_edge again` ( the_edge 2 ) )
    ( out `round_about` ( round_about 50 F ) )
    ( out `round_about, large` ( round_about 50 T ) )
    ( out `halves` # i ( halves 0x0123456789abcdef 40 ) )
    ( out `changed_elsewhere` ( changed_elsewhere 5 ) )
    ( out `captured` ( captured 20 ) )
    ( out `used` ( used 64 ) )
    ( out `other_masks` ( other_masks 30 ) )
    ^ 0
}
