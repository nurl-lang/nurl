// struct_with_a_view_of_itself_handed_back_inside_another_runs_clean: a struct of a `String` and a view of it, handed back in a field, a payload or an error of the result by a second name or a call, `: SV b a  ^ @ B { b 1 }`, and the argument is a temporary.
// Guard for AGORA-1918: the caller copied the result and released the temporary, and the copy viewed the text of the temporary. The part of the result that is the temporary moves.
// map: §7.6 | A2 | runs-clean | - | a value that views what it owns moves into the result of the call that lent it, in whatever part of it
$ `stdlib/core/string.nu`

: SV { String t s v }

: B { SV f i n }

: D { SV f SV g }

@ mk → SV {
    : String t ( string_from `a text long enough for the heap` )
    : s v ( string_data t )
    ^ @ SV { t v }
}

@ id SV x → SV { ^ x }

@ us SV x → i { ^ + ( nurl_str_len . x v ) ( string_len . x t ) }

@ by_name SV a → B { : SV b a ^ @ B { b 1 } }

@ by_call SV a → B { ^ @ B { ( id a ) 1 } }

@ chosen b c SV a SV o → ?SV { : SV b a ^ @ ?SV { T ? c b o } }

@ result SV a → !SV SV { : SV b a ^ @ !SV SV { T b } }

@ failed SV a → !SV SV { : SV b a ^ @ !SV SV { F b } }

@ both SV a SV o → D { : SV b a ^ @ D { b ( id o ) } }

@ main → i {
    : ~ i r 0
    : B x ( by_name ( mk ) )
    = r + r ( us . x f )
    : B y ( by_call ( mk ) )
    = r + r ( us . y f )
    : ?SV z ( chosen T ( mk ) ( mk ) )
    = r + r ?? z { T q → ( us q ) F → -1 }
    : ?SV w ( chosen F ( mk ) ( mk ) )
    = r + r ?? w { T q → ( us q ) F → -1 }
    : !SV SV e ( result ( mk ) )
    = r + r ?? e { T q → ( us q ) F q → ( us q ) }
    : !SV SV g ( failed ( mk ) )
    = r + r ?? g { T q → ( us q ) F q → ( us q ) }
    : D d ( both ( mk ) ( mk ) )
    = r + r + ( us . d f ) ( us . d g )
    // (a value of its own, which the call only reads: its copy is the result's)
    : SV p ( mk )
    : B k ( by_call p )
    = r + r + ( us . k f ) ( us p )
    ( nurl_println_int r )
    ^ 0
}
