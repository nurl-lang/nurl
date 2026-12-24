// locked_try_take.nu — the value where nobody has it, and at once the answer
// that somebody does (stdlib/std/thread.nu).

$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`

@ look ( Locked String ) l → v {
    ?? ( locked_try_take [String] l ) {
        T text → {
            ( nurl_println ( string_data text ) )
            ( locked_restore [String] l ( string_concat text ( string_from ` and more` ) ) )
        }
        F → { ( nurl_println `somebody has it` ) }
    }
}

@ main → i {
    : ( Locked String ) l ( locked_new [String] ( string_from `some text` ) )
    ( look l )
    : String out ( locked_take [String] l )
    ( look l )
    ( locked_restore [String] l out )
    ( locked_update [String] l \ inout String _s → v {
        ?? ( thread_spawn \ → v { ( look l ) } ) { T t → { : i _j ( thread_join t ) } F _ → {} }
    } )
    ( look l )
    ^ 0
}
