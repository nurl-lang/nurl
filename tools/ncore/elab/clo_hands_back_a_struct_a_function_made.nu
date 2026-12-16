// A closure hands back a struct a function made: nurlc's value clone of the result (`nurl_strdup` of a struct), a copy part by part (AGORA-1187).
$ `stdlib/core/string.nu`

: Head { i len String kind }
: Resp { i code Head head String body }

@ handle i k → Resp {
    ^ @ Resp { k @ Head { 2 ( string_from `text` ) } ( string_from `ok` ) }
}

@ main → i {
    : ( @ Resp i ) f \ i k → Resp { ^ ( handle k ) }
    : Resp r ( f 200 )
    ^ - . r code 200
}
