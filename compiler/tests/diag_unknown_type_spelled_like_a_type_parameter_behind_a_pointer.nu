// The same behind a prefix (CodeRabbit on github#3086): `( Wrap *Q )` reads
// its argument through the full type parser, and the parameter-shaped `Q`
// inside it is judged as a bare one is (AGORA-1371). `( Wrap *i )` stays a
// type.
: Wrap [A] { A value }
: Fine { ( Wrap * i ) h }
: Zed { ( Wrap * Q ) f }

@ main → i { ^ 0 }
