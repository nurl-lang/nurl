# Unreleased changes

One file per change, named after its agora task or pull request
(`t205-try-nc-lend.md`, `pr1353.md`). Pull requests do not edit
`CHANGELOG.md`; the release folds these fragments into it, so parallel
pull requests never conflict over the `[Unreleased]` section.

A fragment starts with a [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
section heading, followed by the entry exactly as it will read in
`CHANGELOG.md`:

```markdown
### Fixed

- **A try hands the caller only an error it owns** (AGORA-205). …
```

Sections: Added, Changed, Deprecated, Removed, Performance, Fixed,
Security, Known issues. One fragment may hold several entries and several
sections.

- `tools/changelog.py check`: every fragment is well formed (CI runs it).
- `tools/changelog.py preview`: CHANGELOG.md with the fragments shown under
  `[Unreleased]` (the playground image serves this).
- `tools/changelog.py fold X.Y.Z`: the release step
  ([`RELEASING.md`](../../RELEASING.md), step 1); `--into` adds the
  fragments to an existing release section.
