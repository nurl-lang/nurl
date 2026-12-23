// A loop whose containers hold, round after round, copies of what they held:
// the check held one loan at a few places of the values more each round, drew
// them together at the place above once they were too many, and got them back
// from the next round — it went to and fro between the two and the compiler
// never ended (AGORA-1548). `~` over a condition, and over a container.
$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`

: S3 { s a s b s c }

: N3 { S3 x S3 y ( Vec S3 ) h }

@ over_cond s t i k → i {
    : ~ S3 e @ S3 { t t t }
    : ( Vec S3 ) q ( vec_new [S3] )
    ( vec_push [S3] q ( mem_dup e ) )
    : ~ N3 n @ N3 { ( mem_dup e ) ( mem_dup e ) ( vec_clone [S3] q ) }
    : ( Vec N3 ) p ( vec_new [N3] )
    ( vec_push [N3] p ( mem_dup n ) )
    : ~ i j 0
    ~ < j k {
        = j + j 1
        ( vec_push [N3] p @ N3 { ( mem_dup . n x ) ( mem_dup e ) ( vec_clone [S3] q ) } )
        = n ( mem_dup ( vec_at [N3] p 0 ) )
        ? == % j 4 0 { = . n x ( mem_dup ( vec_at [S3] q 0 ) ) } {}
        ( vec_push [S3] q ( mem_dup . n y ) )
    }
    ^ + ( vec_len [S3] q ) ( vec_len [N3] p )
}

@ over_items s t ( Vec i ) ks → i {
    : ~ S3 e @ S3 { t t t }
    : ( Vec S3 ) q ( vec_new [S3] )
    ( vec_push [S3] q ( mem_dup e ) )
    : ~ N3 n @ N3 { ( mem_dup e ) ( mem_dup e ) ( vec_clone [S3] q ) }
    : ( Vec N3 ) p ( vec_new [N3] )
    ( vec_push [N3] p ( mem_dup n ) )
    ~ j ks {
        ( vec_push [N3] p @ N3 { ( mem_dup . n x ) ( mem_dup e ) ( vec_clone [S3] q ) } )
        = n ( mem_dup ( vec_at [N3] p 0 ) )
        ? == % j 4 0 { = . n x ( mem_dup ( vec_at [S3] q 0 ) ) continue } {}
        ( vec_push [S3] q ( mem_dup . n y ) )
    }
    ^ + ( vec_len [S3] q ) ( vec_len [N3] p )
}

@ main → i {
    ( nurl_println ( nurl_str_int ( over_cond `x` 9 ) ) )
    : ( Vec i ) ks ( vec_new [i] )
    : ~ i k 0
    ~ < k 9 { ( vec_push [i] ks k ) = k + k 1 }
    ( nurl_println ( nurl_str_int ( over_items `x` ks ) ) )
    ^ 0
}
