// The last call of a function, `^ ( call1 g )`, panics: the closure that the frame has is let go, and what it captured with it.
// The call was marked `tail`, which promises LLVM that the callee reads nothing of the frame: at -O2 the store
// of the closure's owner mark was dropped, which the panic journal reads, and the closure was lost (AGORA-2255).
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: ~ i g_live 0

: Tok { String tag }

@ Tok_drop sink Tok t → v { = g_live - g_live 1 }

@ Tok_clone Tok t → Tok { = g_live + g_live 1 ^ @ Tok { ( string_clone . t tag ) } }

@ tok → Tok { = g_live + g_live 1 ^ @ Tok { ( string_from `a tag long enough for the heap` ) } }

@ risky i k → i { ? == k 32 { ( panic `boom` ) } {} ^ + k 1 }

@ mk i k → ( @ i ) { : Tok t ( tok ) ^ \ → i { ^ ( risky + k ( string_len . t tag ) ) } }

@ call1 ( @ i ) f → i { ^ ( f ) }

@ held i k → i { : ( @ i ) g ( mk k ) ^ ( call1 g ) }

@ main → i {
    : ~ i got 0
    : ~ i k 0
    ~ < k 4 {
        : !v PanicInfo r ( recover \ → v { = got + got ( held k ) } )
        = k + k 1
    }
    ( nurl_println_int got )
    ( nurl_println_int g_live )
    ^ 0
}
