// map: §2.10 | A2 | rejected | - | AGORA-1353: a binding given a value that holds a view of a part of its own old value (in the literal)
// AGORA-1353: refused - the assignment releases the old value, part and all; a handle of a part is no keep rule (main be73174a: accepted, heap-use-after-free)
$ `stdlib/core/string.nu`

: Pair {
    String own
    s txt
}

@ main → i {
    : ~ Pair p @ Pair { ( string_from `a` ) `` }
    = p @ Pair { ( string_from `b` ) ( string_data . p own ) }
    ( nurl_println . p txt )
    ^ 0
}
