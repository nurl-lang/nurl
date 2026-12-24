// binding_with_a_field_given_a_new_value_stored_into_an_option_through_a_cursor: a `: ~` name copies a struct's handles, a field of the struct is given a new value, and the name is put in an option.
// The name still shows the String the field had, which the assignment released. The option took the struct through it.
// main 0ac27d483: accepted (ASan: heap-use-after-free).
// map: §7.6 | A1 | rejected | - | AGORA-1609: a literal reads the cursor it takes a value through
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String t String u }

: X { P p }

@ text → String { ^ ( string_from `a text long enough to be on the heap, surely` ) }

@ eat sink String x → v { ( nurl_println ( string_data x ) ) }

@ main → i {
    : P e @ P { ( text ) ( text ) }
    : ~ P a e
    = . e t ( text )
    : ?P w @ ?P { T a }
    ?? w {
        T q → { ( nurl_println ( string_data . q t ) ) }
        F → {}
    }
    ^ 0
}
