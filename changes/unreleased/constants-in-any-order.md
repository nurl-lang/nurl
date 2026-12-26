### Added

- **A constant may be used above its declaration**, as a function may: in a function's body, in another constant's expression, and in a module that the declaring one imports back. Two modules that import each other can each read the other's constants. A constant that needs its own value is an error.
