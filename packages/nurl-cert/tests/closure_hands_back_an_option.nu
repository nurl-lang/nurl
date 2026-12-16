// A closure whose type's result is an option (`{ i1, i64 }`, a nested type): its interface's never-run body makes a fresh one, the first variant of a fresh payload (AGORA-1187).
@ main → i {
    : ( @ ?i i ) half \ i k → ?i { ? == % k 2 0 @ ?i { T / k 2 } @ ?i { F 0 } }
    ?? ( half 8 ) {
        T h → { ^ - h 4 }
        F _ → { ^ 1 }
    }
}
