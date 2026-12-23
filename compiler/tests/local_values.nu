// local_values.nu — a Local (stdlib/std/local.nu) has a value per fiber and
// per thread, copied to what they start, put back on every way out, and
// dropped with its context.
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/local.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`

: Guard { s name }

% Drop Guard { @ drop Guard g → v { ( nurl_print `drop ` ) ( nurl_println . g name ) } }

: User { String name ( Arc Guard ) guard }

@ make_user → ( Local User ) { ^ ( local_new [User] ) }

@ make_depth → ( Local i ) { ^ ( local_new [i] ) }

: ( Local User ) g_user ( make_user )
: ( Local i ) g_depth ( make_depth )

@ user s name s guard → User {
    ^ @ User { ( string_from name ) ( arc_new [Guard] @ Guard { guard } ) }
}

@ show s what → v {
    ( nurl_print what ) ( nurl_print `: ` )
    ?? ( local_get [User] g_user ) { T u → { ( nurl_print ( string_data . u name ) ) } F → { ( nurl_print `nobody` ) } }
    ( nurl_print ` ` )
    ( nurl_println_int ?? ( local_get [i] g_depth ) { T d → d F → -1 } )
}

@ main → i {
    ( runtime_init 2 )
    ( show `at first` )
    ( local_with [User] g_user ( user `alice, who has a name of some length` `alice` ) \ → v {
        : ?i _none ( local_set [i] g_depth @ ?i { T 1 } )
        ( show `with alice` )

        ( fiber_join ( spawn_joinable \ → v {
            ( show `a fiber` )
            : ?i one ( local_set [i] g_depth @ ?i { T 2 } )
            ( nurl_print `it had ` ) ( nurl_println_int ?? one { T d → d F → -1 } )
            ( local_with [User] g_user ( user `bob` `bob` ) \ → v {
                ( yield )
                ( show `as bob` )
                ( fiber_join ( spawn_joinable \ → v { ( show `a fiber of bob's` ) } ) )
            } )
            ( show `alice again` )
        } ) )
        ( show `the starter keeps its own` )

        : !v PanicInfo r ( recover \ → v {
            : ( LocalHold User ) _h ( local_enter [User] g_user ( user `carol` `carol` ) )
            ( show `as carol` )
            ( panic `out` )
        } )
        ( show `after a panic` )

        ?? ( thread_spawn \ → v {
            ( show `a thread` )
            : ?User was ( local_set [User] g_user @ ?User { F } )
            ( show `without a user` )
        } ) { T t → { : i _r ( thread_join t ) } F _ → {} }
        ( show `alice stays` )
    } )
    ( show `at the end` )
    ( runtime_shutdown )
    ^ 0
}
