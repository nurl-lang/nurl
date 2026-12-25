### Fixed

- **What a program imports no longer decides how a library function is checked**
  (AGORA-1582). A library function is safe code unless it uses raw memory, and a
  field read counted as raw where any library struct in the program had a field
  of that name: 26 functions were checked in one program and trusted in another.
  Only the structs of files the function's own file imports count now.
