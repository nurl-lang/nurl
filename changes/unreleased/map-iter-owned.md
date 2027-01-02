### Security

- **`map_iter` over a map whose keys or values own memory hands out copies** (AGORA-2270), as its description says and as `map_keys` and `map_values` do. It handed out the map's own: each key and value was released twice, by the pair and by the map, in an ordinary program with a `HashMap` of `String` keys. In v0.107.1 to v0.109.2 at least. Nothing changes for keys and values that own nothing.
