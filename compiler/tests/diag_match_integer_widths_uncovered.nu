// diag_match_integer_widths_uncovered.nu — the same where the arms' integers
// differ in width and join at 64 bits. (AGORA-1769)

@ pick i n i32 a i b → i { ^ ?? n { 1 → a 2 → b } }

@ main → i { ^ ( pick 3 # i32 4 5 ) }
