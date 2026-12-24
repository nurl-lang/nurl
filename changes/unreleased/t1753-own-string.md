### Fixed

- **A program's own type named `String`** (AGORA-1753), where core/string.nu is
  not imported, is a type of the program's in every place: held by a struct, an
  option, an enum, a Vec or a closure it was released as the library's handle,
  which read the program's memory as a control block, or did not compile.

### Breaking

- **A number becomes no struct in safe code** (AGORA-1796). `: Foo x 12345` for
  a `Foo` of one pointer field was accepted, and the number became the pointer.
  Write the literal, `@ Foo { … }`; a String, a Vec and the library's handles
  were refused already.
