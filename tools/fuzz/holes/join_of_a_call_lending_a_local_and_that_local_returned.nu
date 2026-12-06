// join_of_a_call_lending_a_local_and_that_local_returned: AGORA-869 — `? c ( id l ) l`: the join names l on one arm and what `id` lends of l on the other
// Guard for the join rule that lets a join with a call's lend on an arm move the owners it names itself: an owner the call may also lend out of is not one it moves, so the lend of l is still refused as released on the way out.
// map: §2.8 | A2 | rejected | - | a join of a local and a call lending that same local, handed back (D has a `drop`, no copy)
$ `stdlib/core/string.nu`

: D { String s }

% Drop D { @ drop D d → v { ( nurl_println `drop` ) } }

@ mk → D { ^ @ D { ( string_from `a string long enough for a heap buffer ok` ) } }

@ id D d → D { ^ d }

@ g b c → D { : D l ( mk ) ? c ( id l ) l }

@ main → i { : D r ( g T ) ( nurl_println_int ( string_len . r s ) ) ^ 0 }
