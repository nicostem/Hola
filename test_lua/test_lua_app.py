"""Teste l'app Lua des lunettes (assets/frame_app.lua) dans l'émulateur Halo :
écrans pixel art (zoom, palette propre), gestes (triple clic, tête levée /
baissée), photo, micro."""
import asyncio, pathlib, time
import numpy as np
from brilliant_msg import TxSprite
from halo_emulator import EmulatorBrilliantMsg, HaloEmulator

import os, sys, tempfile
ROOT = pathlib.Path(__file__).resolve().parents[1]
LUA = str(ROOT / "assets" / "frame_app.lua")
if os.environ.get("HALO_MIN"):  # tester la version allégée, celle qu'envoie l'app
    sys.path.insert(0, str(ROOT / "tools"))
    from minify_lua import minify
    LUA = os.path.join(tempfile.mkdtemp(), "frame_app.lua")
    open(LUA, "w", encoding="utf-8").write(minify(open(ROOT / "assets" / "frame_app.lua", encoding="utf-8").read()))


def lit(emu):
    return sum(1 for px in emu.get_framebuffer().getdata() if px[0] + px[1] + px[2] > 60)


def color_at(emu, x, y):
    return emu.get_framebuffer().getpixel((x, y))[:3]


def item(x, y, color=0, scale=1, own=False):
    return bytes([x >> 8, x & 255, y >> 8, y & 255, 0, 0, 0, 0, color, (scale - 1) | (0x10 if own else 0)])


