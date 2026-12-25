// path_windows_names.nu — a file is judged by the name the system gives it:
// a junction that leads out of a directory is outside it, and a hidden file
// is hidden under its short name too. Where there are no junctions and no
// short names (POSIX, or a volume without them) those steps have nothing
// to find, and the answers are the same.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/process.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_static.nu`

@ say s what b yes → v {
    ( nurl_print what )
    ( nurl_println ? yes `: yes` `: no` )
}

@ status s dir s path → i {
    : HttpRequest req ( request_new )
    = . req path ( string_from path )
    : HttpResponse resp ( serve_static dir req )
    ^ . resp status
}

@ put s dir s name s body → v {
    : String p ( path_join dir name )
    ?? ( write_file ( string_data p ) body ) { T _ → {} F _ → { ( nurl_println `cannot write` ) } }
}

@ mkdir_in s dir s name → String {
    : String p ( path_join dir name )
    ?? ( dir_create_all ( string_data p ) ) { T _ → {} F _ → { ( nurl_println `cannot make a directory` ) } }
    ^ p
}

@ main → i {
    : String tmp ( env_temp_dir )
    ?? ( fs_tempdir ( string_data tmp ) `nurl-names-` ) {
        T top → {
            : String www ( mkdir_in ( string_data top ) `www` )
            : String git ( mkdir_in ( string_data www ) `.git` )
            : String out ( mkdir_in ( string_data top ) `outside` )
            : s w ( string_data www )
            ( put w `index.html` `ok` )
            ( put ( string_data git ) `config` `hidden` )
            ( put ( string_data out ) `secret.txt` `secret` )
            : b win > ( posix_const `O_BINARY` ) 0
            : String link ( path_join w `link` )
            ? win {
                : ( Vec s ) argv ( vec_new [s] )
                ( vec_push [s] argv `/c` ) ( vec_push [s] argv `mklink /J link ..\\outside` )
                ?? ( process_run_ex `cmd` argv `` w 20000 ) { T _ → {} F _ → { ( nurl_println `no junction` ) } }
            } { ( symlink ( string_data out ) ( string_data link ) ) }
            : String secret ( path_join ( string_data link ) `secret.txt` )
            ( say `the link leads to a file` ( file_exists ( string_data secret ) ) )
            ?? ( fs_lstat ( string_data link ) ) {
                T st → { ( say `the link is known for one` ( stat_is_symlink st ) ) }
                F _ → { ( nurl_println `no link` ) }
            }
            ( say `that file is inside` ( path_within w ( string_data secret ) ) )
            ( say `the page is inside` ( path_within w ( string_data ( path_join w `index.html` ) ) ) )
            ( say `the page is served` == 200 ( status w `/index.html` ) )
            ( say `the file behind the link is served` == 200 ( status w `/link/secret.txt` ) )
            ( say `a hidden file is served` == 200 ( status w `/.git/config` ) )
            ( say `a hidden file is served by its short name` == 200 ( status w `/GIT~1/config` ) )
            ?? ( path_name_within w ( string_data ( path_join w `./.git/../index.html` ) ) ) {
                T n → { ( nurl_println ( string_data n ) ) }
                F → { ( nurl_println `not inside` ) }
            }
            // A link's target is seen from where the link lies. (Windows lets
            // not everybody make one: that one error passes, no other.)
            : String rel ( path_join ( string_data top ) `rel` )
            : b led ?? ( fs_symlink `outside` ( string_data rel ) ) {
                T ok → ( file_exists ( string_data ( path_join ( string_data rel ) `secret.txt` ) ) )
                F e → & win ?? e { PermissionDenied → T _ → F }
            }
            ( say `a relative link leads to its directory` led )
            // The tree goes, what a link in it leads to stays.
            ?? ( dir_remove_all w ) { T _ → {} F _ → { ( nurl_println `cannot remove` ) } }
            ( say `the directory is left` ( file_exists w ) )
            ( say `the file outside is left` ( file_exists ( string_data ( path_join ( string_data out ) `secret.txt` ) ) ) )
            ?? ( dir_remove_all ( string_data top ) ) { T _ → {} F _ → {} }
        }
        F _ → { ( nurl_println `no temporary directory` ) }
    }
    ^ 0
}
