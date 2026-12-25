// diag_value_that_never_comes.nu — a binding's value is a block that returns,
// leaves the loop or stops the program: there is none (AGORA-1380). `: i a`
// with no value took the next line's `^ 0` for one.

@ block → i { : i y { ^ 5 } ^ y }

@ returned → i { : i y ^ 5 }

@ forgotten → i {
    : i a
    ^ 0
}

@ in_a_loop i n → i {
    : ~ i y 0
    ~ < y n { = y { break } }
    ^ y
}

@ assigned → i { : ~ i y 0 = y { ^ 5 } ^ y }

@ function → i { : ( @ i ) f { ^ 5 } ^ ( f ) }

@ main → i { ^ 0 }
