// nurllama/tests/history_test.nu — the web chat's conversation store
// (src/history.nu) on a fresh nurldb directory, no model, no server:
//   1. message ids come back with the messages, in order
//   2. an upload is no message's until linked; a link takes only the
//      linker's own unsent uploads; the messages carry their attachments
//   3. a branch copies the messages up to the chosen one — and their
//      attachments, sharing the files — and names its parent; a branch
//      after a message that is not the conversation's is refused
//   4. deleting the parent leaves the branch whole; the files stay
//      referenced until the branch is gone too
//   5. the store reopens with its ids where they were (no reuse)
//
// Run from the package root:
//   NURL_STDLIB=<repo> ../../nurl.sh tests/history_test.nu /tmp/ht && /tmp/ht

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/uuid.nu`
$ `src/history.nu`

: ~ i g_pass 0

: ~ i g_fail 0

@ check s name b ok → v {
    ? ok { = g_pass + g_pass 1 ( nurl_print `  PASS ` ) } { = g_fail + g_fail 1 ( nurl_print `  FAIL ` ) }
    ( nurl_println name )
}

@ msg_at Json arr i k → Json { ^ ?? ( json_arr_get arr k ) { T m → ( json_clone m ) F → ( json_null ) } }

@ num Json o s key → i {
    ?? ( json_obj_get o key ) { T v → { ^ ?? ( json_num_as_i v ) { T n → n F → -99 } } F → {} }
    ^ -99
}

@ str Json o s key → String {
    ?? ( json_obj_get o key ) { T v → { ^ ( string_from ( json_str_data v ) ) } F → {} }
    ^ ( string_new )
}

@ natt Json o → i {
    ?? ( json_obj_get o `attachments` ) { T v → { ^ ( json_arr_len v ) } F → {} }
    ^ -1
}

@ main → i {
    : String dir ( path_join `/tmp` ( string_data ( uuid_v4 ) ) )
    : String err ( hist_open dir )
    ( check `opens a fresh store` == 0 ( string_len err ) )
    : s me `guid-me`
    : s other `guid-other`
    : b _c1 ( hist_ensure_client me 1 )
    : b _c2 ( hist_ensure_client other 1 )
    : i conv ( hist_new_conversation me `m` 10 )
    : i m1 ( hist_add_message_id conv `user` `hello there` 11 )
    : i m2 ( hist_add_message_id conv `assistant` `hi!` 12 )
    : i m3 ( hist_add_message_id conv `user` `and then?` 13 )
    : i m4 ( hist_add_message_id conv `assistant` `then this` 14 )
    ( check `message ids increase` & & & > m1 0 > m2 m1 > m3 m2 > m4 m3 )
    : Json msgs ( hist_get_messages conv )
    ( check `four messages, ids as given` & == 4 ( json_arr_len msgs ) & == m1 ( num ( msg_at msgs 0 ) `id` ) == m4 ( num ( msg_at msgs 3 ) `id` ) )

    // 2. uploads
    : i a1 ( hist_att_new me `pic.png` `image/png` 1234 `file-a` 20 )
    : i a2 ( hist_att_new me `notes.txt` `text/plain` 10 `file-b` 20 )
    : i a3 ( hist_att_new other `theirs.txt` `text/plain` 5 `file-c` 20 )
    ( check `upload ids` & & > a1 0 > a2 a1 > a3 a2 )
    : ( Vec i ) ids ( vec_new [i] )
    ( vec_push [i] ids a1 )
    ( vec_push [i] ids a2 )
    ( vec_push [i] ids a3 )
    ( check `link runs` ( hist_att_link ids me conv m3 ) )
    : Json msgs2 ( hist_get_messages conv )
    ( check `the message carries its two attachments` == 2 ( natt ( msg_at msgs2 2 ) ) )
    ( check `the other messages carry none` & == 0 ( natt ( msg_at msgs2 0 ) ) == 0 ( natt ( msg_at msgs2 3 ) ) )
    ?? ( hist_att_get a3 ) {
        T x → { ( check `someone else's upload is not linked` == 0 . x msg ) }
        F → { ( check `someone else's upload is not linked` F ) }
    }
    ?? ( hist_att_get a1 ) {
        T x → { ( check `att_get reads the row` & & == . x msg m3 == . x conv conv != 0 ( nurl_str_eq ( string_data . x file ) `file-a` ) ) }
        F → { ( check `att_get reads the row` F ) }
    }

    // 3. branches
    : i br ( hist_branch conv m3 me 30 )
    ( check `branch made` > br conv )
    : Json bm ( hist_get_messages br )
    ( check `the branch holds the messages up to the chosen one` == 3 ( json_arr_len bm ) )
    : String last ( str ( msg_at bm 2 ) `content` )
    ( check `… in order, the chosen one last` != 0 ( nurl_str_eq ( string_data last ) `and then?` ) )
    ( check `… with their attachments` == 2 ( natt ( msg_at bm 2 ) ) )
    ( check `… under new message ids` > ( num ( msg_at bm 0 ) `id` ) m4 )
    ( check `a branch after a message of another conversation is refused` == -1 ( hist_branch br m4 me 31 ) )
    ( check `a branch of someone else's conversation is refused` == -1 ( hist_branch conv m2 other 31 ) )
    : Json list ( hist_list_conversations me )
    ( check `both listed, newest first` & == 2 ( json_arr_len list ) == br ( num ( msg_at list 0 ) `id` ) )
    ( check `the branch names its parent` == conv ( num ( msg_at list 0 ) `parent_id` ) )
    ( check `the parent has none` == -1 ( num ( msg_at list 1 ) `parent_id` ) )
    ( check `the title came along` != 0 ( nurl_str_eq ( string_data ( str ( msg_at list 0 ) `title` ) ) `hello there` ) )
    ( check `the file is kept by both` == 2 ( hist_file_refs `file-a` ) )

    // 4. deleting
    : ( Vec String ) files ( hist_conv_files conv )
    ( check `the parent's files listed` == 2 ( vec_len [String] files ) )
    ( check `someone else cannot delete it` ! ( hist_delete_conversation conv other ) )
    ( check `delete the parent` ( hist_delete_conversation conv me ) )
    ( check `the parent's messages are gone` == 0 ( json_arr_len ( hist_get_messages conv ) ) )
    ( check `the branch is whole` == 3 ( json_arr_len ( hist_get_messages br ) ) )
    ( check `the file is still kept by the branch` == 1 ( hist_file_refs `file-a` ) )
    : Json list2 ( hist_list_conversations me )
    ( check `the branch lists, now with no parent` & == 1 ( json_arr_len list2 ) == -1 ( num ( msg_at list2 0 ) `parent_id` ) )
    ( check `delete the branch` ( hist_delete_conversation br me ) )
    ( check `no attachment keeps the file now` == 0 ( hist_file_refs `file-a` ) )

    // 5. reopen
    : i ck ( hist_new_conversation me `m` 35 )
    : i mk ( hist_add_message_id ck `user` `kept` 36 )
    ( hist_close )
    : String err2 ( hist_open dir )
    ( check `reopens` == 0 ( string_len err2 ) )
    : i c2 ( hist_new_conversation me `m` 40 )
    ( check `conversation ids continue past the kept ones` > c2 ck )
    : i m5 ( hist_add_message_id c2 `user` `x` 41 )
    ( check `message ids continue past the kept ones` > m5 mk )
    : i a4 ( hist_att_new me `y` `text/plain` 1 `file-d` 42 )
    ( check `attachment ids continue past the kept ones` > a4 a3 )
    ( hist_close )
    : !v IoErr _r ( dir_remove_all ( string_data dir ) )

    ( nurl_print `history_test: ` )
    ( nurl_print_int g_pass )
    ( nurl_print ` passed, ` )
    ( nurl_print_int g_fail )
    ( nurl_println ` failed` )
    ^ ? > g_fail 0 1 0
}
