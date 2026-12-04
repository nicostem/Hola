-- Hola : l'app unique qui tourne sur les lunettes Brilliant Labs Halo.
--
-- Les lunettes ne réfléchissent pas : elles affichent ce que le téléphone
-- leur envoie (écrans déjà dessinés en pixel art), envoient le micro et les
-- photos au téléphone, jouent la voix et remontent les gestes (bouton, tap,
-- tête levée / baissée). Tout le traitement est sur le téléphone, sans token.
--
-- Téléphone -> lunettes
--   0x30 LISTEN  : [on, rate_khz, bit_depth, gain+10, aec]
--   0x31 SPEAKER : [on, rate_khz, volume, gain_db, interval_ms, canaux, budget]
--   0x40 SCREEN  : en-tête 0xFF (efface l'écran) ou 0xFE (dessine par-dessus),
--                  nb_éléments, puis par élément x(u16) y(u16) l(u16) h(u16) couleur(u8) options(u8)
--                  options : bits 0-3 = zoom - 1, bit 4 = palette propre au sprite,
--                  bit 5 = rectangle plein l x h dessiné ici (pas de sprite),
--                  bit 6 = arc dessiné ici : x, y = centre, l = rayon,
--                          h = (début/2) << 8 | (fin/2) en degrés (0 = haut, sens horaire),
--                          épaisseur = zoom (pas de sprite).
--                  Ensuite un TxSprite par élément qui n'est pas un rectangle, dans l'ordre.
--   0x41 STATUS  : TxCode 0 rien, 1 écoute, 2 réflexion, 3 pause, 4 erreur, 5 parle
--   0x42 CLEAR   : efface l'écran
--   0x43 MODE    : [tête_on, seuil_degrés, caméra_on]
--   0x44 PHOTO   : [qualité 0..4]
--   0x45 SOUND   : [n° de son, volume 0..100, durée/10 ms] (1 blip, 2 pickup, 3 powerup, 4 hit, 5 jump)
--   0x46 TIMER   : [on, restant (u16, secondes), en pause] petit compte à rebours en bas de l'écran
--   0x47 SLEEP   : [délai / 5 s (0 = jamais), seuil de mouvement en degrés] veille de l'écran
--   0x48 DIAG    : demande l'état des composants (réponse 0x55)
-- Lunettes -> téléphone
--   0x05 / 0x06  : audio micro (non final / final)
--   0x07 / 0x08  : photo JPEG (non final / final)
--   0x50 INPUT   : [geste] 1 clic, 2 double clic, 3 appui long, 4 tap, 5 double tap,
--                  6 tête levée, 7 tête baissée, 8 triple clic, 9 réveil (après la veille)
--   0x52 MIC     : [état] 0 arrêté, 1 en écoute, 2 pris par le téléphone (LE Audio)
--   0x53 BATTERY : [niveau 0..100, en charge 0/1]
--   0x55 DIAG    : texte "clé=valeur;..." (firmware, mémoire, capteurs...)

local data = require('data.min')
local code = require('code.min')
local audio = require('audio.min')
local camera = require('camera.min')

local MSG_LISTEN, MSG_SPEAKER = 0x30, 0x31
local MSG_SCREEN, MSG_STATUS, MSG_CLEAR = 0x40, 0x41, 0x42
local MSG_MODE, MSG_PHOTO, MSG_SOUND, MSG_TIMER, MSG_SLEEP = 0x43, 0x44, 0x45, 0x46, 0x47
local MSG_DIAG, MSG_DIAG_OUT = 0x48, 0x55
local MSG_INPUT, MSG_MIC, MSG_BATTERY = 0x50, 0x52, 0x53

local IN_CLICK, IN_DOUBLE, IN_TRIPLE = 1, 2, 8
local IN_UP, IN_DOWN = 6, 7

local STATUS_COLORS = { [1] = 0x2BD97C, [2] = 0xFFC93C, [3] = 0xE5484D, [4] = 0xFF00FF, [5] = 0x4EA8FF }
local SOUNDS = { 'blip', 'pickup', 'powerup', 'hit', 'jump' }
local QUALITIES = { 'VERY_LOW', 'LOW', 'MEDIUM', 'HIGH', 'VERY_HIGH' }

local listening = false
local mic_wanted = false
local mic_raw = nil
local last_check = 0
local last_mic_state = -1
local last_mic_report = 0
local status = 0
local page = nil
local pending_inputs = {}

-- tête levée / baissée (navigation dans le menu)
local tilt_on = false
local tilt_thr = 18
local neutral = nil
local tilt_state = 0
local last_fire = 0
local last_tilt_check = 0

-- triple clic = double clic suivi d'un clic : le double clic attend un peu
local double_at = nil
local TRIPLE_WINDOW = 0.9

local camera_on = false

-- compte à rebours affiché en bas de l'écran (pendant les autres modes)
local timer_end = nil      -- heure de fin (utc) quand il tourne
local timer_left = 0       -- secondes restantes quand il est en pause
local timer_paused = false
local timer_drawn = ''
local last_batt = -100

-- veille : l'écran s'éteint sans activité, et se rallume au moindre mouvement de tête
local sleep_after = 30
local wake_thr = 4
local asleep = false
local last_activity = 0
local last_motion_check = 0
local motion_ref = nil

-- appelé pendant les longs dessins pour ne pas perdre le son du micro
local busy_hook = nil

-- ------------------------------------------------------------------ affichage

local function draw_status()
    local c = STATUS_COLORS[status]
    if c then
        frame.display.circle(128, 9, 5, 0x000000, true)
        frame.display.circle(128, 9, 4, c, true)
    end
end

local function draw_timer(now, force)
    if timer_end == nil and not timer_paused then return end
    local left = timer_paused and timer_left or math.max(0, math.floor(timer_end - now + 0.999))
    local txt = string.format('%d:%02d', left // 60, left % 60)
    if left >= 3600 then txt = string.format('%d:%02d:%02d', left // 3600, (left // 60) % 60, left % 60) end
    if txt == timer_drawn and not force then return end
    timer_drawn = txt
    local w = #txt * 8 + 12
    local x = 128 - w // 2
    frame.display.rect(x, 222, w, 16, 0x000000, true)
    frame.display.rect(x, 222, w, 16, timer_paused and 0x808080 or 0xFFA500, false)
    pcall(frame.display.set_font, 1, 8, 1)
    frame.display.text(txt, x + 7, 226, timer_paused and 0x808080 or 0xFFA500)
end

local function set_timer(raw, now)
    local on = string.byte(raw, 1) == 1
    local left = ((string.byte(raw, 2) or 0) << 8) | (string.byte(raw, 3) or 0)
    timer_paused = on and string.byte(raw, 4) == 1
    if not on then
        if timer_end or timer_left > 0 then frame.display.rect(84, 222, 88, 16, 0x000000, true) end
        timer_end, timer_left, timer_paused, timer_drawn = nil, 0, false, ''
        return
    end
    timer_left = left
    timer_end = (not timer_paused) and (now + left) or nil
    draw_timer(now, true)
end

local function clear_screen()
    frame.display.clear(0x000000)
    page = nil
    timer_drawn = ''
    draw_status()
end

local function u16(s, i) return (string.byte(s, i) << 8) | string.byte(s, i + 1) end

-- palette Halo par défaut (indice 1..15), pour les rectangles
local PALETTE = { 0xFFFFFF, 0x808080, 0xFF0000, 0xFFC0CB, 0x654321, 0x964B00, 0xFFA500, 0xFFFF00,
                  0x006400, 0x00FF00, 0x90EE90, 0x191970, 0x0000CD, 0x87CEEB, 0xF0F8FF }

-- arc de cercle en petits carrés (0° = haut, sens horaire)
local function draw_arc(cx, cy, r, a0, a1, th, rgb)
    if a1 <= a0 then a1 = a1 + 360 end
    local step = math.max(0.4, (th * 0.8) / (r * math.pi / 180))
    local half = th // 2
    local a = a0
    local n = 0
    while a <= a1 do
        local rad = math.rad(a)
        local x = math.floor(cx + r * math.sin(rad) + 0.5) - half
        local y = math.floor(cy - r * math.cos(rad) + 0.5) - half
        frame.display.rect(x + 1, y + 1, th, th, rgb, true)
        a = a + step
        n = n + 1
        if busy_hook and n % 24 == 0 then busy_hook() end
    end
end

-- prochain élément qui attend son sprite (rectangles, arcs et dessins en cache sont dessinés tout de suite)
local function next_sprite_item()
    while page ~= nil and page.next <= page.n do
        local it = page.items[page.next]
        if not it.rect and not it.arc and not it.cached then return it end
        page.next = page.next + 1
    end
    return nil
end

-- petits dessins gardés dans les lunettes (icônes, mascotte...) : envoyés une seule fois
local sprite_cache = {}

local function draw_sprite(it, raw)
    -- TxSprite : width(u16) height(u16) compressed(u8) bpp(u8) num_colors(u8) palette pixels
    local width = u16(raw, 1)
    local bpp = string.byte(raw, 6)
    local num_colors = string.byte(raw, 7)
    local pixels = string.sub(raw, 8 + num_colors * 3)
    local opts = nil
    if it.scale > 1 or it.own then
        opts = {}
        if it.scale > 1 then opts.x_scale = it.scale; opts.y_scale = it.scale end
        if it.own then opts.palette_data = string.sub(raw, 8, 7 + num_colors * 3) end
    end
    local fmt = math.floor(2 ^ bpp)
    local offset = it.own and 0 or it.color
    local ok, err
    if opts then
        ok, err = pcall(frame.display.bitmap, it.x + 1, it.y + 1, width, fmt, offset, pixels, opts)
    else
        ok, err = pcall(frame.display.bitmap, it.x + 1, it.y + 1, width, fmt, offset, pixels)
    end
    if not ok then print('bitmap: ' .. tostring(err)) end
end

local function on_screen_part(raw)
    local first = string.byte(raw, 1)
    if first == 0xFF or first == 0xFE then
        frame.display.power_save(false)
        if first == 0xFF then frame.display.clear(0x000000); timer_drawn = '' end
        if asleep then asleep = false end
        last_activity = frame.time.utc()
        local n = string.byte(raw, 2)
        page = { n = n, next = 1, items = {} }
        for i = 0, n - 1 do
            local b = 3 + i * 10
            local opt = string.byte(raw, b + 9)
            local it = {
                x = u16(raw, b), y = u16(raw, b + 2), w = u16(raw, b + 4), h = u16(raw, b + 6),
                color = string.byte(raw, b + 8),
                scale = (opt & 0x0F) + 1, own = (opt & 0x10) ~= 0, rect = (opt & 0x20) ~= 0,
                arc = (opt & 0x40) ~= 0, cached = (opt & 0x80) ~= 0,
            }
            if it.h >= 0x8000 and not it.rect and not it.arc then it.store = it.h & 0x7FFF end
            page.items[i + 1] = it
            if it.arc then
                local ok, err = pcall(draw_arc, it.x, it.y, it.w, (it.h >> 8) * 2, (it.h & 0xFF) * 2, it.scale,
                    PALETTE[it.color + 1] or 0xFFFFFF)
                if not ok then print('arc: ' .. tostring(err)) end
            elseif it.rect and it.w > 0 and it.h > 0 then
                pcall(frame.display.rect, it.x + 1, it.y + 1, it.w, it.h, PALETTE[it.color + 1] or 0xFFFFFF, true)
            elseif it.cached then
                local raw = sprite_cache[it.w]
                if raw then draw_sprite(it, raw) else print('cache: ' .. it.w) end
            end
        end
        draw_status()
        if next_sprite_item() == nil then page = nil end
        return
    end
    local it = next_sprite_item()
    if it == nil then return end
    page.next = page.next + 1
    if it.store then sprite_cache[it.store] = raw end
    draw_sprite(it, raw)
    if next_sprite_item() == nil then page = nil; collectgarbage('collect') end
end

-- ------------------------------------------------------------------ envoi

local function send_now(payload)
    for _ = 1, 50 do
        if pcall(frame.bluetooth.send, payload) then return true end
        frame.sleep(0.005)
    end
    return false
end

local function wake(now)
    last_activity = now
    if not asleep then return end
    asleep = false
    frame.display.power_save(false)
    pending_inputs[#pending_inputs + 1] = 9 -- le téléphone renvoie l'écran
end

local function queue_input(kind)
    if asleep then -- le premier geste ne fait que rallumer l'écran
        wake(frame.time.utc())
        return
    end
    last_activity = frame.time.utc()
    pending_inputs[#pending_inputs + 1] = kind
end

local function check_sleep(now)
    if now - last_motion_check < 0.15 then return end
    last_motion_check = now
    local ok, d = pcall(frame.imu.direction)
    if ok and d and d.pitch then
        local h = d.heading or 0
        if motion_ref then
            local dh = math.abs(h - motion_ref[3])
            if dh > 180 then dh = 360 - dh end
            local moved = math.abs(d.pitch - motion_ref[1]) + math.abs((d.roll or 0) - motion_ref[2]) + dh / 3
            if moved > wake_thr then
                wake(now)
                motion_ref = { d.pitch, d.roll or 0, h }
            elseif not asleep then
                -- éveillé : la référence suit la tête (seul un vrai mouvement compte)
                motion_ref = { d.pitch, d.roll or 0, h }
            end
        else
            motion_ref = { d.pitch, d.roll or 0, h }
        end
    end
    if not asleep and sleep_after > 0 and now - last_activity > sleep_after then
        asleep = true
        frame.display.power_save(true)
    end
end

local function set_sleep(raw, now)
    sleep_after = (string.byte(raw, 1) or 6) * 5
    wake_thr = math.max(1, string.byte(raw, 2) or 4)
    wake(now)
end

local function send_inputs()
    while #pending_inputs > 0 do
        send_now(string.char(MSG_INPUT, table.remove(pending_inputs, 1)))
    end
end

-- ------------------------------------------------------------------ gestes

local function on_single()
    if double_at ~= nil then
        double_at = nil
        queue_input(IN_TRIPLE)
    else
        queue_input(IN_CLICK)
    end
end

local function on_double()
    double_at = frame.time.utc()
end

local function check_double(now)
    if double_at ~= nil and now - double_at > TRIPLE_WINDOW then
        double_at = nil
        queue_input(IN_DOUBLE)
    end
end

local function check_tilt(now)
    if not tilt_on or now - last_tilt_check < 0.08 then return end
    last_tilt_check = now
    local ok, d = pcall(frame.imu.direction)
    if not ok or d == nil or d.pitch == nil then return end
    local p = d.pitch
    if neutral == nil then neutral = p; return end
    local delta = p - neutral
    local s = 0
    if delta > tilt_thr then s = 1 elseif delta < -tilt_thr then s = -1 end
    if s == 0 then
        if math.abs(delta) < tilt_thr * 0.5 then
            tilt_state = 0
            neutral = neutral * 0.97 + p * 0.03 -- la position "droite" suit doucement la tête
        end
        return
    end
    if s ~= tilt_state then
        tilt_state = s
        last_fire = now
        queue_input(s > 0 and IN_UP or IN_DOWN)
    elseif now - last_fire > 0.9 then -- tête gardée inclinée : on continue de défiler
        last_fire = now
        queue_input(s > 0 and IN_UP or IN_DOWN)
    end
end

local function set_mode(raw)
    local t = (string.byte(raw, 1) or 0) == 1
    tilt_thr = string.byte(raw, 2) or 18
    if t and not tilt_on then neutral = nil; tilt_state = 0 end
    tilt_on = t
    local cam = (string.byte(raw, 3) or 0) == 1
    if cam ~= camera_on then
        camera_on = cam
        pcall(frame.camera.power_save, not cam)
    end
end

-- ------------------------------------------------------------------ micro

local function start_listening(raw)
    mic_raw = raw
    mic_wanted = true
    local rate = (string.byte(raw, 2) or 8) * 1000
    local depth = string.byte(raw, 3) or 16
    local gain = (string.byte(raw, 4) or 10) - 10
    local aec = (string.byte(raw, 5) or 1) == 1
    pcall(frame.microphone.stop)
    local ok, err = pcall(frame.microphone.start,
        { encoder = 'pcm', sample_rate = rate, bit_depth = depth, gain = gain, aec = aec })
    if not ok then print('micro: ' .. tostring(err)) end
    listening = ok
end

local function stop_listening()
    mic_wanted = false
    if listening then
        pcall(audio.stop)
        while true do
            local ok, n = pcall(audio.read_and_send_audio)
            if not ok or n == nil then break end
        end
    end
    pcall(frame.microphone.stop)
    listening = false
end

local function pump_audio()
    if not listening then return end
    for _ = 1, 24 do
        local ok, n = pcall(audio.read_and_send_audio)
        if not ok then print('micro: ' .. tostring(n)); listening = false; return end
        if n == nil then listening = false return end
        if n == 0 then return end
    end
end

busy_hook = pump_audio

local function mic_watchdog(now)
    if now - last_check < 1 then return end
    last_check = now
    if not mic_wanted and last_mic_state == 0 and now - last_mic_report < 3 then return end
    local ok, st = pcall(frame.microphone.status)
    if not ok then st = listening and 'streaming' or 'stopped' end
    if mic_wanted and st ~= 'le_audio' and (not listening or st ~= 'streaming') and mic_raw then
        print('micro relance (' .. tostring(st) .. ')')
        start_listening(mic_raw)
        local ok2, st2 = pcall(frame.microphone.status)
        st = ok2 and st2 or st
    end
    local c = (st == 'streaming' and listening) and 1 or (st == 'le_audio' and 2 or 0)
    if c ~= last_mic_state or now - last_mic_report >= 3 then
        last_mic_state = c
        last_mic_report = now
        send_now(string.char(MSG_MIC, c))
    end
end

-- ------------------------------------------------------------------ haut-parleur et sons

local function speaker(raw)
    if string.byte(raw, 1) == 1 then
        local interval = string.byte(raw, 5) or 0
        if interval > 0 then pcall(frame.bluetooth.connection_interval, interval) end
        local cfg = {
            encoder = 'pcm',
            sample_rate = (string.byte(raw, 2) or 16) * 1000,
            channels = (string.byte(raw, 6) == 2) and 2 or 1,
            bit_depth = 16,
            volume = string.byte(raw, 3) or 70,
            gain = string.byte(raw, 4) or 0,
        }
        local budget = string.byte(raw, 7) or 0
        if budget >= 10 then cfg.budget = budget end
        local ok, err = pcall(frame.speaker.start, cfg)
        if not ok and cfg.budget then -- micrologiciel plus ancien : sans budget
            cfg.budget = nil
            ok, err = pcall(frame.speaker.start, cfg)
        end
        if not ok then print('haut-parleur: ' .. tostring(err)) end
    else
        pcall(frame.speaker.stop)
    end
end

local function play_sound(raw)
    local name = SOUNDS[string.byte(raw, 1) or 1]
    local vol = string.byte(raw, 2) or 30
    local dur = (string.byte(raw, 3) or 15) * 10
    if name and vol > 0 then pcall(frame.sound.play_async, name, { duration_ms = dur, volume = vol }) end
end

-- ------------------------------------------------------------------ photo

local function take_photo(raw)
    local q = QUALITIES[(string.byte(raw, 1) or 3) + 1] or 'HIGH'
    if not camera_on then
        camera_on = true
        pcall(frame.camera.power_save, false)
        frame.sleep(0.3)
    end
    -- cadre blanc immédiat : "clic !"
    frame.display.power_save(false)
    frame.display.rect(20, 20, 216, 216, 0xFFFFFF, false)
    frame.display.rect(22, 22, 212, 212, 0xFFFFFF, false)
    local ok, err = pcall(camera.start_capture, { resolution = 640, quality = q })
    if not ok then print('photo: ' .. tostring(err)) end
end

local function pump_photo()
    if not camera.is_sending() then return end
    local ok, err = pcall(camera.send_pending, 4)
    if not ok then print('photo: ' .. tostring(err)) end
end

-- ------------------------------------------------------------------ boucle

local started_at = 0

local function send_diag(now)
    local parts = {}
    local function add(k, v) parts[#parts + 1] = k .. '=' .. tostring(v) end
    add('fw', frame.FIRMWARE_VERSION or '?')
    add('hw', frame.HARDWARE_VERSION or '?')
    add('tag', frame.GIT_TAG or '?')
    add('mem', math.floor(collectgarbage('count')))
    add('up', math.floor(now - started_at))
    local ok, lvl = pcall(frame.battery_level); add('bat', ok and math.floor(lvl or -1) or -1)
    local ok2, chg = pcall(frame.battery_charging); add('chg', (ok2 and chg) and 1 or 0)
    local ok3, d = pcall(frame.imu.direction)
    add('imu', ok3 and d and d.pitch and string.format('%d,%d,%d', math.floor(d.pitch), math.floor(d.roll or 0), math.floor(d.heading or 0)) or 'err')
    add('cam', frame.camera and 1 or 0)
    add('mic', frame.microphone and 1 or 0)
    add('spk', frame.speaker and 1 or 0)
    add('snd', frame.sound and 1 or 0)
    add('disp', frame.display and 1 or 0)
    add('cache', (function() local n = 0 for _ in pairs(sprite_cache) do n = n + 1 end return n end)())
    add('sleep', sleep_after)
    add('asleep', asleep and 1 or 0)
    add('micon', listening and 1 or 0)
    send_now(string.char(MSG_DIAG_OUT) .. table.concat(parts, ';'))
end

local function handle_messages()
    for _, item in ipairs(data.process_raw_items()) do
        local flag, raw = item[1], item[2]
        if flag == MSG_SCREEN then
            on_screen_part(raw)
        elseif flag == MSG_LISTEN then
            if string.byte(raw, 1) == 1 then start_listening(raw) else stop_listening() end
        elseif flag == MSG_SPEAKER then
            speaker(raw)
        elseif flag == MSG_STATUS then
            status = code.parse_code(raw).value
            draw_status()
        elseif flag == MSG_CLEAR then
            clear_screen()
        elseif flag == MSG_MODE then
            set_mode(raw)
        elseif flag == MSG_PHOTO then
            take_photo(raw)
        elseif flag == MSG_SOUND then
            play_sound(raw)
        elseif flag == MSG_TIMER then
            set_timer(raw, frame.time.utc())
        elseif flag == MSG_SLEEP then
            set_sleep(raw, frame.time.utc())
        elseif flag == MSG_DIAG then
            send_diag(frame.time.utc())

        end
    end
end

local function send_battery(now)
    if now - last_batt < 60 then return end
    last_batt = now
    local ok, lvl = pcall(frame.battery_level)
    local ok2, chg = pcall(frame.battery_charging)
    if ok and lvl then
        send_now(string.char(MSG_BATTERY, math.max(0, math.min(100, math.floor(lvl))), (ok2 and chg) and 1 or 0))
    end
end

local function app_loop()
    frame.display.power_save(false)
    frame.button.single(on_single)
    frame.button.double(on_double)
    frame.button.long(function() queue_input(3) end)
    frame.imu.tap_callback(function(kind)
        queue_input(kind == 'single' and 4 or 5)
    end)

    clear_screen()
    last_activity = frame.time.utc()
    started_at = frame.time.utc()
    last_batt = frame.time.utc() - 56 -- premier niveau de batterie 4 s après le démarrage
    print('Hola pret')

    while true do
        local rc, err = pcall(function()
            local now = frame.time.utc()
            handle_messages()
            check_double(now)
            check_tilt(now)
            send_inputs()
            pump_audio()
            pump_photo()
            mic_watchdog(now)
            draw_timer(now, false)
            send_battery(now)
            check_sleep(now)
            frame.sleep(0.005)
        end)
        if rc == false then
            print(err)
            pcall(frame.microphone.stop)
            pcall(frame.speaker.stop)
            pcall(frame.camera.power_save, true)
            frame.display.clear(0x000000)
            break
        end
    end
end

app_loop()
