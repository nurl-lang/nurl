// diag_type_parameter_as_a_value.nu — a template's parameter where a value
// belongs, in an instance made for a type with arguments: shown as the program
// writes that type (AGORA-2027).
$ `stdlib/core/vec.nu`

@ keep [A] A x → A { ^ A }

@ main → i {
    : ( Vec i ) r ( keep [( Vec i )] ( vec_new [i] ) )
    ^ ( vec_len [i] r )
}
