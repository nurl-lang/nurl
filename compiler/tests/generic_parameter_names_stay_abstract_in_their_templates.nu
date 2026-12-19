// A generic's own type parameters stay abstract in its text, whatever
// their spelling, and a struct named like a parameter is a type
// (AGORA-1371): only a parameter-shaped name nothing declares is refused.
$ `stdlib/core/vec.nu`

: Q2 { i v }
: Pair [K V] { K k V v }
: Wrap [T] { ( Vec T ) items }

@ first [E] ( Vec E ) xs → i { ^ ( vec_len [E] xs ) }

@ main → i {
    : ( Pair i Q2 ) p @ ( Pair i Q2 ) { 1 @ Q2 { 2 } }
    : ( Wrap i ) w @ ( Wrap i ) { ( vec_new [i] ) }
    ( vec_push [i] . w items 5 )
    ( nurl_println_int + + . p k . . p v v ( first [i] . w items ) )
    ^ 0
}
