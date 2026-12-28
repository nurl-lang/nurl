// One argument, a struct: the closure leaves in one field of it a view of the other
// (AGORA-1936).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ one → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) ) ^ v }

: G { ( Vec String ) v ( Vec s ) b }

@ go ( @ v G ) f → v {
    : G h @ G { ( one ) ( vec_new [s] ) }
    ( f h )
    ( vec_set [String] . h v 0 ( mk 5 ) )
    ( nurl_print ( vec_at [s] . h b 0 ) )
}

@ main → i { ( go \ G x → v { ( vec_push [s] . x b ( string_data ( vec_at [String] . x v 0 ) ) ) } ) ^ 0 }
