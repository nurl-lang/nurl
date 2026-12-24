// binding_with_a_field_taken_out_stored_into_a_literal_through_a_cursor: a field of a struct is handed to a `sink`, then a `: ~` name of the struct is stored into a literal, and the literal's copy of the field is read.
// The literal takes the struct through the name, field and all: the String the callee released. A name read for itself is refused there; stored into a literal it was not looked at.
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
    ( eat . e t )
    : X w @ X { a }
    ( nurl_println ( string_data . . w p t ) )
    ^ 0
}
