// value_copied_with_a_handle_whose_own_copy_panics_at_every_call_runs_clean: the copies nurlc writes — of a struct, an enum's payloads, an owned slice, a Vec in a struct, a closure's environment, and of these in each other — of a package handle whose own `_clone` panics at its k-th call, under `recover`, for every k; what was copied before the panic is dropped, each once.
// Guard for AGORA-2055: such a copy held what it had made in registers, a new buffer or a new environment, and nothing released those where the next part's copy panicked.
// map: §7.2 | B | runs-clean | - | AGORA-2055 guard: a copy nurlc writes, of a value with a handle whose own `_clone` panics at any call; every part copied is dropped once, nothing leaks
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_left 0
: ~ i g_live 0

// A package's handle: it owns a heap String, and its copy is its own code.
: Tok { String tag i id }

@ Tok_drop sink Tok t → v { = g_live - g_live 1 }

@ Tok_clone Tok t → Tok {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `clone panics` ) } {}
    = g_live + g_live 1
    ^ @ Tok { ( string_from `a tag long enough for the heap` ) . t id }
}

@ tok i id → Tok {
    = g_live + g_live 1
    ^ @ Tok { ( string_from `a tag long enough for the heap` ) id }
}

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

: One { String a Tok t String b }

: Three { Tok a String s Tok b i n Tok c }

: | Pick { Pair Tok Three Mix String Tok String Tok Non }

: Row { String s [Tok ts [String ss }

: Many { ( Vec Tok ) v ( Vec Three ) w String s }

: May { ? Tok a ! Tok String b ? Three c }

: Call { String s ( @ i i ) f Tok t ( @ i i ) g }

: All { Pick p Row r Many m May o Call c Tok t }

@ three i n → Three { ^ @ Three { ( tok n ) ( text ) ( tok + n 1 ) n ( tok + n 2 ) } }

@ call i n → Call {
    : Tok t ( tok n )
    : Three h ( three n )
    : String s ( text )
    ^ @ Call { ( text ) \ i x → i { ^ + + x . t id + . h n ( string_len s ) } ( tok n ) \ i x → i { ^ + x . h n } }
}

@ row → Row { ^ @ Row { ( text ) [Tok | ( tok 1 ) ( tok 2 ) ( tok 3 )] [String | ( text ) ( text )] } }

@ many → Many {
    : ( Vec Tok ) v ( vec_new [Tok] )
    : ( Vec Three ) w ( vec_new [Three] )
    : ~ i k 0
    ~ < k 4 { ( vec_push [Tok] v ( tok k ) ) ( vec_push [Three] w ( three k ) ) = k + k 1 }
    ^ @ Many { v w ( text ) }
}

@ may → May { ^ @ May { @ ?Tok { T ( tok 1 ) } @ !Tok String { T ( tok 2 ) } @ ?Three { T ( three 3 ) } } }

// Runs `f` with the copy panicking at call k, for k = 1, 2, … until a run finishes; the live
// count must be back where it was after each.
@ sweep s what ( @ v ) f → v {
    : i base g_live
    : ~ i k 1
    : ~ b done F
    : ~ i bad 0
    ~ ! done {
        = g_left k
        : !v PanicInfo r ( recover f )
        = g_left -1
        ?? r { T _ → { = done T } F _ → {} }
        ? != g_live base { = bad + bad 1 } {}
        = k + k 1
    }
    : String o ( string_from what )
    ( string_push_str o `: swept ` )
    ( string_push_int o - k 1 )
    ( string_push_str o ? == bad 0 ` calls, every copy dropped once` ` calls, COPIES LEFT` )
    ( nurl_println ( string_data o ) )
    ? != bad 0 { ( nurl_eprintln ( nurl_str_cat `probe check failed: copies left of ` what ) ) } {}
}

@ main → i {
    {
        : One a @ One { ( text ) ( tok 1 ) ( text ) }
        ( sweep `one` \ → v { : One c ( mem_dup a ) } )
        : Three b ( three 1 )
        ( sweep `three` \ → v { : Three c ( mem_dup b ) } )
        : Pick p @ Pick { Pair ( tok 1 ) ( three 2 ) }
        ( sweep `pair` \ → v { : Pick c ( mem_dup p ) } )
        : Pick q @ Pick { Mix ( text ) ( tok 1 ) ( text ) ( tok 2 ) }
        ( sweep `mix` \ → v { : Pick c ( mem_dup q ) } )
        : Row r ( row )
        ( sweep `row` \ → v { : Row c ( mem_dup r ) } )
        : Many m ( many )
        ( sweep `many` \ → v { : Many c ( mem_dup m ) } )
        : May o ( may )
        ( sweep `may` \ → v { : May c ( mem_dup o ) } )
        : Call f ( call 1 )
        ( sweep `call` \ → v { : Call c ( mem_dup f ) } )
        : All z @ All { @ Pick { Pair ( tok 1 ) ( three 2 ) } ( row ) ( many ) ( may ) ( call 2 ) ( tok 9 ) }
        ( sweep `all` \ → v { : All c ( mem_dup z ) } )
    }
    ? == g_live 0 { ( nurl_println `every Tok dropped` ) } { ( nurl_eprintln ( nurl_str_cat `probe check failed: live Toks left: ` ( nurl_str_int g_live ) ) ) }
    ^ 0
}
