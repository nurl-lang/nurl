### Performance

- **net/relay.nu costs less to compile** (AGORA-1763). The limits of AGORA-1421 made a program that uses the cluster library 9 % dearer: packages/swarm 4.39 to 4.80 billion instructions. It is 4.51 now. The clients and the groups are in one kind of table, whose rooms have numbers, in place of three hash maps; a connection keeps the numbers of its groups and its place in each, so leaving one is a step however many are in it. The limits are what they were.
