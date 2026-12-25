// element_read_across_a_call_that_writes_into_raw_memory_it_owns_runs_clean: a call writes a byte into the memory a struct with a `% Drop` of its own holds by a raw pointer, the struct in a field of a Vec's element; the caller's handle of that element is read after the call.
// The change is one inside that memory, a step past the third of its path, of which no type is known. Cut at the struct it would be a new value of the field, which ends every handle of the element: a first form of AGORA-1559's fix refused packages/RISC-V-emulator so.
// map: §2.10 | A2 | runs-clean | - | AGORA-1559: a summary keeps the step into a container, whatever the type of what it holds
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Raw { * u at i n }

% Drop Raw { unsafe @ drop Raw r → v { ( nurl_free . r at ) } }

unsafe @ raw_new i n → Raw { ^ @ Raw { ( nurl_alloc n ) n } }

unsafe @ raw_put Raw r i k u x → v { : *u p . r at = . p k x }

unsafe @ raw_at Raw r i k → i { : *u p . r at ^ # i . p k }

: J { Raw cells String name }

: M { ( Vec J ) jit i n }

@ note M m i k → v { ( raw_put . ( vec_at [J] . m jit 0 ) cells k # u 7 ) }

@ main → i {
    : ( Vec J ) js ( vec_new [J] )
    ( vec_push [J] js @ J { ( raw_new 16 ) ( string_from `a name on the heap` ) } )
    : M m @ M { js 1 }
    : J j ( vec_at [J] . m jit 0 )
    ( note m 1 )
    ( nurl_println ( string_data . j name ) )
    ( nurl_println_int ( raw_at . j cells 1 ) )
    ^ 0
}
