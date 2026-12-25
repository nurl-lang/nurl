// packages/video/src/h264_crew.nu — who decodes the pictures.
//
// One thread alone, the caller's, or as many workers as the decoder may use.
// Pictures are given out in decoding order and each waits for the rows of
// earlier ones it refers to. An earlier one was always begun before it, so
// nobody waits for work nobody does.

$ `stdlib/core/vec.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/thread.nu`
$ `h264_picture.nu`

: H4Crew {
    ( Channel H4Job ) jobs
    ( Vec Thread ) workers
    i threads  // how many it may have
    H4Canvas own  // the caller's, where there are no workers
}

@ _h4_crew i threads → H4Crew { ^ @ H4Crew { ( chan_new [H4Job] ) ( vec_new [Thread] ) threads ( _h4_canvas ) } }

@ __hw_work ( Channel H4Job ) jobs → v {
    : ~ H4Canvas v ( _h4_canvas )
    ~ T {
        ?? ( chan_recv [H4Job] jobs ) {
            T j → { ( _h4_job v j ) }
            F → { ^ }
        }
    }
}

// Decode the picture, or see to it that a worker does. The workers are
// hired with the first one, so that a stream only looked into costs none.
@ _h4_crew_do inout H4Crew c sink H4Job j → v {
    ? > . c threads 1 {
        ~ & > . c threads ( vec_len [Thread] . c workers ) > . c threads 1 {
            : ( Channel H4Job ) jobs . c jobs
            ?? ( thread_spawn \ → v { ( __hw_work jobs ) } ) {
                T t → { ( vec_push [Thread] . c workers t ) }
                // make do with those there are
                F _ → { = . c threads ( vec_len [Thread] . c workers ) }
            }
        }
    } {}
    ? > ( vec_len [Thread] . c workers ) 0 { : b _sent ( chan_send [H4Job] . c jobs j ) } { ( _h4_job . c own j ) }
}

% Drop H4Crew {
    @ drop sink H4Crew c → v {
        ( chan_close [H4Job] . c jobs )
        ~ t . c workers { : i _j ( thread_join t ) }
    }
}
