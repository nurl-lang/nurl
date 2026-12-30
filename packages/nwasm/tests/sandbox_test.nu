// packages/nwasm/tests/sandbox_test.nu — what a hostile module may not do:
// reach memory that is not its own through an import, use a socket or a
// handle it does not have, race the host with its threads, or leave the
// directory it was given. The modules are tests/wat/sandbox*.wat.
//   NURL_STDLIB=<repo> ../../nurl.sh tests/sandbox_test.nu /tmp/sb && /tmp/sb

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `src/module.nu`
$ `src/interp.nu`

@ wasm_imports → s { ^ `0061736d0100000001410c60027e7e017f60027f7e017f60017f017f60037f7f7e017e60017f0060017f017e60037f7e7e017f60017e017f60027f7f017f60027f7f006000017f6000017e029c031216776173695f736e617073686f745f70726576696577310a72616e646f6d5f676574000016776173695f736e617073686f745f70726576696577310766645f74656c6c000104776173690c7468726561642d737061776e0002086e75726c5f6e6574087564705f62696e640001086e75726c5f6e65740b7564705f636f6e6e6563740003086e75726c5f6e6574087564705f73656e640003086e75726c5f6e6574097564705f636c6f73650004086e75726c5f6e65740d7564705f706565725f616464720003086e75726c5f6e65740c7564705f6572725f6b696e640005086e75726c5f6e65740a7463705f6c697374656e0006086e75726c5f6e6574077463705f7265660004086e75726c5f6e6574097463705f756e7265660004086e75726c5f6e6574097463705f636c6f73650004086e75726c5f6e65740c7463705f6572725f6b696e64000503656e760c637543747844657374726f79000703656e760e63754d6f64756c65556e6c6f6164000703656e760c63754d656d63707944746f48000603656e761063754d6f64756c654c6f6164446174610008030c0b090a0a0a0b0b0b0b0b0a0a05030100010607017f0141e8070b07790d066d656d6f727902000f5f5f737461636b5f706f696e746572030011776173695f7468726561645f73746172740012047074723100130470747238001405737061776e0015047370616e001604706565720017046b696e6400180472656673001906636c6f736564001a03677075001b05696d616765001c0aea020b0a0041c00041013602000b110042ffffffffffffffffff00420110000b1100410142f9ffffffffffffffff0010010b0e00410841e400360200410010020b2f01017f411042001003210020004110420910041a42e4002000410142ffffffffffffffffff0010057e200010087c0b1f01017f411042001003210020004110420910041a200041800142c00010070b1d01017f41104200100321002000100c2000100d42e400200010087e7c0b3502017f017e411042004204100921002000100a2000100b2000100d21012000100b2000100b2000100c2000100d42e40020017e7c0b1801017f41104200100321002000100620001006200010080b2a0042ef9bafcdf8acd19101100e41e807428020100f6c41c0843d41e8fb03420042a08d0610106c6a6a0b4201017f41c8014180081011210041e0084280f603370300200041e8076c41c80141800810116a210041e0084281f603370300200041e8076c41c80141800810116a0b0b4206004180080b057f454c46020041a8080b01400041ba080b04400001000041c4080b01010041d8080b090001000000000000100041100b0a3132372e302e302e310000cc01046e616d6501960112000672616e646f6d010474656c6c0205737061776e03087564705f62696e64040b7564705f636f6e6e65637405087564705f73656e6406097564705f636c6f736507087564705f7065657208077564705f65727209066c697374656e0a037265660b05756e7265660c05636c6f73650d036572720e0b6374785f64657374726f790f06756e6c6f6164100464746f6811046c6f6164022506160100016817010001681801000168190200016801046f70656e1a010001681c0100017207050100027370` }

