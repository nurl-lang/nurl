### Performance

- An instrument that a callback answers (`metric_observe_gauge` and its like) is read in time in proportion to its series (AGORA-2065): 2,000 of them, twice, 362 → 40 million instructions. Each was looked for among all others, three times over.
