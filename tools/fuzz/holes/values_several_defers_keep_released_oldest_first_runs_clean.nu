// values_several_defers_keep_released_oldest_first_runs_clean: owners bound before, between and after `;` defers, in a defer's own body, in a nested defer, in an arm, in a loop, among them values whose `% Drop` reads a view of an older one, left by the end, an early `^` and a failing `\`.
// Closed: the cleanup behind the defer chain releases what the defers kept in one order, the last bound first, whatever its kind (`__dord_a__`, __dord_take, mem_cleanup_snap_drops). Guards of AGORA-1775.
// main fcc628d8: accepted; each later defer's values were released after the earlier ones', and raw strings before everything else: the destructor reads a text that is gone (heap-use-after-free in twelve of the shapes).
// map: §7.1 | A2 | runs-clean | - | AGORA-1775: values kept for several `;` defers were released oldest first, and a destructor read a released view
$ `stdlib/core/string.nu`

: W { s v i n }

% Drop W { @ drop W x → v { ( nurl_print `drop ` ) ( nurl_println . x v ) } }

@ text s t → String { ^ ( string_from ( nurl_str_cat t ` text of its own, on the heap` ) ) }

@ view String a i n → W { ^ @ W { ( string_data a ) n } }

@ arm_f i k → v { : String a ( text `a` ) ; { ( nurl_println `d1` ) } ? > k 0 { : W b ( view a 1 ) ; { ( nurl_println `d2` ) } } {} ( nurl_println `body` ) }

@ early_f i k → v { : String a ( text `a` ) ; { ( nurl_println `d1` ) } ? > k 5 { ^ } {} : W b ( view a 1 ) ; { ( nurl_println `d2` ) } ? > k 0 { ^ } {} ( nurl_println `body` ) }

@ holder_in_defer_f i k → v { : String a ( text `a` ) ; { : W b ( view a 1 ) ( nurl_println `d1` ) } ( nurl_println `body` ) }

@ in_a_loop_f i k → v { : String a ( text `a` ) ; { ( nurl_println `d1` ) } : ~ i j 0 ~ < j 2 { : W b ( view a j ) ; { ( nurl_println `d2` ) } = j + j 1 } ( nurl_println `body` ) }

@ loop_own_f i k → v { ; { ( nurl_println `d1` ) } : ~ i j 0 ~ < j 2 { : String a ( text ? == j 0 `a` `b` ) : W b ( view a j ) ; { ( nurl_println `d2` ) } = j + j 1 } ( nurl_println `body` ) }

@ nested_f i k → v { : String a ( text `a` ) ; { : W b ( view a 1 ) ; { : W c ( view a 2 ) ( nurl_println `child` ) } : String z ( text `z` ) : W d ( view z 3 ) ( nurl_println `d1` ) } ( nurl_println `body` ) }

@ raw_text_f i k → v { : s t ( nurl_str_cat `raw` ` text` ) ; { ( nurl_println `d1` ) } : W b @ W { t 1 } ( nurl_println `body` ) }

@ raw_text_none_f i k → v { : s t ( nurl_str_cat `raw` ` text` ) : W b @ W { t 1 } ( nurl_println `body` ) }

@ raw_text_two_f i k → v { : s t ( nurl_str_cat `raw` ` text` ) ; { ( nurl_println `d1` ) } : W b @ W { t 1 } ; { ( nurl_println `d2` ) } ( nurl_println `body` ) }

@ slice_two_f i k → v { : String a ( text `a` ) ; { ( nurl_println `d1` ) } : [W xs [W | ( view a 1 ) ( view a 2 )] ; { ( nurl_println `d2` ) } ( nurl_println `body` ) }

@ three_defers_f i k → v { : String a ( text `a` ) ; { ( nurl_println `d1` ) } : String b ( text `b` ) : W wa ( view a 1 ) ; { ( nurl_println `d2` ) } : W wb ( view b 2 ) ; { ( nurl_println `d3` ) } : W wc ( view b 3 ) }

@ tryy_g i k → !i i { ? > k 0 { ^ @ !i i { F 3 } } {} ^ @ !i i { T 1 } }
@ tryy_h i k → !i i { : String a ( text `a` ) ; { ( nurl_println `d1` ) } : W b ( view a 1 ) ; { ( nurl_println `d2` ) } : i z \ ( tryy_g k ) ^ @ !i i { T z } }
@ tryy_f i k → v { ?? ( tryy_h k ) { T x → {} F e → { ( nurl_println_int e ) } } }

@ two_bodies_f i k → v { : String a ( text `a` ) ; { : W p ( view a 1 ) ( nurl_println `d1` ) } ; { : String b ( text `b` ) : W q ( view b 2 ) ( nurl_println `d2` ) } ( nurl_println `body` ) }

@ two_defers_f i k → v { : String a ( text `a` ) ; { ( nurl_println `d1` ) } : W b ( view a 1 ) ; { ( nurl_println `d2` ) } ( nurl_println `body` ) }

@ main → i {
    ( arm_f 1 )
    ( early_f 1 )
    ( holder_in_defer_f 1 )
    ( in_a_loop_f 1 )
    ( loop_own_f 1 )
    ( nested_f 1 )
    ( raw_text_f 1 )
    ( raw_text_none_f 1 )
    ( raw_text_two_f 1 )
    ( slice_two_f 1 )
    ( three_defers_f 1 )
    ( tryy_f 1 )
    ( two_bodies_f 1 )
    ( two_defers_f 1 )
    ^ 0
}
