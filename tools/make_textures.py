"""Generates the game's surface textures (no photos or downloads needed).

Run:  python3 tools/make_textures.py   -> writes assets/textures/<name>_albedo.jpg, _normal.png, _rough.jpg
Needs python3 + numpy + pillow. Every texture tiles seamlessly: the noise is made in frequency space,
which repeats by construction, and every filter wraps around the edges.

Each material is one tile of a known real size (see SIZES in scripts/arena.gd), mapped onto the
boxes with world-space triplanar mapping, so a 4 m floor panel is 4 m wherever it lands.
"""
import os
import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "textures")
rng = np.random.default_rng(11)


# --- building blocks ---------------------------------------------------------------------------

def noise(n, beta=2.0, lo=1.0, seed=None):
    """Tileable fractal noise in 0..1. Higher beta = smoother. lo cuts frequencies below it."""
    r = np.random.default_rng(seed) if seed is not None else rng
    f = np.fft.fftfreq(n) * n
    fx, fy = np.meshgrid(f, f)
    rad = np.sqrt(fx * fx + fy * fy)
    rad[0, 0] = 1.0
    amp = rad ** (-beta / 2.0)
    amp[rad < lo] = 0.0
    phase = np.fft.fft2(r.standard_normal((n, n)))
    img = np.real(np.fft.ifft2(phase * amp))
    img -= img.min()
    return img / max(img.max(), 1e-9)


def blur(img, passes=2):
    out = img
    for _ in range(passes):
        out = (out + np.roll(out, 1, 0) + np.roll(out, -1, 0) + np.roll(out, 1, 1) + np.roll(out, -1, 1)) / 5.0
    return out


def normal_map(height, strength):
    """OpenGL-style normal map (green up), which is what Godot expects."""
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5 * strength
    nz = np.ones_like(height)
    length = np.sqrt(dx * dx + dy * dy + nz * nz)
    nx, ny, nz = -dx / length, dy / length, nz / length
    rgb = np.stack([nx, ny, nz], -1) * 0.5 + 0.5
    return (np.clip(rgb, 0, 1) * 255).astype(np.uint8)


def colorize(t, a, b):
    """Blend from colour a to colour b by t (0..1)."""
    a = np.array(a, float)[None, None, :]
    b = np.array(b, float)[None, None, :]
    return a + (b - a) * t[..., None]


