// (AGORA-2021) Two functions that change a value of the caller's, each of a type of its own.
// selftest.sh has `both` give the one's value to the other, and one argument too many.
$ `stdlib/core/string.nu`

: One { String t }

: Two { i n String t }

@ set_one inout One x → v { = . x t ( string_from `one` ) }

@ set_two inout Two x → v { = . x t ( string_from `two` ) }

@ both → i {
    : ~ One a @ One { ( string_from `a` ) }
    : ~ Two b @ Two { 1 ( string_from `b` ) }
    ( set_one a )
    ( set_two b )
    ^ - + ( string_len . a t ) ( string_len . b t ) 6
}

@ main → i { ^ ( both ) }
