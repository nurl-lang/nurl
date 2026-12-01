// overaligned_payload_in_a_shared_handle_reads_back_runs_clean: a value aligned above 8 — a struct with a v128, a v256 and a v512 field, and an owned String — inside every shared handle (`Locked`, `RwLocked`, `Arc`, `Rc`, `Box`) is built, read back and dropped, and every lane and the name come back as they went in. The payload sits where the handle's layout puts it (16, 32 or 64 bytes in, not a fixed 8 / 16 / 24), and an access to it claims the 16-byte alignment the heap block has (AGORA-1066). Checked in the default build too: the sanitizer's allocator aligns blocks differently and hides the fault.
// map: B8 | B | runs-clean | - | guard: a payload aligned to 16, 32 or 64 behind Locked / RwLocked / Arc / Rc / Box is read at its layout's offset with the storage's alignment (AGORA-1066)
// check: default-build
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/rwlock.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/rc.nu`

: Wide { v128 a v256 b v512 c String name i tag }

@ make i k → Wide {
    ^ @ Wide {
        ( nurl_v128_set64 + k 1 + k 2 )
        ( nurl_v256_set64 + k 3 + k 4 + k 5 + k 6 )
        ( nurl_v512_join256 ( nurl_v256_set64 + k 7 + k 8 + k 9 + k 10 ) ( nurl_v256_set64 + k 11 + k 12 + k 13 + k 14 ) )
        ( string_from `a name long enough to live on the heap, not inline` )
        k
    }
}

// 0 when every lane, the name and the tag are the ones make k wrote.
@ bad Wide w i k → i {
    : ~ i e 0
    ? != # i ( nurl_v128_get64 . w a 0 ) + k 1 { = e + e 1 } {}
    ? != # i ( nurl_v128_get64 . w a 1 ) + k 2 { = e + e 1 } {}
    : ~ i j 0
    ~ < j 4 {
        ? != # i ( nurl_v256_get64 . w b j ) + + k 3 j { = e + e 1 } {}
        ? != # i ( nurl_v256_get64 ( nurl_v512_lo256 . w c ) j ) + + k 7 j { = e + e 1 } {}
        ? != # i ( nurl_v256_get64 ( nurl_v512_hi256 . w c ) j ) + + k 11 j { = e + e 1 } {}
        = j + j 1
    }
    ? != ( string_len . w name ) 50 { = e + e 1 } {}
    ? != . w tag k { = e + e 1 } {}
    ^ e
}

// `simd`: the AVX2 clone, whose 32- and 64-byte vector moves are the
// ones an over-claimed alignment turns into aligned moves.
simd @ round i k → i {
    : ~ i e 0
    : ( Locked Wide ) l ( locked_new [Wide] ( make k ) )
    = e + e ( bad ( locked_get [Wide] l ) k )
    ( locked_set [Wide] l ( make + k 1 ) )
    = e + e ( bad ( locked_get [Wide] l ) + k 1 )
    : ( RwLocked Wide ) rw ( rw_new [Wide] ( make + k 2 ) )
    {
        : ( RGuard Wide ) g ( rw_read [Wide] rw )
        = e + e ( bad ( rguard_get [Wide] g ) + k 2 )
    }
    : ( Arc Wide ) ar ( arc_new [Wide] ( make + k 3 ) )
    : ( Arc Wide ) ar2 ( arc_clone [Wide] ar )
    = e + e ( bad ( arc_get [Wide] ar2 ) + k 3 )
    : ( Rc Wide ) r ( rc_new [Wide] ( make + k 4 ) )
    = e + e ( bad ( rc_get [Wide] r ) + k 4 )
    : ( Box Wide ) bx ( box_new [Wide] ( make + k 5 ) )
    = e + e ( bad ( box_get [Wide] bx ) + k 5 )
    ^ e
}

@ main → i {
    : ~ i e 0
    : ~ i k 0
    ~ < k 40 {
        // A short-lived String between rounds moves the next block's
        // address by 16, so both residues mod 32 and 64 are met.
        : String pad ( string_from `pad` )
        = e + e ( round * k 100 )
        = k + k 1
    }
    ? == e 0 { ( nurl_println `every payload read back whole` ) } { ( nurl_eprintln `probe check failed: a payload read from the wrong place` ) }
    ^ 0
}