def save(name, albedo, height, rough, strength):
    os.makedirs(OUT, exist_ok=True)
    alb = (np.clip(albedo, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)  # linear -> sRGB
    Image.fromarray(alb, "RGB").save(os.path.join(OUT, name + "_albedo.jpg"), quality=90)
    Image.fromarray(normal_map(height, strength), "RGB").save(os.path.join(OUT, name + "_normal.png"), optimize=True)
    r = (np.clip(rough, 0, 1) * 255).astype(np.uint8)
    Image.fromarray(r, "L").save(os.path.join(OUT, name + "_rough.jpg"), quality=90)
    print("wrote", name)


def grid(n):
    y, x = np.mgrid[0:n, 0:n] / n
    return x, y


# --- materials ---------------------------------------------------------------------------------

def concrete_floor(n=1024):
    """Warehouse slab, one 4 m panel: saw-cut joints at the edges, tyre marks, oil stains, wear."""
    x, y = grid(n)
    mottle = noise(n, 2.6, seed=1)
    fine = noise(n, 1.0, lo=60, seed=2)
    speck = (noise(n, 0.3, lo=200, seed=3) > 0.78).astype(float)  # aggregate showing through
    stains = np.clip((noise(n, 3.0, seed=4) - 0.62) * 4, 0, 1)      # big dark patches
    oil = np.clip((noise(n, 2.2, lo=3, seed=5) - 0.72) * 6, 0, 1)   # smaller, darker blots
    # forklift tyre tracks: faint dark bands running along x
    tracks = np.exp(-((y - 0.33) / 0.025) ** 2) + np.exp(-((y - 0.41) / 0.025) ** 2)
    tracks *= 0.5 + 0.5 * noise(n, 2.0, seed=6)
    # saw-cut joint on the tile edge (so panels meet in a joint)
    d = np.minimum(np.minimum(x, 1 - x), np.minimum(y, 1 - y)) * 4.0  # metres from the edge
    joint = np.clip(1 - d / 0.006, 0, 1)

    shade = 0.38 + 0.22 * (mottle - 0.5) + 0.10 * (fine - 0.5) + 0.06 * speck
    shade *= 1 - 0.35 * stains - 0.45 * oil - 0.18 * tracks - 0.6 * joint
    albedo = colorize(np.clip(shade, 0, 1), (0, 0, 0), (0.98, 0.96, 0.92))
    height = 0.6 * fine + 0.25 * mottle - 2.0 * joint + 0.3 * speck
    rough = 0.78 - 0.20 * mottle * (1 - stains) - 0.25 * oil + 0.08 * fine  # worn and oily spots shine
    save("concrete_floor", albedo, blur(height, 1), rough, 10.0)


def block_wall(n=1024):
    """Painted concrete block wall, 4 m x 4 m: 0.4 x 0.2 m blocks, recessed mortar, scuffs near the floor."""
    x, y = grid(n)
    bx, by = 0.4 / 4.0, 0.2 / 4.0
    row = np.floor(y / by)
    xo = (x + (row % 2) * bx / 2) % 1.0
    u = (xo % bx) / bx
    v = (y % by) / by
    mortar = np.clip(1 - np.minimum(np.minimum(u, 1 - u) * bx * 4, np.minimum(v, 1 - v) * by * 4) / 0.006, 0, 1)
    block_id = np.floor(xo / bx) + row * 37
    tint = (np.sin(block_id * 12.9898) * 43758.5453) % 1.0
    pores = noise(n, 0.6, lo=150, seed=7)
    mottle = noise(n, 2.4, seed=8)
    grime = np.clip((noise(n, 2.8, seed=9) - 0.55) * 3, 0, 1) * 0.5  # patchy dirt (the floor-level dirt is a separate strip)
    shade = 0.62 + 0.04 * (tint - 0.5) + 0.06 * (pores - 0.5) + 0.05 * (mottle - 0.5)
    shade *= 1 - 0.18 * mortar - 0.30 * grime
    albedo = colorize(np.clip(shade, 0, 1), (0, 0, 0), (0.92, 0.93, 0.95))
    height = 0.5 * pores - 1.5 * mortar + 0.1 * tint
    rough = 0.82 + 0.1 * pores - 0.1 * grime
    save("block_wall", albedo, blur(height, 1), rough, 8.0)


def corrugated(n=512):
    """Galvanised corrugated steel sheet, one 1 m tile, ribs running vertically, rust streaks."""
    x, y = grid(n)
    ribs = 0.5 + 0.5 * np.sin(x * 2 * np.pi * 7)  # 7 ribs per metre
    streaks = blur(np.repeat(noise(n, 1.2, lo=8, seed=10)[:1, :], n, 0), 2)  # vertical runs
    streaks = np.clip((streaks * (0.6 + 0.4 * noise(n, 2.0, seed=11)) - 0.45) * 3, 0, 1)
    rust = np.clip((noise(n, 2.5, seed=12) - 0.68) * 5, 0, 1)
    spangle = noise(n, 0.8, lo=40, seed=13)
    base = 0.55 + 0.06 * (spangle - 0.5) + 0.05 * ribs
    col = colorize(np.clip(base, 0, 1), (0, 0, 0), (0.80, 0.83, 0.86))
    rust_col = colorize(noise(n, 1.0, lo=30, seed=14), (0.18, 0.07, 0.03), (0.45, 0.20, 0.08))
    albedo = col * (1 - 0.35 * streaks[..., None])
    albedo = albedo * (1 - rust[..., None]) + rust_col * rust[..., None]
    height = 3.0 * ribs + 0.15 * spangle + 0.2 * rust
    rough = 0.42 + 0.2 * spangle + 0.25 * streaks + 0.4 * rust
    save("corrugated", albedo, height, rough, 6.0)


def painted_steel(n=512):
    """Light, worn paint on steel, 1 m tile. Tinted per object in the game (racks blue, beams orange...)."""
    chips = np.clip((noise(n, 1.4, lo=6, seed=15) - 0.72) * 8, 0, 1)
    scratches = np.clip((noise(n, 0.4, lo=120, seed=16) - 0.83) * 6, 0, 1)
    grime = noise(n, 2.6, seed=17)
    paint = 0.85 + 0.12 * (noise(n, 1.0, lo=20, seed=18) - 0.5) - 0.30 * grime
    bare = 0.22
    shade = paint * (1 - chips) + bare * chips
    shade = shade * (1 - 0.4 * scratches) + 0.35 * scratches
    albedo = colorize(np.clip(shade, 0, 1), (0, 0, 0), (1, 1, 1))
    height = 0.6 * (1 - chips) - 0.4 * scratches + 0.1 * grime
    rough = 0.55 + 0.15 * grime + 0.1 * chips - 0.15 * scratches
    save("painted_steel", albedo, blur(height, 1), rough, 6.0)


def plywood(n=512):
    """Plywood sheet for crates, 1.2 m tile: long grain along x, knots, edge dirt."""
    x, y = grid(n)
    warp = noise(n, 2.4, seed=19)
    grain = 0.5 + 0.5 * np.sin((y * 28 + warp * 4 + 0.15 * noise(n, 1.5, lo=4, seed=40)) * 2 * np.pi)
    grain = grain ** 3
    fibres = noise(n, 0.6, lo=100, seed=20)
    knots = np.clip((noise(n, 1.8, lo=5, seed=21) - 0.85) * 10, 0, 1)
    tone = noise(n, 2.8, seed=22)
    shade = 0.58 + 0.16 * (tone - 0.5) - 0.18 * grain + 0.08 * (fibres - 0.5) - 0.35 * knots
    albedo = colorize(np.clip(shade, 0, 1), (0.0, 0.0, 0.0), (0.95, 0.70, 0.45))
    height = 0.4 * grain + 0.3 * fibres - 0.5 * knots
    rough = 0.80 + 0.1 * fibres
    save("plywood", albedo, height, rough, 6.0)


def cardboard(n=512):
    """Brown corrugated cardboard, 1 m tile, with tape bands and printed-label patches."""
    x, y = grid(n)
    fibre = noise(n, 0.7, lo=80, seed=23)
    tone = noise(n, 2.5, seed=24)
    flutes = 0.5 + 0.5 * np.sin(y * 2 * np.pi * 160)
    tape = (np.abs(x - 0.5) < 0.04).astype(float)
    shade = 0.50 + 0.06 * (tone - 0.5) + 0.05 * (fibre - 0.5)
    albedo = colorize(np.clip(shade, 0, 1), (0, 0, 0), (0.86, 0.62, 0.38))
    tape_col = colorize(np.full((n, n), 0.75), (0, 0, 0), (0.92, 0.80, 0.55))
    albedo = albedo * (1 - tape[..., None]) + tape_col * tape[..., None]
    height = 0.2 * flutes + 0.3 * fibre + 0.5 * tape
    rough = 0.88 - 0.45 * tape
    save("cardboard", albedo, blur(height, 1), rough, 4.0)


def asphalt(n=1024):
    """Outdoor yard surface, 4 m tile: aggregate, patches, cracks."""
    stones = noise(n, 0.4, lo=150, seed=25)
    mottle = noise(n, 2.6, seed=26)
    patch = np.clip((noise(n, 3.0, seed=27) - 0.6) * 5, 0, 1)
    crack_src = noise(n, 1.6, lo=4, seed=28)
    crack = np.clip(1 - np.abs(crack_src - 0.5) / 0.006, 0, 1) * (noise(n, 2.0, seed=29) > 0.55)
    shade = 0.20 + 0.10 * (stones - 0.5) + 0.05 * (mottle - 0.5) - 0.06 * patch - 0.12 * crack
    albedo = colorize(np.clip(shade, 0, 1), (0, 0, 0), (1, 1, 1))
    height = 0.8 * stones - 1.2 * crack
    rough = 0.9 - 0.1 * patch
    save("asphalt", albedo, height, rough, 8.0)


def wrap_film(n=512):
    """Shrink-wrapped pallet load seen from outside: cardboard showing through glossy film, 1 m tile."""
    x, y = grid(n)
    wrinkles = noise(n, 1.6, lo=6, seed=30)
    bands = 0.5 + 0.5 * np.sin((y + 0.05 * wrinkles) * 2 * np.pi * 6)
    tone = noise(n, 2.5, seed=31)
    shade = 0.48 + 0.08 * (tone - 0.5) + 0.06 * bands
    albedo = colorize(np.clip(shade, 0, 1), (0, 0, 0), (0.88, 0.70, 0.50))
    height = 0.8 * wrinkles + 0.3 * bands
    rough = 0.25 + 0.2 * wrinkles
    save("wrap_film", albedo, height, rough, 5.0)


def crate_atlas(cell=512):
    """Wooden crate faces for Godot's BoxMesh, whose UVs put the six faces in a 3 x 2 grid.
    Every cell is the same framed plywood panel: edge battens and a diagonal brace, nailed on."""
    n = cell
    x, y = grid(n)
    warp = noise(n, 3.4, seed=41)
    grain = (0.5 + 0.5 * np.sin((y * 9 + x * 0.6 + warp * 2.0) * 2 * np.pi)) ** 2
    grain = 0.6 * grain + 0.4 * (0.5 + 0.5 * np.sin((y * 31 + warp * 5.0) * 2 * np.pi))
    fibres = noise(n, 0.6, lo=60, seed=42)
    tone = noise(n, 2.8, seed=43)
    b = 0.09  # batten width, as a share of the face
    edge = np.minimum(np.minimum(x, 1 - x), np.minimum(y, 1 - y))
    frame = (edge < b).astype(float)
    brace = (np.abs(x - y) < b * 0.75).astype(float) * (1 - frame)
    batten = np.clip(frame + brace, 0, 1)
    # battens: grain runs along each piece, a bit darker and raised
    bgrain = np.where(np.minimum(x, 1 - x) < np.minimum(y, 1 - y), noise(n, 1.0, lo=30, seed=44), fibres)
    nails = np.zeros_like(x)
    for cx in (b / 2, 1 - b / 2):
        for cy in (b / 2, 1 - b / 2, 0.5):
            nails += np.exp(-(((x - cx) ** 2 + (y - cy) ** 2) / (0.006 ** 2)))
            nails += np.exp(-(((x - cy) ** 2 + (y - cx) ** 2) / (0.006 ** 2)))
    nails = np.clip(nails, 0, 1)
    gap = np.clip(1 - np.abs(edge - b) / 0.004, 0, 1) + np.clip(1 - (np.abs(np.abs(x - y) - b * 0.75) / 0.004), 0, 1) * (1 - frame)
    dirt = np.clip((noise(n, 2.6, seed=45) - 0.5) * 2, 0, 1) * (1 - edge * 2) ** 2  # grubby near the edges
    shade = 0.60 + 0.12 * (tone - 0.5) - 0.12 * grain + 0.03 * (fibres - 0.5)
    shade = shade * (1 - batten) + (0.47 + 0.06 * (bgrain - 0.5) - 0.06 * grain) * batten
    shade *= 1 - 0.55 * np.clip(gap, 0, 1) - 0.25 * dirt
    albedo = colorize(np.clip(shade, 0, 1), (0, 0, 0), (0.92, 0.68, 0.44))
    albedo = albedo * (1 - nails[..., None]) + 0.12 * nails[..., None]
    height = 0.3 * grain + 0.2 * fibres + 2.0 * batten - 1.0 * np.clip(gap, 0, 1) + 0.5 * nails
    rough = 0.82 + 0.08 * fibres - 0.4 * nails
    tile = lambda a: np.concatenate([np.concatenate([a, a, a], 1)] * 2, 0)
    save("crate", tile(albedo), tile(blur(height, 1)), tile(rough), 8.0)


def camo(name, palette, n=512):
    """Original four-tone blotch camouflage on woven fabric, 0.6 m tile (uniforms)."""
    x, y = grid(n)
    a = noise(n, 3.2, lo=2, seed=50)
    b = noise(n, 3.0, lo=3, seed=51)
    c = noise(n, 2.6, lo=5, seed=52)
    idx = np.zeros((n, n), int)
    idx[a > 0.55] = 1
    idx[(b > 0.6) & (idx == 0)] = 2
    idx[c > 0.66] = 3
    pal = np.array(palette, float)
    albedo = pal[idx]
    weave = 0.5 + 0.25 * np.sin(x * 2 * np.pi * 180) + 0.25 * np.sin(y * 2 * np.pi * 180)
    fibre = noise(n, 0.5, lo=100, seed=53)
    wear = noise(n, 2.4, seed=54)
    albedo = albedo * (0.9 + 0.12 * weave[..., None] + 0.08 * (fibre[..., None] - 0.5)) * (0.92 + 0.12 * wear[..., None])
    height = 0.6 * weave + 0.4 * fibre
    rough = 0.88 + 0.06 * fibre
    save(name, albedo, height, rough, 2.5)


def cordura(n=512):
    """Heavy nylon for vests and pouches, 0.4 m tile: coarse weave, webbing rows, scuffs. Tinted in game."""
    x, y = grid(n)
    weave = 0.5 + 0.25 * np.sign(np.sin(x * 2 * np.pi * 110)) * np.sign(np.sin(y * 2 * np.pi * 110))
    webbing = (np.sin(y * 2 * np.pi * 10) > 0.55).astype(float)   # MOLLE-style straps
    scuff = np.clip((noise(n, 1.8, lo=4, seed=55) - 0.7) * 4, 0, 1)
    fibre = noise(n, 0.5, lo=120, seed=56)
    shade = 0.75 + 0.06 * weave - 0.10 * webbing + 0.15 * scuff + 0.05 * (fibre - 0.5)
    albedo = colorize(np.clip(shade, 0, 1), (0, 0, 0), (1, 1, 1))
    height = 0.4 * weave + 1.2 * webbing + 0.2 * fibre
    rough = 0.82 - 0.1 * webbing + 0.08 * scuff
    save("cordura", albedo, blur(height, 1), rough, 3.0)


def skin(n=256):
    """Skin, 0.15 m tile: pores and slight blotchiness. Tinted in game."""
    pores = noise(n, 0.4, lo=60, seed=57)
    blotch = noise(n, 2.8, seed=58)
    shade = 0.92 + 0.06 * (blotch - 0.5) - 0.04 * (pores > 0.7)
    albedo = colorize(np.clip(shade, 0, 1), (0, 0, 0), (1, 1, 1))
    height = 0.5 * pores
    rough = 0.55 + 0.1 * pores
    save("skin", albedo, height, rough, 1.0)


if __name__ == "__main__":
    concrete_floor()
    block_wall()
    corrugated()
    painted_steel()
    plywood()
    cardboard()
    asphalt()
    wrap_film()
    crate_atlas()
    camo("camo_urban", [(0.27, 0.30, 0.34), (0.19, 0.22, 0.27), (0.34, 0.36, 0.39), (0.13, 0.15, 0.18)])
    camo("camo_desert", [(0.50, 0.42, 0.30), (0.40, 0.33, 0.23), (0.58, 0.51, 0.38), (0.30, 0.25, 0.18)])
    cordura()
    skin()
