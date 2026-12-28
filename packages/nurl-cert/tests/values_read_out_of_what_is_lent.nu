// AGORA-1644: what a function hands back out of something it was lent: a
// struct of numbers copied out of an option `vec_get` made, a text that its
// table holds or the default it was handed, a text behind an `Arc`, and a
// struct of an option's own given away after its fields were read.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

: Pt { i x i y }
: Kv { String key String val }
: Theme { i id ( Vec Kv ) kv }
: Names { ( Vec String ) all i n }

@ pt_at ( Vec Pt ) v i k → Pt {
    ?? ( vec_get [Pt] v k ) { T p → { ^ p } F _ → {} }
    ^ @ Pt { 0 0 }
}

@ theme_text Theme t s key s deflt → s {
    : ~ i k 0
    ~ < k ( vec_len [Kv] . t kv ) {
        ?? ( vec_get [Kv] . t kv k ) {
            T e → { ? != 0 ( nurl_str_eq ( string_data . e key ) key ) { ^ ( string_data . e val ) } {} }
            F _ → {}
        }
        = k + k 1
    }
    ^ deflt
}

@ name_at Names n i k → s {
    ?? ( vec_get [String] . n all k ) { T t → { ^ ( string_data t ) } F _ → {} }
    ^ ``
}

@ shared_name ( Arc Names ) a i k → s { ^ ( name_at ( arc_get [Names] a ) k ) }

@ entry i k → ?Kv {
    ? < k 0 { ^ @ ?Kv { F } } {}
    ^ @ ?Kv { T @ Kv { ( string_from `ink` ) ( string_from `black` ) } }
}

@ add ( Vec Kv ) kv i k → i {
    ?? ( entry k ) {
        T e → {
            : i n ( string_len . e key )
            ( vec_push [Kv] kv e )
            ^ n
        }
        F → { ^ 0 }
    }
}

@ main → i {
    : ( Vec Pt ) ps ( vec_new [Pt] )
    ( vec_push [Pt] ps @ Pt { 3 4 } )
    : Pt a ( pt_at ps 0 )
    : ( Vec Kv ) kv ( vec_new [Kv] )
    : i k ( add kv 1 )
    : Theme t @ Theme { 1 kv }
    : i n ( nurl_str_len ( theme_text t `ink` `none` ) )
    : ( Vec String ) all ( vec_new [String] )
    ( vec_push [String] all ( string_from `first` ) )
    : ( Arc Names ) sh ( arc_new [Names] @ Names { all 1 } )
    : i m ( nurl_str_len ( shared_name sh 0 ) )
    ^ - + + + . a x k n m 16
}
