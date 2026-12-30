// diag_global_value_handed_over.nu — a global keeps what it holds. A value that
// cannot be copied, handed over to a new owner, was released by both, in unsafe
// code without a word (AGORA-2098): handed back, given to a `sink`, put into a
// struct or an option.
: Dev { i id }

@ Dev_drop sink Dev d → v {}

: Held { Dev d }

: ~ Dev g_dev 0

@ eat sink Dev d → v {}

unsafe @ returned → Dev { ^ g_dev }

unsafe @ tail → Dev { g_dev }

unsafe @ in_a_struct → Held { ^ @ Held { g_dev } }

unsafe @ in_an_option → ?Dev { ^ @ ?Dev { T g_dev } }

@ main → i { ^ 0 }
