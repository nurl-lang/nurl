#!/usr/bin/env python3
"""The inputs of the library rows, made from fixed seeds: same bytes on every run.

    python3 bench/additional/gen_corpora.py DIR

They have the shape of files that library benchmarks like to use (canada, citm_catalog, gsoc, a log, a
4K photo), not their bytes: those are other projects' files. Needs Pillow, numpy and zstandard.
"""
import json, random, sys, zlib
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]


def geo(r):
    """canada.json: rings of coordinate pairs with 15 to 17 digits."""
    rings = []
    for _ in range(480):
        x, y = -141 + r.random() * 88, 41 + r.random() * 42
        ring = []
        for _ in range(116):
            x += (r.random() - 0.5) * 0.02
            y += (r.random() - 0.5) * 0.02
            ring.append([x, y])
        rings.append(ring)
    return {"type": "FeatureCollection", "features": [{"type": "Feature", "properties": {"name": "Canada"},
            "geometry": {"type": "Polygon", "coordinates": rings}}]}


def catalog(r):
    """citm_catalog.json: small integers, nulls and short keys, indented."""
    perf = []
    for i in range(3000):
        perf.append({"eventId": 138586341 + i, "id": 339887544 + i, "logo": None, "name": None,
                     "prices": [{"amount": r.randrange(1000, 99999), "audienceSubCategoryId": 337100890,
                                 "seatCategoryId": 338937295 + j} for j in range(3)],
                     "seatCategories": [{"areas": [{"areaId": 205705999 + a, "blockIds": []} for a in range(4)],
                                         "seatCategoryId": 338937295}],
                     "seatMapImage": None, "start": 1372701600000 + i * 1000, "venueCode": "PLEYEL_PLEYEL"})
    return {"areaNames": {str(205705993 + i): f"Arrière-scène {i}" for i in range(60)}, "performances": perf}


WORDS = ("the project student open source summer code library parser network kernel driver support add "
         "improve test runtime memory graph image audio video compiler language module interface user "
         "system data model server client protocol storage index query cache thread safe fast small").split()


def prose(r, n):
    return " ".join(r.choice(WORDS) for _ in range(n)).capitalize() + "."


def gsoc(r):
    """gsoc-2018.json: an object of records that are mostly long strings."""
    return {str(i): {"@context": "http://schema.org", "@type": "SoftwareSourceCode",
                     "name": prose(r, 6), "description": "\n".join(prose(r, 40) for _ in range(4)),
                     "sponsor": {"@type": "Organization", "name": prose(r, 3), "url": f"https://example.org/{i}"},
                     "author": {"@type": "Person", "name": prose(r, 2)}} for i in range(2500)}


def events(r):
    """The document of the filter row, about 15 MB."""
    lv = ["debug", "info", "info", "info", "warn", "error"]
    return [{"id": i, "level": r.choice(lv), "service": r.choice(WORDS), "ms": round(r.random() * 900, 3),
             "tags": [r.choice(WORDS), r.choice(WORDS)], "user": {"id": r.randrange(10 ** 6), "name": prose(r, 2)}}
            for i in range(100_000)]


def log(r, size):
    out, n, i = [], 0, 0
    lv = ["DEBUG", "INFO", "INFO", "INFO", "INFO", "INFO", "INFO", "WARN", "ERROR"]
    while n < size:
        i += 1
        ip = ".".join(str(r.randrange(1, 255)) for _ in range(4))
        s = f"2026-12-{1 + i % 28:02}T{i % 24:02}:{i % 60:02}:{i * 7 % 60:02}Z {r.choice(lv)} {r.choice(WORDS)}[{r.randrange(99999)}] {ip} "
        s += prose(r, 9) if r.random() < 0.8 else f"request took {r.randrange(1, 9000)}ms user={r.choice(WORDS)}{r.randrange(999)}@example.com"
        out.append(s)
        n += len(s) + 1
    return "\n".join(out) + "\n"


def photo():
    """A 4K picture with the statistics of a photo: smooth shapes, edges and sensor noise."""
    g = np.random.default_rng(7)
    h, w = 2160, 3840
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    im = np.stack([120 + 80 * np.sin(xx / 310 + c) * np.cos(yy / 270 - c) for c in range(3)], -1)
    for _ in range(220):
        cx, cy, rad = g.integers(0, w), g.integers(0, h), g.integers(20, 260)
        y0, y1, x0, x1 = max(cy - rad, 0), min(cy + rad, h), max(cx - rad, 0), min(cx + rad, w)
        m = (xx[y0:y1, x0:x1] - cx) ** 2 + (yy[y0:y1, x0:x1] - cy) ** 2 < rad * rad
        im[y0:y1, x0:x1][m] = im[y0:y1, x0:x1][m] * 0.4 + g.integers(0, 255, 3) * 0.6
    im += g.normal(0, 4, im.shape)
    return Image.fromarray(np.clip(im, 0, 255).astype(np.uint8), "RGB")


def main():
    d = Path(sys.argv[1])
    d.mkdir(parents=True, exist_ok=True)
    compact = dict(separators=(",", ":"), ensure_ascii=False)
    (d / "geo.json").write_text(json.dumps(geo(random.Random(1)), **compact))
    (d / "catalog.json").write_text(json.dumps(catalog(random.Random(2)), indent=4, ensure_ascii=False))
    (d / "gsoc.json").write_text(json.dumps(gsoc(random.Random(3)), **compact))
    (d / "events.json").write_text(json.dumps(events(random.Random(4)), **compact))
    text = log(random.Random(5), 50_000_000)
    (d / "app.log").write_text(text)
    (d / "log16.txt").write_text(text[:16_000_000])
    src = b"".join(p.read_bytes() for p in sorted((ROOT / "stdlib").rglob("*.nu")))
    (d / "source.txt").write_bytes(src)
    r = random.Random(6)
    (d / "floats_map.txt").write_text("\n".join(repr(-141 + r.random() * 88) for _ in range(111_126)) + "\n")
    (d / "floats_long.txt").write_text(
        "\n".join(f"{r.random():.{r.randrange(19, 40)}f}" for _ in range(500_000)) + "\n")
    r = random.Random(8)
    (d / "table.csv").write_text("id,name,city,qty,price,note\n" + "".join(
        f"{i},{r.choice(WORDS)},{r.choice(WORDS)},{r.randrange(1000)},{r.randrange(10 ** 5) / 100},"
        f"{chr(34) + prose(r, 4)[:-1] + ', x' + chr(34) if i % 10 == 0 else r.choice(WORDS)}\n" for i in range(600_000)))
    for f in ("source.txt", "log16.txt"):
        b = (d / f).read_bytes()
        (d / (f + ".deflate")).write_bytes(zlib.compress(b, 6)[2:-4])
    import zstandard
    for f in ("source.txt", "log16.txt"):
        (d / (f + ".zst")).write_bytes(zstandard.ZstdCompressor(level=3).compress((d / f).read_bytes()))
    im = photo()
    im.save(d / "photo.jpg", quality=85, subsampling=2)
    im.save(d / "photo_prog.jpg", quality=85, subsampling=2, progressive=True)
    im.save(d / "photo.png", compress_level=6)


main()
