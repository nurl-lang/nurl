// try_over_a_binding_a_field_or_a_block_hands_its_payload_over: `\ q`, `q` a binding, a block, a field or what a `?` picks, gave its payload to a `sink`, a field, a push or a name, and what it was read out of released it again; with no copy (`%Say`, a `% Drop` struct) even bound to a name.
// Closed: `\ e` is compiled as the match it stands for, `?? e { T v → v  F e → ^ @ … { F e } }`, and the payload goes over with its owner as it does there (agora #1439).
// main (before this PR): ASan heap-use-after-free.
// map: §2.2 | A2 | runs-clean | - | a try hands its payload over as the match it stands for
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

% Say [T] { @ say T x → i }

: Dog { String nm }

% Say Dog { @ say Dog d → i { ^ ( string_len . d nm ) } }

: Held { % Say what i k }

: Text { String s i k }

: Word { ! String i r i k }

@ text i t → !String i { ^ ? > t 0 @ !String i { T ( ms t ) } @ !String i { F 5 } }

@ held i t → !Held i { ^ ? > t 0 @ !Held i { T @ Held { ( dyn Say @ Dog { ( ms t ) } ) 2 } } @ !Held i { F 5 } }

@ many i t → !( Vec String ) i {
    ? <= t 0 { ^ @ !( Vec String ) i { F 5 } } {}
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( ms t ) )
    ^ @ !( Vec String ) i { T v }
}

@ eat sink String s → i { ^ ( string_len s ) }

@ take sink Held h → i { ^ ( say . h what ) }

@ all sink ( Vec String ) v → i { ^ ( vec_len [String] v ) }

@ names i t → !i i {
    : !String i q1 ( text t )
    : !String i q2 ( text t )
    : !String i q3 ( text t )
    : !String i q4 ( text t )
    : String x \ q1
    : i n ( eat \ q2 )
    : Text l @ Text { \ q3 3 }
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v \ q4 )
    ^ @ !i i { T + + ( string_len x ) n + ( string_len . l s ) ( vec_len [String] v ) }
}

@ no_copy i t → !i i {
    : !Held i q1 ( held t )
    : !Held i q2 ( held t )
    : !Held i q3 ( held t )
    : Held x \ q1
    : ( Vec Held ) v ( vec_new [Held] )
    ( vec_push [Held] v \ q3 )
    ^ @ !i i { T + + ( say . x what ) ( take \ q2 ) ( vec_len [Held] v ) }
}

@ places i t → !i i {
    : Word w @ Word { ( text t ) 1 }
    : !String i q ( text t )
    : !( Vec String ) i m ( many t )
    : String f \ . w r
    : String g \ { q }
    : String h \ { ? > t 5 ( text 1 ) ( text t ) }
    ^ @ !i i { T + + ( string_len f ) ( string_len g ) + ( string_len h ) ( all \ m ) }
}

@ main → i {
    : ~ i sum 0
    : ~ i t 0
    ~ < t 8 {
        ?? ( names t ) { T n → { = sum + sum n } F e → { = sum + sum e } }
        ?? ( no_copy t ) { T n → { = sum + sum n } F e → { = sum + sum e } }
        ?? ( places t ) { T n → { = sum + sum n } F e → { = sum + sum e } }
        = t + t 1
    }
    ? != sum 1996 {
        ( nurl_eprintln ( nurl_str_cat `probe check failed: the sum is ` ( nurl_str_int sum ) ) )
        ^ 1
    } {}
    ^ 0
}
