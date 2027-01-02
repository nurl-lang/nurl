// locked_restore_of_a_lent_value_with_no_copy_refused: locked_restore takes its value over: one that the function was lent has no copy to give
// map: §2.11 | A2 | rejected | - | AGORA-2270: locked_restore takes its value over: one that the function was lent has no copy to give
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`

: Own { String t i n }

% Drop Own { @ drop Own d → v {} }

@ put ( Locked Own ) l Own x → v { ( locked_restore [Own] l x ) }

@ main → i {
    : ( Locked Own ) l ( locked_new [Own] @ Own { ( string_from `x` ) 1 } )
    : Own a ( locked_take [Own] l )
    ( put l a )
    ^ . a n
}
