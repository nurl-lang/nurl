// (AGORA-2059) A slice literal on each way of a branch, in a loop, beside an owner assigned anew:
// each is made and released there. Before the literal was followed from where it is made, its
// release was taken for one of a value already released.
$ `stdlib/core/string.nu`

@ say String o [i at i c → v {}

@ body b q → String {
    : ~ String o ( string_new )
    = o ( string_replace o `a` `b` )
    : ~ i k 0
    ~ < k 16 {
        ? q { ( say o [i | 8] ? < k 8 97 98 ) } { ( say o [i | k] 0 ) }
        = k + k 1
    }
    ^ o
}

@ main → i { ( nurl_println ( string_data ( body T ) ) ) ^ 0 }
