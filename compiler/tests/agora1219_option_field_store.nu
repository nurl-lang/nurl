// agora1219_option_field_store.nu — a store into an option field of a
// struct moved into a mutable binding (`: ~ Big b c0`, then `= . b w …`)
// leaked the new value on every store (AGORA-1219): an option or result
// field took the __fs_other path, which dropped the replaced old value
// under the binding's own drop flag and tracked the new one nowhere, so
// the scope-end drop never saw it. Option and result fields that own
// something now get the same per-field flag a handle field gets in that
// case (mem_ff_slot), and the flag's consumers release what the store
// put in. Handle-field and directly-bound-mutable IR is unchanged.
//
// The loop makes a leak reliably visible to LeakSanitizer: a single
// shot can leave the block reachable from a dead frame's stale stack
// slot, which LSan scans. Under compiler/tests/run_san_tests.sh (leak
// detection on) this file SAN_FAILs on a compiler without the fix.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/waker.nu`

: BigS { i n ? String w }
: BigW { i n ? Waker w }
: BigV { i n ? ( Vec u ) w }

@ run_s → v {
    : BigS c0 @ BigS { 0 @ ?String { T ( string_from `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa` ) } }
    : ~ BigS b c0
    = . b w @ ?String { T ( string_from `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb` ) }
}

@ run_w → v {
    : BigW c0 @ BigW { 0 @ ?Waker { F } }
    : ~ BigW b c0
    = . b w @ ?Waker { T ( waker_new ) }
}

@ run_v → v {
    : ~ ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 42 )
    : BigV c0 @ BigV { 0 @ ?( Vec u ) { F } }
    : ~ BigV b c0
    = . b w @ ?( Vec u ) { T v }
}

@ main → i {
    : ~ i k 0
    ~ < k 200 { ( run_s ) ( run_w ) ( run_v ) = k + k 1 }
    ( nurl_println `option-field-store ok` )
    ^ 0
}
