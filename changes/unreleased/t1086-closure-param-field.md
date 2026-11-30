### Fixed

- **A closure argument may read a field of its own parameter named like a binding the same call moves** (AGORA-1086). The closure's capture scan took `. s a` for a capture of an outer binding `a` in two cases, and refused the call as reading what an earlier argument moved:
  - when the parameter was spelled like a type keyword (`s`, `i`, `v`, …), the scan did not take it for a name at all;
  - for any closure parameter, the scan asked only the outer scope whether its type was a struct.

  The scan now treats such names as names, and a parameter whose type is a struct by value has fields after its `.`. A pointer parameter still indexes by the value after it (`. p j` reads `j`). A closure that really reads the moved binding is still refused.
