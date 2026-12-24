// pattern.nu — Lua patterns.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `value.nu`

: i CAP_UNFINISHED -1
: i CAP_POSITION -2

: i MAX_CAPTURES 32

: i MAX_MATCH_DEPTH 200

: Matcher {
    ( Slice u ) src
    ( Slice u ) pat
    i nsrc
    i npat
    // The captures: where each starts, and its length or CAP_*.
    ( Vec i ) start
    ( Vec i ) len
    i depth
    // What is wrong with the pattern, empty when nothing is.
    String err
}

@ matcher_new ( Slice u ) src ( Slice u ) pat → Matcher {
    ^ @ Matcher {
        src pat ( slice_len [u] src ) ( slice_len [u] pat ) ( vec_new [i] ) ( vec_new [i] ) 0 ( string_new )
    }
}

@ matcher_reset inout Matcher m → v {
    ( vec_clear [i] . m start )
    ( vec_clear [i] . m len )
    = . m depth 0
}

@ __bad inout Matcher m s msg → i {
    ? == 0 ( string_len . m err ) { = . m err ( string_from msg ) } {}
    ^ -1
}

@ __ok Matcher m → b { ^ == 0 ( string_len . m err ) }

@ __p Matcher m i at → i { ^ ( slice_byte . m pat at ) }

// The end of the single-character class that starts at p.
@ __class_end inout Matcher m i p → i {
    ? >= p . m npat { ^ ( __bad m `malformed pattern (missing arguments to '%')` ) } {}
    : i c ( __p m p )
    : ~ i q + p 1
    ? == c 37 {
        ? >= q . m npat { ^ ( __bad m `malformed pattern (ends with '%')` ) } {}
        ^ + q 1
    } {}
    ? == c 91 {
        ? == ( __p m q ) 94 { = q + q 1 } {}
        : ~ b first T
        ~ | first != ( __p m q ) 93 {
            ? >= q . m npat { ^ ( __bad m `malformed pattern (missing ']')` ) } {}
            : i d ( __p m q )
            = q + q 1
            ? == d 37 {
                ? >= q . m npat { ^ ( __bad m `malformed pattern (missing ']')` ) } {}
                = q + q 1
            } {}
            = first F
        }
        ? >= q . m npat { ^ ( __bad m `malformed pattern (missing ']')` ) } {}
        ^ + q 1
    } {}
    ^ q
}

@ __between i c i lo i hi → b { ^ & >= c lo <= c hi }

@ is_punct_byte i c → b { ^ & & > c 32 < c 127 ! | ( __between c 48 57 ) | ( __between c 65 90 ) ( __between c 97 122 ) }

// Whether c is of the class a letter names (`%a`).
@ __in_class i c i cl → b {
    : i l | cl 32
    : ~ b r F
    ? == l 122 { = r == c 0 } {
        ? == l 97 { = r | ( __between c 65 90 ) ( __between c 97 122 ) } {
            ? == l 100 { = r ( __between c 48 57 ) } {
                ? == l 108 { = r ( __between c 97 122 ) } {
                    ? == l 115 { = r | == c 32 ( __between c 9 13 ) } {
                        ? == l 117 { = r ( __between c 65 90 ) } {
                            ? == l 119 { = r | ( __between c 48 57 ) | ( __between c 65 90 ) ( __between c 97 122 ) } {
                                ? == l 120 { = r | ( __between c 48 57 ) | ( __between c 65 70 ) ( __between c 97 102 ) } {
                                    ? == l 112 { = r ( is_punct_byte c ) } {
                                        ? == l 99 { = r | < c 32 == c 127 } {
                                            ? == l 103 { = r ( __between c 33 126 ) } {
                                                ^ == cl c
                                            } } } } } } } } } } }
    ^ ? ( __between cl 65 90 ) ! r r
}

@ __in_set Matcher m i c i p i ec → b {
    : ~ i q + p 1
    : ~ b sig T
    ? == ( __p m q ) 94 { = sig F = q + q 1 } {}
    ~ < q ec {
        : i d ( __p m q )
        ? == d 37 {
            ? ( __in_class c ( __p m + q 1 ) ) { ^ sig } {}
            = q + q 2
        } {
            ? & == ( __p m + q 1 ) 45 < + q 2 ec {
                ? ( __between c d ( __p m + q 2 ) ) { ^ sig } {}
                = q + q 3
            } {
                ? == d c { ^ sig } {}
                = q + q 1
            }
        }
    }
    ^ ! sig
}

@ __single Matcher m i si i p i ep → b {
    ? >= si . m nsrc { ^ F } {}
    : i c ( slice_byte . m src si )
    : i d ( __p m p )
    ? == d 46 { ^ T } {}
    ? == d 37 { ^ ( __in_class c ( __p m + p 1 ) ) } {}
    ? == d 91 { ^ ( __in_set m c p - ep 1 ) } {}
    ^ == d c
}

// Match the pattern from p on against the source from s on: the end of
// the match, or -1.
@ do_match inout Matcher m i s0 i p0 → i {
    = . m depth + . m depth 1
    ? > . m depth MAX_MATCH_DEPTH { ^ ( __bad m `pattern too complex` ) } {}
    : i r ( __match m s0 p0 )
    = . m depth - . m depth 1
    ^ r
}

