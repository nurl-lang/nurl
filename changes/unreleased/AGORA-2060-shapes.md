### Performance

- **`nurlc --lint` takes the memory of a compile** (AGORA-2060): 247 MB for nurlc's own source, 2.2 GB before, and a fifth less time. The names of a file, its functions, its imports and a function's bindings were each kept as one text that was copied for every name.
- **Three shapes of one function no longer cost nurlc the cube of their length** (AGORA-1430, AGORA-2060): `= . p a v` in a closure, 600 of them 2.6 GB allocated and now 18 MB; early returns with views alive, 600 of each 1.1 GB resident and now 68 MB; early returns with closures that own a text, 652 and now 206 MB. What a way out writes is still the release of every owner there is.
- `nurlc -g` names a function that has no line of its own without measuring the whole module before it, and a generic whose type parameter is named `T` or `F` is instantiated in proportion to its length.
