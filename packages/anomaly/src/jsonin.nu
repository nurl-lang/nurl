// jsonin.nu — JSON text as this package reads it.
//
// A member's name becomes the name of a column, a header, a setting: a C
// string, which ends at its first zero byte. stdlib's json_obj_get compares
// whole names, so a member `a\u0000b` that json_obj_keys lists would not be
// found by the name the list gives. an_json_parse cuts each name there, in
// the text, and leaves every other byte of it as it is. Every member stays,
// in its place; of several with one name the first is found, as in any
// object.
//
//   ( an_json_parse text )   → !Json JsonError    json_parse, with such names

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/json.nu`

@ an_json_parse s text → !Json JsonError {
    : !Json JsonError r ( json_parse text )
    // (Only this escape makes a zero byte: a bare one is no JSON.)
    ? < ( nurl_str_find text `\\u0000` ) 0 { ^ r } {}
    ^ ?? r {
        T _ → {
            : String cut ( __cut_names ( slice_of_str text ) )
            ( json_parse ( string_data cut ) )
        }
        F e → @ !Json JsonError { F e }
    }
}

// `t`, a JSON text, with each member's name up to its first `\u0000`: a
// string is a name when a colon follows it.
@ __cut_names ( Slice u ) t → String {
    : i n ( slice_len [u] t )
    : String out ( string_with_cap n )
    : ~ i done 0  // the bytes before it are written
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte t k ) 34 { = k + k 1 } {
            : ~ i zero -1  // where the string's first `\u0000` is
            : ~ i e + k 1
            ~ && < e n != ( slice_byte t e ) 34 {
                ? == ( slice_byte t e ) 92 {
                    ? & < zero 0 ( __zero_escape t e ) { = zero e } {}
                    = e + e 2
                } { = e + e 1 }
            }
            = k + e 1
            ? && >= zero 0 ( __colon_follows t k ) {
                ( string_push_window out t done - zero done )
                = done e
            } {}
        }
    }
    ( string_push_window out t done - n done )
    ^ out
}

// Is the escape at `k` `\u0000`?
@ __zero_escape ( Slice u ) t i k → b {
    ? != ( slice_byte t + k 1 ) 117 { ^ F } {}
    : ~ i zeros 0
    ~ && < zeros 4 == ( slice_byte t + + k 2 zeros ) 48 { = zeros + zeros 1 }
    ^ == zeros 4
}

@ __colon_follows ( Slice u ) t i from → b {
    : ~ i k from
    ~ | | | == ( slice_byte t k ) 32 == ( slice_byte t k ) 9 == ( slice_byte t k ) 10 == ( slice_byte t k ) 13 { = k + k 1 }
    ^ == ( slice_byte t k ) 58
}
