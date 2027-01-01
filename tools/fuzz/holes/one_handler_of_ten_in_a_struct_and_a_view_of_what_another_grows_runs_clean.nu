// one_handler_of_ten_in_a_struct_and_a_view_of_what_another_grows_runs_clean: a struct of ten closures, each over a Vec of its own: one runs while what another would grow is viewed
// The closures of a value are told apart where there are no more than 64 places of them.
// map: §2.10 | A2 | runs-clean | - | AGORA-2254: a struct of ten closures, each over a Vec of its own: one runs while what another would grow is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ pusher ( Vec i ) x → ( @ i ) { ^ \ → i { : ~ i k 0 ~ < k 1000 { ( vec_push [i] x k ) = k + k 1 } ^ 0 } }

: Handlers { ( @ i ) a ( @ i ) b ( @ i ) c ( @ i ) d ( @ i ) e ( @ i ) f ( @ i ) g ( @ i ) h ( @ i ) j ( @ i ) k }

@ one_of i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ( Vec i ) a ( one_of 1 ) : ( Vec i ) b ( one_of 2 ) : ( Vec i ) c ( one_of 3 ) : ( Vec i ) d ( one_of 4 ) : ( Vec i ) e ( one_of 5 )
    : ( Vec i ) f ( one_of 6 ) : ( Vec i ) g ( one_of 7 ) : ( Vec i ) h ( one_of 8 ) : ( Vec i ) j ( one_of 9 ) : ( Vec i ) k ( one_of 10 )
    : Handlers hs @ Handlers { ( pusher a ) ( pusher b ) ( pusher c ) ( pusher d ) ( pusher e ) ( pusher f ) ( pusher g ) ( pusher h ) ( pusher j ) ( pusher k ) }
    : ( Slice i ) w ( slice_from_vec [i] b )
    : ( @ i ) one . hs e
    : i z ( one )
    ( nurl_println_int + z ( first w ) )
    ^ 0
}
