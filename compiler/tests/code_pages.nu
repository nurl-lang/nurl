// code_pages.nu — a page of generated code goes back and forth between
// writable and executable (nurl_code_seal, nurl_code_open), so that code can
// be added or patched after the first of it has run.
//
// Only x86-64 hosts with mmap have such pages. Elsewhere every call answers
// "not here", which is checked, and the rest is printed as if it had been
// tried: a program that makes code links everywhere.

unsafe & `c` @ nurl_code_alloc i n → *u

unsafe & `c` @ nurl_code_seal *u p i n → i

unsafe & `c` @ nurl_code_open *u p i n → i

unsafe & `c` @ nurl_code_free *u p i n → v

unsafe & `c` @ nurl_call_code *u f *u a → i

@ say s what b ok → v { ( nurl_print what ) ( nurl_println ? ok `: yes` `: NO` ) }

// mov eax, n; ret
unsafe @ put_code * u p i n → v {
    = . p 0 # u 184
    = . p 1 # u n
    = . p 2 # u 0
    = . p 3 # u 0
    = . p 4 # u 0
    = . p 5 # u 195
}

unsafe @ pages → v {
    : i LEN 4096
    : *u p ( nurl_code_alloc LEN )
    : b here != # i p 0
    ? here { ( put_code p 7 ) } {}
    : i sealed ( nurl_code_seal p LEN )
    ( say `sealed, or not here` == sealed ? here 0 -1 )
    ( say `the code runs` | ! here == 7 ( nurl_call_code p p ) )
    : i opened ( nurl_code_open p LEN )
    ( say `opened, or not here` == opened ? here 0 -1 )
    ? here { ( put_code p 9 ) } {}
    ( say `sealed again` == ( nurl_code_seal p LEN ) ? here 0 -1 )
    ( say `the changed code runs` | ! here == 9 ( nurl_call_code p p ) )
    ( nurl_code_free p LEN )
}

unsafe @ main → i {
    ( pages )
    ^ 0
}
