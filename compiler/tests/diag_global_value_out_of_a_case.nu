// diag_global_value_out_of_a_case.nu — see diag_global_value_given_to_a_sink.nu: the
// global is handed over by a case of a `??` (AGORA-2098).
: Dev { i id }

@ Dev_drop sink Dev d → v {}

: ~ Dev g_dev 0

unsafe @ given ? i c → v { ( late ?? c { T _n → g_dev F → @ Dev { 1 } } ) }

@ late Dev d → v { ( eat d ) }

@ eat sink Dev d → v {}

@ main → i {
    ( given @ ?i { T 1 } )
    ^ 0
}
