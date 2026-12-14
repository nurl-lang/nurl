// AGORA-1256: a result's literals, an ok (`T`) and an error (`F`) of
// numbers, then matched. A2 types the result `{ i1, T, E }` as `sum E T`:
// the error the first variant (`.inl e T`), the value the second
// (`.inr E x`), each with its payload, not an option's None of none.

@ half i k → !i i { ? == % k 2 0 { ^ @ !i i { T / k 2 } } {} ^ @ !i i { F k } }

@ main → i {
    : !i i r ( half 6 )
    ?? r { T x → { ^ x } F e → { ^ e } }
}
