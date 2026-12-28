### Performance

- **A program that ends does not walk its data to release it.** What `main`
  still owns when it returns, and whose release can do nothing but give memory
  back, is left to the process's end. A drop that does anything more (a `% Drop`
  that writes or prints, a map, a file, a lock, a reference count) runs as before. The compiler reads which is
  which off the finished module. A third fewer instructions on a program that
  reads a JSON document and ends. Under `--san`, `-g` and Valgrind everything is
  released as before.
