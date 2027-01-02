// temporary_enum_of_a_closure_beside_a_named_value_in_the_result_of_a_call_refused: a temporary whose only payload is a closure, alone or in an option, given to a call beside a named value of a type with a destructor and no copy, and the result holds both
// The result released the named value, and its owner did again: a literal around a closure was taken for one that owns nothing (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: a result that takes over a temporary holds nothing beside it that an owner keeps
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: | E { Run ( @ i i ) Not }

: P { ? E c H h }

@ pair ? E a H b → P { ^ @ P { a b } }

@ see P x → i { ^ . . x h n }

@ main → i {
    : H h @ H { 5 }
    : i k 3
    ( nurl_println_int ( see ( pair @ ?E { T @ E { Run \ i x → i { ^ + x k } } } h ) ) )
    ^ . h n
}
