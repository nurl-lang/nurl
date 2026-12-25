// `( kept [v] 1 )` would hand a `v` over: said of the instance, for a generic
// function whose result alone is a `v` is right (AGORA-1380).
@ kept [A] A x → A { ^ x }

@ main → i {
    ( kept [v] 1 )
    ^ 0
}
