// regex_scan.nu — a RegexScan gives a text's matches one after another, with
// the offsets, the anchors and the groups of the whole text, at a cost linear
// in it; and it carries what it worked out from one text to the next.

$ `stdlib/core/io.nu`
$ `stdlib/ext/regex.nu`

@ compiled s pat → Regex { ^ ?? ( regex_compile pat ) { T r → r F _ → { ( nurl_panic `does not compile` ) } } }

// Every match as [start,end), and its groups where there are any.
@ show inout RegexScan scan s text → v {
    : ( Slice u ) t ( slice_of_str text )
    : ( Vec i ) slots ( vec_new [i] )
    ( nurl_print text )
    ( nurl_print `:` )
    : ~ ? Match found ( regex_first scan t )
    : ~ b more T
    ~ more {
        ?? found {
            T m → {
                ( regex_groups scan slots )
                : ~ i k 0
                ~ < k ( vec_len [i] slots ) {
                    ( nurl_print ? == k 0 ` [` `(` )
                    ( nurl_print_int ( vec_at [i] slots k ) )
                    ( nurl_print `,` )
                    ( nurl_print_int ( vec_at [i] slots + k 1 ) )
                    ( nurl_print `)` )
                    = k + k 2
                }
                = found ( regex_next scan t )
            }
            F _ → { = more F }
        }
    }
    ( nurl_print `\n` )
}

@ text_of s unit i n → String {
    : String t ( string_new )
    ~ < ( string_len t ) n { ( string_push_str t unit ) }
    ^ t
}

// The positions entered per byte of a text of `n`, all its matches taken.
@ per_byte s pat s unit i n b groups → i {
    : Regex r ( compiled pat )
    : String text ( text_of unit n )
    : ( Slice u ) t ( string_bytes text )
    : ~ RegexScan scan ? groups ( regex_scan_caps r ) ( regex_scan r )
    : ~ ? Match found ( regex_first scan t )
    : ~ i matches 0
    ~ ?? found { T _ → T F _ → F } {
        = matches + matches 1
        = found ( regex_next scan t )
    }
    ( nurl_print_int matches )
    ( nurl_print ` ` )
    ^ / - + . . scan run round . t len 1 . t len
}

@ linear s pat s unit b groups → v {
    ( nurl_print pat )
    ( nurl_print ? groups ` with groups on ` ` on ` )
    ( nurl_print unit )
    ( nurl_print `: ` )
    : i small ( per_byte pat unit 2000 groups )
    : i large ( per_byte pat unit 8000 groups )
    ( nurl_println ? <= large + small 1 `linear` `NOT linear` )
}

@ main → i {
    : Regex word ( compiled `([a-z])([a-z0-9]*)` )
    : ~ RegexScan caps ( regex_scan_caps word )
    ( show caps `one b2, three` )
    ( show caps `` )
    ( show caps `x` )
    : ~ RegexScan plain ( regex_scan word )
    ( show plain `one b2, three` )

    // An anchor is the text's end, not the last match's.
    : ~ RegexScan first ( regex_scan ( compiled `^a|b$` ) )
    ( show first `aaabb` )
    // Empty matches, and one beside a match.
    : ~ RegexScan empty ( regex_scan ( compiled `x*` ) )
    ( show empty `axxb` )

    // From a place of the caller's, before the last match's end too.
    : ~ RegexScan over ( regex_scan ( compiled `aba` ) )
    : ( Slice u ) t ( slice_of_str `ababa` )
    ?? ( regex_first over t ) { T m → ( nurl_println_int . m start ) F _ → {} }
    ?? ( regex_next_from over t 1 ) { T m → ( nurl_println_int . m start ) F _ → {} }
    ?? ( regex_next over t ) { T _ → ( nurl_println `another` ) F _ → ( nurl_println `no more` ) }
    ?? ( regex_next over t ) { T _ → ( nurl_println `another` ) F _ → ( nurl_println `still none` ) }

    ( linear `a` `ab` F )
    ( linear `(a)(b?)` `ab` T )
    ( linear `a|a+b` `a` F )
    ( linear `(a)|a+b` `a` T )
    ( linear `[a-z]+` `lorem ipsum ` F )

    // Text after text: after a while each byte is one step of the table, and
    // the simulation has the ends of a text alone.
    : ~ RegexScan many ( regex_scan ( compiled `[a-z]+@[a-z]+` ) )
    : String line ( text_of `some words and me@example ` 100 )
    : ( Slice u ) l ( string_bytes line )
    : ~ i k 0
    : ~ i hits 0
    ~ < k 50 {
        ?? ( regex_first many l ) { T m → { = hits + hits . m len } F _ → {} }
        = k + k 1
    }
    ( nurl_println_int hits )
    ^ 0
}
