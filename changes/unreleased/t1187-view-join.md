### Added

- **nurl-cert translates a join of views** (AGORA-1187): raw text a `?` or `??` gives from arms that each give a literal or a binding that is a view, for example `( string_data s )` in one arm and a literal in the other. nurlc stores the address each arm gives and copies nothing, so the join is a view: of static text, or of what that arm's view views. nurl-cert (`__view_join`) and C.Elab (`viewJoinB`) translate it as a join of literals is translated: an empty static block until an arm stores its copy of a view. Before, it was "raw text assigned from another binding".

A join given a value is a view of what that value views (`assign vJ use …`: `__views_of` / `viewEdges`). So a join given a view of a temporary and read after the temporary's drop is not translated.