@ wasm_threads → s { ^ `0061736d01000000012c0960017f017f60027f7e017f60037f7f7e017e60017f017e6000017f60000060017f0060027f7f006000017e02550404776173690c7468726561642d737061776e0000086e75726c5f6e6574087564705f62696e640001086e75726c5f6e6574087564705f73656e640002086e75726c5f6e65740c7564705f6572725f6b696e640003030c0b0404050607070404040408040701700104a08d060504010301040607017f0141e8070b075a08066d656d6f727902000f5f5f737461636b5f706f696e746572030011776173695f7468726561645f73746172740008067461626c6573000a0567726f776e000b05636861696e000c07636861696e6564000d047370616e000e090c020041000b020405030001050afb020b040041010b040041020b150041004101fe1e02001a410041e400fe0002001a0b2600024003404100fe10020020004f0d0141004100fe10020042c0843dfe0102001a0c000b0b0b6001017f200128020021022002417f4604404100d20526000340d07041c000fc0f00417f470d000b0b2002417e460440410140001a0b200241004a0440200141106a200241016b360200200141186a418827360200200141106a10001a0b10060b160020002001360200200041a01f360208200010001a0b3701027f418002417f1009418004417f10090340200041001104006a2100200141016a22014190ce00490d000b410210072000fc10006a0b3a01017f418002417e10094101100741084207370380800441c08004410141c000fc0b003f0041e8076c4108280280800441ff80042d00006a6a0b0b004180024128100941280b08004100fe1002000b3201017f41800141b0dcc00136020041800142001001210042e4002000410142ffffffffffffffffff0010027e200010037c0b00a001046e616d650142090005737061776e01087564705f62696e6402087564705f73656e6403077564705f65727204036f6e65050374776f0604646f6e6507047761697409057374617274023106070100016e08030003746964010361726702016b09020002617401016b0a020001730101690b01000261740e01000168031503070200036f757401016c08010101670a0100016c05040100017407050100027370` }

@ wasm_path → s { ^ `0061736d0100000001280560097f7f7f7f7f7e7e7f7f017f60037f7f7f017f60057f7f7f7f7f017f60027f7f017f6000017f029b010416776173695f736e617073686f745f707265766965773109706174685f6f70656e000016776173695f736e617073686f745f707265766965773110706174685f756e6c696e6b5f66696c65000116776173695f736e617073686f745f707265766965773111706174685f66696c65737461745f676574000216776173695f736e617073686f745f707265766965773108617267735f6765740003030504040404040503010001072304066d656d6f727902000472656164000506637265617465000606756e6c696e6b00070a78042201017f418020410010031a034020002d00000440200041016a21000c010b0b20000b2f01017f1004210041e807410341014100200041800810026c4103410141002000410042024200410041801010006a0b18004103410141001004410942c0004200410041801010000b0a0041034100100410010b003c046e616d6501200500046f70656e0106756e6c696e6b02047374617403046172677304036c656e020b02040100016e050100016e030601040100016c` }

@ wasm_swap → s { ^ `0061736d0100000001460960097f7f7f7f7f7e7e7f7f017f60067f7f7f7f7f7f017f60037f7f7f017f60057f7f7f7f7f017f60057f7f7f7e7f017f60047f7f7f7f017f60017f017f60017f006000017f02b4020816776173695f736e617073686f745f707265766965773109706174685f6f70656e000016776173695f736e617073686f745f70726576696577310b706174685f72656e616d65000116776173695f736e617073686f745f707265766965773115706174685f6372656174655f6469726563746f7279000216776173695f736e617073686f745f707265766965773110706174685f756e6c696e6b5f66696c65000216776173695f736e617073686f745f707265766965773111706174685f66696c65737461745f676574000316776173695f736e617073686f745f70726576696577310a66645f72656164646972000416776173695f736e617073686f745f70726576696577310866645f7772697465000516776173695f736e617073686f745f70726576696577310766645f73796e630006030605070608080805030100010606017f01417b0b072304066d656d6f72790200066f70656e6564000a066e6573746564000b0466696c65000c0ac0020514002000417f2300417b462300200046721b24000b9f010041034110410341034128410310010440417e0f0b41034114410341034110410310010440417d0f0b200041014118410141004202420041004180101000100820004101411c4103410942c00042004100418010100010082000410141184101418008100410082000411c4103100210082000411841014103411c41031001100820004118410110031008200041802041802042004180101005100823000b25004103410141104103410242004200410041801010000440417c0f0b41801028020010090b0600410410090b5b004103410141204104410942c0004200410041801010000440417c0f0b41800441203602004184044104360200418010280200418004410141880410061a4103412c410441034120410410010440417e0f0b41801028020010070b0b42080041100b037375620041140b036469720041180b017300411c0b036e65770041200b046d696e650041280b036f6c6400412c0b0466696c650041300b04676f6e650059046e616d6501430a00046f70656e010672656e616d6502056d6b6469720306756e6c696e6b04047374617405046c69737406057772697465070473796e63080473616d65090473776170020701090100026664070401000165` }

: ~ i g_fail 0

@ load s hex → Module {
    ?? ( bytes_from_hex hex ) {
        T bytes → { ^ ( module_decode bytes ) }
        F _ → { ( nurl_println `bad hex` ) = g_fail + g_fail 1 ^ ( module_decode ( vec_new [u] ) ) }
    }
}

