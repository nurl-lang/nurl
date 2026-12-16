// (AGORA-1304) A payload the arm moves out whole, of a result or an option
// a local binding holds: a buffer into a binding (`T v → v`) and a struct
// into an option's literal (`T d → @ ?Pair { T d }`). nurlc takes it out of
// its enum: A2's match by value (`.taker`). Before, it was lent (`.getr`),
// and its move a copy of a borrowed owner, which the verified checker
// refuses. A `: ~` cursor bound to a payload borrows it: the option stays
// whole and is matched again. Every function proved.
$ `stdlib/core/vec.nu`

: Pair { ( Vec u ) a ( Vec u ) b }

@ fill i n → !( Vec u ) i {
    ? > n 0 {
        : ( Vec u ) v ( vec_new [u] )
        ( vec_push [u] v 7 )
        ^ @ !( Vec u ) i { T v }
    } {}
    ^ @ !( Vec u ) i { F 3 }
}

@ pair i n → ?Pair {
    ? > n 0 { ^ @ ?Pair { T @ Pair { ( vec_new [u] ) ( vec_new [u] ) } } } {}
    ^ @ ?Pair { F # Pair 0 }
}

@ first i n → ?Pair {
    : ?Pair r ( pair n )
    : ~ ? Pair out @ ?Pair { F # Pair 0 }
    ?? r { T d → { = out @ ?Pair { T d } } F → {} }
    ^ out
}

@ peek i n → i {
    : !( Vec u ) i r ( fill n )
    : ~ i k 0
    ?? r {
        T x → {
            : ~ ( Vec u ) c x
            = k ( vec_len [u] c )
        }
        F _ → {}
    }
    ?? r {
        T x → { = k + k ( vec_len [u] x ) }
        F _ → {}
    }
    ^ k
}

@ main → i {
    : ( Vec u ) got ?? ( fill 2 ) { T v → v F _ → ( vec_new [u] ) }
    : i k ?? ( first 1 ) { T p → ( vec_len [u] . p a ) F → 9 }
    ^ - + ( vec_len [u] got ) ( peek 1 ) + 3 k
}
