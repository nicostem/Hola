"""Rejoue les écrans enregistrés par test/screenshots_test.dart dans l'émulateur
Halo officiel, avec la vraie app des lunettes (assets/frame_app.lua), et
enregistre ce qu'on voit dans le rond de l'écran.

python tools/render_halo_screens.py build/halo_screens screenshots
"""
import asyncio, pathlib, sys, tempfile, time

from PIL import Image, ImageDraw, ImageFont
from halo_emulator import EmulatorBrilliantMsg, HaloEmulator

ROOT = pathlib.Path(__file__).resolve().parents[1]
LUA = str(ROOT / "assets" / "frame_app.lua")
SCALE = 3


def read_messages(path):
    data = path.read_bytes()
    out, i = [], 0
    while i < len(data):
        code, n = data[i], (data[i + 1] << 8) | data[i + 2]
        out.append((code, data[i + 3:i + 3 + n]))
        i += 3 + n
    return out


def lens(fb):
    """Écran 256x256 agrandi, dans un rond façon verre de lunettes."""
    size = 256 * SCALE
    pad = 18
    img = Image.new("RGB", (size + 2 * pad, size + 2 * pad), (24, 20, 34))
    screen = fb.convert("RGB").resize((size, size), Image.NEAREST)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, size - 1, size - 1), fill=255)
    img.paste(screen, (pad, pad), mask)
    d = ImageDraw.Draw(img)
    d.ellipse((pad - 6, pad - 6, pad + size + 5, pad + size + 5), outline=(90, 80, 120), width=6)
    return img


async def wait_stable(emu, timeout=6.0):
    last, since, t0 = None, time.monotonic(), time.monotonic()
    while time.monotonic() - t0 < timeout:
        await asyncio.sleep(0.15)
        cur = emu.get_framebuffer().tobytes()
        if cur != last:
            last, since = cur, time.monotonic()
        elif time.monotonic() - since > 0.6:
            break


async def main(src, dst):
    dst.mkdir(parents=True, exist_ok=True)
    prints = []
    emu = HaloEmulator(sandbox_dir=pathlib.Path(tempfile.mkdtemp()), print_handler=None)
    f = EmulatorBrilliantMsg(emu)
    await f.connect()
    await f.upload_stdlua_libs(lib_names=["data", "code", "audio", "camera"])
    await f.upload_frame_app(LUA, "frame_app.lua")
    f.attach_print_response_handler(prints.append)
    await f.start_frame_app("frame_app")
    await asyncio.sleep(0.5)

    shots = []
    for path in sorted(src.glob("*.bin")):
        await f.send_message(0x41, bytes([0, 0]))  # pas de point d'état
        await f.send_message(0x42, b"\x00")
        await asyncio.sleep(0.2)
        for code, payload in read_messages(path):
            await f.send_message(code, payload)
        await wait_stable(emu)
        out = lens(emu.get_framebuffer())
        out.save(dst / f"halo_{path.stem}.png")
        shots.append((path.stem, out))
        print("ok", path.stem, flush=True)

    await f.stop_frame_app()
    err = emu.get_error()
    emu.stop()
    errs = [p for p in prints if "bitmap" in p or "rror" in p]
    if err or errs:
        print("ERREURS :", err, errs)

    # planche de toutes les vues
    if shots:
        thumb = 300
        cols = 4
        rows = (len(shots) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * (thumb + 20) + 20, rows * (thumb + 54) + 20), (16, 12, 26))
        d = ImageDraw.Draw(sheet)
        try:
            font = ImageFont.truetype(str(ROOT / "assets/fonts/PixelifySans.ttf"), 20)
        except Exception:
            font = ImageFont.load_default()
        for k, (name, im) in enumerate(shots):
            x = 20 + (k % cols) * (thumb + 20)
            y = 20 + (k // cols) * (thumb + 54)
            sheet.paste(im.resize((thumb, thumb), Image.LANCZOS), (x, y))
            d.text((x + 6, y + thumb + 8), name[3:].replace("_", " "), fill=(200, 190, 230), font=font)
        sheet.save(dst / "halo_planche.png")


if __name__ == "__main__":
    asyncio.run(main(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])))
