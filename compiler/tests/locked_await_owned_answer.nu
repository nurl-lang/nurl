// locked_await_owned_answer.nu — std/thread.nu locked_await with an answer
// that owns memory (AGORA-1446): a Vec, a String and a struct holding both
// are the caller's once the wait ends, whether the first run answers or a
// later one. The answer used to be freed on the way out.
// requires: live

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`

: Job { String name ( Vec i ) xs }

: Desk { ( Vec Job ) jobs i left }

@ job i n → Job {
    : ( Vec i ) xs ( vec_new [i] )
    ( vec_push [i] xs n )
    ( vec_push [i] xs * n 10 )
    : String name ( string_from `job ` )
    ( string_push_int name n )
    ^ @ Job { name xs }
}

// Job `n`, which is put on the desk only once `asked` says a run of this wait
// found the desk without it: the answer is a later run's, every time.
@ take ( Locked Desk ) d ( Locked i ) asked i n → Job {
    ^ ( locked_await [Desk Job] d \ inout Desk k → ?Job {
        ?? ( vec_pop [Job] . k jobs ) {
            T j → { ^ @ ?Job { T j } }
            F → {
                ( locked_set [i] asked n )
                ^ @ ?Job { F }
            }
        }
    } )
}

// What a freed answer's memory would be given out for.
@ churn → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k 50 {
        : ( Vec i ) v ( vec_zeroed [i] 2 )
        = t + t ( vec_at [i] v 0 )
        = k + k 1
    }
    ^ t
}

@ main → i {
    // answered at once
    : ( Locked ( Vec i ) ) l ( locked_new [( Vec i )] ( vec_new [i] ) )
    ( locked_update [( Vec i )] l \ inout ( Vec i ) v → v { ( vec_push [i] v 7 ) ( vec_push [i] v 8 ) } )
    : ( Vec i ) copy ( locked_await [( Vec i ) ( Vec i )] l \ inout ( Vec i ) v → ?( Vec i ) { ^ ? > ( vec_len [i] v ) 1 @ ?( Vec i ) { T ( mem_dup v ) } @ ?( Vec i ) { F } } )
    : i z ( churn )
    ( nurl_print `copy: ` ) ( nurl_println_int + z + * 10 ( vec_at [i] copy 0 ) ( vec_at [i] copy 1 ) )
    : String s ( locked_await [( Vec i ) String] l \ inout ( Vec i ) v → ?String { ^ @ ?String { T ( string_from `text of its own` ) } } )
    : i z2 ( churn )
    ( nurl_print `text: ` ) ( nurl_println ( string_data s ) )

    // answered by a later run: jobs another thread puts there
    : ( Locked Desk ) d ( locked_new [Desk] @ Desk { ( vec_new [Job] ) 0 } )
    : ( Locked Desk ) theirs ( Locked_share [Desk] d )
    : ( Locked i ) asked ( locked_new [i] 0 )
    : ( Locked i ) heard ( Locked_share [i] asked )
    : !Thread ThreadErr r ( thread_spawn_owned \ → v {
        : ~ i n 1
        ~ <= n 200 {
            : i k n
            : i _a ( locked_await [i i] heard \ inout i a → ?i { ^ ? >= a k @ ?i { T a } @ ?i { F } } )
            ( locked_update [Desk] theirs \ inout Desk q → v { ( vec_push [Job] . q jobs ( job k ) ) } )
            = n + n 1
        }
    } )
    ?? r {
        T producer → {
            : ~ i sum + z z2
            : ~ i named 0
            : ~ i got 0
            ~ < got 200 {
                : Job j ( take d asked + got 1 )
                = sum + sum + + ( vec_at [i] . j xs 0 ) ( vec_at [i] . j xs 1 ) ( churn )
                : String want ( string_from `job ` )
                ( string_push_int want + got 1 )
                ? != 0 ( nurl_str_eq ( string_data . j name ) ( string_data want ) ) { = named + named 1 } {}
                = got + got 1
            }
            ( thread_join producer )
            ( nurl_print `sum:   ` ) ( nurl_println_int sum )
            ( nurl_print `named: ` ) ( nurl_println_int named )
            ^ 0
        }
        F _ → {
            ( nurl_println `no thread to be had` )
            ^ 1
        }
    }
}
