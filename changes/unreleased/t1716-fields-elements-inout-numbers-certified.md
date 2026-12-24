### Added

- **`nurl-cert` covers more ordinary code** (AGORA-1674, AGORA-1677, AGORA-1716): a number taken `inout` (`@ step inout i k → v { = k + k 1 }`), a push into a `Vec` that a struct's field holds and a number field handed back (`( vec_push [i] . s items x )`, `^ . s n`), and an element read out of such a `Vec` (`( vec_at [String] . t names k )`). A program with an `inout` number was refused; the other functions were assumed. 385 more functions of the repository's examples and packages are translated instead of assumed.
