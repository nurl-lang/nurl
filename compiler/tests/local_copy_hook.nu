// local_copy_hook.nu — copying a FiberLocal's value
// (stdlib/std/fiber_local.nu) runs the program's own copy hook, which may
// read and set any FiberLocal, start a fiber or panic. The value is out of
// its FiberLocal meanwhile and back in it after, unless the hook set
// another; a panic in a hook starts nothing and loses nothing. Dropping one
// runs its destructor, which may do the same.
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`

// What Tag_clone and Tag_drop do besides: 0 nothing, 1 the hook sets a
// FiberLocal that had no value and one that has, 2 the hook reads and sets its
// own, 3 the hook panics, 4 the destructor panics, 5 the hook starts a
// fiber, 6 the copy's destructor panics.
: Tag { String name i does }

// A value of no bytes is one all the same.
: Mark {}

: Big { String text i a i b i c i d i e i f i g }

@ make_mark → ( FiberLocal Mark ) { ^ ( fiber_local_new [Mark] ) }

@ make_first → ( FiberLocal String ) { ^ ( fiber_local_new [String] ) }

@ make_tag → ( FiberLocal Tag ) { ^ ( fiber_local_new [Tag] ) }

@ make_opt → ( FiberLocal ? String ) { ^ ( fiber_local_new [? String] ) }

@ make_other → ( FiberLocal Tag ) { ^ ( fiber_local_new [Tag] ) }

@ make_big → ( FiberLocal Big ) { ^ ( fiber_local_new [Big] ) }

: ( FiberLocal Mark ) g_mark ( make_mark )
: ( FiberLocal String ) g_first ( make_first )
: ( FiberLocal Tag ) g_tag ( make_tag )
: ( FiberLocal ? String ) g_opt ( make_opt )
: ( FiberLocal Tag ) g_other ( make_other )
: ( FiberLocal Big ) g_big ( make_big )

@ tag s name i does → Tag { ^ @ Tag { ( string_from name ) does } }

@ big s text → Big { ^ @ Big { ( string_from text ) 1 2 3 4 5 6 7 } }

@ set_first s x → v { : ?String _was ( fiber_local_set [String] g_first @ ?String { T ( string_from x ) } ) }

@ set_big s x → v { : ?Big _was ( fiber_local_set [Big] g_big @ ?Big { T ( big x ) } ) }

@ set_opt s x → v {
    : ?? String _was ( fiber_local_set [? String] g_opt @ ?? String { T @ ?String { T ( string_from x ) } } )
}

@ set_tag s x i does → v { : ?Tag _was ( fiber_local_set [Tag] g_tag @ ?Tag { T ( tag x does ) } ) }

@ Tag_clone Tag t → Tag {
    ? == . t does 1 {
        ( set_first `the first, set by a copy hook that ran in the middle` )
        ( set_opt `an option, set by the hook` )
        ( set_big `a big one, which makes the block grow` )
    } {}
    ? == . t does 2 {
        ( nurl_print `the hook finds ` )
        ( nurl_println ?? ( fiber_local_get [Tag] g_tag ) { T _x → `a tag` F → `no tag` } )
        ( set_tag `set by its own hook, with a long name of its own` 0 )
    } {}
    ? == . t does 3 { ( panic `in a copy hook` ) } {}
    ? == . t does 5 { ( fiber_join ( spawn_joinable \ → v { ( show `a fiber the hook started` ) } ) ) } {}
    ^ @ Tag { ( string_clone . t name ) ? == . t does 6 4 0 }
}

@ Tag_drop sink Tag t → v {
    ? == . t does 4 {
        ( nurl_print `drop ` ) ( nurl_println ( string_data . t name ) )
        ( set_first `left behind by a destructor` )
        ( panic `in a destructor` )
    } {}
}

@ show s what → v {
    ( nurl_print what ) ( nurl_print `: ` )
    ?? ( fiber_local_get [String] g_first ) { T x → { ( nurl_print ( string_data x ) ) } F → { ( nurl_print `-` ) } }
    ( nurl_print ` | ` )
    ?? ( fiber_local_get [Tag] g_tag ) { T x → { ( nurl_print ( string_data . x name ) ) } F → { ( nurl_print `-` ) } }
    ( nurl_print ` | ` )
    ?? ( fiber_local_get [? String] g_opt ) {
        T x → { ?? x { T y → { ( nurl_print ( string_data y ) ) } F → { ( nurl_print `none` ) } } }
        F → { ( nurl_print `-` ) }
    }
    ( nurl_print ` | ` )
    ?? ( fiber_local_get [Big] g_big ) { T x → { ( nurl_print ( string_data . x text ) ) } F → { ( nurl_print `-` ) } }
    ( nurl_print `\n` )
}

@ clear → v {
    : ?String _a ( fiber_local_set [String] g_first @ ?String { F } )
    : ?Tag _b ( fiber_local_set [Tag] g_tag @ ?Tag { F } )
    : ?? String _c ( fiber_local_set [? String] g_opt @ ?? String { F } )
    : ?Big _d ( fiber_local_set [Big] g_big @ ?Big { F } )
}

@ caught s what ( @ v ) body → v {
    ( nurl_print what )
    ( nurl_print `: ` )
    ?? ( recover body ) {
        T _ → { ( nurl_println `no panic` ) }
        F e → { ( nurl_print `panicked ` ) ( nurl_println ( string_data . e msg ) ) }
    }
}

@ in_a_thread ( @ v ) body → v {
    ?? ( thread_spawn body ) { T t → { : i _r ( thread_join t ) } F _ → { ( nurl_println `no thread` ) } }
}

@ main → i {
    ( runtime_init 2 )
    // In a thread each: a context whose block has room for nothing yet.
    ( in_a_thread \ → v {
        ( set_first `the first` )
        ( set_tag `a tag whose copy sets the others` 1 )
        ( fiber_join ( spawn_joinable \ → v { ( show `started while they changed` ) } ) )
        ( show `the starter after it` )
    } )
    ( in_a_thread \ → v {
        ( set_tag `a tag whose copy sets itself` 2 )
        ( show `read` )
        ( show `read again` )
    } )
    ( in_a_thread \ → v {
        ( set_first `kept` )
        ( set_tag `a tag that cannot be copied today` 3 )
        ( set_big `kept too` )
        ( caught `a read` \ → v { ( show `reading` ) } )
        ( caught `a fiber` \ → v { ( fiber_join ( spawn_joinable \ → v { ( nurl_println `never` ) } ) ) } )
        : String held ( string_from `what the thread's closure holds` )
        ( caught `a thread` \ → v { ( in_a_thread \ → v { ( nurl_println ( string_data held ) ) } ) } )
        // (Still there: the hook runs, and panics, again.)
        ( caught `a read again` \ → v { ( show `reading` ) } )
        : ?Tag was ( fiber_local_set [Tag] g_tag @ ?Tag { F } )
        ( nurl_println ?? was { T t → ( string_data . t name ) F → `lost` } )
        ( show `without it` )
    } )
    ( in_a_thread \ → v {
        ( set_first `the thread's` )
        ( set_tag `a tag that starts a fiber when copied` 5 )
        ( show `and its copy` )
    } )
    ( in_a_thread \ → v {
        ( caught `a hold that ends` \ → v {
            : ( FiberLocalHold Tag ) _h ( fiber_local_enter [Tag] g_tag ( tag `dropped at the end of its hold` 4 ) )
        } )
        ( show `after it` )
        ( clear )
        ( show `cleared` )
    } )
    ( in_a_thread \ → v {
        ( set_first `the starter's own` )
        ( set_tag `a copy that is dropped, and panics` 6 )
        : ?Tag _was ( fiber_local_set [Tag] g_other @ ?Tag { T ( tag `the hook after it panics` 3 ) } )
        ( caught `a fiber` \ → v { ( fiber_join ( spawn_joinable \ → v { ( nurl_println `never` ) } ) ) } )
        ?? ( fiber_local_get [String] g_first ) { T x → { ( nurl_println ( string_data x ) ) } F → { ( nurl_println `lost` ) } }
    } )
    ( in_a_thread \ → v {
        : ?Mark _was ( fiber_local_set [Mark] g_mark @ ?Mark { T @ Mark {} } )
        ( set_first `beside it` )
        ( nurl_println ?? ( fiber_local_get [Mark] g_mark ) { T _ → `the mark is there` F → `the mark is lost` } )
    } )
    ( runtime_shutdown )
    ^ 0
}
