// diag_loop_body_in_a_block.nu — `~ c ( f )` is no loop: `~ c` flips a value,
// and nothing took it (AGORA-1380). A slice, an option and an f32 made a
// module that LLVM refused.

@ call i n → v { ~ < n 3 ( nurl_println_int n ) }

@ slice [i p → v { ~ p [i | 3 4] }

@ option ? i p → v { ~ p ( nurl_println_int 1 ) }

@ next_line i n → v {
    ~ n
    ( nurl_println_int n )
}

@ value_of_a_slice [i p → [i { ~ p }

@ value i n → i { ~ n }

@ value_f32 f32 x → f32 { ~ x }

@ main → i { ^ 0 }
