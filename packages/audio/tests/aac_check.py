#!/usr/bin/env python3
"""The AAC encoder against ffmpeg's decoder.

  aac_check.py <audio binary> <work dir>

Makes signals, encodes them with `audio aac`, walks the ADTS headers, decodes
with ffmpeg and compares what comes back. Prints a line for each check that
begins with `ok` or `FAIL`; the exit code says whether all are ok.
"""
import subprocess, sys, wave
import numpy as np

AUDIO, WORK = sys.argv[1:3]
RATES = {48000: 3, 44100: 4, 32000: 5}
bad = 0


def say(fine, what):
    global bad
    bad += not fine
    print(("ok   " if fine else "FAIL ") + what)


def save(name, x, rate):
    x = x[:, None] if x.ndim == 1 else x
    with wave.open(f"{WORK}/{name}.wav", "wb") as w:
        w.setnchannels(x.shape[1])
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes((np.clip(x, -1, 1) * 32767).round().astype("<i2").tobytes())
    return x


def units(path, rate, channels):
    """The access units' sizes, from headers that have to tile the file."""
    d = open(path, "rb").read()
    at, out = 0, []
    while at < len(d):
        h = d[at:at + 7]
        assert len(h) == 7 and h[0] == 255 and h[1] == 0xF1, f"no header at {at}"
        assert (h[2] >> 6, h[2] >> 2 & 15) == (1, RATES[rate]), "not AAC-LC at this rate"
        assert (h[2] & 1) << 2 | h[3] >> 6 == channels, "wrong channels"
        size = (h[3] & 3) << 11 | h[4] << 3 | h[5] >> 5
        assert size > 7 and at + size <= len(d), "a unit runs past the end"
        assert size - 7 <= 768 * channels, "a unit has more than 6144 bits a channel"
        out.append(size - 7)
        at += size
    return out


def trip(name, x, rate, kbps):
    """Encode and decode; the sizes, and what came back, the delay cut off."""
    x = save(name, x, rate)
    n, ch = x.shape
    aac = f"{WORK}/{name}.aac"
    subprocess.run([AUDIO, "aac", f"{WORK}/{name}.wav", aac, "--bitrate", str(kbps)], check=True, stdout=subprocess.DEVNULL)
    sizes = units(aac, rate, ch)
    assert len(sizes) == (n + 1024 + 1023) // 1024, f"{len(sizes)} units for {n} samples"
    r = subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i", aac, "-f", "f32le", "-"], capture_output=True)
    assert r.returncode == 0 and not r.stderr, r.stderr.decode()[:300]
    y = np.frombuffer(r.stdout, "<f4").reshape(-1, ch).astype(float)
    assert np.isfinite(y).all()
    return sizes, y[1024:1024 + n], (x * 32767).round() / 32768, y


def snr(a, b):
    return 10 * np.log10((a ** 2).sum() / max(((a - b) ** 2).sum(), 1e-20))


def judged(what, f):
    try:
        said = f()
        say(True, f"{what}: {said}")
    except AssertionError as e:
        say(False, f"{what}: {e}")


def all_rates():
    rng = np.random.RandomState(1)
    count = 0
    for rate in RATES:
        for ch, many in ((1, (32, 64, 96, 128, 160)), (2, (64, 96, 128, 192, 256, 320))):
            for kbps in many:
                n = 3 * rate + rng.randint(0, 2000)
                sizes, y, x, _ = trip("rates", 0.2 * rng.randn(n, ch), rate, kbps)
                got = sum(sizes) * 8 * rate / 1024 / len(sizes) / 1000
                assert abs(got / kbps - 1) < 0.04, f"{got:.1f} kbit/s asked for {kbps} at {rate} x {ch}"
                count += 1
    return f"{count} streams of noise, each within 4 % of its bitrate"


def tones():
    t = np.arange(2 * 48000) / 48000
    worst = 999
    for hz in (100, 440, 997, 3000, 8000, 13000):
        a = 0.5 * np.sin(2 * np.pi * hz * t)
        for x, kbps in ((a, 96), (np.stack([a, 0.3 * np.sin(2 * np.pi * hz * 0.71 * t)], 1), 192)):
            _, y, x, _ = trip("tone", x, 48000, kbps)
            worst = min(worst, snr(x[4096:-4096], y[4096:-4096]))
    assert worst > 40, f"{worst:.1f} dB"
    return f"SNR {worst:.1f} dB at least, 100 Hz to 13 kHz"


