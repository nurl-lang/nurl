### Added

- **`nurl --certify`: a function no run enters costs a program nothing**
  (AGORA-1870). What `main` cannot reach is left out of the certificate's term and
  named there as `unreached`. Before, one such function could cost a package its
  certificate (nurl-cert 0.22.0). A certificate made before of a program with such
  functions no longer verifies: certify it again.

### Fixed

- **`nurl-cert panics` lists the places in a `% Drop` body and in a generic
  handle's hooks** (AGORA-1934). A division by zero in one was missing from the list
  of places a program can stop at.
