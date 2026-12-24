// binding_given_a_lend_that_cannot_be_copied_further_on_in_a_loop_pushed_into_a_vec: `: ~ D w ( mk )  ~ … { <take w>  = w . h d }`, D with a `% Drop` of its own, `w` pushed into a Vec: from the second round on `h` keeps the value
// Closed (AGORA-1508): refused; a D cannot be copied, and its drop flag, known at run time only, cannot stop the taker.
// main 3986f4e: accepted; the D was released twice.
// map: §7.6 | A1 | rejected | - | AGORA-1508: a `: ~` binding given a lend with no copy by an `=` further on in the loop, pushed into a Vec, is refused
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { String q i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

: H { D d i n }

@ mk i n → D { ^ @ D { ( string_from `a string that is long` ) n } }

@ eat sink D a → i { ^ . a n }

@ main → i {
    : H h @ H { ( mk 1 ) 7 }
    : ~ H hf @ H { ( mk 2 ) 8 }
    : ( Vec D ) kp ( vec_new [D] )
    : ~ D w ( mk 3 )
    : ~ i k 0
    ~ < k 2 {
        ( vec_push [D] kp w )
        = w . h d
        = k + k 1
    }
    ( nurl_println_int + . hf n ( vec_len [D] kp ) )
    ^ 0
}
