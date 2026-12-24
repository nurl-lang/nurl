// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `b` borrows its value where no arm ran, and owns it on the other runs. What is
// stored into a field of it is its own on both, and is released with it once;
// what stood there before is its owner's.
// map: §7.6 | A2 | runs-clean | - | a field given to a copy that borrows on some runs only is released once, and its old value by its owner (AGORA-1748)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i made 0
: ~ i ended 0

: In { String s i k }

: P { String a ? String o In q i n }

: W { P p i z }

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text of its own, long enough ` ( nurl_str_int n ) ) ) }

@ digit String s → i { ^ - ( nurl_str_get ( string_data s ) 31 ) 48 }

@ mk i n → P { ^ @ P { ( text n ) @ ?String { T ( text n ) } @ In { ( text n ) n } n } }

@ sees P x → i { ^ + * 100 ( digit . x a ) + * 10 ?? . x o { T s → ( digit s ) F → 0 } ( digit . . x q s ) }

@ eat sink String s → i { ^ ( digit s ) }

@ id P q → P { ^ q }

@ want i got i n s what → v {
    ? != got n { ( nurl_eprintln ( nurl_str_cat4 `probe check failed: ` what ` gave ` ( nurl_str_int got ) ) ) } {}
}

@ a_string P p b c → i {
    : ~ P b ( id p )
    ? c { = b ( mk 7 ) } {}
    = . b a ( text 9 )
    ^ ( sees b )
}

@ an_option P p b c → i {
    : ~ P b p
    ? c { = b ( mk 7 ) } {}
    = . b o @ ?String { T ( text 9 ) }
    ^ ( sees b )
}

@ a_struct ( Vec P ) v b c → i {
    : ~ P b ( vec_at [P] v 0 )
    ? c {} { = b ( mk 7 ) }
    = . b q @ In { ( text 9 ) 1 }
    ^ ( sees b )
}

// (lent further down the loop: owned on the first round, a copy from there on)
@ in_a_loop ( Vec P ) v → i {
    : ~ P b ( mk 7 )
    : ~ i sum 0
    : ~ i k 0
    ~ < k 3 {
        = . b a ( text k )
        = sum + sum ( sees b )
        = b ( vec_at [P] v 0 )
        = k + k 1
    }
    ^ sum
}

@ longer P p String s → String { ^ ? > . p n 100 ( text 0 ) s }

// (beside another binding given what a call hands back)
@ beside P p b c → i {
    : ~ P b p
    ? c { = b ( mk 7 ) } {}
    : ~ String out ( text 1 )
    : ~ i k 0
    ~ < k 2 {
        = . b q @ In { ( text + 5 k ) 1 }
        = out ( longer b out )
        = k + k 1
    }
    ^ + * 1000 ( sees b ) ( digit out )
}

@ written_back inout W w b c → v {
    : P o ( mk 7 )
    : ~ P b . w p
    ? c { = b o } {}
    = . b q @ In { ( text 9 ) 1 }
    = . w p b
}

@ a_reader W w b c → i {
    : P o ( mk 7 )
    : ~ P b . w p
    ? c { = b o } {}
    : String r . b a
    = . b a ( text 9 )
    = b ( mk 8 )
    ^ + * 10 ( eat r ) ( digit . b a )
}

@ main → i {
    : P q ( mk 3 )
    ( want ( a_string q T ) 977 `a String, owned` )
    ( want ( a_string q F ) 933 `a String, lent` )
    ( want ( an_option q T ) 797 `an option, owned` )
    ( want ( an_option q F ) 393 `an option, lent` )
    : ( Vec P ) v ( vec_new [P] )
    ( vec_push [P] v ( mk 4 ) )
    ( want ( a_struct v F ) 779 `a struct, owned` )
    ( want ( a_struct v T ) 449 `a struct, lent` )
    ( want ( in_a_loop v ) + + 77 144 244 `a loop` )
    ( want ( sees ( vec_at [P] v 0 ) ) 444 `the element` )
    ( want ( beside q T ) 776001 `beside a string, owned` )
    ( want ( beside q F ) 336001 `beside a string, lent` )
    : ~ W w @ W { ( mk 5 ) 0 }
    ( written_back w F )
    ( want ( sees . w p ) 559 `written back` )
    ( written_back w T )
    ( want ( sees . w p ) 779 `written over` )
    ( want ( a_reader w T ) 78 `a reader, handed over` )
    ( want ( a_reader w F ) 78 `a reader, lent` )
    ( want ( sees . w p ) 779 `the field` )
    ( want ( sees q ) 333 `the parameter` )
    ^ 0
}
