// diag_type_argument_in_two_parentheses.nu — read by the pre-scan before the
// function that names it (AGORA-2022).
: D [T] { T f }

@ run ( D ( D D ( ( D i ) ) ) ) x → i { ^ 0 }

@ main → i { ^ 0 }
