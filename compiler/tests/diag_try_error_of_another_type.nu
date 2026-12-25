// The error that a `\` hands on is of the type this function returns, whatever
// stands behind the `\`: a name, a field, a call through a closure, a call of a
// generic function. Each was a module LLVM refuses.
$ `stdlib/core/string.nu`

: | Fault { Bad i Lost }

: Box { ! i i r }

@ number i k → !i i { ^ @ !i i { T k } }

@ failed [A] A a → !i A { ^ @ !i A { F a } }

@ of_a_name i k → !i Fault {
    : !i i r ( number k )
    : i x \ r
    ^ @ !i Fault { T x }
}

@ of_a_field Box b → !i s {
    : i x \ . b r
    ^ @ !i s { T x }
}

@ of_a_closure i k → !i String {
    : ( @ !i i i ) g \ i a → !i i { ^ ( number a ) }
    : i x \ ( g k )
    ^ @ !i String { T x }
}

@ of_a_generic_function i k → !i b {
    : i x \ ( failed [i] k )
    ^ @ !i b { T x }
}

@ of_a_call i k → !i Fault {
    ^ @ !i Fault { T + 1 \ ( number k ) }
}

@ main → i { ^ 0 }
