// fixture: module; alias_payload_types_mod.nu — imported plainly and under an
// alias by alias_payload_types.nu and alias_payload_types_plain.nu: enums whose
// payloads are base, library and own types, globals of any type, a trait bound.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | Num { NI i NF f NP i i NN }

: | Js { JS String JL ( Vec i ) JO ? String JP Pt JB [i JN }

: Pt { i x i y }

: ~ String greeting 0

: s title `hello`

: i step 3

% Sized { @ size_of Self x → i }

% Sized Pt { @ size_of Pt x → i { ^ + . x x . x y } }

: Pair [A B] { A first B second }

@ size_in [A : Sized B] A x B y → i { ^ ( size_of x ) }

@ num i a → Num { ^ ? > a 0 @ Num { NI a } @ Num { NP a a } }

@ num_val Num n → i { ^ ?? n { NI a → a NF a → 0 NP a b → + a b NN → 1 } }

@ js i k → Js {
    ? == k 0 { ^ @ Js { JS ( string_from `abc` ) } } {}
    ? == k 1 { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 9 ) ^ @ Js { JL v } } {}
    ? == k 2 { ^ @ Js { JO @ ?String { T ( string_from `four` ) } } } {}
    ? == k 3 { ^ @ Js { JP @ Pt { 3 4 } } } {}
    ? == k 4 { ^ @ Js { JB [i | 1 2 3 4 5 6] } } {}
    ^ @ Js { JN }
}

@ js_len Js j → i {
    ^ ?? j {
        JS s → ( string_len s )
        JL v → ( vec_len [i] v )
        JO o → ?? o { T s → ( string_len s ) F → 0 }
        JP p → ( size_in [Pt i] p 0 )
        JB b → . b length
        JN → 5
    }
}

@ greet → i { ^ + ( nurl_str_len title ) step }
