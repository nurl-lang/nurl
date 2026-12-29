### Changed

- **Compiling a function with many names of one value, or many closures, takes time in
  proportion** (AGORA-1965, AGORA-1967). A chain `: String b a  : String c b …` of 2 000
  names took 10.7 s and takes 0.5; a function that sets up 1 000 closures over values of
  its own, as one that registers a server's routes does, takes 42 % of the instructions it
  took, and twice as many closures twice as much; 4 000 traits that each require another,
  40 %. The code that is made is the same.
