// AGORA-1290: a bare-ident argument of a needs-drop type, handed to a
// parameter that is no sink and no autodrop enum, is a place the call
// reads WHEN IT RUNS (docs/dev/CORE_IR.md §1) — after every argument's
// side effects, not when the argument is evaluated. The engine has
// always read it that way (core_arg_read keeps how=0 places on CT_OS);
// the checker now agrees.
//
// `( pick v k ( swap_in v ) )` must hand pick the vec swap_in left, not
// the one the argument evaluation loaded. The clone-if-kept wrap the
// argument transform adds (mem_emit_cloneif_k) reads the place too, so
// it must clone that call-time value as well — before, it was emitted
// early on the early load, the deferral gate saw the argument moved off
// the place and refused, and the call read the pre-swap vec whose buffer
// swap_in had freed: this program segfaulted.

$ `stdlib/core/vec.nu`

@ swap_in inout ( Vec i ) v → i { = v ( vec_zeroed [i] 3 ) ^ 0 }

@ pick ( Vec i ) v i k i z → i { ^ + ( vec_at [i] v k ) z }

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 5 ) ( vec_push [i] v 6 ) ( vec_push [i] v 7 )
    : ~ i t 0
    : ~ i k 0
    ~ < k 3 {
        = t + t ( vec_at [i] v k )
        = t + t ( pick v k ( swap_in v ) )
        = k + k 1
    }
    ( nurl_println ( nurl_str_int t ) )
    ^ 0
}
