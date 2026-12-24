// nurl_str_find_from against a search written out here: needles of 0 to 9
// bytes in haystacks of up to 41 over one to three letters, so that most
// places almost match, from each of the first nine bytes, so that the
// search starts at every distance from a word's; and one needle that a
// long run of one letter only just misses.

$ `stdlib/core/string.nu`

@ slow_find s h i from s n → i {
    : i hl ( nurl_str_len h )
    : i nl ( nurl_str_len n )
    : ~ i at from
    ~ <= + at nl hl {
        : ~ i k 0
        ~ & < k nl == ( nurl_str_get h + at k ) ( nurl_str_get n k ) { = k + k 1 }
        ? == k nl { ^ at } {}
        = at + at 1
    }
    ^ -1
}

@ letters u64 seed i n u64 kinds → String {
    : String out ( string_new )
    : ~ u64 x seed
    : ~ i k 0
    ~ < k n {
        = x + * x 6364136223846793005 1442695040888963407
        ( string_push_char out + 97 # i % >> x 33 kinds )
        = k + k 1
    }
    ^ out
}

@ main → i {
    : ~ i asked 0
    : ~ i hits 0
    : ~ i wrong 0
    : ~ i seed 1
    ~ < seed 200 {
        : u64 kinds # u64 + 1 % seed 3
        : String hay ( letters # u64 seed % * seed 7 42 kinds )
        : ~ i nl 0
        ~ < nl 10 {
            : String needle ( letters # u64 + * seed 1000 nl nl kinds )
            : ~ i from 0
            ~ & < from 9 <= from ( string_len hay ) {
                : i want ( slow_find ( string_data hay ) from ( string_data needle ) )
                : i got ( nurl_str_find_from ( string_data hay ) from ( string_data needle ) )
                = asked + asked 1
                ? >= want 0 { = hits + hits 1 } {}
                ? != want got { = wrong + wrong 1 } {}
                = from + from 1
            }
            = nl + nl 1
        }
        = seed + seed 1
    }
    ( nurl_print `asked ` ) ( nurl_println_int asked )
    ( nurl_print `found ` ) ( nurl_println_int hits )
    ( nurl_print `wrong ` ) ( nurl_println_int wrong )
    // a…ab in a…a, and in a…ab
    : String many ( letters 1 5000 1 )
    : String near ( letters 1 600 1 )
    ( string_push_char near 98 )
    ( nurl_println_int ( nurl_str_find ( string_data many ) ( string_data near ) ) )
    ( string_push_char many 98 )
    ( nurl_println_int ( nurl_str_find ( string_data many ) ( string_data near ) ) )
    // bytes past 127
    : s tail ( nurl_str_cat `ääkköset ` `öljyä öljyyn` )
    ( nurl_println_int ( nurl_str_find tail `öljyy` ) )
    ( nurl_println_int ( nurl_str_find tail `ö` ) )
    ( nurl_println_int ( nurl_str_find tail `õ` ) )
    ^ 0
}
