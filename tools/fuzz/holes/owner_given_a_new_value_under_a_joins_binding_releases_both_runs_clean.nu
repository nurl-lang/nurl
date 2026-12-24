// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `e` holds `h`'s value where `c` does. `h` is then given a new one, on
// every run, on some, or in a loop: `e` keeps the old value and releases it
// when its block ends, and `h` keeps the new one.
// map: §7.6 | A2 | runs-clean | - | a join's binding returns an owner's value only where the owner still holds it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { String t i n }

: | E { One String Two i }

@ ms i k → String {
    : ~ String s ( string_from `a text of its own, number ` )
    ( string_push_int s k )
    ^ s
}

@ len s x i k → i { ^ ? ( nurl_str_eq x ( string_data ( ms k ) ) ) 0 1 }

@ text b c → i {
    : ~ String h ( ms 1 )
    : ~ String other ( ms 2 )
    : ~ i bad 0
    {
        : String e ? c h other
        = h ( ms 3 )
        = bad + bad ( len ( string_data e ) ? c 1 2 )
    }
    ^ + bad + ( len ( string_data h ) 3 ) ( len ( string_data other ) 2 )
}

@ record b c b d → i {
    : ~ H h @ H { ( ms 1 ) 1 }
    : ~ H other @ H { ( ms 2 ) 2 }
    : ~ i bad 0
    {
        : H e ? c h other
        ? d { = h @ H { ( ms 3 ) 3 } } {}
        = bad + bad ( len ( string_data . e t ) ? c 1 2 )
    }
    ^ + bad ( len ( string_data . h t ) ? d 3 1 )
}

@ option b c → i {
    : ~ ? String h @ ?String { T ( ms 1 ) }
    : ~ ? String other @ ?String { F }
    : ~ i bad 0
    {
        : ?String e ? c other h
        : ~ i k 0
        ~ < k 2 {
            = h @ ?String { T ( ms + 3 k ) }
            = k + k 1
        }
        = bad + bad ?? e { T s → ( len ( string_data s ) 1 ) F → ? c 0 1 }
    }
    ^ + bad ?? h { T s → ( len ( string_data s ) 4 ) F → 1 }
}

@ choice b c → i {
    : ~ E h @ E { One ( ms 1 ) }
    : ~ i bad 0
    {
        : E e ? c h h
        = h @ E { Two 7 }
        = bad + bad ?? e { One s → ( len ( string_data s ) 1 ) Two n → 1 }
    }
    ^ + bad ?? h { One s → 1 Two n → - n 7 }
}

@ list b c → i {
    : ~ ( Vec String ) h ( vec_new [String] )
    ( vec_push [String] h ( ms 1 ) )
    : ~ ( Vec String ) other ( vec_new [String] )
    : ~ i bad 0
    {
        : ( Vec String ) e ? c h other
        = h ( vec_new [String] )
        = bad + bad ? == ( vec_len [String] e ) ? c 1 0 0 1
    }
    ^ + bad ( vec_len [String] h )
}

@ both b c → i {
    ^ + + + ( text c ) + ( record c T ) ( record c F ) ( option c ) + ( choice c ) ( list c )
}

@ main → i {
    : i bad + ( both T ) ( both F )
    ? != bad 0 { ( nurl_eprintln `probe check failed: a value is not the one it was given` ) ^ 1 } {}
    ^ 0
}
