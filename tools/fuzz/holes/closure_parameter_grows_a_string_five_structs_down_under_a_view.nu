// map: §2.11 | A2 | rejected | - | as deep as a loan is followed (AGORA-1981)
$ `stdlib/core/string.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

: A { String s i n } : B { A a i n } : C { B b i n } : D { C c i n } : E { D d i n }

@ outer ( @ v E ) g E v → v { : s w ( string_data . . . . . v d c b a s ) ( g v ) ( nurl_println w ) }

@ main → i { : E e @ E { @ D { @ C { @ B { @ A { ( mk 1 ) 1 } 1 } 1 } 1 } 1 } ( outer \ E x → v { ( string_push_str . . . . . x d c b a s `more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more` ) } e ) ^ 0 }
