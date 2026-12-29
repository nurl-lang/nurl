// fs_match.nu — std/fs.nu: a name against a pattern, and how much of a text a
// pattern takes from its front and from its end.
//
// Every pattern of up to three of the tokens below, with every name of up to
// four bytes, against the definition written out: a star is tried at every
// split. The definition takes a time that is a power of the length for each
// star more; the library's matcher takes at most length times pattern, which
// the last lines see: they would not come to an end otherwise.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`

@ tokens → ( Vec String ) { ^ ( string_split ( string_from `a b * ? [ab] [!a] [b-c] [*]` ) ` ` ) }

// Does the class `t`, or a single byte, hold `c`?
@ holds s t i c → b {
    ? != 0 ( nurl_str_eq t `?` ) { ^ T } {}
    ? != 0 ( nurl_str_eq t `[ab]` ) { ^ | == c 97 == c 98 } {}
    ? != 0 ( nurl_str_eq t `[!a]` ) { ^ != c 97 } {}
    ? != 0 ( nurl_str_eq t `[b-c]` ) { ^ | == c 98 == c 99 } {}
    ? != 0 ( nurl_str_eq t `[*]` ) { ^ == c 42 } {}
    ^ == c ( nurl_str_get t 0 )
}

// The definition: tokens `pick` from the k-th on against name[from..to).
@ takes ( Vec String ) ts ( Vec i ) pick i k s name i from i to → b {
    ? == k ( vec_len [i] pick ) { ^ == from to } {}
    : s t ( string_data ( vec_at [String] ts ( vec_at [i] pick k ) ) )
    ? != 0 ( nurl_str_eq t `*` ) {
        : ~ i j from
        ~ <= j to {
            ? ( takes ts pick + k 1 name j to ) { ^ T } {}
            = j + j 1
        }
        ^ F
    } {}
    ? >= from to { ^ F } {}
    ^ & ( holds t ( nurl_str_get name from ) ) ( takes ts pick + k 1 name + from 1 to )
}

@ names → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ( vec_push [String] out ( string_new ) )
    : ~ i at_ 0
    ~ < at_ ( vec_len [String] out ) {
        : String n ( string_clone ( vec_at [String] out at_ ) )
        ? < ( string_len n ) 4 {
            : ~ i c 0
            ~ < c 3 {
                : String m ( string_clone n )
                ( string_push_char m ( nurl_str_get `ab*` c ) )
                ( vec_push [String] out m )
                = c + c 1
            }
        } {}
        = at_ + at_ 1
    }
    ^ out
}

@ main → i {
    : ( Vec String ) ts ( tokens )
    : ( Vec String ) ns ( names )
    : i nt ( vec_len [String] ts )
    : ~ i cases 0
    : ~ i hits 0
    : ~ i wrong 0
    : ~ i code 0
    // `code` counts the patterns in base nt + 1, 0 for no token there.
    ~ < code * * + nt 1 + nt 1 + nt 1 {
        : ( Vec i ) pick ( vec_new [i] )
        : String p ( string_new )
        : ~ i rest code
        ~ > rest 0 {
            : i d - % rest + nt 1 1
            ? >= d 0 {
                ( vec_push [i] pick d )
                ( string_append p ( vec_at [String] ts d ) )
            } {}
            = rest / rest + nt 1
        }
        : ~ i k 0
        ~ < k ( vec_len [String] ns ) {
            : s name ( string_data ( vec_at [String] ns k ) )
            : i n ( nurl_str_len name )
            : ~ i front_short -1 : ~ i front_long -1
            : ~ i end_short -1 : ~ i end_long -1
            : ~ i j 0
            ~ <= j n {
                ? ( takes ts pick 0 name 0 j ) { ? < front_short 0 { = front_short j } {} = front_long j } {}
                ? ( takes ts pick 0 name - n j n ) { ? < end_short 0 { = end_short j } {} = end_long j } {}
                = j + j 1
            }
            : s pat ( string_data p )
            : b whole == front_long n
            ? whole { = hits + hits 1 } {}
            ? | | != whole ( fs_match pat name ) | != front_short ( fs_match_prefix pat name F ) != front_long ( fs_match_prefix pat name T )
            | != end_short ( fs_match_suffix pat name F ) != end_long ( fs_match_suffix pat name T ) {
                = wrong + wrong 1
                ( nurl_print pat ) ( nurl_print ` against ` ) ( nurl_println name )
            } {}
            = cases + cases 1
            = k + k 1
        }
        = code + code 1
    }
    ( nurl_print_int cases ) ( nurl_print ` cases, ` ) ( nurl_print_int hits ) ( nurl_print ` match, ` ) ( nurl_print_int wrong ) ( nurl_println ` wrong` )
    // A class that does not end matches nothing, not even its own text.
    ( nurl_println ? | ( fs_match `[a` `[a` ) | ( fs_match `a[b` `ab` ) >= ( fs_match_prefix `a*[b` `ab` T ) 0 `match` `no match` )
    : String long ( string_repeat ( string_from `a` ) 20000 )
    ( nurl_println ? ( fs_match `*a*a*a*a*a*a*a*b` ( string_data long ) ) `match` `no match` )
    ( nurl_print_int ( fs_match_prefix `*a*a*a*a*b` ( string_data long ) T ) ) ( nurl_println `` )
    ( nurl_print_int ( fs_match_suffix `a*a*a*` ( string_data long ) F ) ) ( nurl_println `` )
    ^ 0
}
