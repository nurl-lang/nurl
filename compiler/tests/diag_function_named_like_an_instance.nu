// nurlc writes `( same [i] … )` under the name `same__i64`: a function of the
// program with that name was called in its place (AGORA-1552).
@ same [T] T a → T { ^ a }

@ same__i64 i a → i { ^ + a 1 }

@ main → i { ^ + ( same [i] 1 ) ( same__i64 1 ) }
