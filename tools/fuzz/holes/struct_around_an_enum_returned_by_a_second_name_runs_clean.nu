// struct_around_an_enum_returned_by_a_second_name_runs_clean: a struct whose
// only owned field is an enum, or a struct around one, is told from another
// value by the first pointer it owns. With nothing to tell it by, the value a
// name stood for was copied where it was handed back and the original leaked,
// or the original was released under the option that held it (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | the first pointer a value owns tells it from every other, wherever it is
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | E { Text ? String Num i None }
: In { E e i k }
: Out { In x i k }

@ mk i n → Out { ^ @ Out { @ In { @ E { Text @ ?String { T ( string_from `some text on the heap, long` ) } } n } n } }

@ us Out o → i { ^ + . o k ?? . . o x e { Text q → ?? q { T s → ( string_len s ) F → 0 } Num q → q None → 0 } }

@ id Out o → Out { ^ o }

@ wrap → ?Out { : ~ Out a ( mk 1 ) : Out v ( id a ) ^ @ ?Out { T v } }

@ bare → Out { : ~ Out o ( mk 1 ) : Out q ( mk 2 ) : ~ Out a o = a q : Out v a ^ v }

@ pick b c Out a Out o → ?Out { : Out x a : Out u o : ~ Out v a = v ? c x u ^ @ ?Out { T v } }

@ main → i {
    ( nurl_println_int ?? ( wrap ) { T q → ( us q ) F → 0 } )
    ( nurl_println_int ( us ( bare ) ) )
    ( nurl_println_int ?? ( pick T ( mk 3 ) ( mk 4 ) ) { T q → ( us q ) F → 0 } )
    ( nurl_println_int ?? ( pick F ( mk 3 ) ( mk 4 ) ) { T q → ( us q ) F → 0 } )
    ^ 0
}
