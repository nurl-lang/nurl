// diag_global_of_an_unknown_type.nu — a global's type is looked up also where it
// is written out, an option or a closure's, and not a name alone (AGORA-2190).
: Box [A] { A x }

: ~ ( @ Box ) g_makes 0

: ~ ? Nowhere g_maybe 0

: ~ ( @ i Nowhere ) g_takes 0

: ~ ( @ Later ) g_later 0

: Later { i x }

@ main → i { ^ 0 }
