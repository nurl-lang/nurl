// An OrdMap holds values that have a destructor and no copy (AGORA-1549's
// sweep): looking a key up copied the key it compared, in a form that no
// generic could make for such a value's map. Each Job is destroyed once.
$ `stdlib/std/ordmap.nu`
$ `stdlib/std/cmp.nu`
$ `stdlib/core/string.nu`

: ~ i g_gone 0
: Job { i id String what }

% Drop Job { @ drop Job j → v { = g_gone + g_gone 1 } }

@ main → i {
    : ( OrdMap String Job ) m ( ordmap_new [String Job] )
    : ~ i k 0
    ~ < k 50 {
        : String key ( string_from `job ` )
        ( string_push_int key % * k 7 50 )
        ?? ( ordmap_set [String Job] m key @ Job { k ( string_from `work` ) } \ String a String b → i { ^ ( cmp_string a b ) } ) { T old → { ( nurl_println `replaced` ) } F → {} }
        = k + k 1
    }
    ( nurl_println_int ( ordmap_len [String Job] m ) )
    : String q ( string_from `job 21` )
    ?? ( ordmap_get [String Job] m q \ String a String b → i { ^ ( cmp_string a b ) } ) { T j → { ( nurl_println_int . j id ) } F → { ( nurl_println `none` ) } }
    ( nurl_println ? ( ordmap_contains [String Job] m q \ String a String b → i { ^ ( cmp_string a b ) } ) `there` `not there` )
    ?? ( ordmap_remove [String Job] m q \ String a String b → i { ^ ( cmp_string a b ) } ) { T j → { ( nurl_println_int . j id ) } F → { ( nurl_println `none` ) } }
    ( nurl_println_int g_gone )
    ( nurl_println ? ( ordmap_contains [String Job] m q \ String a String b → i { ^ ( cmp_string a b ) } ) `there` `not there` )
    ( ordmap_free [String Job] m )
    ( nurl_println_int g_gone )
    ^ 0
}
