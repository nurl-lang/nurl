### Fixed

- **`nurl-cert` assumes nothing of a function that its summary contradicts** (AGORA-1678): a closure it hands back that will change its argument, a view it stores beside the value viewed, a buffer that moves through another name. Such a function was assumed as if it did none of these, so a certificate could not have caught a use after the change, had the compiler missed it. `nurlc --emit-core` prints `retclomut`, the parameters that a run of the returned closure may change.
