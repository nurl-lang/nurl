### Fixed

- **A closure returned through a call no longer reads freed memory** (AGORA-1680). `^ ( id \ → i { ^ ( string_len s ) } )`, where `s` is a local and `id` hands its argument back, was accepted: the closure held only a handle of `s`, which the function released on its way out. Such a literal now owns what it captured, as one written directly in the `^` does. A closure bound to a name first (`: ( @ i ) g \ …` then `^ ( id g )`) is rejected, as `^ g` is. Migration: write the closure where it is returned.
