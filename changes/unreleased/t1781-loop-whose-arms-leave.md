### Performance

- **A loop whose match arms leave by `break` and `continue` compiles in memory
  that does not grow with the number of exits** (AGORA-1781). An interpreter's
  loop over an instruction of 80 variants took 3.1 GB and 6.5 s, and one of 160
  ran out of memory; they take 13 MB and 0.08 s, 14 MB and 0.2 s. Each exit
  carried on every record of where a loan ended that the round had made, those
  the last round's exits carried among them.
