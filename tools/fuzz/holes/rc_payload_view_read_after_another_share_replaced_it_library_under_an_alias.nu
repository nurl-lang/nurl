// rc_payload_view_read_after_another_share_replaced_it_library_under_an_alias: AGORA-1606 — an alias on a standard library import renamed the module's declarations (`r::Rc` was `r__Rc`), so the rules that know a shared handle by the library's name did not see one: `rc_set` through a second handle left a view of the old payload alive. A library module keeps its own names; its alias is a second spelling of them.
// map: §2.10 | A2 | rejected | - | AGORA-1606: a view of an Rc's payload, rc.nu imported under an alias
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu` r

: Nd { String t }

@ main → i {
    : ( r::Rc Nd ) a ( r::rc_new [Nd] @ Nd { ( string_from `a text long enough for the heap` ) } )
    : ( r::Rc Nd ) b ( r::rc_clone [Nd] a )
    : s v ( string_data . ( r::rc_get [Nd] a ) t )
    ( r::rc_set [Nd] b @ Nd { ( string_from `another text long enough for it` ) } )
    ( nurl_println v )
    ^ 0
}
