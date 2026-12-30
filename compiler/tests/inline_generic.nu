// inline_generic.nu — `inline` on a generic function (AGORA-2131).
//
// The word goes with the template, and each instance is compiled as if it
// stood there: alwaysinline on the definition, the same values. That the
// attribute is there, whole_program_ir.sh checks.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

inline @ pick [A] ( Vec A ) v i k → A { ^ ( vec_at [A] v k ) }

pub inline @ twice [A B] A a B b ( @ B A B ) f → B { ^ ( f a ( f a b ) ) }

// One that calls another, and a function without the word after both.
inline @ sum_by [A] ( Vec A ) v ( @ i A ) weigh → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k ( vec_len [A] v ) { = s + s ( weigh ( pick [A] v k ) ) = k + k 1 }
    ^ s
}

@ plain [A] ( Vec A ) v → i { ^ ( vec_len [A] v ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 3 )
    ( vec_push [i] v 4 )
    ( nurl_println_int ( pick [i] v 1 ) )
    ( nurl_println_int ( twice [i i] ( pick [i] v 0 ) 1 \ i a i b → i { ^ + * a b 1 } ) )
    ( nurl_println_int ( sum_by [i] v \ i x → i { ^ * x 10 } ) )
    : ( Vec String ) w ( vec_new [String] )
    ( vec_push [String] w ( string_from `ab` ) )
    ( vec_push [String] w ( string_from `cde` ) )
    ( nurl_println_int ( sum_by [String] w \ String t → i { ^ ( string_len t ) } ) )
    ( nurl_println_int + ( plain [i] v ) ( plain [String] w ) )
    ^ 0
}
