### Fixed

- **A result made around a second name of a parameter no longer leaks a copy of it** (AGORA-2023). A closure that hands back a struct, an option or a result around such a name, `\ String p → ?String { : String y p ^ @ ?String { T y } }`, copied the value twice and released one copy nowhere. A function that does it around what a call lends, of its parameter on some runs and of its own local on others, `: String y ( pick c p l ) ^ @ D { y 3 }`, told its caller that the result was borrowed though it was the caller's own, so no one released it.
