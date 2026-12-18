// A closure with a capture, whose code hands its two parameters to a
// function keeping a view of one in the other: the hold pair names the
// parameters by position, though the capture is numbered first (review of
// #3020).
$ `stdlib/core/vec.nu`

@ keep inout ( Vec s ) out s t → v { ( vec_push [s] out t ) }

@ main → i {
    : i n 2
    : ( @ i inout ( Vec s ) s ) add \ inout ( Vec s ) out s t → i {
        ( keep out t )
        ^ + ( vec_len [s] out ) n
    }
    : ~ ( Vec s ) xs ( vec_new [s] )
    : i r ( add xs `a` )
    ^ r
}
