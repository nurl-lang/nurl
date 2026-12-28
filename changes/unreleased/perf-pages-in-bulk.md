### Performance

- **Memory about to be written is asked of Linux in bulk.** A buffer of 4 MiB
  or more made at its full size asks for huge pages, and a full region of small
  blocks has its pages brought in by one call. 4 to 12 % less time on programs
  that read a large file or build a large document. A buffer that grows is left
  alone, because its end may never be written.
