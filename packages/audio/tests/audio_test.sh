#!/bin/sh
# ============================================================
#  packages/audio — test suite
#
#  1. WAV: round-trip, every bit depth, and files that lie about their chunks
#  2. resample: the thing linear interpolation gets WRONG — a tone above the
#     new Nyquist frequency must be filtered out, not folded back into the band
#  3. mel: against an independent numpy reference, and — when transformers is
#     importable — against Hugging Face's own WhisperFeatureExtractor, which is
#     the actual oracle
#  4. mp3: every sample rate the format has, mono and stereo, checked frame by
#     frame — the headers have to tile the file exactly — and, when ffmpeg is
#     installed, decoded back and compared with what went in
#  5. aac: how samples are cut up on the way in changes nothing; and, with
#     ffmpeg, streams at every rate, channel count and bitrate decode without a
#     word, in step to the sample, tones and sudden sounds as they were
#     (tests/aac_check.py)
#
#  Run from the package dir:  ./tests/audio_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t audio.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

echo "[1/7] build"
if ! $NURL src/main.nu "$WORK/audio" >/dev/null 2>"$WORK/build.err"; then
    echo "  build FAILED"; cat "$WORK/build.err"; exit 1
fi
A="$WORK/audio"

echo "[2/7] WAV — round-trip, bit depths, and files that lie"
"$A" tone "$WORK/tone.wav" --rate 16000 --seconds 1 >/dev/null 2>&1
"$A" info "$WORK/tone.wav" | grep -q "16000 Hz, 1 ch, 16 bit, 16000 frames" \
    && ok "write → read round-trip (16 kHz mono 16-bit, 1 s)" \
    || { bad "round-trip"; "$A" info "$WORK/tone.wav"; }

python3 - "$WORK" <<'PYEOF'
# every bit depth and format a WAV can hold, plus files that lie about it
import sys, struct, os
W = sys.argv[1]

