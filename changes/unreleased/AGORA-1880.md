### Fixed

- **`( txt @ U { One p } )`, `txt` handing back a view of what is in the literal, no
  longer takes the parameter `p` over** (AGORA-1880): `p` can be read after it.
