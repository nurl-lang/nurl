// (AGORA-1187) A slice parameter of numbers the function only reads, its
// length and its elements (`.slice .int`, a view: `.slen`, `.sat`), handed
// a slice literal's buffer viewed; the literal's own length read too.

@ total [i src → i {
    : i n . src length
    : ~ i s 0
    : ~ i k 0
    ~ < k n {
        : i v . src k
        = s + s v
        = k + k 1
    }
    ^ s
}

@ last [i src → i {
    : i n . src length
    ? == n 0 { ^ -1 } {}
    : i k - n 1
    : i v . src k
    ^ v
}

@ main → i {
    : [i xs [i | 1 2 3]
    : [i ys [i | 7 8]
    : i nx . xs length
    ( nurl_println_int ( total xs ) )
    ( nurl_println_int ( last ys ) )
    ( nurl_println_int nx )
    ^ 0
}
