### Fixed

- An error in the body of a function whose header names a type by its import's alias (`lib::Vec`) is said as it is (AGORA-2157). The `::` was taken for another language's `name: type`, and the message proposed the header that was there.
