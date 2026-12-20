// stdlib/std/source.nu — a program's source text, read whole.
//
// Source is text, handed back as a C string (`s`), so a NUL byte in it
// would end the text there and drop the rest without a word. These read
// the whole file, or standard input, and refuse a NUL at its line and
// column, written as a compiler diagnostic (`file:line:col: error: …`, the
// line and a caret); the process then ends with status 1, as it does when
// the file cannot be opened or read. nurlc reads every source it compiles
// through them.
//
//   ( nurl_read_source        s path )  → s OWNED  the file's text
//   ( nurl_read_source_stdin  s name )  → s OWNED  stdin's text, reported as `name`
//
// To read data that may hold a NUL, read bytes: `read_file_bytes`
// (stdlib/std/fs.nu).

& `c` @ nurl_read_source in s path → sink s

& `c` @ nurl_read_source_stdin in s name → sink s
