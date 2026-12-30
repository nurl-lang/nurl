// diag_pointer_as_a_string.nu — in checked code a raw pointer does not become a raw
// string on its way to a result, a binding, an argument, a field, an element or
// out of a join: checked code reads a string up to a zero, and the memory behind
// the pointer need not have one (AGORA-2096). `# s p` says it in unsafe code.
$ `stdlib/core/vec.nu`

: Named { s name }

@ takes s t → i { ^ 0 }

@ result * u p → s { ^ p }

@ binding * u p → i { : s t p ^ ( takes t ) }

@ argument * u p → i { ^ ( takes p ) }

@ field * u p → Named { ^ @ Named { p } }

@ assigned * u p → s { : ~ s t `` = t p ^ t }

@ element * u p ( Vec s ) v → v { ( vec_push [s] v p ) }

@ joined * u p b c → s { ^ ? c `x` p }

@ matched * u p ? i k → s { ^ ?? k { T n → `x` F → p } }

@ closure * u p → i { : ( @ s ) f \ → s { ^ p } ^ ( takes ( f ) ) }

@ of_ints * i p → s { ^ p }

@ main → i { ^ 0 }
