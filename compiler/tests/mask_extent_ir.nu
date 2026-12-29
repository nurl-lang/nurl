// mask_extent_ir.nu — a mask of byte comparisons in a function that runs inside
// a `recover` extent. In a module with a `simd` function the primitive hands its
// mask on through an `asm` of no instruction (__mask_ret), and an `asm` calls
// nothing and cannot panic: the function that uses it needs no journal, and
// neither does the rest of the program, which no extent ever runs.
// journal_null_ir.sh reads the IR for that; the output here is the sound of it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/panic.nu`

// How many commas the first 64 bytes have: the letters are all above `,`. (By the
// mask whose text is in the module before anything asks which calls may panic.)
simd @ commas ( Slice u ) text → i {
    : v128 behind ( nurl_v128_bcast8 45 )
    : ~ i n 0
    : ~ i k 0
    ~ < k 4 {
        = n + n # i ( nurl_popcnt ( nurl_v128_sltmask8 ( slice_v128 text * 16 k ) behind ) )
        = k + k 1
    }
    ^ n
}

@ main → i {
    : ( Vec u ) text ( vec_new [u] )
    : ~ i i 0
    ~ < i 64 { ( vec_push [u] text ? == % i 5 0 # u 44 # u + 97 % i 26 ) = i + i 1 }
    : ( Slice u ) t ( slice_from_vec [u] text )
    : !v PanicInfo r ( recover \ → v { ( nurl_println ( nurl_str_int ( commas t ) ) ) } )
    ?? r { T _ → {} F _ → { ( nurl_println `a panic` ) } }
    // Outside of every extent, with an owner in hand where it may panic; called
    // through a value, as a handler is: what an extent might reach when nothing is
    // known of what it calls.
    : ( @ i ( Slice u ) i ) outside \ ( Slice u ) x i at → i {
        : ( Vec u ) copy ( slice_to_vec [u] x )
        ? > at 100 { ( nurl_panic `outside` ) } {}
        ^ # i ( vec_at [u] copy at )
    }
    ( nurl_println ( nurl_str_int ( outside t 7 ) ) )
    ^ 0
}