@ __match inout Matcher m i s0 i p0 → i {
    : ~ i s0i s0
    : ~ i p p0
    ~ < p . m npat {
        : i c ( __p m p )
        ? == c 40 {
            ? == ( __p m + p 1 ) 41 { ^ ( __start_capture m s0i + p 2 CAP_POSITION ) } {}
            ^ ( __start_capture m s0i + p 1 CAP_UNFINISHED )
        } {}
        ? == c 41 { ^ ( __end_capture m s0i + p 1 ) } {}
        ? & == c 36 == + p 1 . m npat { ^ ? == s0i . m nsrc s0i -1 } {}
        ? == c 37 {
            : i d ( __p m + p 1 )
            ? == d 98 {
                = s0i ( __balance m s0i + p 2 )
                ? < s0i 0 { ^ -1 } {}
                = p + p 4
                continue
            } {}
            ? == d 102 {
                = p + p 2
                ? != ( __p m p ) 91 { ^ ( __bad m `missing '[' after '%f' in pattern` ) } {}
                : i ep ( __class_end m p )
                ? < ep 0 { ^ -1 } {}
                : i before ? == s0i 0 0 ( slice_byte . m src - s0i 1 )
                : i here ( slice_byte . m src s0i )
                ? & ! ( __in_set m before p - ep 1 ) ( __in_set m here p - ep 1 ) { = p ep continue } {}
                ^ -1
            } {}
            ? ( ch_digit d ) {
                = s0i ( __back_reference m s0i d )
                ? < s0i 0 { ^ -1 } {}
                = p + p 2
                continue
            } {}
        } {}
        : i ep ( __class_end m p )
        ? < ep 0 { ^ -1 } {}
        : i e ( __p m ep )
        ? & == e 63 < ep . m npat {
            ? ( __single m s0i p ep ) {
                : i r ( do_match m + s0i 1 + ep 1 )
                ? | >= r 0 ! ( __ok m ) { ^ r } {}
            } {}
            = p + ep 1
            continue
        } {}
        ? & == e 43 < ep . m npat { ^ ? ( __single m s0i p ep ) ( __max_expand m + s0i 1 p ep ) -1 } {}
        ? & == e 42 < ep . m npat { ^ ( __max_expand m s0i p ep ) } {}
        ? & == e 45 < ep . m npat { ^ ( __min_expand m s0i p ep ) } {}
        ? ! ( __single m s0i p ep ) { ^ -1 } {}
        = s0i + s0i 1
        = p ep
    }
    ^ s0i
}

@ __max_expand inout Matcher m i si i p i ep → i {
    : ~ i k 0
    ~ ( __single m + si k p ep ) { = k + k 1 }
    ~ >= k 0 {
        : i r ( do_match m + si k + ep 1 )
        ? | >= r 0 ! ( __ok m ) { ^ r } {}
        = k - k 1
    }
    ^ -1
}

@ __min_expand inout Matcher m i si0 i p i ep → i {
    : ~ i si si0
    ~ T {
        : i r ( do_match m si + ep 1 )
        ? | >= r 0 ! ( __ok m ) { ^ r } {}
        ? ( __single m si p ep ) { = si + si 1 } { ^ -1 }
    }
    ^ -1
}

@ __start_capture inout Matcher m i si i p i what → i {
    ? >= ( vec_len [i] . m start ) MAX_CAPTURES { ^ ( __bad m `too many captures` ) } {}
    ( vec_push [i] . m start si )
    ( vec_push [i] . m len what )
    : i n ( vec_len [i] . m start )
    : i r ( do_match m si p )
    ? < r 0 {
        ( vec_truncate [i] . m start - n 1 )
        ( vec_truncate [i] . m len - n 1 )
    } {}
    ^ r
}

@ __end_capture inout Matcher m i si i p → i {
    : ~ i l - ( vec_len [i] . m len ) 1
    ~ & >= l 0 != ( vec_at [i] . m len l ) CAP_UNFINISHED { = l - l 1 }
    ? < l 0 { ^ ( __bad m `invalid pattern capture` ) } {}
    ( vec_put [i] . m len l - si ( vec_at [i] . m start l ) )
    : i r ( do_match m si p )
    ? & < r 0 < l ( vec_len [i] . m len ) { ( vec_put [i] . m len l CAP_UNFINISHED ) } {}
    ^ r
}

@ __balance inout Matcher m i si i p → i {
    ? >= + p 1 . m npat { ^ ( __bad m `malformed pattern (missing arguments to '%b')` ) } {}
    ? >= si . m nsrc { ^ -1 } {}
    : i open ( __p m p )
    : i shut ( __p m + p 1 )
    ? != ( slice_byte . m src si ) open { ^ -1 } {}
    : ~ i deep 1
    : ~ i k + si 1
    ~ < k . m nsrc {
        : i c ( slice_byte . m src k )
        ? == c shut {
            = deep - deep 1
            ? == deep 0 { ^ + k 1 } {}
        } { ? == c open { = deep + deep 1 } {} }
        = k + k 1
    }
    ^ -1
}

@ __back_reference inout Matcher m i si i d → i {
    : i l - d 49
    ? | | < l 0 >= l ( vec_len [i] . m len ) == ( vec_at [i] . m len ? & >= l 0 < l ( vec_len [i] . m len ) l 0 ) CAP_UNFINISHED {
        : String e ( string_from `invalid capture index %` )
        ( string_push_int e + l 1 )
        ^ ( __bad m ( string_data e ) )
    } {}
    : i from ( vec_at [i] . m start l )
    : i n ( vec_at [i] . m len l )
    ? > n - . m nsrc si { ^ -1 } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte . m src + from k ) ( slice_byte . m src + si k ) { ^ -1 } {}
        = k + k 1
    }
    ^ + si n
}

// Whether a pattern is plain text.
@ no_specials ( Slice u ) p → b {
    : ~ i k 0
    ~ < k ( slice_len [u] p ) {
        : i c ( slice_byte p k )
        ? | | | == c 94 == c 36 | == c 42 == c 43 | | == c 63 == c 46 | == c 40 | == c 41 | == c 91 | == c 93 | == c 37 == c 45 { ^ F } {}
        = k + k 1
    }
    ^ T
}
