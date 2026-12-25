// returned_literal_of_a_parameter_a_name_for_it_and_a_value_of_its_own: `: V r p  ^ @ Q { p r ( mk ) }`, `: V j ? c p q  ^ @ P { j p }`, `^ @ P { . x a ( mk ) }`: a field was lent beside one that was the literal's own (it leaked, or was released twice), or two fields held one value.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: a literal with a value of its own owns every field: what it was given lent is copied, a parameter named whole is taken over, one value goes into one field
$ `stdlib/core/vec.nu`

: P { ( Vec i ) a ( Vec i ) b }
: Q { ( Vec i ) a ( Vec i ) b ( Vec i ) c }

@ mk → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 1 ) ^ v }

@ whole_second ( Vec i ) p → Q { : ( Vec i ) r p ^ @ Q { p r ( mk ) } }

@ second_only ( Vec i ) p → P { : ( Vec i ) r p ^ @ P { r ( mk ) } }

@ join_whole b c ( Vec i ) p ( Vec i ) q → P { : ( Vec i ) j ? c p q ^ @ P { j p } }

@ part P x → P { ^ @ P { . x a ( mk ) } }

@ two ( Vec i ) p ( Vec i ) q → Q { ^ @ Q { p q ( mk ) } }

@ lent ( Vec i ) p ( Vec i ) q → P { : ~ ( Vec i ) m p ^ @ P { m q } }

@ show ( Vec i ) v → v { ( nurl_println_int ( vec_len [i] v ) ) }

@ main → i {
    : ( Vec i ) p ( mk )
    : ( Vec i ) q ( mk )
    { : Q r ( whole_second ( mk ) ) ( vec_push [i] . r a 2 ) ( show . r b ) ( show . r c ) }
    { : P r ( second_only p ) ( vec_push [i] . r a 2 ) ( show . r b ) }
    { : P r ( join_whole T ( mk ) q ) ( vec_push [i] . r a 2 ) ( show . r b ) }
    { : P r ( join_whole F ( mk ) q ) ( vec_push [i] . r a 2 ) ( show . r b ) }
    { : P x @ P { ( mk ) ( mk ) } : P r ( part x ) ( vec_push [i] . r a 2 ) ( show . x a ) }
    { : Q r ( two ( mk ) ( mk ) ) ( show . r c ) }
    ( show p )
    { : P r ( lent p q ) ( vec_push [i] . r a 2 ) }
    ( show p )
    ( show q )
    ^ 0
}
