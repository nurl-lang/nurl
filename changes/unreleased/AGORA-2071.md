### Fixed

- **A closure that gives away a changeable name of a `sink` parameter runs** (AGORA-2071). `: ~ H b a  ? c { = b o } {}  : ( @ i ) g \ → i { ^ ( eat b ) }  ( g )`, H a type that cannot be copied: on the runs where the `=` did not happen the program ended with "a closure that gave away a value it captured was run again", though it had run once. What a call only lent, `: ~ H b ( id a )  ? c { = b o } {}`, is refused in such a closure at compile time, as `( eat b )` outside one was: it ended the same way.