def in_step():
    rng = np.random.RandomState(2)
    for rate in RATES:
        x = np.cumsum(rng.randn(rate))
        x -= np.convolve(x, np.ones(400) / 400, "same")
        _, _, x, y = trip("step", x / abs(x).max() * 0.8, rate, 96)
        a, b = x[:, 0], y[:, 0]
        n = 1 << 18
        at = int(np.argmax(np.fft.irfft(np.fft.rfft(b, n) * np.conj(np.fft.rfft(a, n)), n)))
        assert at == 1024, f"comes {at} samples late at {rate} Hz"
    return "1024 samples late, to the sample, at every rate"


def clicks():
    """Short bursts out of silence, at every place in a block."""
    rng = np.random.RandomState(3)
    n = 48000 * 4
    x = np.zeros(n)
    on = [6000 + k * 6000 + k * 97 for k in range(30)]
    for p in on:
        x[p:p + 1500] += rng.randn(1500) * np.exp(-np.arange(1500) / 200) * 0.3
    x = np.clip(x, -0.9, 0.9)
    _, y, x, _ = trip("clicks", np.stack([x, 0.6 * x], 1), 48000, 128)
    far = max(10 * np.log10((y[p - 4000:p - 300] ** 2).sum() / (x[p:p + 1500] ** 2).sum() + 1e-12) for p in on)
    near = max(10 * np.log10((y[p - 300:p - 1] ** 2).sum() / (x[p:p + 1500] ** 2).sum() + 1e-12) for p in on)
    assert far < -50, f"{far:.0f} dB more than 6 ms before a burst"
    assert near < -15, f"{near:.0f} dB just before a burst"
    assert abs(y).max() < 1.1 * abs(x).max() + 0.05, "louder than what went in"
    return f"echo ahead of a burst {near:.0f} dB in the last 6 ms, {far:.0f} dB before that"


def switches():
    """A tone under clicks: blocks change length, the tone goes on."""
    t = np.arange(3 * 48000) / 48000
    x = 0.3 * np.sin(2 * np.pi * 500 * t)
    for p in range(5000, len(t) - 5000, 9973):
        x[p:p + 32] += 0.6 * np.sin(np.arange(32) * np.pi / 8)
    _, y, x, _ = trip("switches", x, 48000, 128)
    e = (x - y)[:, 0]
    # away from the clicks the error is as small as it is without them
    far = np.ones(len(e), bool)
    for p in range(5000, len(t) - 5000, 9973):
        far[p - 2500:p + 2500] = False
    far[:3000] = far[-3000:] = False
    worst = abs(e[far]).max()
    assert worst < 0.004, f"an error of {worst:.4f} between the clicks"
    jump = abs(e).max()
    assert jump < 0.35, f"an error of {jump:.2f} at a click"
    return f"the tone between them is off by {worst:.4f} at most"


def extremes():
    t = np.arange(48000) / 48000
    square = np.sign(np.sin(2 * np.pi * 441 * t) + 1e-9)
    _, y, x, _ = trip("square", np.stack([square, -square], 1), 48000, 192)
    assert snr(x, y) > 15, f"full-scale square {snr(x, y):.1f} dB"
    sizes, y, _, _ = trip("silence", np.zeros((48000, 2)), 48000, 128)
    assert abs(y).max() == 0 and max(sizes) < 20, "silence is not silent"
    for n in (1, 1023, 1024, 1025, 2048, 5000):
        trip("short", 0.5 * np.sin(np.arange(n) * 0.1), 44100, 96)
    rng = np.random.RandomState(5)
    loud = np.where(rng.rand(48000, 2) < 0.5, -1.0, 1.0)
    trip("loud", loud, 48000, 256)
    trip("loud", loud[:, :1], 32000, 160)
    return "full-scale square and noise, silence, and 1 to 5000 samples"


def alike():
    """Two channels that are one cost hardly more than one."""
    rng = np.random.RandomState(6)
    x = np.convolve(rng.randn(96000), np.ones(8) / 8, "same") * 0.3
    _, y, a, _ = trip("alike", np.stack([x, x], 1), 48000, 128)
    _, z, c, _ = trip("alike", np.stack([x, np.roll(x, 30000)], 1), 48000, 128)
    one, two = snr(a, y), snr(c, z)
    assert abs(y[:, 0] - y[:, 1]).max() < 1e-6, "the channels drift apart"
    assert one > two + 4, f"{one:.1f} dB, two unlike ones {two:.1f}"
    return f"{one:.1f} dB, two unlike ones {two:.1f} at the same bitrate"


judged("rates, channels, bitrates", all_rates)
judged("tones", tones)
judged("in step", in_step)
judged("bursts", clicks)
judged("blocks changing length", switches)
judged("extremes", extremes)
judged("channels alike", alike)
sys.exit(bad > 0)
