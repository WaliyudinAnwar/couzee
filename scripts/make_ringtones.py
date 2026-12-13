"""Membuat nada dering Couzee sendiri (gelombang sinus), jadi bebas lisensi.

Jalankan: python3 scripts/make_ringtones.py
Menghasilkan:
  assets/sounds/dering_masuk.wav   nada panggilan masuk (diulang)
  assets/sounds/nada_tunggu.wav    nada tunggu saat menelepon (diulang)
  android/app/src/main/res/raw/couzee_dering.wav  dering (notifikasi + di aplikasi, tablet)
  android/app/src/main/res/raw/couzee_tunggu.wav  nada tunggu (tablet)
"""
import math
import struct
import wave

RATE = 22050


def note(freq, dur, vol=0.5, decay=6.0):
    """Nada ala marimba: sinus + sedikit harmonik, cepat meredup."""
    out = []
    n = int(RATE * dur)
    for i in range(n):
        t = i / RATE
        env = math.exp(-decay * t) * min(1.0, i / (RATE * 0.004))
        s = math.sin(2 * math.pi * freq * t) + 0.25 * math.sin(2 * math.pi * freq * 4 * t) * math.exp(-20 * t)
        out.append(vol * env * s / 1.25)
    return out


def soft_tone(freq, dur, vol=0.35):
    """Nada tunggu lembut dengan awal dan akhir halus."""
    out = []
    n = int(RATE * dur)
    fade = int(RATE * 0.03)
    for i in range(n):
        t = i / RATE
        env = min(1.0, i / fade, (n - i) / fade)
        s = math.sin(2 * math.pi * freq * t) + 0.3 * math.sin(2 * math.pi * freq * 2 * t)
        out.append(vol * env * s / 1.3)
    return out


def silence(dur):
    return [0.0] * int(RATE * dur)


def write(path, samples):
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', int(max(-1, min(1, s)) * 32767)) for s in samples))


def mix_seq(parts):
    out = []
    for p in parts:
        out.extend(p)
    return out


# Panggilan masuk: arpeggio ceria C-E-G-C, dua kali, lalu jeda.
C5, E5, G5, C6 = 523.25, 659.25, 783.99, 1046.5
phrase = mix_seq([note(C5, .16), note(E5, .16), note(G5, .16), note(C6, .42)])
ring = mix_seq([phrase, silence(.12), phrase, silence(1.0)])

# Nada tunggu: "tu-tuut" lembut 440/554 Hz lalu jeda (mirip nada sambung).
wait = mix_seq([soft_tone(440, .35), silence(.08), soft_tone(554.37, .55), silence(2.4)])

write('assets/sounds/dering_masuk.wav', ring)
write('assets/sounds/nada_tunggu.wav', wait)
write('android/app/src/main/res/raw/couzee_dering.wav', ring)
write('android/app/src/main/res/raw/couzee_tunggu.wav', wait)
print('ok')
