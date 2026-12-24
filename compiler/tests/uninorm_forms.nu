// uninorm_forms.nu — stdlib/std/uninorm.nu: the four forms of every code point,
// alone and between a letter and two marks, as a hash of what comes out. The
// golden's numbers are those Python's unicodedata (Unicode 15.0.0, what
// tools/gen_uninorm.py reads) gives: see the end of this file.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/uninorm.nu`

@ say s label b ok → v {
    ( nurl_print label )
    ( nurl_print ? ok `: ok\n` `: FAILED\n` )
}

@ mix i h ( Vec i ) v → i {
    : ~ i out % + * h 31 ( vec_len [i] v ) 1000000007
    ~ c v { = out % + * out 31 c 1000000007 }
    ^ out
}

@ all s name b compat b compose → v {
    : ( Vec i ) one ( vec_new [i] )
    ( vec_push [i] one 0 )
    : ( Vec i ) four ( vec_new [i] )
    ( vec_push [i] four 97 )
    ( vec_push [i] four 0 )
    ( vec_push [i] four 769 )
    ( vec_push [i] four 803 )
    : ~ i h 0
    : ~ i c 1
    ~ < c 200000 {
        ? == c 55296 { = c 57344 } {}
        ( vec_set [i] one 0 c )
        ( vec_set [i] four 1 c )
        = h ( mix h ( uninorm_cps one compat compose ) )
        = h ( mix h ( uninorm_cps four compat compose ) )
        = c + c 1
    }
    : String o ( string_from name )
    ( string_push_char o 32 )
    ( string_push_int o h )
    ( nurl_println ( string_data o ) )
}

@ is ? String got s want → b {
    : String have ?? got { T x → x F → { ^ F } }
    ^ != 0 ( nurl_str_eq ( string_data have ) want )
}

@ none ? String got → b { ^ ?? got { T _ → F F → T } }

@ main → i {
    ( all `nfc` F T )
    ( all `nfd` F F )
    ( all `nfkc` T T )
    ( all `nfkd` T F )
    ( say `an accent of its own, and in one` & ( is ( utf8_nfc `Amélie` ) `Amélie` ) ( is ( utf8_nfd `Amélie` ) `Amélie` ) )
    ( say `a ligature and a circled one` & ( is ( utf8_nfkc `ﬁ ①` ) `fi 1` ) ( is ( utf8_nfc `ﬁ` ) `ﬁ` ) )
    ( say `Hangul` & ( is ( utf8_nfd `한` ) `한` ) ( is ( utf8_nfkc `한` ) `한` ) )
    ( say `ASCII and nothing` & ( is ( utf8_nfkd `plain` ) `plain` ) ( is ( utf8_nfc `` ) `` ) )
    ( say `not UTF-8` ( none ( utf8_nfc ( string_data ( utf8_half ) ) ) ) )

    // 200 000 marks on one letter, the two kinds in turn: a sort that moves
    // each past all the others would take hours.
    : ( Vec i ) long ( vec_new [i] )
    ( vec_push [i] long 97 )
    : ~ i k 0
    ~ < k 100000 { ( vec_push [i] long 769 ) ( vec_push [i] long 803 ) = k + k 1 }
    : ( Vec i ) sorted ( uninorm_cps long F F )
    : ( Slice i ) got ( slice_from_vec [i] sorted )
    ( say `many marks` & & == ( slice_len [i] got ) 200001 == ( slice_at [i] got 100000 ) 803 == ( slice_at [i] got 100001 ) 769 )
    ^ 0
}

@ utf8_half → String {
    : String o ( string_from `a` )
    ( string_push_char o 195 )
    ^ o
}

// import unicodedata as U
// def mix(h, t):
//     h = (h * 31 + len(t)) % 1000000007
//     for c in t: h = (h * 31 + ord(c)) % 1000000007
//     return h
// for form in ("NFC", "NFD", "NFKC", "NFKD"):
//     h = 0
//     for c in [*range(1, 0xD800), *range(0xE000, 200000)]:
//         h = mix(h, U.normalize(form, chr(c)))
//         h = mix(h, U.normalize(form, "a" + chr(c) + "\u0301\u0323"))
//     print(form.lower(), h)
