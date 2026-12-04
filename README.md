<p align="center"><img src="docs/img/icon.png" width="112" alt="Hola icon"></p>
<h1 align="center">Hola</h1>
<p align="center">
  <i>The all-in-one companion app for Brilliant Labs Halo glasses</i><br>
  <i>L'app compagnon tout-en-un des lunettes Brilliant Labs Halo</i>
</p>

<p align="center">
  <a href="../../releases/latest"><b>⬇️ Download the APK</b></a> ·
  <a href="#français">🇫🇷 Français</a> ·
  <a href="#privacy">🔒 Privacy</a>
</p>

<p align="center"><img src="docs/img/banner.png" alt="Hola on the Halo display"></p>

**Free. No account. No AI tokens. Everything runs on your phone.**
Hola turns the Halo into a pocket assistant with ~20 modes, all in a cozy pixel-art style. Speech recognition, translation, image recognition and summaries run **on-device** (Parakeet, Silero VAD, ML Kit, Gemini Nano). Nothing you say or see is sent to a server.

> ⚠️ Hola is an independent community project, still in testing. It is not affiliated with Brilliant Labs.

## Modes

| | Mode | What it does |
|---|---|---|
| 🔔 | **Notifications** | Messages from the apps you choose, with a soft ping and unread counter |
| 📞 | **Calls** | Incoming caller on the glasses, answer or decline with a click |
| 💬 | **Translate** | 24 languages heard around you, translated and spoken in your ear |
| 📝 | **Subtitles** | Live captions of what people say |
| 📖 | **Read** | One click translates the text you're looking at |
| 👁️ | **What's that?** | One click names the plant, animal, dish or object in front of you |
| 🔳 | **Scanner** | QR codes (links, Wi-Fi passwords) and foreign prices converted to euros (ECB rates) |
| 🧐 | **Fact-o-meter** | Checks what's being said, with a gauge |
| 💡 | **Topics** | Conversation starters, real anecdotes and follow-ups |
| 🧠 | **Memory** | Remembers faces and names (encrypted, on the phone) |
| 🗂️ | **Meeting** | Takes notes, then gives you the decisions and to-dos |
| 📚 | **Vocabulary** | Flashcards on your nose |
| 🎤 | **Teleprompter** | Your speech, scrolling with a head tilt |
| 📅 | **Agenda** | Your next appointment and a reminder |
| ✅ | **Lists** | Shopping and to-do lists, dictated by voice |
| 📍 | **Where did I put…?** | A photo + a word to find your keys or your car later |
| 🎵 | **Music** | What's playing, play/pause/skip |
| ☀️ | **Weather** | Now and the next 12 hours (Open-Meteo) |
| 🧭 | **Compass** | Arrow and distance to your saved places |
| ⏱️ | **Timer** | Countdown with a rocket launch |
| 📷 | **Photo** | One click, one photo in your gallery |
| 🗺️ | **GPS** | Google Maps turn-by-turn copied to the glasses |

Plus a **home screen** (time, batteries, background apps), **screen sleep** that wakes with a head nod, **Do not disturb** with a schedule, a phone **widget**, and a **health page** that checks every component of the glasses with a score.

<p align="center">
  <img src="docs/img/subs.png" width="160"> <img src="docs/img/call.png" width="160"> <img src="docs/img/facts.png" width="160"> <img src="docs/img/timer.png" width="160"><br>
  <img src="docs/img/weather.png" width="160"> <img src="docs/img/compass.png" width="160"> <img src="docs/img/agenda.png" width="160"> <img src="docs/img/music.png" width="160">
</p>

## Gestures

| On the glasses | |
|---|---|
| Tilt head up / down | move in the menu |
| Click | open the mode / main action |
| Triple click | back to the menu · from the menu: home screen |
| Long press on home | toggle Do not disturb |

Each mode lists its own gestures in the phone app.

## Install

1. On your Android phone, open the **[latest release](../../releases/latest)** and tap the `.apk` file (allow installing from your browser if asked).
2. Close the **Noa** app: the glasses only talk to one app at a time.
3. Open Hola: it finds and connects to the glasses by itself.
4. The voice models (~500 MB) download once, on first use (Wi-Fi recommended).

Requires Android 8+ and Halo glasses. Gemini Nano features (summaries, smart replies) need a compatible phone; everything else works without it.

## Privacy

- No account, no analytics, no ads.
- Audio is processed in memory and never recorded. Meeting mode keeps only the summary.
- Faces and names are stored encrypted (Android Keystore) on your phone only.
- Internet is only used to download the voice models once, weather (Open-Meteo), exchange rates (ECB), and map tiles for GPS.

## Build

Flutter app + a Lua app running on the glasses (`assets/frame_app.lua`).
GitHub Actions tests the Lua app in the Halo emulator (`test_lua/`), builds the APK and publishes a release on every push.

```sh
flutter pub get
flutter build apk --release
```

Fonts: Pixelify Sans and Press Start 2P (SIL OFL). Face embeddings: MobileFaceNet.

## Support

If Hola is useful to you, you can buy me a coffee: [paypal.me/nicolasstemart](https://paypal.me/nicolasstemart) ☕
Bugs and ideas: open an [issue](../../issues).

---

## Français

**Gratuit, sans compte, sans token d'IA : tout tourne sur le téléphone.**
Hola transforme les Halo en petit assistant de poche, avec une vingtaine de modes en pixel art : notifications, appels, traduction de 24 langues, sous-titres, lecture de texte, « C'est quoi ? », scanner de QR codes et de prix convertis en euros, vérificateur de faits, sujets de conversation, mémoire des visages, résumé de réunion, vocabulaire, prompteur, agenda, listes, « Où j'ai mis… ? », musique, météo, boussole, minuteur, photo et GPS.

Aussi : écran d'accueil (heure, batteries, apps en fond), mise en veille réveillée d'un mouvement de tête, « Ne pas déranger » programmable, widget, et une page santé qui teste tous les composants des lunettes.

**Installer** : sur le téléphone, ouvre la **[dernière version](../../releases/latest)** et touche le fichier `.apk`. Ferme l'app Noa, ouvre Hola : elle se connecte toute seule. Les modèles de voix (~500 Mo) se téléchargent une fois (Wi-Fi conseillé).

**Vie privée** : pas de compte, pas de pub, pas de statistiques. Le son est traité en mémoire et jamais enregistré ; les visages sont chiffrés sur le téléphone.

Projet indépendant, en phase de test, sans lien avec Brilliant Labs. Développé par **nicostem**.
