"""Makes the extra lobby music tracks (audio/song_*.wav) with a small synthesizer.

Run from the project folder:  python tools/compose_songs.py
Needs numpy. Every song is made from code (drums, bass, chords, melody), so there are no
outside samples or copyrighted music. Same format as the other tracks: 16-bit stereo, 22050 Hz.
Each song is written so its end leads back into its start (the game loops it).
"""
import wave
import numpy as np

SR = 22050
RNG = np.random.default_rng(2026)

NOTE = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6,
        "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}
CHORD = {"": [0, 4, 7], "m": [0, 3, 7], "7": [0, 4, 7, 10], "m7": [0, 3, 7, 10], "maj7": [0, 4, 7, 11],
         "sus2": [0, 2, 7], "add9": [0, 4, 7, 14]}


def midi(name, octave):
    return 12 * (octave + 1) + NOTE[name]


def freq(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


def parse(chord):
    root = chord[:2] if len(chord) > 1 and chord[1] in "#b" else chord[:1]
    return NOTE[root], CHORD[chord[len(root):]]


# --- Sound building blocks ---

def env(n, attack=0.005, decay=0.2, sustain=0.0, release=0.05):
    t = np.arange(n) / SR
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    d = sustain + (1 - sustain) * np.exp(-np.maximum(t - attack, 0) / max(decay, 1e-4))
    out = a * d
    r = int(release * SR)
    if 0 < r < n:
        out[-r:] *= np.linspace(1, 0, r)
    return out


def lowpass(x, cutoff):
    # One-pole low-pass, run twice for a softer slope.
    a = np.exp(-2 * np.pi * cutoff / SR)
    for _ in range(2):
        y = np.empty_like(x)
        acc = 0.0
        b = 1 - a
        for i in range(len(x)):
            acc = b * x[i] + a * acc
            y[i] = acc
        x = y
    return x


def lowpass_fast(x, cutoff):
    # Moving-average low-pass (fast, for long buffers).
    width = max(1, int(SR / cutoff / 2))
    kernel = np.ones(width) / width
    return np.convolve(np.convolve(x, kernel, "same"), kernel, "same")


def osc(kind, f, n, detune=0.0, vibrato=0.0):
    t = np.arange(n) / SR
    phase = 2 * np.pi * f * (1 + detune) * t
    if vibrato:
        phase += vibrato * np.sin(2 * np.pi * 5.5 * t) * np.clip(t * 3, 0, 1)
    if kind == "sine":
        return np.sin(phase)
    if kind == "tri":
        return 2 / np.pi * np.arcsin(np.sin(phase))
    if kind == "square":
        return np.tanh(np.sin(phase) * 4)
    if kind == "saw":
        return 2 * ((phase / (2 * np.pi)) % 1.0) - 1
    raise ValueError(kind)


def kick(n):
    t = np.arange(n) / SR
    f = 45 + 80 * np.exp(-t * 30)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 7)


def snare(n):
    t = np.arange(n) / SR
    noise = RNG.uniform(-1, 1, n)
    noise = noise - lowpass_fast(noise, 1500)
    return (noise * 0.8 + 0.4 * np.sin(2 * np.pi * 185 * t)) * np.exp(-t * 18)


def hat(n, open_=False):
    t = np.arange(n) / SR
    noise = RNG.uniform(-1, 1, n)
    noise = np.diff(noise, prepend=0)
    return noise * np.exp(-t * (12 if open_ else 60)) * 0.5


def shaker(n):
    t = np.arange(n) / SR
    noise = np.diff(RNG.uniform(-1, 1, n), prepend=0)
    return noise * np.sin(np.pi * np.clip(t / 0.08, 0, 1)) * 0.4