def arc(cx, cy, r, a0, a1, color=0, th=3):
    h = ((a0 // 2) << 8) | (a1 // 2)
    return bytes([cx >> 8, cx & 255, cy >> 8, cy & 255, r >> 8, r & 255, h >> 8, h & 255, color, 0x40 | (th - 1)])


def rect(x, y, w, h, color=0):
    return bytes([x >> 8, x & 255, y >> 8, y & 255, w >> 8, w & 255, h >> 8, h & 255, color, 0x20])


def tone(sec, rate=16000):
    t = np.arange(int(sec * rate)) / rate
    return (0.3 * np.sin(2 * np.pi * 300 * t) * 32767).astype("<i2").tobytes()


async def start(emu, prints=None):
    f = EmulatorBrilliantMsg(emu)
    await f.connect()
    await f.upload_stdlua_libs(lib_names=["data", "code", "audio", "camera"])
    await f.upload_frame_app(LUA, "frame_app.lua")
    if prints is not None:  # avant le lancement : impossible ensuite (Lua occupé)
        f.attach_print_response_handler(prints.append)
    await f.start_frame_app("frame_app")
    await asyncio.sleep(0.5)
    return f


def test_ecrans_et_gestes(tmp_path):
    emu = HaloEmulator(sandbox_dir=tmp_path, print_handler=None)
    prints, inputs = [], []

    async def main():
        f = await start(emu, prints)
        f.register_data_response_handler(inputs, [0x50], lambda d: inputs.append(d[1]))

        # 1) un rectangle blanc 1 bit 60x20 + un sprite 16 couleurs 4x4 rouge zoomé x4
        w, h = 60, 20
        mono = TxSprite(width=w, height=h, num_colors=2,
                        palette_data=bytes([0, 0, 0, 255, 255, 255]),
                        pixel_data=bytes([1]) * (w * h)).pack()
        rgb = TxSprite(width=4, height=4, num_colors=16,
                       palette_data=bytes([0, 0, 0, 255, 0, 0] + [0] * 42),
                       pixel_data=bytes([1]) * 16).pack()
        # + un rectangle plein vert 10x10 dessiné par les lunettes (sans sprite), placé entre les deux
        await f.send_message(0x40, bytes([0xFF, 3]) + item(40, 100) + rect(200, 40, 10, 10, 9)
                             + item(150, 150, scale=4, own=True))
        await f.send_message(0x40, mono)
        await f.send_message(0x40, rgb)
        await asyncio.sleep(1.0)
        assert lit(emu) >= w * h + 16 * 16 * 0.9 + 90, lit(emu)
        r, g, b = color_at(emu, 160, 160)
        assert r > 200 and g < 60 and b < 60, (r, g, b)
        r, g, b = color_at(emu, 205, 45)
        assert g > 200 and r < 60, (r, g, b)

        # 1b) anneau complet + arc jaune en haut (de -30° à +30°)
        await f.send_message(0x40, bytes([0xFF, 2]) + arc(128, 128, 120, 0, 358, 1) + arc(128, 128, 110, 330, 30, 7, th=5))
        await asyncio.sleep(1.0)
        r, g, b = color_at(emu, 128, 18)
        assert r > 200 and g > 200 and b < 80, ('arc jaune', r, g, b)
        r, g, b = color_at(emu, 128, 248)
        assert 90 < r < 170 and abs(r - g) < 20, ('anneau gris', r, g, b)
        r, g, b = color_at(emu, 128, 128)
        assert r + g + b < 30, ('centre vide', r, g, b)

        # 2) effacement
        await f.send_message(0x42, b"\x00")
        await asyncio.sleep(0.4)
        assert lit(emu) == 0, lit(emu)

        # 3) clic, puis triple clic (= double clic + clic), puis double clic seul
        emu.inject_button_single(); await asyncio.sleep(0.4)
        emu.inject_button_double(); await asyncio.sleep(0.2)
        emu.inject_button_single(); await asyncio.sleep(0.4)
        emu.inject_button_double(); await asyncio.sleep(1.4)
        assert inputs[:3] == [1, 8, 2], inputs

        # 4) tête levée / baissée (le menu active le mode « tête »)
        inputs.clear()
        emu.set_imu_direction(pitch=0.0, roll=0.0, heading=0.0)
        await f.send_message(0x43, bytes([1, 18, 0]))
        await asyncio.sleep(0.5)
        emu.set_imu_direction(pitch=30.0, roll=0.0, heading=0.0); await asyncio.sleep(0.4)
        emu.set_imu_direction(pitch=0.0, roll=0.0, heading=0.0); await asyncio.sleep(0.4)
        emu.set_imu_direction(pitch=-30.0, roll=0.0, heading=0.0); await asyncio.sleep(0.4)
        emu.set_imu_direction(pitch=0.0, roll=0.0, heading=0.0); await asyncio.sleep(0.4)
        assert inputs == [6, 7], inputs
        # mode « tête » coupé : plus rien
        await f.send_message(0x43, bytes([0, 18, 0]))
        await asyncio.sleep(0.3)
        emu.set_imu_direction(pitch=30.0, roll=0.0, heading=0.0); await asyncio.sleep(0.5)
        assert inputs == [6, 7], inputs

        # 5) son (ne doit pas planter)
        await f.send_message(0x45, bytes([1]))
        await asyncio.sleep(0.3)
        await f.stop_frame_app()

    asyncio.run(main())
    err = emu.get_error(); emu.stop()
    assert err is None, err
    assert not any('bitmap' in p for p in prints), prints


def test_photo(tmp_path):
    emu = HaloEmulator(sandbox_dir=tmp_path, print_handler=None)
    prints, chunks, done = [], [], []

    async def main():
        f = await start(emu, prints)
        f.register_data_response_handler(chunks, [0x07], lambda d: chunks.append(bytes(d[1:])))
        f.register_data_response_handler(done, [0x08], lambda d: done.append(bytes(d[1:])))
        await f.send_message(0x43, bytes([0, 18, 1]))  # caméra allumée
        await asyncio.sleep(0.5)
        await f.send_message(0x44, bytes([3]))
        for _ in range(100):
            if done:
                break
            await asyncio.sleep(0.1)
        assert done, prints
        jpeg = b"".join(chunks) + done[0]
        assert jpeg[:2] == b"\xff\xd8", jpeg[:4]
        await f.stop_frame_app()

    asyncio.run(main())
    err = emu.get_error(); emu.stop()
    assert err is None, err


def test_micro(tmp_path):
    emu = HaloEmulator(sandbox_dir=tmp_path, print_handler=None)
    audio = []

    async def main():
        f = await start(emu)
        f.register_data_response_handler(audio, [0x05], lambda d: audio.append(len(d) - 1))
        await f.send_message(0x30, bytes([1, 16, 16, 10, 1]))
        emu.inject_microphone_data(tone(0.5)); await asyncio.sleep(1.5)
        assert sum(audio) >= 15000, sum(audio)
        await f.send_message(0x30, bytes([0]))
        await asyncio.sleep(0.5)
        await f.stop_frame_app()

    asyncio.run(main())
    err = emu.get_error(); emu.stop()
    assert err is None, err


def test_minuteur_et_batterie(tmp_path):
    emu = HaloEmulator(sandbox_dir=tmp_path, print_handler=None)
    emu.set_battery_level(42)
    prints, batt = [], []

    async def main():
        f = await start(emu, prints)
        f.register_data_response_handler(batt, [0x53], lambda d: batt.append(bytes(d[1:])))
        await asyncio.sleep(4.5)
        assert batt and batt[0][0] == 42, batt
        # compte à rebours 1:05 : un badge orange en bas de l'écran
        await f.send_message(0x46, bytes([1, 0, 65, 0]))
        await asyncio.sleep(0.4)
        orange = sum(1 for x in range(80, 176) for y in range(220, 240) if color_at(emu, x, y)[0] > 200 and color_at(emu, x, y)[2] < 80)
        assert orange > 20, orange
        # il survit à un nouvel écran (redessiné aussitôt)
        await f.send_message(0x40, bytes([0xFF, 1]) + rect(10, 10, 20, 20, 0))
        await asyncio.sleep(0.4)
        orange2 = sum(1 for x in range(80, 176) for y in range(220, 240) if color_at(emu, x, y)[0] > 200 and color_at(emu, x, y)[2] < 80)
        assert orange2 > 20, orange2
        # arrêt : le badge disparaît
        await f.send_message(0x46, bytes([0, 0, 0, 0]))
        await asyncio.sleep(0.3)
        lit = sum(1 for x in range(80, 176) for y in range(220, 240) if sum(color_at(emu, x, y)) > 60)
        assert lit == 0, lit
        await f.send_message(0x45, bytes([1, 10, 4]))  # son très court et doux
        await asyncio.sleep(0.2)
        assert not [p for p in prints if 'error' in p.lower() or 'attempt' in p], prints
        await f.stop_frame_app()

    asyncio.run(main())
    err = emu.get_error(); emu.stop()
    assert err is None, err


def test_veille(tmp_path):
    emu = HaloEmulator(sandbox_dir=tmp_path, print_handler=None)
    prints, inputs = [], []

    async def main():
        f = await start(emu, prints)
        f.register_data_response_handler(inputs, [0x50], lambda d: inputs.append(d[1]))
        emu.set_imu_direction(pitch=0.0, roll=0.0, heading=0.0)
        await f.send_message(0x47, bytes([1, 4]))  # veille après 5 s, réveil dès 4°
        await asyncio.sleep(6.0)
        emu.set_imu_direction(pitch=1.0, roll=0.0, heading=0.0)  # trop léger
        await asyncio.sleep(0.5)
        assert 9 not in inputs, inputs
        emu.set_imu_direction(pitch=6.0, roll=0.0, heading=0.0)  # petit mouvement de tête
        await asyncio.sleep(0.6)
        assert 9 in inputs, inputs
        # endormi de nouveau puis un clic : il rallume seulement
        inputs.clear()
        await asyncio.sleep(5.8)
        emu.press_button() if hasattr(emu, 'press_button') else None
        await asyncio.sleep(0.6)
        await f.stop_frame_app()

    asyncio.run(main())
    err = emu.get_error(); emu.stop()
    assert err is None, err


def test_cache_diag_boussole(tmp_path):
    emu = HaloEmulator(sandbox_dir=tmp_path, print_handler=None)
    prints, diag = [], []

    def stored(x, y, slot, scale=4):
        return bytes([x >> 8, x & 255, y >> 8, y & 255, 0, 0, 0x80 | (slot >> 8), slot & 255, 0, (scale - 1) | 0x10])

    def cached(x, y, slot, scale=4):
        return bytes([x >> 8, x & 255, y >> 8, y & 255, slot >> 8, slot & 255, 0, 0, 0, 0x80 | (scale - 1) | 0x10])

    async def main():
        f = await start(emu, prints)
        f.register_data_response_handler(diag, [0x55], lambda d: diag.append(bytes(d[1:]).decode()))
        red = TxSprite(width=4, height=4, num_colors=16,
                       palette_data=bytes([0, 0, 0, 255, 0, 0] + [0] * 42),
                       pixel_data=bytes([1]) * 16).pack()
        # 1er écran : le dessin est envoyé et rangé dans la case 3
        await f.send_message(0x40, bytes([0xFF, 1]) + stored(40, 40, 3))
        await f.send_message(0x40, red)
        await asyncio.sleep(0.6)
        assert color_at(emu, 45, 45)[0] > 200
        # 2e écran : seulement l'en-tête, le dessin vient du cache, ailleurs
        await f.send_message(0x40, bytes([0xFF, 1]) + cached(150, 150, 3))
        await asyncio.sleep(0.6)
        assert color_at(emu, 155, 155)[0] > 200, color_at(emu, 155, 155)
        assert sum(color_at(emu, 45, 45)) < 30
        # état des composants
        await f.send_message(0x48, b"\x00")
        await asyncio.sleep(0.5)
        assert diag and 'fw=' in diag[0] and 'cache=1' in diag[0], diag
        assert not [p for p in prints if 'error' in p.lower() or 'cache:' in p], prints
        await f.stop_frame_app()

    asyncio.run(main())
    err = emu.get_error(); emu.stop()
    assert err is None, err
