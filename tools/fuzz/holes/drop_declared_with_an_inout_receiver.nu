// drop_declared_with_an_inout_receiver: AGORA-1442: the release glue calls `drop` with the value, the body read it as an address
// A one-line destructor with `inout` in its receiver read past the value.
// map: §7.6 | A2 | rejected | - | AGORA-1442: a `% Drop` whose `drop` takes its receiver `inout`
$ `stdlib/core/string.nu`

: D { String nm }

% Drop D { @ drop inout D d → v { ( nurl_println ( string_data . d nm ) ) } }

@ main → i {
    : D a @ D { ( string_from `a` ) }
    ( nurl_println `x` )
    ^ 0
}
