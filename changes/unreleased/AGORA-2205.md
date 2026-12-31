### Performance

- The check that a text is ASCII, asked for each attribute of a span, a log
  record and a measurement, is inlined in a program built in parts, too: a log
  record takes 5 % fewer instructions there, a recorded span 1.5 % (AGORA-2205).
