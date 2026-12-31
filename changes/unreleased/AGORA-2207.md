### Performance

- **A large program built in parts is nearly as fast as one built whole again**
  (AGORA-2207). Since 0.108.0 a program of 400 KB of IR and more is compiled in parts,
  and one of many small calls took up to a fifth more instructions for it. What a part
  calls of another is in it now up to 2,400 bytes of IR, not 1,600, and up to 32,000
  where a single function names it, and it is `internal` there. Instructions more than
  the same program built whole, before and now: `nurlbox sort` 17.5 and 2.7 %, a recorded
  span 10.8 and none, a log record 6.2 and none, a time with attributes 10.9 and 6.9 %.
  A build after an edit of the program's own file takes up to 0.8 s longer.
