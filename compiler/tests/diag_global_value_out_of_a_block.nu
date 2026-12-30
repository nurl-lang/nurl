// diag_global_value_out_of_a_block.nu — see diag_global_value_given_to_a_sink.nu: the
// global is handed over by the end of a block (AGORA-2098).
: Dev { i id }

@ Dev_drop sink Dev d → v {}

: ~ Dev g_dev 0

unsafe @ given → v { ( late { g_dev } ) }

@ late Dev d → v { ( eat d ) }

@ eat sink Dev d → v {}

@ main → i {
    ( given )
    ^ 0
}
