// `< a b` of two texts compared where they lie in memory, so the answer hung on
// where each was allocated (AGORA-1402). The line is written with the order of
// their bytes.
$ `stdlib/core/string.nu`

@ before s a s b → b { ^ < a b }

@ not_before String a s b → b { ? >= ( string_data a ) b { ^ T } {} ^ F }

@ between s lo s x s hi → b { ^ & <= lo x > hi x }

@ main → i { ^ 0 }
