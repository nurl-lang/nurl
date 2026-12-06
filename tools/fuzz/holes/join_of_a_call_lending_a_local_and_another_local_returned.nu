// join_of_a_call_lending_a_local_and_another_local_returned: AGORA-869 — `? c ( id l ) m`: the local m moves out with the return, but what `id` lends of the local l does not, and l is released on the way out (D has a `drop`, so it has no copy)
// Guard for the join rule that lets a join with a call's lend on an arm move the owners it names itself: l is only reached through the call, so it is no owner the join moves. Accepted, the caller would hold l's value after g released it.
// map: §2.8 | A2 | rejected | - | a join of a call lending a local and another local, handed back
$ `stdlib/core/string.nu`

: D { String s }

% Drop D { @ drop D d → v { ( nurl_println `drop` ) } }

@ mk → D { ^ @ D { ( string_from `a string long enough for a heap buffer ok` ) } }

@ id D d → D { ^ d }

@ g b c → D { : D l ( mk ) : D m ( mk ) ? c ( id l ) m }

@ main → i { : D r ( g T ) ( nurl_println_int ( string_len . r s ) ) ^ 0 }
