// diag_import_name_with_record_separator.nu — nurlc parts the words of its own
// records by blanks and writes a blank in a file name as 0x1F there: a file with
// that byte in its name would be read back as another one. (AGORA-1786)

$ `stdlib/corevec.nu`

@ main → i { ^ 0 }
