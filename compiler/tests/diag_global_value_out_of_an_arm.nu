// diag_global_value_out_of_an_arm.nu — see diag_global_value_given_to_a_sink.nu: the
// global is handed over by an arm of a `?` (AGORA-2098).
: Dev { i id }

@ Dev_drop sink Dev d → v {}

: ~ Dev g_dev 0

unsafe @ given b c → v { ( late ? c g_dev @ Dev { 1 } ) }

@ late Dev d → v { ( eat d ) }

@ eat sink Dev d → v {}

@ main → i {
    ( given T )
    ^ 0
}
