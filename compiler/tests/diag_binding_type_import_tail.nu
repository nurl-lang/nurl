// diag_binding_type_import_tail.nu — a binding of a stdlib type whose
// module is not imported. The message explains the binding shape first and
// ends with the import line, which is the whole of the offered fix.
@ main → i {
    : String a ( string_from `foo` )
    ^ 0
}
