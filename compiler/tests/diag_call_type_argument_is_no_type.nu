// What stands in a call's type arguments and begins no type is refused where
// it is written: a slice literal's '|', whatever its elements are, and a '}'.
$ `stdlib/core/vec.nu`

: | E { A i }

@ mk i x → E { ^ @ E { A x } }

@ total sink [E xs → i { : ~ i t 0 ~ x xs { = t + t ?? x { A n → n } } ^ t }
@ sum [i xs → i { : ~ i t 0 ~ x xs { = t + t x } ^ t }

@ calls → i { ^ ( total [E | ( mk 7 ) ( mk 70 )] ) }
@ numbers → i { ^ ( sum [i | 4 5 6] ) }
@ behind_a_mark → v { : ( Vec ? i ) v ( vec_new [? }] ) }

@ main → i { : ( Vec i ) v ( vec_new [}] ) ^ + ( calls ) ( numbers ) }
