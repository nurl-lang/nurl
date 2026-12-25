// An arm over an integer is a number known when the program is compiled: what
// else stands there is named, with what to write (AGORA-1540).
: i RED 1

: i BIG 70000

: ~ i level 5

: s NAME `red`

@ a_binding i code i k → i { ^ ?? code { k → 1 _ → 2 } }

@ a_changing_global i code → i { ^ ?? code { level → 1 _ → 2 } }

@ a_text i code → i { ^ ?? code { NAME → 1 _ → 2 } }

@ too_large u16 code → i { ^ ?? code { BIG → 1 _ → 2 } }

@ too_large_beside u16 code → i { ^ ?? code { 1 | 2 | BIG → 1 _ → 2 } }

@ unknown i code → i { ^ ?? code { BLUE → 1 _ → 2 } }

@ unknown_beside i code → i { ^ ?? code { RED | BLUE → 1 _ → 2 } }

@ twice i code → i { ^ ?? code { 1 → 1 2 → 3 RED → 2 _ → 4 } }

@ twice_beside i code → i { ^ ?? code { 1 | 3 → 1 2 | 3 → 2 _ → 4 } }

@ guarded_first i code i k → i { ^ ?? code { 1 ? > k 0 → 1 1 → 2 _ → 3 } }

@ no_number i code → i { ^ ?? code { 1 | → 1 _ → 2 } }

@ main → i { ^ 0 }
