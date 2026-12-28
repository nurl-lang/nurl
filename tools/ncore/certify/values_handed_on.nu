// (AGORA-1644) Values a function hands on: a struct of numbers read out of an
// element or a parameter; a payload given away on each way out; a buffer
// changed under a second name, and one handed back under it.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Pt { i x i y }

@ pt_at ( Vec Pt ) v i k → Pt {
    : Pt p ( vec_at [Pt] v k )
    ^ p
}

@ nearer Pt a Pt b → Pt {
    ? < + . a x . a y + . b x . b y { ^ a } {}
    ^ @ Pt { . b x . b y }
}

@ last_of ( Vec Pt ) v → Pt {
    : ~ Pt best @ Pt { 0 0 }
    : ~ i k 0
    ~ < k ( vec_len [Pt] v ) {
        : Pt p ( vec_at [Pt] v k )
        = best p
        = k + k 1
    }
    ^ best
}

@ grown ( Vec i ) v → i {
    : ~ ( Vec i ) more v
    ( vec_push [i] more 5 )
    ^ ( vec_len [i] more )
}

@ named s base i k → String {
    ? < k 0 { ^ ( string_new ) } {}
    : String head ( string_from base )
    : ~ String out head
    ( string_push_str out ` more` )
    ^ out
}

@ taken sink String s → i { ^ ( string_len s ) }

@ made i k → !String i {
    ? < k 0 { ^ @ !String i { F 0 } } {}
    ^ @ !String i { T ( string_from `five!` ) }
}

@ size_of i k → i {
    : !String i r ( made k )
    ?? r {
        T s → {
            ? == k 1 { ^ ( taken s ) } {}
            ^ + 1 ( taken s )
        }
        F e → { ^ e }
    }
}

@ main → i {
    : ( Vec Pt ) ps ( vec_new [Pt] )
    ( vec_push [Pt] ps @ Pt { 3 4 } )
    : Pt a ( pt_at ps 0 )
    : Pt l ( last_of ps )
    : Pt b ( nearer a l )
    : ( Vec i ) v ( vec_new [i] )
    : i g ( grown v )
    : String s ( named `a` 1 )
    ^ - + + + . b x g ( string_len s ) ( size_of 1 ) 15
}
