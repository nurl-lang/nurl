// parameter_with_no_copy_taken_over_by_a_nested_literal_and_named_again: `^ @ S { @ In { h ( mk ) } h }`: the inner literal takes h over beside a value of its own, and the outer one names it again. Two owners of one value.
// map: §7.6 | A2 | rejected | - | AGORA-1805
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

: In { K k String s }

: S { In a K b }

@ f K h → S { ^ @ S { @ In { h ( string_from `another text of its own` ) } h } }

@ main → i {
    : S s ( f ( mk 1 ) )
    ( nurl_println_int . . s b n )
    ^ 0
}
