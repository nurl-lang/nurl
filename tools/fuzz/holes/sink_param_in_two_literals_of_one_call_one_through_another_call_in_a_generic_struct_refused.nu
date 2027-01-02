// sink_param_in_two_literals_of_one_call_one_through_another_call_in_a_generic_struct_refused: …in a generic struct
// The call took both literals, and each of them the value: what one of them had was gone
// map: §7.6 | A2 | rejected | - | AGORA-2263: a literal that is taken goes with what it names, and no other literal may show that
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: W [A] { A a H h }

@ take [A] sink A x → A { ^ x }

@ pass [A] sink A x → A { ^ ( take [A] x ) }

@ pick [A] sink A x sink A y → A { ^ x }

@ f sink String s sink H p → ( W String ) { ^ ( pick [( W String )] @ ( W String ) { ( string_from `zz` ) p } ( pass [( W String )] @ ( W String ) { s p } ) ) }

@ main → i {
    : ( W String ) y ( f ( string_from `ss` ) ( mk 5 ) )
    ( nurl_println_int . . y h n )
    ^ 0
}
