### Security

- **nurl-cert checks claims only against `formal/`'s build of the tree it
  hashed** (AGORA-1069, items 3 and 4). A certificate names `formal/`'s
  tree by the hash of its sources, but Lean read the modules from
  `formal/.lake/`, which nothing compared with those sources. After a
  `git pull` that changed a checker definition, and no rebuild, `certify`
  checked the claims against the old definitions and stamped the new
  tree's hash, and `verify` agreed. Before each Lean run, `certify` and
  `verify` now run `lake build` of exactly the modules that run imports, in
  `formal/` (`$LAKE`, else the `lake` beside `lean`, else the one on
  `PATH`). That is a no-op (≈ 0.2 s) on a fresh build and builds the
  modules again after a change. A build lake cannot make fails closed:
  Lean does not run, and nothing is proved. **Needs** `lake` where `lean`
  is, which elan and every Lean toolchain provide.
- **A bundle's error text names no machine's path.** Lean's messages named
  the bundle's combined file by its absolute path (`/home/…/p.cert/.build/All.lean`),
  and that went into the claims' `reason`s. They now name it
  `.build/All.lean`, and a program that could not start is named by its
  file name. `verify`'s check that the bundle names no machine's paths
  now covers every `reason` too (a word that starts `/`, `\` or a drive).
  A bundle written before this whose reasons hold such a path no longer
  verifies: certify it again.
