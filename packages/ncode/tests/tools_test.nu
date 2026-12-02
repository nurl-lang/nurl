// tests/tools_test.nu — the built-in tools on the cases a model gets
// wrong: a missing argument must not empty a file, text copied from
// read_file must edit a CRLF file, a search root that is not there is an
// error. Run by tests/agent_test.sh in a scratch directory; prints one
// line per check and exits 1 when one fails.

$ `stdlib/std/fs.nu`
$ `stdlib/ext/json.nu`
$ `../src/tools.nu`

@ run s name s args → ToolOut {
    : ToolCtx ctx @ ToolCtx { T F 1000 }
    : Json a ?? ( json_parse args ) { T j → j F _ → ( json_obj_new ) }
    ^ ( builtin_run ctx name a )
}

@ file s path → String {
    ?? ( read_file path ) { T t → { ^ t } F _ → {} }
    ^ ( string_from `<missing>` )
}

@ check inout i fails s what b ok → v {
    ( nurl_print ? ok `ok   ` `FAIL ` )
    ( nurl_print what )
    ( nurl_print `\n` )
    ? ok {} { = fails + fails 1 }
}

@ main → i {
    : ~ i fails 0
    : !v IoErr _w ( write_file `a.txt` `keep me\n` )

    : ToolOut w ( run `write_file` `{"path": "a.txt"}` )
    ( check fails `write_file without content is refused` . w is_error )
    ( check fails `…and the file is untouched` ( string_eq ( file `a.txt` ) ( string_from `keep me\n` ) ) )
    : ToolOut w2 ( run `write_file` `{"path": "empty.txt", "content": ""}` )
    ( check fails `write_file with an empty content writes an empty file` & ! . w2 is_error == ( string_len ( file `empty.txt` ) ) 0 )

    : ToolOut e ( run `edit_file` `{"path": "a.txt", "old_string": "keep"}` )
    ( check fails `edit_file without new_string is refused` . e is_error )
    ( check fails `…and the file is untouched` ( string_eq ( file `a.txt` ) ( string_from `keep me\n` ) ) )
    : ToolOut e2 ( run `edit_file` `{"path": "a.txt", "old_string": "keep ", "new_string": ""}` )
    ( check fails `edit_file with an empty new_string deletes the text` & ! . e2 is_error ( string_eq ( file `a.txt` ) ( string_from `me\n` ) ) )

    : !v IoErr _c ( write_file `crlf.txt` `alpha\r\nbeta\r\ngamma\r\n` )
    : ToolOut c ( run `edit_file` `{"path": "crlf.txt", "old_string": "alpha\\nbeta", "new_string": "one\\ntwo"}` )
    ( check fails `edit_file matches lines copied from a CRLF file` ! . c is_error )
    ( check fails `…and keeps its CRLF line ends` ( string_eq ( file `crlf.txt` ) ( string_from `one\r\ntwo\r\ngamma\r\n` ) ) )

    // a replacement that already has CRLF keeps it, with no extra CR
    : !v IoErr _c2 ( write_file `crlf2.txt` `alpha\r\nbeta\r\n` )
    : ToolOut c2 ( run `edit_file` `{"path": "crlf2.txt", "old_string": "alpha\\nbeta", "new_string": "one\\r\\ntwo"}` )
    ( check fails `edit_file keeps a replacement's own CRLF as it is` & ! . c2 is_error ( string_eq ( file `crlf2.txt` ) ( string_from `one\r\ntwo\r\n` ) ) )

    // mixed line ends: the exact text matches, and nothing is converted
    : !v IoErr _m ( write_file `mixed.txt` `alpha\nbeta\nlast\r\n` )
    : ToolOut mx ( run `edit_file` `{"path": "mixed.txt", "old_string": "alpha\\nbeta", "new_string": "a\\nb"}` )
    ( check fails `edit_file matches exact text in a file of mixed line ends` & ! . mx is_error ( string_eq ( file `mixed.txt` ) ( string_from `a\nb\nlast\r\n` ) ) )

    : ToolOut s ( run `search` `{"pattern": "x", "path": "no-such-file.txt"}` )
    ( check fails `search in a path that is not there is an error` . s is_error )
    : ToolOut s2 ( run `search` `{"pattern": "gam+a", "path": "crlf.txt"}` )
    ( check fails `search in a file finds its line` & ! . s2 is_error ( string_contains . s2 text `crlf.txt:3` ) )
    ^ ? == fails 0 0 1
}
