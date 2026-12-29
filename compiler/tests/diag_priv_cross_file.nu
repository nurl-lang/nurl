// diag_priv_cross_file.nu — a function named with two underscores is private
// to its file: calling another file's is an error that names the file and
// the way to share a helper, one underscore.
$ `compiler/tests/diag_priv_cross_file_mod.nu`

@ main → i {
    ^ - ( __only_here 3 ) 30
}
