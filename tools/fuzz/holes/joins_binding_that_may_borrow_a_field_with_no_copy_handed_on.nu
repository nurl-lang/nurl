// joins_binding_that_may_borrow_a_field_with_no_copy_handed_on: the store hands
// `. h a` to `keep`, and where `c` does not hold `keep` still reads `. h b`.
// 'eat' would release that, and `h` once more.
// map: §7.6 | A2 | rejected | - | what a join's binding borrows on some runs of a value with no copy is not handed on (AGORA-1460)
$ `stdlib/core/string.nu`

: N { String t }

% Drop N { @ drop sink N x → v { ( nurl_println_int ( string_len . x t ) ) } }

: H { N a N b }

@ mk i k → N { ^ @ N { ( string_from ( nurl_str_cat `a text of its own, long enough ` ( nurl_str_int k ) ) ) } }

@ eat sink N x → v {}

@ f b c → v {
    : ~ H h @ H { ( mk 1 ) ( mk 2 ) }
    : N keep ? c . h a . h b
    = . h a ( mk 3 )
    ( eat keep )
}

@ main → i {
    ( f T )
    ( f F )
    ^ 0
}
