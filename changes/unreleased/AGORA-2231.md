### Fixed

- **A struct handed back with a named option of a view beside the text it views is no longer copied** (AGORA-2231). `: ?s o @ ?s { T ( string_data t ) }  ^ @ Q { o t }` took the option, which owns nothing, for something lent and copied the whole struct for the caller. The text moved into the struct leaked on every call, and the option in the copy went on viewing the leaked text rather than its own. The struct is now handed over as it is, with no copy.
