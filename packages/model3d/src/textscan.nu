// model3d/textscan.nu — numbers and lines read out of a text's bytes.
//
//   : TxTens t ( _tx_tens )
//   : ~ i at 0
//   : f x ( _tx_num b t at )    // `at` moves past the number, or stays: none
//
// What the text formats share. A number is read eight digits at a step and is
// the double nearest to what is written, as float_parse_slice gives it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/float.nu`

// Powers of ten: as whole numbers up to 10^8, as doubles up to 10^22 (where
// they are exact).
: TxTens { ( Vec i ) whole ( Vec f ) real }

@ _tx_tens → TxTens {
    : ( Vec i ) w ( vec_new [i] )
    : ( Vec f ) r ( vec_new [f] )
    : ~ i p 1
    : ~ i k 0
    ~ <= k 18 {
        ? <= k 8 { ( vec_push [i] w p ) } {}
        ( vec_push [f] r # f p )
        = p * p 10
        = k + k 1
    }
    ( vec_push [f] r 1.0e19 ) ( vec_push [f] r 1.0e20 ) ( vec_push [f] r 1.0e21 ) ( vec_push [f] r 1.0e22 )
    ^ @ TxTens { w r }
}

inline @ _tx_digit i c → b { ^ & >= c 48 <= c 57 }

// Past blanks: spaces, tabs and carriage returns.
inline @ _tx_blank ( Slice u ) b inout i at → v {
    ~ T {
        : i c ( slice_byte b at )
        ? | | == c 32 == c 9 == c 13 { = at + at 1 } { ^ }
    }
}

// Past blanks and ends of lines.
inline @ _tx_space ( Slice u ) b inout i at → v {
    ~ T {
        : i c ( slice_byte b at )
        ? | == c 32 & >= c 9 <= c 13 { = at + at 1 } { ^ }
    }
}

// The start of the next line: past the first line feed at or after `at`.
@ _tx_next_line ( Slice u ) b i from → i {
    : i n ( slice_len [u] b )
    : ~ i k from
    : v128 lf ( nurl_v128_bcast8 10 )
    ~ <= + k 16 n {
        : u64 m ( nurl_v128_eqmask8 ( slice_v128 b k ) lf )
        ? != m # u64 0 { ^ + + k # i ( nurl_ctz m ) 1 } {}
        = k + k 16
    }
    ~ < k n {
        ? == ( slice_byte b k ) 10 { ^ + k 1 } {}
        = k + k 1
    }
    ^ n
}

// The digits at `k`, at most eight, as a number; `took` says how many.
inline @ __tx_eight ( Slice u ) b i k inout i took → i {
    : u64 x ^^ # u64 ( slice_u64_le b k ) # u64 0x3030303030303030
    // a byte that is no digit now has a high nibble, or is more than 9
    : u64 bad & | x + x # u64 0x7676767676767676 # u64 0x8080808080808080
    : i n ? == bad # u64 0 8 >> # i ( nurl_ctz bad ) 3
    = took n
    ? == n 0 { ^ 0 } {}
    : u64 d << x - 64 * 8 n
    : u64 p2 & + * d # u64 10 >> d 8 # u64 0x00FF00FF00FF00FF
    : u64 p4 & + * p2 # u64 100 >> p2 16 # u64 0x0000FFFF0000FFFF
    ^ # i & + * p4 # u64 10000 >> p4 32 # u64 0xFFFFFFFF
}

// The number at `at` (past blanks before it). Where there is none `at` stays
// where the blanks end and a NaN comes back; a written `nan` moves it.
inline @ _tx_num ( Slice u ) b TxTens t inout i at → f {
    ( _tx_blank b at )
    : i from at
    : ~ i k from
    : i c0 ( slice_byte b k )
    ? | == c0 45 == c0 43 { = k + k 1 } {}
    ? > + k 40 ( slice_len [u] b ) { ^ ( _tx_num_slow b at ) } {}
    : ( Slice i ) ten ( slice_from_vec [i] . t whole )
    : ~ i took 0
    : ~ i m ( __tx_eight b k took )
    : ~ i digits took
    = k + k took
    ? == took 8 {
        : i m2 ( __tx_eight b k took )
        = m + * m ( slice_at [i] ten took ) m2
        = digits + digits took
        = k + k took
    } {}
    : ~ i e 0
    ? == ( slice_byte b k ) 46 {
        = k + k 1
        : i m3 ( __tx_eight b k took )
        = m + * m ( slice_at [i] ten took ) m3
        = digits + digits took
        = k + k took
        = e - 0 took
        ? & == took 8 < digits 17 {
            : i m4 ( __tx_eight b k took )
            = m + * m ( slice_at [i] ten took ) m4
            = digits + digits took
            = k + k took
            = e - e took
        } {}
    } {}
    : i c ( slice_byte b k )
    // (what follows a number that ends here is a blank, a slash or a bracket;
    // digits left over, an exponent or a letter are the long way's)
    ? | | | == digits 0 >= m 9007199254740992 > digits 18 | | ( _tx_digit c ) >= c 65 == c 46 { ^ ( _tx_num_slow b at ) } {}
    = at k
    : f v ? == e 0 # f m / # f m ( slice_at [f] ( slice_from_vec [f] . t real ) - 0 e )
    ^ ? == c0 45 - 0.0 v v
}

// How long the number at `k` is as it is written, 0 where there is none.
@ __tx_extent ( Slice u ) b i from → i {
    : ~ i k from
    : i c0 ( slice_byte b k )
    ? | == c0 45 == c0 43 { = k + k 1 } {}
    : i c1 | ( slice_byte b k ) 32
    ? | == c1 110 == c1 105 {
        // nan, inf, infinity, and what follows in brackets: nan(ind)
        ~ & >= | ( slice_byte b k ) 32 97 <= | ( slice_byte b k ) 32 122 { = k + k 1 }
        ^ - k from
    } {}
    : ~ i digits 0
    ~ ( _tx_digit ( slice_byte b k ) ) { = k + k 1 = digits + digits 1 }
    ? == ( slice_byte b k ) 46 {
        = k + k 1
        ~ ( _tx_digit ( slice_byte b k ) ) { = k + k 1 = digits + digits 1 }
    } {}
    ? == digits 0 { ^ 0 } {}
    : i ce | ( slice_byte b k ) 32
    ? | == ce 101 == ce 100 {
        : ~ i j + k 1
        : i cs ( slice_byte b j )
        ? | == cs 45 == cs 43 { = j + j 1 } {}
        ? ( _tx_digit ( slice_byte b j ) ) {
            ~ ( _tx_digit ( slice_byte b j ) ) { = j + j 1 }
            = k j
        } {}
    } {}
    ^ - k from
}

@ _tx_num_slow ( Slice u ) b inout i at → f {
    : i n ( __tx_extent b at )
    ? == n 0 { ^ ( float_nan ) } {}
    : ( Slice u ) w ( slice_window [u] b at n )
    : ~ f v ( float_nan )
    ?? ( float_parse_slice w ) {
        T x → { = v x }
        F _ → {
            : i c1 | ( slice_byte w ? | == ( slice_byte w 0 ) 45 == ( slice_byte w 0 ) 43 1 0 ) 32
            ? | == c1 110 == c1 105 {
                ? == c1 105 { = v ? == ( slice_byte w 0 ) 45 / -1.0 0.0 / 1.0 0.0 } {}
            } {
                // `1.`, `.5`, a `d` for the exponent, a value past what a
                // double holds: the nearest there is
                : ~ String s ( string_new )
                : ~ i k 0
                ~ < k n {
                    : i c ( slice_byte w k )
                    ? == c 43 {
                        ? > ( string_len s ) 0 { ( string_push_char s c ) } {}
                    } {
                        ? & == c 46 ! ( _tx_digit ( slice_byte w - k 1 ) ) { ( string_push_char s 48 ) } {}
                        ( string_push_char s ? == | c 32 100 101 c )
                        ? & == c 46 ! ( _tx_digit ( slice_byte w + k 1 ) ) { ( string_push_char s 48 ) } {}
                    }
                    = k + k 1
                }
                = v ( slice_parse_float ( string_bytes s ) )
            }
        }
    }
    = at + at n
    ^ v
}

// The whole number at `at` (past blanks); `at` stays where there is none. One
// past 18 digits is held to the largest that has them.
inline @ _tx_int ( Slice u ) b inout i at → i {
    ( _tx_blank b at )
    : ~ i k at
    : i c0 ( slice_byte b k )
    ? | == c0 45 == c0 43 { = k + k 1 } {}
    : i d0 k
    : ~ i m 0
    ~ T {
        : i c ( slice_byte b k )
        ? ( _tx_digit c ) { = m ? > m 99999999999999999 999999999999999999 + * m 10 - c 48 = k + k 1 } { break }
    }
    ? == k d0 { ^ 0 } {}
    = at k
    ^ ? == c0 45 - 0 m m
}

// Do the bytes at `at` spell `word`?
@ _tx_is ( Slice u ) b i at s word → b {
    : ( Slice u ) w ( slice_of_str word )
    : i n ( slice_len [u] w )
    ? > + at n ( slice_len [u] b ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte b + at k ) ( slice_byte w k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Is the view the word?
@ _tx_eq ( Slice u ) v s word → b { ^ & == ( slice_len [u] v ) ( nurl_str_len word ) ( _tx_is v 0 word ) }

// The word at `at` (past blanks), up to a blank or the line's end.
@ _tx_word ( Slice u ) b inout i at → ( Slice u ) {
    ( _tx_blank b at )
    : i from at
    ~ > ( slice_byte b at ) 32 { = at + at 1 }
    ^ ( slice_window [u] b from - at from )
}

// What is left of the line, without the blanks around it.
@ _tx_rest ( Slice u ) b inout i at → ( Slice u ) {
    ( _tx_blank b at )
    : i from at
    : i next ( _tx_next_line b at )
    : ~ i to next
    ~ & > to from <= ( slice_byte b - to 1 ) 32 { = to - to 1 }
    = at next
    ^ ( slice_window [u] b from - to from )
}

// What a thing in a scene is called: at most NAME_MOST bytes of it, ended between two
// letters. A file may use one name thousands of times, and each thing keeps its own.
: i NAME_MOST 1000

// How many bytes a name takes that is kept so: what a reader charges for each copy of one.
@ _tx_name_room i len → i { ^ + 48 ? < len NAME_MOST len NAME_MOST }

@ _tx_name ( Slice u ) v → String {
    : ~ i n ( slice_len [u] v )
    ? > n NAME_MOST {
        = n NAME_MOST
        ~ & > n 0 == & ( slice_byte v n ) 192 128 { = n - n 1 }
    } {}
    ^ ( string_from_slice v 0 n )
}

@ _tx_string ( Slice u ) v → String { ^ ( string_from_slice v 0 ( slice_len [u] v ) ) }

// The shortest text that reads back as the same 32-bit float (nine digits always
// do, and mostly fewer).
@ _tx_push_f32 String o f32 x TxTens t → v {
    : f v # f x
    : f a ( float_abs v )
    ? & == v ( float_floor v ) < a 1.0e9 {
        ? & == v 0.0 < / 1.0 v 0.0 { ( string_push_char o 45 ) } {}
        ( string_push_int o # i v )
        ^
    } {}
    ? & > a 1.0e-6 < a 1.0e9 {} { ( string_push_float o v ) ^ }
    : ( Slice f ) real ( slice_from_vec [f] . t real )
    // how many places after the point make six digits
    : ~ i places 5
    : ~ f top 10.0
    ~ >= a top { = top * top 10.0 = places - places 1 }
    ~ < a / top 10.0 { = top / top 10.0 = places + places 1 }
    ? < places 0 { = places 0 } {}
    : ~ i left 4
    ~ > left 0 {
        : f ten ( slice_at [f] real places )
        : f m ( float_round * a ten )
        ? == # f32 / m ten # f32 a {
            ? < v 0.0 { ( string_push_char o 45 ) } {}
            ( __tx_push_point o # i m places )
            ^
        } {}
        = places + places 1
        = left - left 1
    }
    ( string_push_float o v )
}

// m / 10^places, without the zeros at its end.
@ __tx_push_point String o i m0 i places0 → v {
    : ~ i m m0
    : ~ i places places0
    ~ & > places 0 == 0 % m 10 { = m / m 10 = places - places 1 }
    : ~ i ten 1
    : ~ i k 0
    ~ < k places { = ten * ten 10 = k + k 1 }
    ( string_push_int o / m ten )
    ? == places 0 { ^ } {}
    ( string_push_char o 46 )
    : ~ i rest % m ten
    ~ > ten 1 {
        = ten / ten 10
        ( string_push_char o + 48 / rest ten )
        = rest % rest ten
    }
}

// Is the text in units of 16 bits? 1: the low byte first, 2: the high one; 0: no.
@ _tx_wide ( Slice u ) b → i {
    : i a ( slice_byte b 0 )
    : i c ( slice_byte b 1 )
    ^ ? & == a 255 == c 254 1 ? & == a 254 == c 255 2 0
}

// The same text in UTF-8, without the mark at its beginning.
@ _tx_narrow ( Slice u ) b → ( Vec u ) {
    : i lo ? == ( _tx_wide b ) 1 0 1
    : i n ( slice_len [u] b )
    // bounded: the text once more
    : ( Vec u ) o ( vec_with_cap [u] n )
    : ~ i k 2
    ~ < + k 1 n {
        : ~ i c | ( slice_byte b + k lo ) << ( slice_byte b + k - 1 lo ) 8
        = k + k 2
        ? & == & c 64512 55296 < + k 1 n {
            : i d | ( slice_byte b + k lo ) << ( slice_byte b + k - 1 lo ) 8
            ? == & d 64512 56320 { = c + 65536 | << & c 1023 10 & d 1023 = k + k 2 } {}
        } {}
        ? < c 128 { ( vec_push [u] o # u c ) } ? < c 2048 {
            ( vec_push [u] o # u | 192 >> c 6 ) ( vec_push [u] o # u | 128 & c 63 )
        } ? < c 65536 {
            ( vec_push [u] o # u | 224 >> c 12 ) ( vec_push [u] o # u | 128 & >> c 6 63 ) ( vec_push [u] o # u | 128 & c 63 )
        } {
            ( vec_push [u] o # u | 240 >> c 18 ) ( vec_push [u] o # u | 128 & >> c 12 63 ) ( vec_push [u] o # u | 128 & >> c 6 63 ) ( vec_push [u] o # u | 128 & c 63 )
        }
    }
    ^ o
}

// Is it UTF-8?
@ _tx_is_utf8 ( Slice u ) b → b {
    : i n ( slice_len [u] b )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte b k )
        : i more ? < c 128 0 ? & >= c 194 <= c 223 1 ? == & c 240 224 2 ? & >= c 240 <= c 244 3 -1
        ? | < more 0 >= + k more n { ^ F } {}
        : ~ i j 1
        ~ <= j more { ? != & ( slice_byte b + k j ) 192 128 { ^ F } {} = j + j 1 }
        // no longer than need be, no half of a pair, none past the last
        : i d ( slice_byte b + k 1 )
        ? | | & == c 224 < d 160 & == c 237 > d 159 | & == c 240 < d 144 & == c 244 > d 143 { ^ F } {}
        = k + + k 1 more
    }
    ^ T
}

// A name as UTF-8: one in another code is taken for Latin-1.
@ _tx_clean ( Slice u ) b → String {
    // bounded: one name or line
    ? ( _tx_is_utf8 b ) { ^ ( _tx_string b ) } {}
    : ~ String o ( string_new )
    : ~ i k 0
    ~ < k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        ? < c 128 { ( string_push_char o c ) } { ( string_push_char o | 192 >> c 6 ) ( string_push_char o | 128 & c 63 ) }
        = k + k 1
    }
    ^ o
}
