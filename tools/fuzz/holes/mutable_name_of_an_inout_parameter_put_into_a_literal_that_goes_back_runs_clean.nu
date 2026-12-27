// mutable_name_of_an_inout_parameter_put_into_a_literal_that_goes_back_runs_clean: `: ~ ?H v a  ^ @ B { v 1 }`, `a` an `inout` parameter and H with a destructor and no copy; the caller gives its binding another value after.
// Guard for AGORA-1868: the literal was refused as one that borrows from `a`, which gives its value away through `v` and leaves the caller's place empty.
// map: §7.6 | A2 | runs-clean | - | a `: ~` name of an `inout` parameter hands its value into a literal, as it does to a `sink`
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { ? H f i k }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `a text long enough for the heap` ) } } }

@ us ? H x → i { ^ ?? x { T q → . q n F → 0 } }

@ f inout ? H a → B {
    : ~ ? H v a
    ^ @ B { v 1 }
}

@ main → i {
    : ~ ? H p ( mk 1 )
    : B z ( f p )
    = p ( mk 5 )
    ( nurl_println_int + * 10 ( us . z f ) ( us p ) )
    ^ 0
}
