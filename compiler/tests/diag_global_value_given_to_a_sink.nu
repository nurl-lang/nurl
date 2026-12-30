// diag_global_value_given_to_a_sink.nu — see diag_global_value_handed_over.nu: the
// function that is handed the global takes it over through another one, which is
// read later (AGORA-2098).
: Dev { i id }

@ Dev_drop sink Dev d → v {}

: ~ Dev g_dev 0

unsafe @ given → v { ( late g_dev ) }

@ late Dev d → v { ( eat d ) }

@ eat sink Dev d → v {}

@ main → i {
    ( given )
    ^ 0
}
