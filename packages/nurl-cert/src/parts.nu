// parts.nu — where a large program's checks are cut into parts (AGORA-1632).
//
// The kernel keeps what it has reduced until a declaration is done, so one
// theorem about a program takes the memory of all its functions. The verdict
// (Claims.lean) and the elaboration (Elab.lean) of a large program are
// therefore several theorems, each about a range of its functions, which a
// lemma joins (formal/C/Parts.lean, formal/C/ElabParts.lean). Where the
// ranges end is a function of Program.lean's text alone, so `verify` writes
// the same theorems again.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// A part's size, in bytes of the functions' text in Program.lean. A part of
// the verdict takes the kernel about half a GB. A part of the elaboration
// reads the program's words again (of dnsd's server, 333 KB: 8 s of the 23 a
// part takes), so it is six times as large, and takes 2.7 GB.
@ cert_verdict_part → i { ^ 32768 }

@ cert_elab_part → i { ^ 196608 }

@ __pt_starts ( Slice u ) t i a i z s w → b {
    : i n ( nurl_str_len w )
    ? > n - z a { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte t + a k ) ( nurl_str_get w k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The bytes each `def fn<k>` of Program.lean takes, in order.
@ __pt_sizes String text → ( Vec i ) {
    : ( Vec i ) sizes ( vec_new [i] )
    : ( Slice u ) t ( string_bytes text )
    : i n ( slice_len [u] t )
    : ~ i open -1
    : ~ i a 0
    ~ < a n {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 10 { = z + z 1 }
        : b is_fn ( __pt_starts t a z `def fn` )
        : b is_p ( __pt_starts t a z `def P : Prog := [` )
        ? & | is_fn is_p >= open 0 {
            ( vec_push [i] sizes - a open )
            = open -1
        } {}
        ? is_fn { = open a } {}
        ? is_p { ^ sizes } {}
        = a + z 1
    }
    ^ sizes
}

// Where the parts of the program whose term is `text` (Program.lean) end:
// one number a part, how many functions are done after it, the last all of
// them. As many parts as whole times `size` bytes go into the functions'
// text, to the nearest (one, for a program of less), about equally long.
@ cert_parts String text i size → ( Vec i ) {
    : ( Vec i ) sizes ( __pt_sizes text )
    : i nf ( vec_len [i] sizes )
    : ~ i total 0
    : ~ i k 0
    ~ < k nf {
        = total + total ( vec_at [i] sizes k )
        = k + k 1
    }
    : i near / + total / size 2 size
    : i parts ? < near 1 1 near
    : ( Vec i ) ends ( vec_new [i] )
    : ~ i done 0
    : ~ i next 1
    = k 0
    ~ < + k 1 nf {
        = done + done ( vec_at [i] sizes k )
        = k + k 1
        ? & < next parts >= * done parts * total next {
            ( vec_push [i] ends k )
            = next + / * done parts total 1
        } {}
    }
    ( vec_push [i] ends nf )
    ^ ends
}
