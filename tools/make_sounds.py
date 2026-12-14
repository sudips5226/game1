"""Generates the game's sound effects (no recordings needed).

Run:  python3 tools/make_sounds.py   -> writes assets/sounds/*.wav
Every sound is synthesised from noise and tones, so they can be tweaked here and regenerated.
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

RATE = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sounds")
rng = np.random.default_rng(7)


def t(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def env(length, attack, decay):
    x = t(length)
    a = np.clip(x / max(attack, 1e-4), 0, 1)
    return a * np.exp(-x / decay)


def lowpass(x, hz, order=2):
    b, a = signal.butter(order, hz / (RATE / 2), "low")
    return signal.lfilter(b, a, x)


def highpass(x, hz, order=2):
    b, a = signal.butter(order, hz / (RATE / 2), "high")
    return signal.lfilter(b, a, x)


def bandpass(x, lo, hi, order=2):
    b, a = signal.butter(order, [lo / (RATE / 2), hi / (RATE / 2)], "band")
    return signal.lfilter(b, a, x)


def noise(length):
    return rng.standard_normal(len(t(length)))


def tone(length, f0, f1=None):
    f1 = f0 if f1 is None else f1
    x = t(length)
    freq = np.linspace(f0, f1, len(x))
    return np.sin(2 * np.pi * np.cumsum(freq) / RATE)


def reverb(x, amount=0.25, length=0.35):
    tail = noise(length) * np.exp(-t(length) / (length / 5))
    tail = lowpass(tail, 3000)
    wet = signal.fftconvolve(x, tail)[: len(x) + len(tail)]
    out = np.zeros(len(wet))
    out[: len(x)] += x
    return out + wet / (np.max(np.abs(wet)) + 1e-9) * np.max(np.abs(x)) * amount


def save(name, x, peak=0.9):
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    fade = min(len(x), int(RATE * 0.01))
    x[-fade:] *= np.linspace(1, 0, fade)
    wavfile.write(os.path.join(OUT, name + ".wav"), RATE, (x * 32767).astype(np.int16))
    print("wrote", name, "%.2fs" % (len(x) / RATE))


def gunshot(length, crack_hz, body_hz, thump_hz, decay, crack_decay):
    crack = highpass(noise(length), crack_hz) * env(length, 0.0005, crack_decay)
    body = lowpass(noise(length), body_hz) * env(length, 0.001, decay)
    thump = tone(length, thump_hz, thump_hz * 0.5) * env(length, 0.002, decay * 0.6)
    return crack * 0.8 + body * 1.0 + thump * 0.9


os.makedirs(OUT, exist_ok=True)

# rifle: sharp crack, punchy body, short room tail
for i in range(3):
    x = gunshot(0.45, 2500 + i * 300, 1800 + i * 200, 90 + i * 8, 0.07, 0.012)
    save("rifle_%d" % i, reverb(x, 0.3, 0.4))

# pump shotgun: bigger, lower boom
x = gunshot(0.8, 1500, 1200, 70, 0.14, 0.02)
save("shotgun", reverb(x, 0.35, 0.6))

# shotgun pump: two mechanical clacks
def clack(length=0.06, hz=2500):
    return bandpass(noise(length), hz * 0.5, hz * 2) * env(length, 0.0005, 0.012)

pump = np.zeros(len(t(0.45)))
for at, hz in [(0.0, 1800), (0.22, 2600)]:
    c = clack(0.06, hz)
    s = int(at * RATE)
    pump[s:s + len(c)] += c
save("pump", pump, 0.6)

# footsteps on concrete: short scuff + low thud, several variants
for i in range(4):
    L = 0.12
    scuff = bandpass(noise(L), 300 + i * 60, 2500 + i * 300) * env(L, 0.002, 0.018 + i * 0.003)
    thud = tone(L, 110 - i * 8, 60) * env(L, 0.002, 0.025)
    save("step_%d" % i, scuff * 0.9 + thud * 0.7, 0.8)

# landing after a jump
L = 0.25
save("land", bandpass(noise(L), 120, 1500) * env(L, 0.002, 0.04) + tone(L, 80, 45) * env(L, 0.002, 0.06), 0.8)

# reload: magazine out, magazine in, bolt
for name, hz, dec in [("mag_out", 1400, 0.02), ("mag_in", 2200, 0.015), ("bolt", 3000, 0.03)]:
    L = 0.15
    c = bandpass(noise(L), hz * 0.5, hz * 2.5) * env(L, 0.0005, dec)
    c += tone(L, hz * 0.6, hz * 0.5) * env(L, 0.001, dec) * 0.3
    save(name, c, 0.6)

# empty click
save("empty", bandpass(noise(0.05), 2000, 7000) * env(0.05, 0.0005, 0.006), 0.5)

# hit marker tick, kill confirm, headshot ping
save("hit", tone(0.06, 1800, 1500) * env(0.06, 0.001, 0.015) + bandpass(noise(0.06), 3000, 8000) * env(0.06, 0.0005, 0.004) * 0.5, 0.55)
k = np.concatenate([tone(0.09, 880) * env(0.09, 0.002, 0.05), tone(0.22, 1320) * env(0.22, 0.002, 0.09)])
save("kill", k, 0.5)
save("headshot", (tone(0.35, 2600, 2500) + 0.5 * tone(0.35, 3900, 3800)) * env(0.35, 0.0005, 0.06), 0.5)

# getting hurt: dull body impact
L = 0.2
save("hurt", lowpass(noise(L), 600) * env(L, 0.002, 0.04) + tone(L, 140, 70) * env(L, 0.002, 0.05), 0.7)

# weapon switch rattle
sw = np.zeros(len(t(0.35)))
for at in [0.0, 0.12, 0.2]:
    c = clack(0.05, 1600 + at * 4000)
    s = int(at * RATE)
    sw[s:s + len(c)] += c
save("switch", sw, 0.5)

# --- more guns ---------------------------------------------------------------

# AKM: heavier, lower and rougher than the M4
for i in range(3):
    x = gunshot(0.5, 2000 + i * 250, 1300 + i * 150, 75 + i * 6, 0.085, 0.014)
    save("akm_%d" % i, reverb(x, 0.32, 0.45))

# SMG: quick, light, snappy
for i in range(3):
    x = gunshot(0.32, 3200 + i * 300, 2600 + i * 200, 130 + i * 10, 0.045, 0.008)
    save("smg_%d" % i, reverb(x, 0.25, 0.3))

# bolt-action sniper: huge crack and a long rolling tail
x = gunshot(1.2, 2200, 1500, 60, 0.18, 0.02)
save("sniper", reverb(x, 0.5, 1.0))

# --- grenades ----------------------------------------------------------------

# frag explosion: deep boom with debris rumble
L = 1.6
boom = lowpass(noise(L), 500, 3) * env(L, 0.002, 0.35)
thump = tone(L, 55, 28) * env(L, 0.003, 0.3)
crack = highpass(noise(L), 1800) * env(L, 0.0005, 0.03)
save("explosion", reverb(boom * 1.2 + thump * 1.0 + crack * 0.6, 0.45, 1.0))

# flashbang: sharp bang
L = 0.8
bang = highpass(noise(L), 900) * env(L, 0.0005, 0.05) + lowpass(noise(L), 800) * env(L, 0.001, 0.12)
save("flashbang", reverb(bang, 0.4, 0.6))

# ringing ears after a flash
L = 3.0
ring = (tone(L, 3400, 3300) + 0.4 * tone(L, 5100, 5000)) * env(L, 0.05, 1.2)
save("ears", ring, 0.35)

# smoke grenade hiss
L = 2.5
hiss = bandpass(noise(L), 2000, 9000) * np.minimum(1.0, t(L) / 0.1) * np.exp(-t(L) / 2.5)
save("smoke", hiss, 0.4)

# pulling the pin, and the grenade bouncing on the floor
save("pin", clack(0.08, 3200) + clack(0.08, 4200) * 0.5, 0.5)
L = 0.12
save("bounce", bandpass(noise(L), 600, 3000) * env(L, 0.0005, 0.02) + tone(L, 420, 300) * env(L, 0.001, 0.03) * 0.6, 0.6)
