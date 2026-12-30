// (AGORA-2112) A function that takes a text (`sink`) and does nothing with it: it releases it, on
// every way out. And one that keeps a view of a raw text, over a call that may panic: the text is
// its caller's.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ gone sink String a i k → i { ^ + k 1 }

: Named { s name String more ( @ i ) f }

@ more i n → String { ? > n 3 { ( panic `no more` ) } {} ^ ( string_from `m` ) }

@ named s name i n → Named { ^ @ Named { name ( more n ) \ → i { ^ n } } }

@ main → i {
    ( nurl_println_int ( gone ( string_from `a` ) 1 ) )
    ?? ( recover \ → v { : Named x ( named `n` 1 ) ( nurl_println . x name ) } ) { T u → {} F e → {} }
    ^ 0
}
