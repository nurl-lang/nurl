// A zero byte in a manifest or a lockfile is refused: names, versions and paths
// are read as C strings, which end there (`"demo\u0000/../x"` was `demo` to one
// reader and the whole text to another). AGORA-1569.
$ `stdlib/ext/manifest.nu`
$ `stdlib/ext/lockfile.nu`

@ man s src → v {
    ?? ( manifest_parse src `nurl.toml` ) {
        T m → { ( nurl_print `ok ` ) ( nurl_println ( string_data . m name ) ) }
        F e → { ( nurl_println ( manifest_err_name e ) ) }
    }
}

@ lock s src → v {
    ?? ( lock_parse src ) {
        T ps → { ( nurl_print `ok ` ) ( nurl_println_int ( vec_len [LockPkg] ps ) ) }
        F e → { ( nurl_println ( lock_err_name e ) ) }
    }
}

@ main → i {
    ( man `[package]\nname = "demo"\nversion = "1.0.0"\n` )
    ( man `[package]\nname = "\\u0000"\nversion = "1.0.0"\n` )
    ( man `[package]\nname = "demo\\u0000x"\nversion = "1.0.0"\n` )
    ( man `[package]\nname = "demo"\nversion = "1.0.0\\u0000"\n` )
    ( man `[package]\nname = "demo"\nversion = "1.0.0"\n[dependencies]\nother = { path = "a\\u0000b" }\n` )
    ( man `[package]\nname = "demo"\nversion = "1.0.0"\n[dependencies]\n"o\\u0000p" = "1.0.0"\n` )
    ( man `[package]\nname = "demo"\nversion = "1.0.0"\n[install]\nassets = ["a", "b\\u0000"]\n` )
    ( lock `[[package]]\nname = "demo"\nversion = "1.0.0"\n` )
    ( lock `[[package]]\nname = "demo"\nversion = "1.0.0"\nchecksum = "ab\\u0000cd"\n` )
    ^ 0
}
