// A packed Vec of an option of an enum (AGORA-1066, CodeRabbit on #2489):
// the option's layout lists ` %Small ` with spaces around it, and its
// alignment is the enum's (8), which the packed layout allows. The
// alignment memo is keyed by the trimmed type, so the field finds what the
// enum's declaration recorded instead of reading as an unknown layout.
$ `stdlib/core/vec.nu`

: | Small { A B i }

unsafe @ scratch → i {
    : ( Vec ? Small ) v ( vec_with_cap_packed [? Small] 4 )
    ^ ( vec_len [? Small] v )
}

@ main → i {
    ( nurl_println_int ( scratch ) )
    ^ 0
}
