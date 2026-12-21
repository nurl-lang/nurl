// regex_oracle.nu — random patterns over random texts, each answer of
// regex_find / find_caps / find_all / replace / split / test checked
// against the definition of a match: the leftmost start, and from it the
// longest end, at which the text between them matches whole. The oracle
// asks `regex_match` about every substring, so it shares neither the
// search for a start nor the scan's memory of dead states with what it
// checks. (No anchors: they hold at a substring's ends.) The generator is
// seeded, so the patterns are the same on every run.

$ `stdlib/core/io.nu`
$ `stdlib/ext/regex.nu`

: Rng { i x }

@ rnd inout Rng g i n → i {
    = . g x & + * . g x 1103515245 12345 2147483647
    ^ % >> . g x 12 n
}

@ gen_atom inout Rng g String out i depth → v {
    : i k ( rnd g ? > depth 0 13 9 )
    ? < k 5 {
        ( string_push_char out + 97 ( rnd g 3 ) )
        ^
    } {}
    ? < k 9 {
        ( string_push_str out ? == k 5 `.` ? == k 6 `[ab]` ? == k 7 `[^a]` `[\\Wb]` )
        ^
    } {}
    ( string_push_str out `(` )
    ( gen_alt g out - depth 1 )
    ( string_push_str out `)` )
}

@ gen_seq inout Rng g String out i depth → v {
    : i n ( rnd g 4 )
    : ~ i k 0
    ~ < k n {
        ( gen_atom g out depth )
        : i q ( rnd g 7 )
        ? < q 3 { ( string_push_str out ? == q 0 `*` ? == q 1 `+` `?` ) } {}
        = k + k 1
    }
}

@ gen_alt inout Rng g String out i depth → v {
    ( gen_seq g out depth )
    ~ == 0 ( rnd g 3 ) {
        ( string_push_str out `|` )
        ( gen_seq g out depth )
    }
}

@ gen_text inout Rng g i longest → String {
    : String out ( string_new )
    : i n ( rnd g longest )
    : i letters + 1 ( rnd g 4 )
    : ~ i k 0
    ~ < k n {
        : i c ( rnd g letters )
        ( string_push_char out ? == c 3 33 + 97 c )
        = k + k 1
    }
    ^ out
}

// The longest end of a match beginning at the first possible start at or
// past `from`, that start in `at`; -1 when there is none.
@ oracle Regex r ( Slice u ) t i from inout i at → i {
    = at from
    ~ <= at . t len {
        : ~ i end . t len
        ~ >= end at {
            : String part ( string_from_slice t at - end at )
            ? ( regex_match r ( string_data part ) ) { ^ end } {}
            = end - end 1
        }
        = at + at 1
    }
    ^ -1
}

// The captures of the match [at, end), found in that text alone.
@ caps_agree Regex r ( Slice u ) t i at i end ( Vec i ) slots → b {
    : String part ( string_from_slice t at - end at )
    : ( Vec i ) own ( vec_new [i] )
    ?? ( regex_find_caps r ( string_data part ) own ) { T _ → {} F _ → { ^ F } }
    ? != ( vec_len [i] own ) ( vec_len [i] slots ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [i] own ) {
        : i o ( vec_at [i] own k )
        ? != ( vec_at [i] slots k ) ? < o 0 o + o at { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The name of the first call that disagrees with the oracle, or "".
@ verdict Regex r String text → s {
    : s raw ( string_data text )
    : ( Slice u ) t ( slice_of_str raw )
    : ~ i at 0
    : i end ( oracle r t 0 at )
    ? != ( regex_test r raw ) >= end 0 { ^ `test` } {}
    ?? ( regex_find r raw ) {
        T m → { ? | != . m start at != + . m start . m len end { ^ `find` } {} }
        F _ → { ? >= end 0 { ^ `find` } {} }
    }
    ? >= end 0 {
        : ( Vec i ) slots ( vec_new [i] )
        ?? ( regex_find_caps r raw slots ) { T _ → {} F _ → { ^ `find_caps` } }
        ? ! ( caps_agree r t at end slots ) { ^ `captures` } {}
    } {}
    : ( Vec Match ) all ( regex_find_all r raw )
    : ( Vec String ) parts ( regex_split r raw )
    : String replaced ( string_new )
    : ~ i copied 0
    : ~ i from 0
    : ~ i cut 0
    : ~ i nparts 0
    : ~ i k 0
    ~ T {
        : i e ( oracle r t from at )
        ? < e 0 { break } {}
        ? >= k ( vec_len [Match] all ) { ^ `find_all (short)` } {}
        : Match m ( vec_at [Match] all k )
        ? | != . m start at != + . m start . m len e { ^ `find_all` } {}
        ( string_push_window replaced t copied - at copied )
        ( string_push_str replaced `<>` )
        = copied e
        ? > e at {
            : String want ( string_from_slice t cut - at cut )
            ? >= nparts ( vec_len [String] parts ) { ^ `split (short)` } {}
            ? ! ( string_eq want ( vec_at [String] parts nparts ) ) { ^ `split` } {}
            = nparts + nparts 1
            = cut e
        } {}
        = from ? > e at e + e 1
        = k + k 1
    }
    ? != k ( vec_len [Match] all ) { ^ `find_all (long)` } {}
    ( string_push_window replaced t copied - . t len copied )
    ? ! ( string_eq replaced ( regex_replace r raw `<>` ) ) { ^ `replace` } {}
    ? != + nparts 1 ( vec_len [String] parts ) { ^ `split (count)` } {}
    : String tail ( string_from_slice t cut - . t len cut )
    ? ! ( string_eq tail ( vec_at [String] parts nparts ) ) { ^ `split (tail)` } {}
    ^ ``
}

@ main → i {
    : ~ Rng g @ Rng { 20261221 }
    : ~ i patterns 0
    : ~ i texts 0
    : ~ i failures 0
    ~ < patterns 1500 {
        : String pat ( string_new )
        ( gen_alt g pat 2 )
        ?? ( regex_compile ( string_data pat ) ) {
            T r → {
                = patterns + patterns 1
                : ~ i k 0
                ~ < k 6 {
                    : String text ( gen_text g 13 )
                    : s wrong ( verdict r text )
                    ? != 0 ( nurl_str_len wrong ) {
                        = failures + failures 1
                        ( nurl_print wrong )
                        ( nurl_print `: /` )
                        ( nurl_print ( string_data pat ) )
                        ( nurl_print `/ on "` )
                        ( nurl_print ( string_data text ) )
                        ( nurl_print `"\n` )
                    } {}
                    = texts + texts 1
                    = k + k 1
                }
            }
            F _ → {}
        }
    }
    ( nurl_print ( nurl_str_int patterns ) )
    ( nurl_print ` patterns, ` )
    ( nurl_print ( nurl_str_int texts ) )
    ( nurl_print ` texts, ` )
    ( nurl_print ( nurl_str_int failures ) )
    ( nurl_print ` failures\n` )
    ^ ? == failures 0 0 1
}
