// A raw string binding read as an argument, a field or an element, and given a new
// value behind it, before the call or the literal takes it (AGORA-1926).
$ `stdlib/core/string.nu`

: W { s v i n }

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ show s x i n → v { ( nurl_println_int + n ( nurl_str_len x ) ) }

@ positional → v { : ~ s m ( mk `a` ) ( show m { = m ( mk m ) 4 } ) }

@ named → v { : ~ s m ( mk `a` ) ( show x : m n : { = m ( mk m ) 4 } ) }

@ a_literal_text → v { : ~ s m `a` ( show m { = m `bcd` 4 } ) }

@ on_some_runs i n → v { : ~ s m ( mk `a` ) ( show m { ? > n 3 { = m ( mk m ) } {} 4 } ) }

@ through_a_closure → v { : ~ s m ( mk `a` ) : ( @ v s i ) f \ s a i b → v { ( show a b ) } ( f m { = m ( mk m ) 4 } ) }

@ field → v { : ~ s m ( mk `a` ) : W w @ W { m { = m ( mk m ) 4 } } ( show . w v 1 ) }

@ element → v { : ~ s m ( mk `a` ) : [s xs [s | m { = m ( mk m ) `z` }] ( show . xs 0 1 ) }

@ add i k → ( @ i i ) { ^ \ i a → i { ^ + a k } }

@ app ( @ i i ) f i n → i { ^ ( f n ) }

@ a_closure → v { : ~ ( @ i i ) f ( add 1 ) ( nurl_println_int ( app f { = f ( add 2 ) 4 } ) ) }

@ change inout ( @ i i ) f → i { = f ( add 3 ) ^ 4 }

@ a_closure_changed_by_a_call → v { : ~ ( @ i i ) f ( add 1 ) ( nurl_println_int ( app f ( change f ) ) ) }

@ main → i { ^ 0 }