// Calls `export` and compares its result, or, when `trap` is not empty, how
// its trap begins.
@ ck Interp it Module m s export s args i want s trap → v {
    ( interp_reset it )
    ( exec_func it ( module_export_func m export ) )
    ( nurl_print export ) ( nurl_print args ) ( nurl_print `: ` )
    ? ( interp_trapped it ) {
        : String msg ( bytes_to_str ( interp_trapmsg it ) )
        : b ok & > ( nurl_str_len trap ) 0 ( string_starts_with msg trap )
        ? ok { ( nurl_println trap ) } { ( nurl_print `FAIL, trapped: ` ) ( nurl_println ( string_data msg ) ) = g_fail + g_fail 1 }
        ^ v
    } {}
    : i got ( interp_stack_at it - ( interp_stack_len it ) 1 )
    : b ok & == ( nurl_str_len trap ) 0 == got want
    ( nurl_println_int got )
    ? ! ok { ( nurl_print `FAIL: want ` ) ( nurl_print trap ) ( nurl_println_int want ) = g_fail + g_fail 1 } {}
}

@ imports_test → v {
    : Module m ( load ( wasm_imports ) )
    : Interp it ( interp_new m )
    ( interp_allow_net it )
    ( interp_allow_gpu it )
    // an address near 2^63: a sum with it wraps
    ( ck it m `ptr1` `` 0 `memory store out of bounds` )
    ( ck it m `ptr8` `` 0 `memory store out of bounds` )
    ( ck it m `spawn` `` -1 `` )
    ( ck it m `span` `` -100 `` )
    ( ck it m `peer` `` 11 `` )
    // 8: no such handle, for the TCP call; the UDP socket is still there
    ( ck it m `kind` `` 8 `` )
    ( ck it m `refs` `` 8 `` )
    ( ck it m `closed` `` 8 `` )
    ( ck it m `gpu` `` 1001001 `` )
    // (100: the library was asked, and has no device)
    ( ck it m `image` `` 100100001 `` )
}

@ threads_test → v {
    : Module m ( load ( wasm_threads ) )
    { : Interp it ( interp_new m ) ( ck it m `tables` `` 10004 `` ) }
    { : Interp it ( interp_new m ) ( ck it m `grown` `` 2008 `` ) }
    {
        : Interp it ( interp_new m )
        ( interp_allow_net it )
        ( ck it m `span` `` -100 `` )
    }
    // An instance waits for every thread before it goes, those included that
    // its threads start while it waits.
    : ~ i k 0
    ~ < k 5 { : Interp it ( interp_new m ) ( ck it m `chain` `` 40 `` ) = k + k 1 }
}

@ path_case s dir s path s export i want → v {
    : Module m ( load ( wasm_path ) )
    : Interp it ( interp_new m )
    ( interp_set_preopen it dir `.` )
    ( interp_push_arg it path )
    : String shown ( string_from ` ` )
    ( string_push_str shown path )
    ( ck it m export ( string_data shown ) want `` )
}

@ link s target s dir s name → b { ^ ?? ( fs_symlink target ( string_data ( path_join dir name ) ) ) { T _ → T F _ → F } }

// Something a guest has open is replaced by a link that leads out.
@ swap_case s b s export i want → v {
    : String in ( path_join b export )
    : s i_ ( string_data in )
    ?? ( dir_create i_ ) { T _ → {} F _ → {} }
    : String sub ( path_join i_ `sub` )
    ?? ( dir_create ( string_data sub ) ) { T _ → {} F _ → {} }
    ? ! & ( link `../out` i_ `dir` ) ( link `../out/s` i_ `file` ) { ( nurl_println `NOT RUN: symbolic links` ) ^ v } {}
    : Module m ( load ( wasm_swap ) )
    : Interp it ( interp_new m )
    ( interp_set_preopen it i_ `.` )
    ( interp_set_preopen it ( string_data sub ) `sub` )
    ( ck it m export ` with its name swapped` want `` )
}

