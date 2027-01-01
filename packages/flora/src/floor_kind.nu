// flora/floor_kind.nu — what a plant of the ground is told by: how it is built, how large it
// is, its colours and flowers, and where it stands.

$ `stdlib/core/string.nu`
$ `deps/vmath/src/vmath.nu`

// How it is built. Shrub: stems that fork with leaves on them. Scale: a shrub with needles
// or scales. Trail: threads on the ground with leaves in pairs. Trefoil: three leaflets on a
// stalk. Broad: some whole leaves from the ground. Tuft: blades of grass from one foot.
// Reedy: a straw with long leaves on it. Frond: a fern. Whorled: a horsetail. Leaved: an
// upright stem with leaves all along it. Rosette: leaves around the foot. Feathery: the
// same two, each leaf cut into leaflets. Bushy: a shrub as high as a man, more or less.
// Pad: a leaf that floats. Cushion: a low mat of small upright shoots.
// Coral: a round cushion of fine stems that fork again and again, as reindeer lichens are.
// Twin: a runner with round leaves in pairs and, on a forked stalk, two bells. Polypody: single leathery leaves, cut to
// the midrib into broad fingers, out of a creeping stem. Feather: moss in small flat fronds, one over the other.
// Star: moss of upright shoots with their leaves spread like a star's rays. Cup: a lichen of small goblets.
: | Build { Shrub Scale Trail Trefoil Broad Tuft Reedy Frond Whorled Leaved Rosette Feathery Bushy Pad Cushion Coral Twin Polypody Feather Star Cup }

// How flowers stand: one on a stalk, along the stem's end, on stalks of one length, in a
// loose tuft, in a dense head, hanging like bells, or as a club.
: | Bloom { Lone Spike Umbel Panicle Knob Bells Club }

: FloorKind {
    String name  // in Finnish
    String latin
    Build build
    f high  // m
    f wide  // of a patch, m
    i stems  // …and how many stand in it; of a fern, its fronds
    f leaf  // the length of a leaf, a needle or a blade, m; of a fern, its frond's
    f slim  // how wide that is to its length
    V3 green
    V3 autumn
    V3 bloom  // of flowers or berries
    i blooms  // how many of them on a patch
    f rich0
    f rich1
    f wet0
    f wet1
    f shade  // 0: wants the open, 1: a closed wood
    f often  // how much of the ground it takes where it does well
    Bloom stand
    f petal  // how wide a flower is, m
    f north0  // from where to where in the land: 0 the south coast, 1 Lapland
    f north1
    f deep  // in how deep water it stands at most, m; 0: on land
}
