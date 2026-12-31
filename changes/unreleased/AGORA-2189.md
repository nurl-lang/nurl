### Performance

- **The compiler that `./build.sh` keeps is linked whole again** (AGORA-2189).
  Its code was generated in four parts, which cost 0.45 % more processor time
  and 1 MB more memory over `nurlc.nu`. The full build takes 184 s where it
  took 229 s before 0.108.0.