@ path_test → v {
    : String base ?? ( fs_tempdir ( string_data ( env_var_or `TEMP` `/tmp` ) ) `nwasm-sandbox` ) { T d → d F _ → ( string_new ) }
    ? == 0 ( string_len base ) { ( nurl_println `FAIL: no temporary directory` ) = g_fail + g_fail 1 ^ v } {}
    : s b ( string_data base )
    : String in ( path_join b `in` )
    : String out ( path_join b `out` )
    : s i_ ( string_data in )
    ?? ( dir_create i_ ) { T _ → {} F _ → {} }
    ?? ( dir_create ( string_data out ) ) { T _ → {} F _ → {} }
    ?? ( dir_create ( string_data ( path_join i_ `sub` ) ) ) { T _ → {} F _ → {} }
    ?? ( write_file ( string_data ( path_join i_ `a` ) ) `inside` ) { T _ → {} F _ → {} }
    : String secret ( path_join ( string_data out ) `s` )
    ?? ( write_file ( string_data secret ) `outside` ) { T _ → {} F _ → {} }
    ( path_case i_ `a` `read` 0 )
    ( path_case i_ `sub/../a` `read` 0 )
    ( path_case i_ `sub` `read` 0 )
    ( path_case i_ `none` `read` 44044 )
    ( path_case i_ `sub/none` `create` 0 )
    ( path_case i_ `sub/none` `unlink` 0 )
    ( path_case i_ `../out/s` `read` 63063 )
    ( path_case i_ `sub/../../out/s` `read` 63063 )
    ( path_case i_ `../in/a` `read` 63063 )
    ( path_case i_ `/etc/passwd` `read` 63063 )
    ( path_case i_ `../out/s` `create` 63 )
    ( path_case i_ `../out/s` `unlink` 63 )
    // links that lead out, where the host lets a program make one
    : b links & & & ( link `../out` i_ `dir` ) ( link `../out/s` i_ `file` ) ( link `../out/new` i_ `dangling` ) ( link `a` i_ `good` )
    ? links {
        ( path_case i_ `./good` `read` 0 )
        ( path_case i_ `dir/s` `read` 63063 )
        ( path_case i_ `file` `read` 63063 )
        ( path_case i_ `dangling` `create` 63 )
        ( path_case i_ `dir/new` `create` 63 )
        ( path_case i_ `dir/s` `unlink` 63 )
        // the link itself is inside
        ( path_case i_ `file` `unlink` 0 )
    } { ( nurl_println `NOT RUN: symbolic links` ) }
    ( swap_case b `opened` 63 )
    ( swap_case b `nested` 63 )
    ( swap_case b `file` 63 )
    ?? ( read_file ( string_data secret ) ) {
        T x → { ? == 0 ( nurl_str_eq ( string_data x ) `outside` ) { ( nurl_println `FAIL: the file outside was written` ) = g_fail + g_fail 1 } {} }
        F _ → { ( nurl_println `FAIL: the file outside is gone` ) = g_fail + g_fail 1 }
    }
    ? ( file_exists ( string_data ( path_join ( string_data out ) `new` ) ) ) { ( nurl_println `FAIL: a file was made outside` ) = g_fail + g_fail 1 } {}
    ?? ( dir_remove_all b ) { T _ → {} F _ → {} }
}

@ main → i {
    ?? ( env_get `NURL_NWASM_JIT` ) { T jv → { ? == 0 ( nurl_str_eq ( string_data jv ) `0` ) { ( interp_enable_jit ) } {} } F → { ( interp_enable_jit ) } }
    ?? ( env_get `NURL_NWASM_TIER` ) { T nv → { ( interp_tier ( nurl_str_to_int ( string_data nv ) ) ) } F → { ( interp_tier 0 ) } }
    ?? ( env_get `NURL_NWASM_PIN` ) { T pv → { ? != 0 ( nurl_str_eq ( string_data pv ) `0` ) { ( interp_disable_pin ) } {} } F → {} }
    ?? ( env_get `NURL_NWASM_RJIT` ) { T rv → { ? != 0 ( nurl_str_eq ( string_data rv ) `0` ) { ( interp_disable_rjit ) } {} } F → {} }
    ?? ( env_get `NURL_NWASM_BMI2` ) { T bv → { ? != 0 ( nurl_str_eq ( string_data bv ) `0` ) { ( interp_disable_bmi2 ) } {} } F → {} }
    ?? ( env_get `NURL_NWASM_GUARD` ) { T gv → { ? != 0 ( nurl_str_eq ( string_data gv ) `0` ) { ( interp_disable_guard ) } {} } F → {} }
    ( imports_test )
    ( threads_test )
    ( path_test )
    ? == g_fail 0 { ( nurl_println `all sandbox tests passed` ) ^ 0 } {}
    ( nurl_print `SANDBOX FAILURES: ` ) ( nurl_println_int g_fail )
    ^ 1
}
