### Performance

- **`nurl_print` of a literal costs no `strlen`, in every program** (AGORA-1225). Each module now defines `nurl_print` as an inline null test and `strlen` in front of a new runtime entry point, `nurl_print_n(text, length)`, as it already did for `nurl_free`. A literal's length is folded where it is printed. nurlc prints an IR line as about eight literal fragments: 2.7 M `strlen` calls on one compile of `bench/http_server.nu`. That compile now runs −0.55 % instructions (self-compile −0.05 %). Output and behaviour are unchanged, including a null text printing nothing; only the module header gains the definition.
- **nurlc's `__strip_spaces` copies its argument once**, where it rebuilt the result with a concatenation and a slice per byte kept.
