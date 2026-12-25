// exit_inside_an_unfinished_expression_releases_what_was_made: `( two ( mk ) \ ( g ) )`, `@ P { ( mk ) \ ( g ) }`, `[String | ( mk ) \ ( g ) ]`: a `\` that fails, a `^`, a `break` or a `continue` in a later argument or field left with nobody to release what the earlier ones had made.
// Closed: what an unfinished call or literal holds is known at every way out, which releases it, newest first (agora #1543).
// main (before this PR): LeakSanitizer.
// map: §2.1 | A2 | runs-clean | - | a way out of an unfinished expression releases what it holds
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Pair { String a String b }

: | Kept { Both String ? String i None }

% Say [T] { @ say T x → i }

: Dog { String nm }

% Say Dog { @ say Dog d → i { ^ ( string_len . d nm ) } }

@ mk → String { ^ ( string_from `a string long enough for the heap` ) }

@ g i t → !String i { ^ ? > t 0 @ !String i { T ( mk ) } @ !String i { F 5 } }

@ n i t → !i i { ^ ? > t 0 @ !i i { T t } @ !i i { F 7 } }

@ len2 String a String b → i { ^ + ( string_len a ) ( string_len b ) }

@ eat2 sink String a i k → i { ^ + ( string_len a ) k }

@ text s a i k → i { ^ + ( nurl_str_len a ) k }

@ spoken %Say w i k → i { ^ + ( say w ) k }

@ run ( @ i i ) f i k → i { ^ ( f k ) }

@ pair i t → !Pair i { ^ @ !Pair i { T @ Pair { ( mk ) \ ( g t ) } } }

@ calls i t → !i i {
    : String own ( mk )
    : String moved ( mk )
    : i a ( len2 ( mk ) \ ( g t ) )
    : i b ( eat2 moved \ ( n t ) )
    : i c ( eat2 ( mk ) ?? ( n t ) { T k → k F e → ^ @ !i i { F e } } )
    : i d ( text ( nurl_str_cat `a raw string ` `made here` ) \ ( n t ) )
    : i e ( spoken ( dyn Say @ Dog { ( mk ) } ) \ ( n t ) )
    : i f ( run \ i k → i { ^ + k ( string_len own ) } \ ( n t ) )
    ^ @ !i i { T + + + a b + c d + e f }
}

@ literals i t → !i i {
    : [String v [String | ( mk ) \ ( g t ) ( mk )]
    : Kept k @ Kept { Both ( mk ) @ ?String { T ( mk ) } \ ( n t ) }
    : i m ( len2 { ( mk ) } ? > t 9 ( mk ) \ ( g t ) )
    ^ @ !i i { T + + ( string_len . v 1 ) m ?? k { Both a o q → + ( string_len a ) q None → 0 } }
}

@ loops i t → i {
    : ~ i sum 0
    : ~ i k 0
    ~ < k 4 {
        = k + k 1
        = sum + sum ( eat2 ( mk ) ?? ( n - t k ) { T q → q F _ → { ? > k 2 { break } {} continue } } )
    }
    ^ sum
}

@ of ! i i r → i { ^ ?? r { T q → q F e → e } }

@ main → i {
    : ~ i sum 0
    : ~ i t 0
    ~ < t 4 {
        = sum + sum ?? ( pair t ) { T p → ( len2 . p a . p b ) F e → e }
        = sum + sum + + ( of ( calls t ) ) ( of ( literals t ) ) ( loops t )
        = t + t 1
    }
    ( nurl_println_int sum )
    ^ 0
}
