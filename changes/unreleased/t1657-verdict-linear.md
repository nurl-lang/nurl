### Changed

- **certify: the kernel's check of a program grows with the program, not with the square of its functions**
  (AGORA-1657). The checker walked the program from its start for every function it looked up, and searched a
  list as long as the program for every call, to tell whether the callee changes something through a borrow and
  whether N.cap's list names it. Generated programs of 600 functions with six calls each: `Cert.verdict` took
  58 s and 8.8 GB and takes 37 s and 5.2 GB, `Cert.runs_closed` took 17 s and takes 1.3 s. Where 300 functions
  change something through a borrow, telling which do took 40 s and takes 1 s. What is accepted is the same: no
  theorem's statement changes.
