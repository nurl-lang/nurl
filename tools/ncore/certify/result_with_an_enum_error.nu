// AGORA-1256: a result whose error is an enum of numbers, built by its
// variants' literals (`@ Fault { Odd }`): A2's `.int`, its tag no part of
// the memory model, carried as the result's first variant.

: | Fault { Missing Odd Huge }

@ halve i k → !i Fault {
    ? > k 1000 { ^ @ !i Fault { F @ Fault { Huge } } } {}
    ? == % k 2 0 { ^ @ !i Fault { T / k 2 } } {}
    ^ @ !i Fault { F @ Fault { Odd } }
}

@ main → i {
    : !i Fault r ( halve 6 )
    ?? r { T x → { ^ x } F e → { ^ 0 } }
}
