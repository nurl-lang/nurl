// diag_import_path_line_break.nu — a '$' import whose path holds a line
// break. No file is named so; the import is refused at the '$' with a
// message of one line, never "cannot open" quoting the broken path.

$ `missing
^
tail.nu`

@ main → i {
    ^ 0
}
