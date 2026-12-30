// mask_low_bits.nu — variables kept in range by a constant mask: the compiler
// works out which low bits one never has set and leaves them out of the mask
// (__mask_lower). Here what the functions give is printed;
// mask_low_bits_ir.sh reads the masks they were compiled to against the line
// above each.

$ `stdlib/core/string.nu`

// A multiple of 16 stays one, and so does what is made of it.
// masks: 48 63 48
@ groups i key → i {
    : ~ i g & key 48
    : ~ i sum 0
    : ~ i round 0
    ~ < round 4 {
        : ~ i lane 0
        ~ < lane 16 { = sum + * sum 3 & + g lane 63 = lane + lane 1 }
        = g & + g 16 63
        = round + round 1
    }
    ^ sum
}

// Each way keeps it a multiple of 8.
// masks: 56 56 248
@ two_ways u64 key → i {
    : ~ u64 g & key 56
    : ~ i round 0
    ~ < round 5 {
        = g ? == 0 % round 2 & + g 24 63 & - g 8 255
        = round + round 1
    }
    ^ # i g
}

// Through a second variable, a product and a shift: 4 after all.
// masks: 252 124
@ through i n → i {
    : ~ i a * n 12
    : ~ i b << n 3
    : ~ i round 0
    ~ < round 3 {
        = b & + a 4 255
        = a & + b 8 127
        = round + round 1
    }
    ^ + * a 1000 b
}

// Begun with an odd number.
// masks: 63
@ odd_start i key → i {
    : ~ i g key
    : ~ i round 0
    ~ < round 3 { = g & + g 16 63 = round + round 1 }
    ^ g
}

// One way takes an odd step.
// masks: 48 63 63
@ odd_step i key → i {
    : ~ i g & key 48
    : ~ i round 0
    ~ < round 5 {
        ? == round 2 { = g & + g 5 63 } { = g & + g 16 63 }
        = round + round 1
    }
    ^ g
}

// Its value is another's, which has every bit.
// masks: 48 63
@ handed i key i other → i {
    : ~ i g & key 48
    : ~ i round 0
    ~ < round 3 {
        ? == round 1 { = g other } { = g & + g 16 63 }
        = round + round 1
    }
    ^ g
}

@ bump inout i x → v { = x + x 1 }

// Its address goes to a function that may write any number.
// masks: 48 63
@ lent i key → i {
    : ~ i g & key 48
    : ~ i round 0
    ~ < round 3 {
        ( bump g )
        = g & + g 16 63
        = round + round 1
    }
    ^ g
}

@ main → i {
    : ~ i k 0
    ~ < k 200 {
        ( nurl_print ( nurl_str_int ( groups k ) ) ) ( nurl_print ` ` )
        ( nurl_print ( nurl_str_int ( two_ways # u64 k ) ) ) ( nurl_print ` ` )
        ( nurl_print ( nurl_str_int ( through k ) ) ) ( nurl_print ` ` )
        ( nurl_print ( nurl_str_int ( odd_start k ) ) ) ( nurl_print ` ` )
        ( nurl_print ( nurl_str_int ( odd_step k ) ) ) ( nurl_print ` ` )
        ( nurl_print ( nurl_str_int ( handed k + k 7 ) ) ) ( nurl_print ` ` )
        ( nurl_println_int ( lent k ) )
        = k + k 29
    }
    ^ 0
}
