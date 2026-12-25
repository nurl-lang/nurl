### Fixed

- **A value nothing takes is released where it stands** (AGORA-1837). A call that copied a part of its temporary, a literal, a field read out of a call and a `mem_dup`, each a statement by itself, leaked, and so did the operand of `( mem_dup ( mk ) )`, what `? c ( pick d ( mk ) a ) b` copied, and the fresh value of `^ . ( f x ) s` where f answers per run. A literal by itself takes over what it is given by name, as a bound one does.
- The payload of an option that a call lent on some runs, stored in a literal or a field, and a local that a call lent back, returned in an option literal, leaked on the runs the call had made a new value (AGORA-1837).
- A `sink` parameter assigned to a name, `= v a`, leaked when a panic followed (AGORA-1837).
- `^ ( id ( pick c a ) )`, a call that hands back what another call made on some runs, told its caller that it lends on every run: the value leaked. It answers per run (AGORA-1837).
