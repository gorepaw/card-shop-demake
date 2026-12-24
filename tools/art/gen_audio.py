#!/usr/bin/env python3
"""Generate the original chiptune music and sound effects in engine/assets/audio/.

Everything here is composed and synthesized by this script (CC0-1.0, like the
placeholder art). Output is 8-bit mono WAV at 22050 Hz, close to what the
GBA's DirectSound channels played. Music files carry a RIFF "smpl" loop so
Godot loops them on import without extra settings.

Standard library only. Run from anywhere: python tools/art/gen_audio.py
"""
import math
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "engine" / "assets" / "audio"
RATE = 22050


# --- WAV output ---------------------------------------------------------------
def write_wav(name, samples, loop=False):
    """samples: floats in [-1, 1]. Soft-clips, writes 8-bit unsigned PCM."""
    data = bytes(int(round(math.tanh(s * 1.1) * 0.92 * 127)) + 128 for s in samples)
    chunks = [b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, RATE, RATE, 1, 8)]
    if loop:
        smpl = struct.pack("<9I", 0, 0, 1_000_000_000 // RATE, 60, 0, 0, 0, 1, 0)
        smpl += struct.pack("<6I", 0, 0, 0, len(data) - 1, 0, 0)
        chunks.append(b"smpl" + struct.pack("<I", len(smpl)) + smpl)
    body = b"WAVE" + b"".join(chunks) + b"data" + struct.pack("<I", len(data)) + data
    if len(data) % 2:
        body += b"\0"
    path = OUT / (name + ".wav")
    path.write_bytes(b"RIFF" + struct.pack("<I", len(body)) + body)
    return path


# --- oscillators ----------------------------------------------------------------
def midi_freq(n):
    return 440.0 * 2 ** ((n - 69) / 12)


NOTE_PC = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def parse_note(tok):
    """'C5', 'F#4', 'Bb3' -> midi number."""
    pc = NOTE_PC[tok[0]]
    rest = tok[1:]
    while rest and rest[0] in "#b":
        pc += 1 if rest[0] == "#" else -1
        rest = rest[1:]
    return 12 * (int(rest) + 1) + pc


def envelope(i, n, attack, decay, sustain, release):
    """Per-sample gain for a note of n samples (times in samples)."""
    if i < attack:
        g = i / attack
    elif i < attack + decay:
        g = 1 - (1 - sustain) * (i - attack) / decay
    else:
        g = sustain
    left = n - i
    if left < release:
        g *= left / release
    return g


class Lfsr:
    """GB/GBA noise channel: 15-bit (hiss) or 7-bit (metallic) LFSR."""

    def __init__(self, short=False):
        self.reg = 0x7FFF
        self.short = short

    def step(self):
        bit = (self.reg ^ (self.reg >> 1)) & 1
        self.reg = (self.reg >> 1) | (bit << 14)
        if self.short:
            self.reg = (self.reg & ~0x40) | (bit << 6)
        return 1.0 if self.reg & 1 == 0 else -1.0


def tone(wave, freq, n, vol, env=(40, 800, 0.7, 220), vibrato=0.0, duty=0.25, slide=0.0):
    """One note: wave in pulse/tri/sine. slide = semitones over the note."""
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        f = freq * 2 ** (slide * i / n / 12)
        if vibrato and i > RATE // 8:
            f *= 2 ** (vibrato * math.sin(2 * math.pi * 5.5 * i / RATE) / 12)
        phase = (phase + f / RATE) % 1.0
        if wave == "pulse":
            v = 1.0 if phase < duty else -1.0
        elif wave == "tri":  # 4-bit stepped, like the wave channel
            v = round((4 * abs(phase - 0.5) - 1) * 7.5) / 7.5
        else:
            v = math.sin(2 * math.pi * phase)
        out[i] = v * vol * envelope(i, n, *env)
    return out


def noise(n, vol, rate_hz, short=False, env=(10, 400, 0.0, 60), sweep=0.0):
    out = [0.0] * n
    lfsr = Lfsr(short)
    acc, v = 0.0, 1.0
    for i in range(n):
        r = rate_hz * 2 ** (sweep * i / n)
        acc += r / RATE
        while acc >= 1.0:
            acc -= 1.0
            v = lfsr.step()
        out[i] = v * vol * envelope(i, n, *env)
    return out


def mix_into(buf, part, at):
    end = min(len(buf), at + len(part))
    for i in range(at, end):
        buf[i] += part[i - at]


def ms(x):
    return int(RATE * x / 1000)


# --- drums ------------------------------------------------------------------------
def kick():
    n = ms(110)
    out = tone("tri", 140, n, 0.55, env=(5, ms(90), 0.0, ms(15)), slide=-24)
    mix_into(out, noise(ms(15), 0.15, 9000), 0)
    return out


def snare():
    return noise(ms(130), 0.22, 7000, env=(5, ms(120), 0.0, ms(10)))


def hat():
    return noise(ms(30), 0.08, 16000, short=True, env=(5, ms(28), 0.0, ms(2)))


DRUMS = {"k": kick, "s": snare, "h": hat}


# --- sequencing -------------------------------------------------------------------
CHORDS = {
    "C": (0, (0, 4, 7)), "Dm": (2, (0, 3, 7)), "Em": (4, (0, 3, 7)), "E": (4, (0, 4, 7)),
    "F": (5, (0, 4, 7)), "G": (7, (0, 4, 7)), "Am": (9, (0, 3, 7)), "Bb": (10, (0, 4, 7)),
}


def render_line(steps, step_len, total, voice):
    """steps: tokens per step ('C5', '.', '-'). voice: dict of tone() args."""
    buf = [0.0] * total
    i = 0
    while i < len(steps):
        tok = steps[i]
        if tok in (".", "-"):
            i += 1
            continue
        length = 1
        while i + length < len(steps) and steps[i + length] == ".":
            length += 1
        n = min(int(step_len * length * voice.get("gate", 1.0)), total - i * step_len)
        kw = {k: v for k, v in voice.items() if k not in ("wave", "gate")}
        mix_into(buf, tone(voice["wave"], midi_freq(parse_note(tok)), n, **kw), i * step_len)
        i += length
    return buf


def chord_line(chords, pattern, octave):
    """pattern: per-step offsets, as 'r' (root), '3', '5', 'o' (octave), '-' rest,
    '.' hold, or ints of semitones above the root."""
    out = []
    names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    for name in chords:
        root, ivs = CHORDS[name]
        for p in pattern:
            if p in ("-", "."):
                out.append(p)
                continue
            semi = {"r": 0, "3": ivs[1], "5": ivs[2], "o": 12, "O": 19}.get(p, None)
            if semi is None:
                semi = int(p)
            n = 12 * (octave + 1) + root + semi
            out.append(names[n % 12] + str(n // 12 - 1))
    return out


def song(bpm, bars, melody, chords, bass_pat, harm_pat, drum_pat, voices, loop=True, tail=0):
    step_len = int(RATE * 60 / bpm / 2)  # 8th notes
    total = step_len * 8 * bars + tail
    mel = melody.split()
    assert len(mel) == 8 * bars, (len(mel), 8 * bars)
    buf = render_line(mel, step_len, total, voices["melody"])
    if bass_pat:
        mix_into(buf, render_line(chord_line(chords, bass_pat, 2), step_len, total, voices["bass"]), 0)
    if harm_pat:
        mix_into(buf, render_line(chord_line(chords, harm_pat, 4), step_len, total, voices["harmony"]), 0)
    if drum_pat:
        for bar in range(bars):
            for s, d in enumerate(drum_pat):
                if d in DRUMS:
                    mix_into(buf, DRUMS[d](), (bar * 8 + s) * step_len)
    if loop:  # fold the tail of the last notes onto the loop start
        return buf[: step_len * 8 * bars]
    return buf


# --- music ------------------------------------------------------------------------
def shop_theme():
    melody = """
    E5 . G5 . C6 . G5 .   A5 . . G5 E5 . C5 .   F5 . A5 . C6 . A5 G5   G5 . . . D5 . . .
    E5 . G5 . C6 . D6 .   E6 . D6 C6 A5 . . .   F5 . E5 D5 A5 . F5 .   G5 . . . B4 . D5 .
    A5 . C6 . F6 . E6 .   D6 . B5 . G5 . . .   F5 . A5 . D6 . C6 .   B5 . . . G5 . . .
    E5 G5 C6 E6 D6 . C6 .   A5 . E5 . C5 . E5 .   F5 . G5 . A5 . B5 .   D6 . . . B5 . G5 .
    """
    chords = "C Am F G C Am Dm G F Em Dm G C Am F G".split()
    voices = {
        "melody": {"wave": "pulse", "duty": 0.25, "vol": 0.20, "vibrato": 0.15,
                   "env": (ms(3), ms(120), 0.6, ms(25)), "gate": 0.92},
        "bass": {"wave": "tri", "vol": 0.42, "env": (ms(2), ms(60), 0.8, ms(15)), "gate": 0.85},
        "harmony": {"wave": "pulse", "duty": 0.125, "vol": 0.09,
                    "env": (ms(2), ms(80), 0.3, ms(15)), "gate": 0.6},
    }
    return song(112, 16, melody, chords, ["r", "-", "o", "-", "5", "-", "o", "-"],
                ["-", "3", "-", "5", "-", "3", "-", "5"], "khshkhsh", voices)


def duel_theme():
    melody = """
    A4 . C5 . E5 . A5 .   G5 . F5 . E5 . C5 .   D5 . G5 . B5 . D6 .   B5 . . . G#5 . E5 .
    A5 . . E5 A5 . C6 .   B5 . A5 . F5 . A5 .   G5 . B5 . D6 . B5 .   E6 . . . . . - .
    F5 . A5 . D6 . A5 .   E5 . A5 . C6 . A5 .   F5 . A5 . C6 . E6 .   D6 . C6 . B5 . G#5 .
    D6 . F6 . E6 . D6 .   C6 . E6 . A5 . . .   C6 . A5 . F5 . A5 .   G#5 . B5 . E6 . . .
    """
    chords = "Am F G E Am F G E Dm Am F E Dm Am F E".split()
    voices = {
        "melody": {"wave": "pulse", "duty": 0.5, "vol": 0.16, "vibrato": 0.2,
                   "env": (ms(2), ms(100), 0.7, ms(20)), "gate": 0.95},
        "bass": {"wave": "tri", "vol": 0.45, "env": (ms(2), ms(40), 0.7, ms(10)), "gate": 0.7},
        "harmony": {"wave": "pulse", "duty": 0.125, "vol": 0.08,
                    "env": (ms(2), ms(50), 0.2, ms(10)), "gate": 0.5},
    }
    return song(144, 16, melody, chords, ["r", "o"] * 4,
                ["r", "3", "5", "o", "5", "3", "r", "3"], "khskkhsh", voices)


def jingle(bpm, melody, chords, voices, tail_ms=600):
    bars = len(melody.split()) // 8
    return song(bpm, bars, melody, chords, ["r", ".", ".", ".", "5", ".", ".", "."],
                ["r", ".", ".", ".", ".", ".", ".", "."], None, voices, loop=False, tail=ms(tail_ms))


JINGLE_VOICES = {
    "melody": {"wave": "pulse", "duty": 0.25, "vol": 0.22, "vibrato": 0.2,
               "env": (ms(3), ms(200), 0.6, ms(120))},
    "bass": {"wave": "tri", "vol": 0.4, "env": (ms(2), ms(200), 0.7, ms(80))},
    "harmony": {"wave": "pulse", "duty": 0.125, "vol": 0.08, "env": (ms(2), ms(300), 0.4, ms(150))},
}


def win_jingle():
    return jingle(150, "G4 C5 E5 G5 . E5 G5 .   C6 . . . . . . .", ["C", "C"], JINGLE_VOICES)


def lose_jingle():
    return jingle(96, "E5 . D#5 . D5 . . .   C#5 . . . . . . .", ["Am", "Dm"], JINGLE_VOICES, 900)


def day_end_jingle():
    return jingle(132, "C5 E5 G5 C6 . G5 . .   F5 A5 C6 F6 . . E6 .   D6 . . . C6 . . .",
                  ["C", "F", "C"], JINGLE_VOICES)


# --- sound effects ----------------------------------------------------------------
def seq(*parts):
    """parts: (start_ms, samples)."""
    total = max(ms(t) + len(p) for t, p in parts)
    buf = [0.0] * total
    for t, p in parts:
        mix_into(buf, p, ms(t))
    return buf


def sfx_cursor():
    return tone("pulse", 1568, ms(35), 0.25, env=(ms(1), ms(30), 0.0, ms(4)), duty=0.5)


def sfx_confirm():
    e = (ms(1), ms(60), 0.3, ms(10))
    return seq((0, tone("pulse", 1046, ms(50), 0.25, env=e, duty=0.5)),
               (45, tone("pulse", 1568, ms(80), 0.25, env=e, duty=0.5)))


def sfx_cancel():
    e = (ms(1), ms(60), 0.3, ms(10))
    return seq((0, tone("pulse", 784, ms(50), 0.25, env=e, duty=0.5)),
               (45, tone("pulse", 523, ms(80), 0.25, env=e, duty=0.5)))


def sfx_error():
    return tone("pulse", 110, ms(180), 0.3, env=(ms(2), ms(150), 0.5, ms(20)), duty=0.5)


def sfx_cash():
    e = (ms(1), ms(250), 0.0, ms(30))
    return seq((0, noise(ms(40), 0.25, 12000, short=True)),
               (40, tone("pulse", 2093, ms(220), 0.18, env=e, duty=0.25)),
               (100, tone("pulse", 2637, ms(300), 0.18, env=e, duty=0.25)))


def sfx_door():
    e = (ms(2), ms(500), 0.0, ms(60))
    return seq((0, tone("sine", 1318, ms(450), 0.35, env=e)),
               (220, tone("sine", 1046, ms(600), 0.35, env=e)))


def sfx_pack_open():
    return seq((0, noise(ms(260), 0.25, 3000, env=(ms(20), ms(240), 0.0, ms(20)), sweep=2.5)),
               (240, tone("pulse", 1760, ms(120), 0.12, env=(ms(1), ms(110), 0.0, ms(10)))))


def sfx_card_flip():
    return noise(ms(45), 0.3, 6000, env=(ms(1), ms(40), 0.0, ms(4)), sweep=-1.5)


def sfx_summon():
    e = (ms(1), ms(70), 0.4, ms(15))
    notes = [523, 659, 784, 1046, 1318]
    return seq(*[(i * 45, tone("pulse", f, ms(90), 0.2, env=e, duty=0.25)) for i, f in enumerate(notes)])


def sfx_activate():
    return tone("pulse", 880, ms(260), 0.2, env=(ms(2), ms(240), 0.0, ms(20)), duty=0.125, slide=12,
                vibrato=0.6)


def sfx_attack():
    return seq((0, noise(ms(160), 0.28, 2500, env=(ms(40), ms(120), 0.0, ms(10)), sweep=2.0)),
               (150, kick()))


def sfx_damage():
    return seq((0, tone("pulse", 440, ms(260), 0.25, env=(ms(1), ms(250), 0.0, ms(10)), duty=0.5,
                        slide=-19)),
               (0, noise(ms(120), 0.18, 5000)))


def sfx_recover():
    e = (ms(1), ms(80), 0.4, ms(20))
    return seq((0, tone("sine", 784, ms(100), 0.3, env=e)), (80, tone("sine", 988, ms(100), 0.3, env=e)),
               (160, tone("sine", 1318, ms(180), 0.3, env=e)))


MUSIC = {"music_shop": shop_theme, "music_duel": duel_theme}
JINGLES = {"jingle_win": win_jingle, "jingle_lose": lose_jingle, "jingle_day_end": day_end_jingle}
SFX = {
    "sfx_cursor": sfx_cursor, "sfx_confirm": sfx_confirm, "sfx_cancel": sfx_cancel,
    "sfx_error": sfx_error, "sfx_cash": sfx_cash, "sfx_door": sfx_door,
    "sfx_pack_open": sfx_pack_open, "sfx_card_flip": sfx_card_flip, "sfx_summon": sfx_summon,
    "sfx_activate": sfx_activate, "sfx_attack": sfx_attack, "sfx_damage": sfx_damage,
    "sfx_recover": sfx_recover,
}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, fn in MUSIC.items():
        p = write_wav(name, fn(), loop=True)
        print(p.relative_to(ROOT), p.stat().st_size)
    for name, fn in {**JINGLES, **SFX}.items():
        p = write_wav(name, fn())
        print(p.relative_to(ROOT), p.stat().st_size)


if __name__ == "__main__":
    main()
