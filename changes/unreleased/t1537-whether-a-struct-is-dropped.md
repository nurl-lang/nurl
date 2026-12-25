### Fixed

- **Whether a struct is dropped no longer depends on what was compiled
  before it** (AGORA-1537). A struct that holds a struct with an enum that
  has a boxed payload (`: | E { A Pt B String }`) was released only where the
  compiler had been asked about the inner struct first. Otherwise it leaked,
  or LLVM refused the module: `use of undefined value '@__nurl_fn.drop__O'`.
