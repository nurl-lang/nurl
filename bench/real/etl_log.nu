// etl_log — an access log read line by line, grouped by path, reported.
//
// What a log report does: stream the file through a BufReader, cut each
// line into its fields, keep one record per path in a map, sort the
// records by bytes sent, write the report to a file and print a summary.
// Usage: etl_log <access.log> <report-out>
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bufio.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/fs.nu`

: PathStat { String path i hits i errors i bytes i slowest }

@ field_int ( Vec String ) f i k → i {
    ?? ( string_to_int ( vec_at [String] f k ) ) { T n → { ^ n } F _ → { ^ 0 } }
}

@ main → i {
    : s in_path ( nurl_argv_get 1 )
    : s out_path ( nurl_argv_get 2 )
    : ( @ i String ) hash \ String k → i { ^ ( hash_string ( string_data k ) ) }
    : ( @ b String String ) eq \ String a String b → b { ^ ( string_eq a b ) }
    : ( HashMap String i ) index ( map_new [String i] )
    : ( Vec PathStat ) stats ( vec_new [PathStat] )
    : ~ i lines 0
    ?? ( bufreader_open in_path ) {
        F _ → { ( nurl_println `cannot open the log` ) ^ 1 }
        T br → {
            : String line ( string_new )
            : ~ b more T
            ~ more {
                ? ( bufreader_read_line_into br line ) {
                    = lines + lines 1
                    : ( Vec String ) f ( string_split line ` ` )
                    // 10.0.0.1 - - [ts zone] "GET /path?q HTTP/1.1" status bytes "-" "agent …" ms
                    : ( Vec String ) url ( string_split ( vec_at [String] f 6 ) `?` )
                    : String path ( string_clone ( vec_at [String] url 0 ) )
                    : i status ( field_int f 8 )
                    : i bytes ( field_int f 9 )
                    : i ms ( field_int f - ( vec_len [String] f ) 1 )
                    : i at ?? ( map_get [String i] index path hash eq ) {
                        T k → k
                        F → {
                            : i k ( vec_len [PathStat] stats )
                            ( vec_push [PathStat] stats @ PathStat { ( string_clone path ) 0 0 0 0 } )
                            ( map_set [String i] index path k hash eq )
                            k
                        }
                    }
                    : PathStat old ( vec_at [PathStat] stats at )
                    ( vec_put [PathStat] stats at @ PathStat {
                        ( string_clone . old path )
                        + . old hits 1
                        + . old errors ? >= status 400 1 0
                        + . old bytes bytes
                        ? > ms . old slowest ms . old slowest
                    } )
                } { = more F }
            }
            ? ( bufreader_error br ) { ( nurl_println `cannot read the log` ) ^ 1 } {}
        }
    }
    ( sort_by [PathStat] stats \ PathStat a PathStat b → i { ^ - . b bytes . a bytes } )
    : String report ( string_new )
    : i n ( vec_len [PathStat] stats )
    : ~ i k 0
    : ~ i total 0
    ~ < k n {
        : PathStat st ( vec_at [PathStat] stats k )
        ( string_append report . st path )
        ( string_push_char report 9 )
        ( string_push_int report . st hits )
        ( string_push_char report 9 )
        ( string_push_int report . st errors )
        ( string_push_char report 9 )
        ( string_push_int report . st bytes )
        ( string_push_char report 9 )
        ( string_push_int report . st slowest )
        ( string_push_char report 10 )
        = total + total . st bytes
        = k + k 1
    }
    ?? ( write_file out_path ( string_data report ) ) { T _ → {} F _ → { ^ 1 } }
    ( nurl_print `lines=` ) ( nurl_print_int lines )
    ( nurl_print ` paths=` ) ( nurl_print_int n )
    ( nurl_print ` bytes=` ) ( nurl_println_int total )
    ^ 0
}
