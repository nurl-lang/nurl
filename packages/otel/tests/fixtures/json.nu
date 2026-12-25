// json.nu — an OTLP request in protobuf, read from a file, as JSON.
//
//   json Traces|Metrics|Logs FILE

$ `deps/otel/src/otlp_json.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/fs.nu`

@ main → i {
    : ( Vec u ) bytes ?? ( read_file_bytes ( string_data ( env_arg 2 ) ) ) { T b → b F _ → { ^ 2 } }
    : String message ( env_arg 1 )
    ( nurl_println ( string_data ( otlp_json_text ( otlp_json ) ( string_data message ) ( slice_from_vec [u] bytes ) ) ) )
    ^ 0
}