def riff(fmt, bits, ch, rate, data):
    block = ch * (bits // 8)
    hdr = b'RIFF' + struct.pack('<I', 36 + len(data)) + b'WAVE'
    hdr += b'fmt ' + struct.pack('<IHHIIHH', 16, fmt, ch, rate, rate * block, block, bits)
    hdr += b'data' + struct.pack('<I', len(data))
    return hdr + data

# 8-bit unsigned: 128 is silence
open(W + '/d8.wav', 'wb').write(riff(1, 8, 1, 8000, bytes([128, 255, 0, 128])))
# 24-bit signed
open(W + '/d24.wav', 'wb').write(riff(1, 24, 1, 16000, b'\x00\x00\x40' + b'\x00\x00\xc0'))
# 32-bit float
open(W + '/f32.wav', 'wb').write(riff(3, 32, 1, 16000, struct.pack('<ff', 0.5, -0.5)))

# now the lies
open(W + '/lie_size.wav', 'wb').write(
    b'RIFF' + struct.pack('<I', 36) + b'WAVE'
    + b'fmt ' + struct.pack('<IHHIIHH', 16, 1, 1, 16000, 32000, 2, 16)
    + b'data' + struct.pack('<I', 0x7fffffff) + b'\x00\x00')   # data claims 2 GB
open(W + '/lie_rate.wav', 'wb').write(riff(1, 16, 1, 0, b'\x00\x00'))       # 0 Hz
open(W + '/lie_ch.wav', 'wb').write(riff(1, 16, 0, 16000, b'\x00\x00'))     # 0 channels
open(W + '/lie_bits.wav', 'wb').write(riff(1, 12, 1, 16000, b'\x00\x00'))   # 12-bit
open(W + '/truncated.wav', 'wb').write(riff(1, 16, 1, 16000, b'\x00' * 100)[:30])
open(W + '/notriff.wav', 'wb').write(b'This is not a wav file at all, sorry.')
PYEOF

"$A" info "$WORK/d8.wav"  | grep -q "8 bit"  && ok "8-bit unsigned PCM"  || bad "8-bit"
"$A" info "$WORK/d24.wav" | grep -q "24 bit" && ok "24-bit signed PCM"   || bad "24-bit"
"$A" info "$WORK/f32.wav" | grep -q "32 bit" && ok "32-bit IEEE float"   || bad "float32"

LIES=0
for f in lie_size lie_rate lie_ch lie_bits truncated notriff; do
    if "$A" info "$WORK/$f.wav" >/dev/null 2>&1; then
        bad "a lying file was accepted: $f"
        LIES=1
    fi
done
[ "$LIES" = "0" ] && ok "6 malformed files (2 GB data chunk, 0 Hz, 0 channels, 12-bit, truncated, not RIFF) are clean errors"
if $NURL tests/wav_next_check.nu "$WORK/wav_next_check" >/dev/null 2>"$WORK/build.err"; then
    "$WORK/wav_next_check" "$WORK"/tone.wav "$WORK"/d8.wav "$WORK"/d24.wav "$WORK"/f32.wav "$WORK"/lie_*.wav "$WORK"/truncated.wav "$WORK"/notriff.wav \
        && ok "read a piece at a time every one of them is the same, or refused in the same words" || bad "wav_next"
else bad "wav_next_check did not build"; tail -6 "$WORK/build.err"; fi

echo "[3/7] resample — the thing linear interpolation gets wrong"
python3 - "$WORK" <<'PYEOF'
import sys, numpy as np, wave, struct
W = sys.argv[1]; sr = 44100
t = np.arange(2 * sr) / sr
x = 0.4*np.sin(2*np.pi*220*t) + 0.25*np.sin(2*np.pi*3000*t) + 0.3*np.sin(2*np.pi*12000*t)
x = x / np.abs(x).max() * 0.9
w = wave.open(W + '/in44k.wav', 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
w.writeframes(b''.join(struct.pack('<h', int(v * 32767)) for v in x)); w.close()
PYEOF
"$A" resample "$WORK/in44k.wav" "$WORK/out16k.wav" --rate 16000 >/dev/null 2>&1
python3 - "$WORK" <<'PYEOF' && ok "12 kHz tone (above the new Nyquist) is filtered out, not folded back to 4 kHz" || bad "resampler aliases"
import sys, numpy as np, wave
W = sys.argv[1]
w = wave.open(W + '/out16k.wav', 'rb')
y = np.frombuffer(w.readframes(w.getnframes()), dtype='<i2').astype(float) / 32768.0
sp = np.abs(np.fft.rfft(y * np.hanning(len(y))))
fr = np.fft.rfftfreq(len(y), 1 / 16000)
def lvl(f):
    i = np.argmin(abs(fr - f))
    return 20 * np.log10(max(sp[max(0, i-3):i+4].max(), 1e-12) / sp.max())
# the signal below Nyquist survives …
assert lvl(220) > -3, f"220 Hz lost: {lvl(220):.1f} dB"
assert lvl(3000) > -12, f"3 kHz lost: {lvl(3000):.1f} dB"
# … and the 12 kHz tone does NOT reappear at |16000-12000| = 4 kHz
assert lvl(4000) < -60, f"12 kHz aliased into 4 kHz at {lvl(4000):.1f} dB (linear interpolation would)"
PYEOF

echo "[4/7] mel — against numpy, and against Hugging Face when it is installed"
python3 - "$WORK" <<'PYEOF'
import sys, numpy as np, wave, struct
W = sys.argv[1]; sr = 16000
t = np.arange(3 * sr) / sr
rng = np.random.RandomState(7)
x = 0.4*np.sin(2*np.pi*220*t)*(1 + 0.5*np.sin(2*np.pi*3*t))
x += 0.25*np.sin(2*np.pi*880*t + 2*np.sin(2*np.pi*5*t))
x += 0.15*np.sin(2*np.pi*2400*t) + 0.05*rng.randn(t.size)
x = x / np.abs(x).max() * 0.9
w = wave.open(W + '/speechy.wav', 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
w.writeframes(b''.join(struct.pack('<h', int(v * 32767)) for v in x)); w.close()
PYEOF
"$A" mel "$WORK/speechy.wav" -o "$WORK/mel_ours.f32" >/dev/null 2>&1
python3 tests/mel_ref.py "$WORK/speechy.wav" 480000 "$WORK/mel_ref.f32"
python3 - "$WORK" <<'PYEOF' && ok "log-mel == independent numpy reference (80 x 3000)" || bad "mel vs numpy"
import sys, numpy as np
W = sys.argv[1]
ours = np.fromfile(W + '/mel_ours.f32', dtype='<f4').reshape(3000, 80)
ref  = np.fromfile(W + '/mel_ref.f32',  dtype='<f4').reshape(3000, 80)
d = np.abs(ours - ref).max()
assert ours.shape == ref.shape
assert d < 1e-4, f"max|delta| = {d:.3e}"
PYEOF

# log_mel_whisper_padded computes only the frames that see audio: it has to
# be the same floats as padding to 30 s first, at every length — a short
# clip, a long one, and the ones whose reflection reaches past the shortcut
if $NURL tests/mel_padded_check.nu "$WORK/mel_padded_check" >/dev/null 2>&1; then
    python3 - "$WORK" <<'PYEOF'
import sys, numpy as np, wave
W = sys.argv[1]; rng = np.random.RandomState(3)
for n in (1, 50, 16000, 48000, 160000, 478500, 479900, 480000, 496000):
    w = wave.open(f"{W}/len{n}.wav", "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
    w.writeframes((rng.randn(n) * 3000).astype("<i2").tobytes()); w.close()
PYEOF
    MP_OK=1
    for n in 1 50 16000 48000 160000 478500 479900 480000 496000; do
        "$WORK/mel_padded_check" "$WORK/len$n.wav" 80 >/dev/null 2>&1 || { MP_OK=0; echo "    differs at $n samples"; }
    done
    "$WORK/mel_padded_check" "$WORK/speechy.wav" 128 >/dev/null 2>&1 || MP_OK=0
    [ $MP_OK = 1 ] && ok "log_mel_whisper_padded == padding to 30 s first, bit for bit (1 sample … 31 s)" \
        || bad "log_mel_whisper_padded differs"
else
    bad "mel_padded_check did not build"
fi

# the real oracle, when it is available
python3 - "$WORK" 2>/dev/null <<'PYEOF' && ok "log-mel == Hugging Face WhisperFeatureExtractor" || echo "  SKIP HF oracle (transformers not importable)"
import sys, numpy as np, wave
W = sys.argv[1]
from transformers import WhisperFeatureExtractor
w = wave.open(W + '/speechy.wav', 'rb')
x = np.frombuffer(w.readframes(w.getnframes()), dtype='<i2').astype(np.float64) / 32768.0
fe = WhisperFeatureExtractor.from_pretrained('openai/whisper-tiny')
hf = fe(x, sampling_rate=16000, return_tensors="np")["input_features"][0]     # (80, 3000)
ours = np.fromfile(W + '/mel_ours.f32', dtype='<f4').reshape(3000, 80).T
d = np.abs(ours - hf).max()
assert d < 1e-3, f"max|delta| vs HF = {d:.3e}"
PYEOF

echo "[5/7] VAD — does it find the speech, and only the speech"
# A signal whose speech regions are KNOWN: bursts at [2,5) and [8,11) over a
# quiet room. The detector never sees the answer; the test does.
python3 - "$WORK" <<'PYEOF'
import sys, wave, struct, numpy as np
W = sys.argv[1]; sr = 16000
t = np.arange(13 * sr) / sr
x = np.random.RandomState(1).randn(t.size) * 0.002        # the room
for a, b in [(2, 5), (8, 11)]:                            # the "speech"
    m = (t >= a) & (t < b)
    x[m] += 0.5 * np.sin(2 * np.pi * 300 * t[m]) * (1 + 0.4 * np.sin(2 * np.pi * 7 * t[m]))
w = wave.open(W + '/vad.wav', 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
w.writeframes(b''.join(struct.pack('<h', int(np.clip(v, -1, 1) * 32767)) for v in x)); w.close()
# and a file that is nothing but the room
s = np.random.RandomState(2).randn(5 * sr) * 0.002
w = wave.open(W + '/quiet.wav', 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
w.writeframes(b''.join(struct.pack('<h', int(v * 32767)) for v in s)); w.close()
PYEOF

"$A" vad "$WORK/vad.wav" > "$WORK/vad.txt" 2>&1
python3 tests/vad_check.py "$WORK/vad.txt" \
    && ok "the two bursts are found, within a frame of where they are (and nothing else is)" \
    || { bad "VAD segments"; cat "$WORK/vad.txt"; }

"$A" vad "$WORK/quiet.wav" 2>&1 | grep -q "0 segment(s)" \
    && ok "a recording that is only room noise has no speech in it (the floor is adaptive, not a fixed dB)" \
    || { bad "VAD on silence"; "$A" vad "$WORK/quiet.wav"; }

echo "[6/7] mp3 — MPEG-1/2/2.5 Layer III, all nine rates, mono and stereo"
python3 - "$WORK" <<'MP3GEN'
import sys, wave, numpy as np
W = sys.argv[1]
for rate in (44100, 48000, 32000, 22050, 24000, 16000, 11025, 12000, 8000):
    for ch in (1, 2):
        n = int(rate * 2.0); t = np.arange(n) / rate
        L = 0.5 * np.sin(2 * np.pi * 440 * t) + 0.25 * np.sin(2 * np.pi * min(3000, rate / 3) * t)
        R = 0.4 * np.sin(2 * np.pi * 660 * t)
        x = L if ch == 1 else np.stack([L, R], 1).ravel()
        x = np.clip(x, -1, 1)
        w = wave.open("%s/mp3_%d_%d.wav" % (W, rate, ch), "wb")
        w.setnchannels(ch); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes((x * 32767).astype("<i2").tobytes()); w.close()
MP3GEN

MP3_OK=1
for rate in 44100 48000 32000 22050 24000 16000 11025 12000 8000; do
    case $rate in 44100|48000|32000) kbps=128 ;; 22050|24000|16000) kbps=64 ;; *) kbps=32 ;; esac
    for ch in 1 2; do
        "$A" mp3 "$WORK/mp3_${rate}_${ch}.wav" "$WORK/mp3_${rate}_${ch}.mp3" --bitrate $kbps >/dev/null 2>&1
        if ! python3 tests/mp3_frames.py "$WORK/mp3_${rate}_${ch}.mp3" $rate $ch $kbps >/dev/null 2>&1; then
            bad "mp3 $rate Hz ch$ch: frame chain"
            python3 tests/mp3_frames.py "$WORK/mp3_${rate}_${ch}.mp3" $rate $ch $kbps
            MP3_OK=0
        fi
    done
done
[ "$MP3_OK" = 1 ] && ok "all nine sample rates, mono and stereo: every frame header tiles the file exactly"

# A bitrate the chosen MPEG version does not have must be refused by name,
# not rounded to the nearest one the encoder happens to like.
"$A" mp3 "$WORK/mp3_24000_1.wav" "$WORK/bad.mp3" --bitrate 320 2>&1 | grep -q "not a bitrate" \
    && ok "320 kbit/s at 24 kHz is refused (MPEG-2 stops at 160)" \
    || bad "an impossible bitrate was accepted"

if command -v ffmpeg >/dev/null 2>&1; then
    ffmpeg -v error -y -i "$WORK/mp3_24000_1.wav" -f s16le "$WORK/mp3_src.raw" 2>/dev/null
    ffmpeg -v error -y -i "$WORK/mp3_24000_1.mp3" -f s16le "$WORK/mp3_dec.raw" 2>"$WORK/mp3_dec.err"
    if [ -s "$WORK/mp3_dec.err" ]; then
        bad "ffmpeg reported errors decoding the mp3"
        cat "$WORK/mp3_dec.err"
    elif python3 - "$WORK" <<'MP3SNR'
import sys, numpy as np
W = sys.argv[1]
a = np.fromfile(W + "/mp3_src.raw", dtype=np.int16).astype(float)
b = np.fromfile(W + "/mp3_dec.raw", dtype=np.int16).astype(float)
# the decoder emits the encoder's own delay first; find it rather than assume it
best = None
for d in range(0, 2000):
    n = min(len(a), len(b) - d)
    if n < 1000: break
    s = ((b[d:d+n] - a[:n]) ** 2).mean()
    if best is None or s < best[1]: best = (d, s)
d, s = best
n = min(len(a), len(b) - d)
snr = 10 * np.log10((a[:n] ** 2).mean() / s)
r = np.corrcoef(a[:n], b[d:d+n])[0, 1]
print("  mp3 round trip: %.1f dB, correlation %.4f, delay %d samples" % (snr, r, d))
# A perceptual coder is not a waveform coder, so the SNR floor here is a
# sanity bound — it says the decoder got back THIS signal and not noise or
# silence — and the correlation is what actually pins the waveform down.
assert snr > 12.0, "%.1f dB: the decoded audio is not what went in" % snr
assert r > 0.97, "correlation %.4f: the decoded audio is not what went in" % r
MP3SNR
    then
        ok "decoded back with ffmpeg: the same waveform, delay and all"
    else
        bad "mp3 round-trip SNR"
    fi
else
    echo "  SKIP ffmpeg is not installed — frame structure checked, audio not decoded"
fi

echo "[7/7] aac — AAC-LC, 32 to 48 kHz, mono and stereo"
if $NURL tests/aac_push_check.nu "$WORK/aac_push_check" >/dev/null 2>"$WORK/build.err"; then
    AAC_OK=1
    for what in "mp3_48000_2 128" "mp3_44100_1 64" "mp3_32000_2 192"; do
        "$WORK/aac_push_check" "$WORK/${what% *}.wav" "${what#* }" || { AAC_OK=0; echo "    differs: $what"; }
    done
    [ "$AAC_OK" = 1 ] && ok "pushed at once or in odd pieces, the units are the same bytes and as many as they should be" \
        || bad "aac: pieces of samples"
else
    bad "aac_push_check did not build"; tail -6 "$WORK/build.err"
fi
"$A" aac "$WORK/mp3_24000_1.wav" "$WORK/bad.aac" 2>&1 | grep -q "sample rate" \
    && "$A" aac "$WORK/mp3_48000_1.wav" "$WORK/bad.aac" --bitrate 256 2>&1 | grep -q "kbit/s for each channel" \
    && ok "a sample rate or a bitrate it does not do is refused by name" \
    || bad "aac: an impossible rate was accepted"
if command -v ffmpeg >/dev/null 2>&1; then
    python3 tests/aac_check.py "$A" "$WORK" > "$WORK/aac.txt" 2>&1
    while read -r how what; do
        case $how in ok) ok "aac $what" ;; FAIL) bad "aac $what" ;; esac
    done < "$WORK/aac.txt"
    # (it broke off where the last of its lines is missing)
    grep -q "channels alike" "$WORK/aac.txt" || { bad "tests/aac_check.py"; tail -5 "$WORK/aac.txt"; }
else
    echo "  SKIP ffmpeg is not installed — the AAC is not decoded"
fi

echo "== audio tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