class Song:
    def __init__(self, bpm, bars, beats_per_bar=4):
        self.bpm = bpm
        self.beat = 60.0 / bpm
        self.bpb = beats_per_bar
        self.length = int(bars * beats_per_bar * self.beat * SR)
        self.left = np.zeros(self.length + SR * 4)
        self.right = np.zeros(self.length + SR * 4)

    def add(self, sound, at_beats, gain=1.0, pan=0.0):
        start = int(at_beats * self.beat * SR)
        end = start + len(sound)
        # Anything that rings past the end wraps around to the start, so the loop is seamless.
        l = sound * gain * np.sqrt(0.5 * (1 - pan))
        r = sound * gain * np.sqrt(0.5 * (1 + pan))
        if end <= len(self.left):
            self.left[start:end] += l
            self.right[start:end] += r

    def note(self, kind, m, at, beats, gain, pan=0.0, attack=0.01, decay=0.3, sustain=0.3,
             detune=0.0, vibrato=0.0, cutoff=None, harmonics=None):
        n = int(beats * self.beat * SR + 0.08 * SR)
        f = freq(m)
        if harmonics:
            tone = sum(h_gain * osc("sine", f * h, n) for h, h_gain in harmonics)
        else:
            tone = osc(kind, f, n, vibrato=vibrato)
            if detune:
                tone = 0.5 * (tone + osc(kind, f, n, detune=detune, vibrato=vibrato))
        tone = tone * env(n, attack, decay, sustain, 0.06)
        if cutoff:
            tone = lowpass_fast(tone, cutoff)
        self.add(tone, at, gain, pan)

    def echo(self, beats, feedback, mix):
        d = int(beats * self.beat * SR)
        for ch in (self.left, self.right):
            wet = np.zeros_like(ch)
            src = ch.copy()
            g = mix
            for k in range(1, 5):
                wet[d * k:] += src[:-d * k] * g
                g *= feedback
            ch += wet
        # Ping-pong feel: swap a bit of the echo between channels.
        self.left, self.right = self.left * 0.9 + self.right * 0.1, self.right * 0.9 + self.left * 0.1

    def finish(self, path, loudness=0.32, warm=None, crackle=0.0, rain=0.0):
        n = self.length
        # Fold the tail (ringing notes, echoes) back onto the start: seamless loop.
        for ch in (self.left, self.right):
            tail = ch[n:].copy()
            ch[:len(tail)] += tail
        left, right = self.left[:n], self.right[:n]
        if warm:
            left, right = lowpass_fast(left, warm), lowpass_fast(right, warm)
        if crackle:
            pops = (RNG.random(n) < 0.0006) * RNG.uniform(-1, 1, n)
            hiss = RNG.normal(0, 0.012, n)
            left = left + (pops + hiss) * crackle
            right = right + (np.roll(pops, 37) + RNG.normal(0, 0.012, n)) * crackle
        if rain:
            for ch_i, ch in enumerate((left, right)):
                noise = RNG.normal(0, 1, n)
                noise = lowpass_fast(noise - lowpass_fast(noise, 400), 3500)
                drops = (RNG.random(n) < 0.002) * RNG.uniform(0.3, 1, n)
                drops = np.convolve(drops, np.exp(-np.arange(200) / 25.0), "same")
                if ch_i == 0:
                    left = left + (noise * 0.25 + drops * 0.3) * rain
                else:
                    right = right + (noise * 0.25 + drops * 0.3) * rain
        stereo = np.stack([left, right], axis=1)
        rms = np.sqrt(np.mean(stereo ** 2)) + 1e-9
        stereo *= loudness / rms
        # Soft limit, then leave headroom like the other tracks (peaks around 0.89).
        stereo = np.tanh(stereo) * 0.89
        stereo = np.clip(stereo, -1, 1)
        data = (stereo * 32000).astype(np.int16)
        with wave.open(path, "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(data.tobytes())
        print("wrote", path, "%.1f s" % (n / SR))


# --- Melody: chord tones on strong beats, scale steps between, a repeated motif ---

def melody(progression, scale_root, scale, octave, rhythm, rng, motif_bars=2):
    notes = []
    scale_notes = [scale_root + s + 12 * o for o in range(-1, 3) for s in scale]
    motif = None
    prev = midi("C", octave) + scale_root
    for bar, chord in enumerate(progression):
        root, tones = parse(chord)
        chord_pcs = {(root + t) % 12 for t in tones}
        if motif is not None and bar % (motif_bars * 2) >= motif_bars and rng.random() < 0.7:
            # Repeat the motif, moved to fit this chord.
            for beat, length, step in motif[bar % motif_bars]:
                notes.append((bar, beat, length, step + root))
            continue
        bar_notes = []
        for beat, length in rhythm[rng.integers(len(rhythm))]:
            strong = beat == int(beat)
            near = [m for m in scale_notes if abs(m + 12 * (octave + 1) - prev) <= 7]
            pool = [m for m in near if (m % 12) in chord_pcs] if strong else near
            if not pool:
                pool = near or scale_notes
            pick = pool[rng.integers(len(pool))] + 12 * (octave + 1)
            prev = pick
            bar_notes.append((beat, length, pick - root))
            notes.append((bar, beat, length, pick))
        if motif is None:
            motif = {}
        motif[bar % motif_bars] = bar_notes
    return notes


MAJOR = [0, 2, 4, 5, 7, 9, 11]
MINOR = [0, 2, 3, 5, 7, 8, 10]
DORIAN = [0, 2, 3, 5, 7, 9, 10]
PENTA = [0, 2, 4, 7, 9]
MINOR_PENTA = [0, 3, 5, 7, 10]


def chords_in(song, progression, octave, beats, kind, gain, **kw):
    for bar, chord in enumerate(progression):
        root, tones = parse(chord)
        base = midi("C", octave) + root
        for t in tones:
            song.note(kind, base + t, bar * song.bpb, beats, gain / len(tones), **kw)


# --- Songs ---

def sunny_plaza():
    rng = np.random.default_rng(11)
    prog = ["C", "G", "Am", "F"] * 2 + ["F", "G", "Em", "Am", "F", "G", "C", "C"] + ["C", "G", "Am", "F"] * 2
    s = Song(112, len(prog))
    for bar, chord in enumerate(prog):
        root, _ = parse(chord)
        b = bar * 4
        for beat in range(4):
            s.add(kick(int(0.4 * SR)), b + beat, 0.55 if beat in (0, 2) else 0.0)
            if beat in (1, 3):
                s.add(snare(int(0.3 * SR)), b + beat, 0.32, 0.1)
            s.add(hat(int(0.1 * SR)), b + beat + 0.5, 0.18, 0.4)
            s.add(hat(int(0.05 * SR)), b + beat, 0.1, 0.4)
        for i, (beat, length) in enumerate([(0, 0.75), (0.75, 0.75), (1.5, 0.5), (2, 1), (3, 0.5), (3.5, 0.5)]):
            s.note("tri", midi("C", 2) + root + (12 if i == 4 else 0), b + beat, length, 0.42, attack=0.005, decay=0.25, sustain=0.5)
    chords_in(s, prog, 4, 4, "saw", 0.28, attack=0.06, decay=1.5, sustain=0.6, detune=0.006, cutoff=1800, pan=-0.2)
    rhythm = [[(0, 0.5), (0.5, 0.5), (1, 1), (2.5, 0.5), (3, 1)], [(0, 1.5), (1.5, 0.5), (2, 1), (3, 0.5), (3.5, 0.5)],
              [(0.5, 0.5), (1, 0.5), (1.5, 1.5), (3, 1)]]
    for bar, beat, length, m in melody(prog, NOTE["C"], MAJOR, 4, rhythm, rng):
        if 8 <= bar < 16 or bar >= 16:
            s.note("square", m, bar * 4 + beat, length, 0.17, pan=0.25, attack=0.005, decay=0.18, sustain=0.25, cutoff=3500)
    s.echo(0.75, 0.35, 0.22)
    s.finish("audio/song_sunny_plaza.wav", warm=6000)


def neon_arcade():
    rng = np.random.default_rng(22)
    prog = ["Am", "F", "C", "G"] * 6
    s = Song(100, len(prog))
    for bar, chord in enumerate(prog):
        root, tones = parse(chord)
        b = bar * 4
        for beat in range(4):
            s.add(kick(int(0.5 * SR)), b + beat, 0.6)
            if beat in (1, 3) and bar >= 4:
                s.add(snare(int(0.4 * SR)), b + beat, 0.38)
            for k in range(2):
                s.add(hat(int(0.06 * SR)), b + beat + k * 0.5 + 0.25, 0.12, -0.3)
        # Driving eighth-note bass.
        for k in range(8):
            s.note("saw", midi("A", 1) + ((root - 9) % 12), b + k * 0.5, 0.45, 0.32, attack=0.003, decay=0.12, sustain=0.4, cutoff=900)
        # Arpeggio.
        for k in range(16):
            t = tones[k % len(tones)] + (12 if (k // len(tones)) % 2 else 0)
            s.note("square", midi("C", 4) + root + t, b + k * 0.25, 0.25, 0.08, pan=0.4 if k % 2 else -0.4,
                   attack=0.002, decay=0.08, sustain=0.1, cutoff=4000)
    chords_in(s, prog, 3, 4, "saw", 0.3, attack=0.4, decay=2.0, sustain=0.7, detune=0.01, cutoff=1200)
    rhythm = [[(0, 1.5), (1.5, 0.5), (2, 2)], [(0, 0.5), (0.5, 0.5), (1, 1), (2, 1), (3, 1)], [(0, 3), (3, 1)]]
    for bar, beat, length, m in melody(prog, NOTE["A"], MINOR, 4, rhythm, rng):
        if bar >= 8:
            s.note("saw", m, bar * 4 + beat, length, 0.14, pan=0.1, attack=0.02, decay=0.6, sustain=0.6, detune=0.004,
                   vibrato=0.25, cutoff=2600)
    s.echo(0.75, 0.45, 0.3)
    s.finish("audio/song_neon_arcade.wav")


def rainy_window():
    rng = np.random.default_rng(33)
    prog = ["Dm7", "G7", "Cmaj7", "Am7"] * 4 + ["Fmaj7", "Em7", "Dm7", "G7"] * 2
    s = Song(76, len(prog))
    for bar, chord in enumerate(prog):
        root, tones = parse(chord)
        b = bar * 4
        # Lazy, swung beat.
        s.add(kick(int(0.5 * SR)), b, 0.45)
        s.add(kick(int(0.5 * SR)), b + 2.66, 0.35)
        s.add(snare(int(0.35 * SR)), b + 1, 0.22)
        s.add(snare(int(0.35 * SR)), b + 3, 0.22)
        for beat in range(4):
            s.add(hat(int(0.05 * SR)), b + beat, 0.08, 0.3)
            s.add(hat(int(0.05 * SR)), b + beat + 0.66, 0.06, 0.3)
        s.note("sine", midi("C", 2) + root, b, 2.5, 0.5, attack=0.01, decay=0.8, sustain=0.4)
        s.note("sine", midi("C", 2) + root + 7, b + 2.66, 1.2, 0.35, attack=0.01, decay=0.5, sustain=0.3)
        # Soft electric piano, rolled chord.
        for i, t in enumerate(tones):
            s.note("sine", midi("C", 4) + root + t, b + i * 0.04, 3.8, 0.11,
                   harmonics=[(1, 1.0), (2, 0.25), (3, 0.08), (4, 0.04)], attack=0.004, decay=1.3, sustain=0.2,
                   pan=-0.2 + i * 0.13)
    rhythm = [[(0.66, 0.33), (1, 1), (2.66, 1.33)], [(0, 1.5), (2, 0.66), (2.66, 1)], [(1, 0.66), (1.66, 0.33), (2, 2)]]
    for bar, beat, length, m in melody(prog, NOTE["C"], MAJOR, 5, rhythm, rng):
        if bar % 8 >= 2:
            s.note("sine", m, bar * 4 + beat, length, 0.1, harmonics=[(1, 1.0), (3, 0.15)], attack=0.003,
                   decay=0.5, sustain=0.15, pan=0.3)
    s.echo(0.66, 0.4, 0.25)
    s.finish("audio/song_rainy_window.wav", loudness=0.31, warm=3000, crackle=0.6, rain=0.35)


def funky_garage():
    rng = np.random.default_rng(44)
    prog = ["Em7", "Em7", "A7", "A7"] * 3 + ["Cmaj7", "B7", "Em7", "Em7"] * 2
    s = Song(106, len(prog))
    for bar, chord in enumerate(prog):
        root, tones = parse(chord)
        b = bar * 4
        for beat, g in [(0, 0.6), (1.75, 0.35), (2.5, 0.5)]:
            s.add(kick(int(0.4 * SR)), b + beat, g)
        s.add(snare(int(0.3 * SR)), b + 1, 0.36)
        s.add(snare(int(0.3 * SR)), b + 3, 0.36)
        s.add(snare(int(0.15 * SR)), b + 3.75, 0.1)
        for k in range(16):
            s.add(hat(int(0.04 * SR), open_=k % 8 == 6), b + k * 0.25, 0.13 if k % 2 else 0.07, 0.35)
        # Slappy syncopated bass.
        for beat, step, length in [(0, 0, 0.4), (0.75, 0, 0.2), (1.5, 12, 0.2), (2, 7, 0.4), (2.75, 10, 0.2), (3.25, 12, 0.2), (3.5, 0, 0.4)]:
            s.note("saw", midi("C", 2) + root + step, b + beat, length, 0.4, attack=0.002, decay=0.15, sustain=0.2, cutoff=1300)
        # Clavinet stabs on the off-beats.
        for beat in (0.5, 1.5, 2.25, 3.5):
            for t in tones[1:]:
                s.note("square", midi("C", 4) + root + t, b + beat, 0.15, 0.05, attack=0.001, decay=0.06, sustain=0.0,
                       cutoff=3200, pan=-0.35)
    rhythm = [[(0, 0.25), (0.25, 0.25), (0.5, 0.5), (1.5, 0.5), (2, 1)], [(0.5, 0.5), (1, 0.25), (1.25, 0.75), (3, 0.5)],
              [(0, 1), (1.5, 0.25), (1.75, 0.25), (2, 0.5), (3, 1)]]
    for bar, beat, length, m in melody(prog, NOTE["E"], MINOR_PENTA, 4, rhythm, rng):
        if bar >= 4 and bar % 4 != 3:
            s.note("saw", m, bar * 4 + beat, length, 0.12, attack=0.01, decay=0.25, sustain=0.4, detune=0.005,
                   vibrato=0.4, cutoff=2400, pan=0.3)
    s.echo(0.5, 0.3, 0.15)
    s.finish("audio/song_funky_garage.wav")


def campfire_waltz():
    rng = np.random.default_rng(55)
    prog = ["G", "Em", "C", "D"] * 3 + ["C", "D", "G", "Em", "C", "D", "G", "G"] + ["G", "Em", "C", "D"]
    s = Song(96, len(prog), beats_per_bar=3)
    for bar, chord in enumerate(prog):
        root, tones = parse(chord)
        b = bar * 3
        s.note("tri", midi("C", 2) + root, b, 1, 0.45, attack=0.005, decay=0.5, sustain=0.2)
        # Strummed guitar on beats 2 and 3.
        for beat in (1, 2):
            for i, t in enumerate(tones + [12]):
                s.note("saw", midi("C", 3) + root + t, b + beat + i * 0.025, 0.9, 0.045, attack=0.002, decay=0.35,
                       sustain=0.0, cutoff=2200, pan=-0.3 + i * 0.15)
        for beat in range(3):
            s.add(shaker(int(0.12 * SR)), b + beat + 0.5, 0.12, 0.5)
    rhythm = [[(0, 1), (1, 1), (2, 1)], [(0, 2), (2, 1)], [(0, 1.5), (1.5, 0.5), (2, 1)]]
    for bar, beat, length, m in melody(prog, NOTE["G"], PENTA, 4, rhythm, rng):
        if bar >= 4:
            s.note("sine", m, bar * 3 + beat, length, 0.18, harmonics=[(1, 1.0), (2, 0.4), (3, 0.15)], attack=0.03,
                   decay=0.8, sustain=0.4, pan=0.2, vibrato=0.0)
    s.echo(1.0, 0.3, 0.18)
    s.finish("audio/song_campfire_waltz.wav", warm=4500)


if __name__ == "__main__":
    sunny_plaza()
    neon_arcade()
    rainy_window()
    funky_garage()
    campfire_waltz()
