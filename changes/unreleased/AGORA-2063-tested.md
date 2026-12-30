### Changed

- **The merge queue does not test again what a pull request's own run tested** (AGORA-2063): where `main` has not moved since, `tools/ci_tested.py` finds that run by the two trees, and the group runs the queue's own jobs alone.
