// diag_no_value_is_a_v.nu — `v` stands for "gives nothing", as a function's
// result: there is no value of it to hold, to pass or to put in a Vec
// (AGORA-1380). Each was accepted, and LLVM refused the module.

$ `stdlib/core/vec.nu`

: P { v x i y }

: | E { A v B }

: v g 0

@ local → i { : v x 1 ^ 0 }

@ parameter v x → i { ^ 0 }

@ element [v x → i { ^ 0 }

@ option ? v x → i { ^ 0 }

@ a_vec → i { : ( Vec v ) x ( vec_new [v] ) ^ 0 }

@ type_argument → i { ( vec_new [v] ) ^ 0 }

@ closure_takes ( @ i v ) f → i { ^ 0 }

@ main → i { ^ 0 }
