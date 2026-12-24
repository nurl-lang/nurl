// AGORA-1569: a TOML document defines each key and each table once, and
// what toml.nu writes it reads back (tools/fuzz/libdiff.py).
$ `stdlib/ext/toml.nu`

@ show s text → v {
    ?? ( toml_parse text ) {
        T v → { ( nurl_print ( string_data ( toml_stringify v ) ) ) }
        F e → { ( nurl_println ( toml_err_name e ) ) }
    }
    ( nurl_println `--` )
}

@ main → i {
    // twice: an error, where both values were kept
    ( show `a = 1\na = 2\n` )
    ( show `x = { b = 1, b = 2 }\n` )
    ( show `[a]\nb = 1\n[c]\n[a]\nd = 2\n` )
    ( show `[a]\n[a]\n` )
    ( show `a = { b = 1 }\n[a]\nc = 1\n` )
    ( show `a = [{ b = 1 }]\n[[a]]\nb = 2\n` )
    ( show `[[a]]\n[a]\n` )
    ( show `[a]\n[[a]]\n` )
    // the same name in another table is another key
    ( show `[a]\nx = 1\n[b]\nx = 2\n[a.b]\nx = 3\n` )
    // a table may be opened after one inside it
    ( show `[a.b]\nx = 1\n[a]\ny = 2\n` )
    ( show `[[p]]\nn = 1\n[p.x]\nk = 1\n[[p]]\nn = 2\n[p.x]\nk = 2\n[[p.y.z]]\nw = 1\n[[p.y.z]]\nw = 2\n` )
    // one pair or header to a line
    ( show `a = 1 b = 2\n` )
    ( show `[a] b = 1\n` )
    ( show `a = "x\nb = "y"\n` )
    ( show `a = 022\n` )
    ( show `a = 0_22\n` )
    // control characters are written as escapes
    ( show `"k\\u0000l" = "\\u0001\\u001f\\u007f\\u0000z"\n"k\\u0000m" = 0\n` )
    // a name is all of its bytes: the first of these is not `a`
    ?? ( toml_parse `"a\u0000b" = 1\na = 2\n` ) {
        T v → { ( nurl_println ?? ( toml_get v `a` ) { T x → ?? x { TInt n → ? == n 2 `a is 2` `a is another` _ → `a is no number` } F → `no a` } ) }
        F e → { ( nurl_println ( toml_err_name e ) ) }
    }
    // tables are found by their name, not by a look at all of them
    : String many ( string_new )
    : ~ i k 0
    ~ < k 20000 { ( string_push_str many `[t` ) ( string_push_int many k ) ( string_push_str many `.u]\nv = 1\n` ) = k + k 1 }
    ?? ( toml_parse ( string_data many ) ) {
        T v → { ?? v { TTable t → { ( nurl_println_int ( vec_len [TomlEntry] t ) ) } _ → {} } }
        F e → { ( nurl_println ( toml_err_name e ) ) }
    }
    ^ 0
}
