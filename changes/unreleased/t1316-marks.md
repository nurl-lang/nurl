### Added

- **`nurl-cert` certifies a program that changes a part of a value through a function** (AGORA-1316 stage 5b). `( json_arr_push arr s )` on an `arr` looked up in a `Json` hands the function a borrow, not an owner. The term now says that such a parameter is lent and changed in place (A2's `Fn.thru`), where some call of the program needs it.
  - `examples/jira_manager.nu` is accepted; it was refused. A program with no such call keeps its term and its bundle, byte for byte.
  - A bundle whose term has such a parameter proves its term by `C.Elab.elabIRMarked` (`Cert.elab`).
  - Not yet: a part handed to such functions more than once (`examples/smtp_send`), as the call ends it.
