// number_with_a_destructor_of_one_of_two_owners_returned: a value with a
// destructor and nothing in it to tell it by, under a name given one of two
// owners' by `=`: which of them holds it is not known, and both gave it up: a
// destructor never ran (AGORA-1844).
// map: §2.2, §7.6 | A2 | rejected | - | refused where nothing tells which owner holds it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: N { i n }

% Drop N { @ drop sink N x → v { ( nurl_print `drop ` ) ( nurl_println_int . x n ) } }

: B { N f i k }

@ f b c → B { : ~ N a @ N { 1 } : ~ N o @ N { 2 } : ~ N v @ N { 3 } = v ? c a o ^ @ B { v 1 } }

@ main → i { : B z ( f > ( nurl_argc ) 0 ) ( nurl_println_int . . z f n ) ^ 0 }
