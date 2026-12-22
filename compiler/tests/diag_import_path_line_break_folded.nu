// diag_import_path_line_break_folded.nu — a '$' import whose line break
// sits in a step that normalization folds away ('a' + break + '/..'): it
// is still refused at the '$', since the check reads the path as written.

$ `stdlib/a
/../core/vec.nu`

@ main → i {
    ^ 0
}
