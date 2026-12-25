// number_with_a_destructor_of_one_of_two_owners_returned_runs_clean: a value
// with a destructor and nothing in it to tell it by, under a name given one
// of two owners' by `=`: the arm that ran says which owner gives it up. Both
// did, and a destructor never ran (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | the arm that ran says which owner it was
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: N { i n }

% Drop N { @ drop sink N x → v { ( nurl_print `drop ` ) ( nurl_println_int . x n ) } }

: B { N f i k }

@ f b c → B { : ~ N a @ N { 1 } : ~ N o @ N { 2 } : ~ N v @ N { 3 } = v ? c a o ^ @ B { v 1 } }

@ main → i { : B z ( f T ) ( nurl_println_int . . z f n ) : B y ( f F ) ( nurl_println_int . . y f n ) ^ 0 }
