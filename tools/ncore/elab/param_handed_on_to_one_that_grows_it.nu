// AGORA-2103: a function hands its parameter on, whole, to one that grows it
// under another name (`: ~ more v`). The summaries of both say `ireallocs`
// alone, and the grower's term takes it `inout .drop`; so does the caller's,
// and in turn that caller's (C.Elab's raiseOf).
$ `stdlib/core/vec.nu`

@ grow ( Vec ( Vec i ) ) v → v {
    : ~ ( Vec ( Vec i ) ) more v
    ( vec_push [( Vec i )] more ( vec_new [i] ) )
}

@ f ( Vec ( Vec i ) ) v → v { ( grow v ) }

@ g i n ( Vec ( Vec i ) ) v → v { ? > n 0 { ( f v ) ( g - n 1 v ) } {} }

@ main → i {
    : ( Vec ( Vec i ) ) v ( vec_new [( Vec i )] )
    ( g 2 v )
    ^ - ( vec_len [( Vec i )] v ) 2
}
