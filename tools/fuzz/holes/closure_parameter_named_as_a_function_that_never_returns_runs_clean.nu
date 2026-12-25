// closure_parameter_named_as_a_function_that_never_returns_runs_clean: a closure parameter hides a function of its name, also for whether the call comes back.
// Closed (AGORA-1612): a call through a closure value goes by a name no function has (`$stop`, gen_call_body), and a block's last call is looked up among the functions that never return only where no binding or parameter has the name (__names_value).
// main 5868ee52f: `( stop 1 )` ends the block with `unreachable`; the code behind it, the caller's drops included, is whatever comes next in the module.
// map: §2.11 | A2 | runs-clean | - | a call through a closure value has the summary of its type, never that of a function of its name
$ `stdlib/core/string.nu`

@ stop i x → i { ( nurl_panic `never called` ) }

@ run ( @ v i ) stop b c → v { ? c { ( stop 1 ) } { ( stop 2 ) } }

@ main → i {
    : String s ( string_from `a text that is long enough for the heap` )
    ( run \ i k → v { ( nurl_println_int k ) } T )
    ( nurl_println ( string_data s ) )
    ^ 0
}
