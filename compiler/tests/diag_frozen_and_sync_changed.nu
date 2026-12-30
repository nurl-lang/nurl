// diag_frozen_and_sync_changed.nu — `% Frozen` says that nothing changes what a
// handle lends, and `% Sync` that several threads may reach it at once. A type
// with both marks was taken for one that orders changes itself, and checked code
// changed what other threads read (AGORA-2116).
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`

: Impl { ( Vec i ) xs }
: Hdl { ( Shared Impl ) ctl }

unsafe % Send Hdl {}

unsafe % Sync Hdl {}

% Frozen Hdl {}

unsafe @ hdl_new → Hdl { ^ @ Hdl { ( shared_new [Impl] @ Impl { ( vec_new [i] ) } ) } }

unsafe @ hdl_xs Hdl h → ( Vec i ) { ^ . . ( shared_ptr [Impl] . h ctl ) 0 xs }

@ grow Hdl h → v { ( vec_push [i] ( hdl_xs h ) 1 ) }

@ main → i { : Hdl h ( hdl_new ) ( grow h ) ^ 0 }
