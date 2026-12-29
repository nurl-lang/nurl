// (AGORA-1969) `pick` hands back a value of its own on some calls and a part of its
// parameter on others; nurlc asks it which right after each call (`@__nurl_ret_own`).
// `once` keeps the result till its end, `each` in a loop, `joined` past a join. selftest.sh
// turns the answer round, takes it for always or for never, and uses the result past
// what it may be lent out of.
$ `stdlib/core/string.nu`

: Row { String name i n }

@ len String s → i { ^ ( string_len s ) }

@ pick Row r b own → String {
    ? own { ^ ( string_from `a text of its own` ) } {}
    ^ . r name
}

@ once Row r b own → i {
    : String p ( pick r own )
    ^ ( len p )
}

@ each Row r i n → i {
    : ~ i k 0
    : ~ i sum 0
    ~ < k n {
        : String p ( pick r == k 1 )
        = sum + sum ( len p )
        = k + k 1
    }
    ^ sum
}

@ joined Row r b own b more → i {
    : String p ( pick r own )
    : ~ i a ( len p )
    ? more { = a + a ( len p ) } {}
    ^ + a ( len p )
}

// (`r` is released at the end, after the last use of what may be a part of it)
@ out_of_its_own b own → i {
    : Row r @ Row { ( string_from `lent` ) 1 }
    : String p ( pick r own )
    ^ ( len p )
}

// (never the caller's: it says so of no call)
@ name_of Row r → String { ^ . r name }

@ given_another b c → i {
    : Row r @ Row { ( string_from `lent` ) 1 }
    : ~ String p ( name_of r )
    ? c { = p ( string_from `own` ) } {}
    ^ ( len p )
}

@ second_name b c → i {
    : Row r @ Row { ( string_from `lent` ) 1 }
    : ~ Row p r
    ? c { = p @ Row { ( string_from `own` ) 2 } } {}
    ^ ( len . p name )
}

@ main → i {
    : Row r @ Row { ( string_from `lent` ) 1 }
    ^ - + + + + + ( once r T ) ( each r 3 ) ( joined r F T ) ( out_of_its_own F ) ( given_another T ) ( second_name F ) 65
}
