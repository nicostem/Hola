<p align="center"><img src="docs/img/icon.png" width="120" alt="Hola"></p>

<h1 align="center">Hola</h1>

<p align="center">
  <b>The all-in-one companion app for Brilliant Labs Halo glasses</b><br>
  <i>L'app compagnon tout-en-un des lunettes Brilliant Labs Halo</i>
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/nicostem/Hola?label=download&style=for-the-badge&color=f2b33d" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/Android-8%2B-3ddc84?style=for-the-badge&logo=android&logoColor=white" alt="Android 8+">
  <img src="https://img.shields.io/badge/AI-on--device-7a5af8?style=for-the-badge" alt="On-device AI">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=for-the-badge" alt="MIT"></a>
</p>

<p align="center">
  <a href="#-english"><b>🇬🇧 English</b></a> &nbsp;·&nbsp; <a href="#-français"><b>🇫🇷 Français</b></a>
</p>

---

# 🇬🇧 English

<p align="center"><img src="docs/img/en/banner.png" alt="Hola on the Halo display"></p>

Hola turns your Halo glasses into a pocket assistant: **23 modes** (translation, live subtitles, notifications, calls, "what's that?", meeting notes, GPS and more), all drawn in a cozy pixel-art style.

- 🆓 **Free, no account, no subscription, no AI tokens.**
- 📱 **Everything runs on your phone**: speech recognition, translation, image recognition and summaries work on-device, most of them offline.
- 🔒 **Private by design**: audio is processed in memory and never recorded, nothing you say or see is sent to a server.
- 🧩 **Pick what you need**: hide the modes you don't use, the glasses menu stays short.

> [!NOTE]
> Hola is an independent community project, still in testing. It is not affiliated with or endorsed by Brilliant Labs.

## 📥 Install

1. On your Android phone, open the **[latest release](../../releases/latest)** and tap the **`Hola-v….apk`** file.
2. If Android asks, allow your browser to install apps.
3. **Close the Noa app** (the glasses talk to one app at a time).
4. Open Hola, turn on your glasses: Hola finds and connects to them by itself.
5. The first time you use a voice mode, the speech models (~500 MB) download once. Wi-Fi recommended.

New versions install over the old one: your settings and data are kept.

**Requirements:** Halo glasses · a 64-bit Android 8+ phone · ~1 GB of free space for the voice models. The features using Gemini Nano (meeting summaries, smart replies, Memory) need a recent compatible phone (for example a recent Pixel or Galaxy S24 and later); everything else works on any phone.

## 🕶️ Using the glasses

The glasses menu is sorted into **5 categories**. Tilt your head to choose, click to open.

<p align="center">
  <img src="docs/img/en/menu.png" width="210"> &nbsp; <img src="docs/img/en/menu_see.png" width="210"> &nbsp; <img src="docs/img/en/home.png" width="210">
</p>

| Gesture | Action |
|---|---|
| Tilt head up / down | move in the menu |
| Click | open the category or the mode, then the mode's main action |
| Triple click | back: mode → category → categories → home screen |
| Long press on the home screen | toggle Do not disturb |

### ⌚ With a watch (Wear OS)

The **Hola watch app** (for example on a Galaxy Watch) is a remote control. It shows the same menu as the glasses: the selected mode in large, the other icons in a circle.

| On the watch | In the glasses |
|---|---|
| Turn the bezel (or crown), or swipe left / right | next / previous mode (or page inside a mode) |
| Tap the screen | click (open) |
| Long press | long press |
| "↩" button at the bottom, swipe down or Back key | back (= triple click) |

While the watch app is on screen, head movements no longer change mode or page (waking the screen with a movement still works). They can also be turned off for good: Settings → Gestures and connection → "Navigate with head tilt".

Install `Hola-montre-vX.apk` (Releases page) on the watch, for example with `adb` over Wi-Fi (watch developer options) or an installer app from the phone. Hola must be open on the phone.

The **home screen** shows the time, the glasses and phone batteries, and what runs in the background (unread notifications, a running timer, GPS…). The display goes to **sleep** after a while and wakes up with a small head movement.

## 🧩 The 23 modes

### ⭐ Favourites
Your 5 most-used modes, updated automatically.

### 💬 Talk

<p align="center">
  <img src="docs/img/en/translate.png" width="160"> <img src="docs/img/en/subs.png" width="160"> <img src="docs/img/en/facts.png" width="160"> <img src="docs/img/en/memory.png" width="160"> <img src="docs/img/en/meeting.png" width="160">
</p>

| Mode | What it does | Gestures |
|---|---|---|
| **Translate** | Listens to one of **24 languages** and shows the translation in yours. The translation is also spoken in your ear, with suggested replies. | Click: repeat / stop the voice · Double click: replies · Long press: pause |
| **Subtitles** | Live captions of what people say around you. | Click: clear · Long press: pause |
| **Bullshit-o-meter** | Fact-checks what's being said, with a gauge from "true" to "nonsense". | Long press: pause · Tap: last verdict |
| **Topics** | Conversation starters: a question, a true anecdote, a follow-up. | Click: another · Double click: follow-up · Long press: AI-made topic |
| **Memory** | Recognises faces and remembers names and what was said. Everything stays encrypted on the phone. | Click: who is this? · Long press: ask a question |
| **Meeting** | Takes notes during a meeting. At the end you get a **summary, the decisions and the to-dos**. Only the summary is kept. | Click: start · Long press: finish and summarise |
| **Prompter** | Your speech or notes, page by page. | Head down / click: next page |
| **Vocabulary** | Flashcards (German, Luxembourgish, or your own words). | Click: answer · Double click: review again |

### 👁️ See

<p align="center">
  <img src="docs/img/en/look.png" width="160"> <img src="docs/img/en/price.png" width="160"> <img src="docs/img/en/qr.png" width="160"> <img src="docs/img/en/read.png" width="160"> <img src="docs/img/en/find.png" width="160">
</p>

| Mode | What it does | Gestures |
|---|---|---|
| **What's that?** | One click names the plant, animal, dish or object in front of you, offline. | Click: what am I looking at? |
| **Scanner** | Reads **QR codes**: links open on the phone, Wi-Fi codes show the password. Without a QR code, it converts **foreign prices to euros** using the daily European Central Bank rates. | Click: scan · Double click: open the last link |
| **Card value** | Look at a Pokémon card and click: Hola reads its name and number and shows its **Cardmarket price** (via TCGdex). Keeps a list with the total. | Click: price the card · Double click: other match |
| **Read** | One click reads the text you're looking at (menu, sign, label) and translates it. | Click: read · Long press: original / translation |
| **Photo** | One click, one photo, saved to your gallery. | Click: photo · Double click: last one |
| **Where did I put…?** | Take a photo and say a word ("car keys", "parking level 3"). Find it later with the photo, the time and the place on a map. | Click: remember · Down: browse |

### 📅 My day

<p align="center">
  <img src="docs/img/en/notif.png" width="160"> <img src="docs/img/en/call.png" width="160"> <img src="docs/img/en/agenda.png" width="160"> <img src="docs/img/en/list.png" width="160"> <img src="docs/img/en/timer.png" width="160"> <img src="docs/img/en/music.png" width="160">
</p>

| Mode | What it does | Gestures |
|---|---|---|
| **Notifs** | Messages from the apps you choose (WhatsApp, texts, email…), even on top of other modes, with a very soft ping. | Click: clear · Double click: show the last one |
| **Calls** | Who's calling. Answer or decline without taking out your phone. | Click: answer · Long press: decline |
| **Agenda** | Your next appointment, with a reminder before it starts. | Click: next appointment |
| **Shopping** | Shopping and to-do lists, several lists, add items by voice. | Click: check · Long press: add by voice |
| **Timer** | A countdown that ends with a rocket launch, plus extra timers. | Click: start / pause · Double click: +1 min |
| **Music** | What's playing, play / pause / next track. | Click: play / pause · Double click: next |

### 🧭 Outside

<p align="center">
  <img src="docs/img/en/gps.png" width="160"> <img src="docs/img/en/compass.png" width="160"> <img src="docs/img/en/weather.png" width="160">
</p>

| Mode | What it does | Gestures |
|---|---|---|
| **GPS** | Google Maps turn-by-turn directions copied to the glasses: arrow, distance, street, mini-map, arrival time. | Directions update by themselves |
| **Compass** | An arrow and the distance to your saved places (your car, your hotel…). | Click: next place · Long press: save where I am |
| **Weather** | Temperature and rain for the next 12 hours. | Click: refresh |

## 📱 The phone app

<p align="center">
  <img src="docs/img/en/p_home.png" width="200"> &nbsp; <img src="docs/img/en/p_health.png" width="200"> &nbsp; <img src="docs/img/en/p_scan.png" width="200">
</p>

- **Live mirror** of what's shown in the glasses, with buttons for the menu and the home screen.
- **A page for each mode**: settings, history (scanned codes, meeting summaries, saved items…).
- **Hola health**: tests every component of the glasses and the phone (Bluetooth, firmware, battery, camera, microphone, speaker, display, AI models), with a score out of 100 and how to fix each problem.
- **Settings**: language (English / French), menu by category, hidden modes, phone or glasses microphone, screen sleep, Do not disturb with a schedule, volume…
- **Home-screen widget** with the glasses battery and the current mode.

## 🔐 Permissions

| Permission | Why |
|---|---|
| Bluetooth / nearby devices | connect to the glasses |
| Notification access | Notifs, Calls, Music and GPS read the notifications of the apps you choose |
| Microphone | only if you choose the phone's microphone instead of the glasses' |
| Calendar | Agenda mode |
| Location | Weather, Compass and "Where did I put…?" |

Every permission is optional and only asked for when you open the mode that needs it.

## 🔒 Privacy

- No account, no analytics, no ads, no trackers.
- Audio is processed in memory and **never recorded**. Meeting mode keeps only the final summary.
- Faces and names are stored **encrypted** (Android Keystore) on your phone only.
- Hola only goes online to: download the voice and translation models once, get the weather (Open-Meteo), get the exchange rates (European Central Bank), card prices (TCGdex), and load map tiles for GPS.

## 🛠️ Troubleshooting

<details>
<summary><b>The glasses don't connect</b></summary>

Close the Noa app completely, turn the glasses off and on, then tap **Connect glasses**. If an error message stays, tap **Repair**: it removes the start-up app another app left on the glasses (Noa puts it back if you reopen it).
</details>

<details>
<summary><b>Voice modes don't understand well</b></summary>

In Settings, try the **phone microphone** instead of the glasses' microphone, and use the **microphone test**. Keep the phone fairly close to the speaker.
</details>

<details>
<summary><b>Something looks wrong</b></summary>

Open **Settings → Hola health**: each problem comes with a fix. If it persists, open an <a href="../../issues">issue</a> with a screenshot of the health page.
</details>

## ⚙️ How it works

```mermaid
flowchart LR
  G["Halo glasses<br/>Lua app: display, gestures,<br/>camera, microphone"] <-- Bluetooth LE --> P["Hola on the phone (Flutter)"]
  P --> A["Speech recognition<br/>Parakeet + Silero VAD"]
  P --> M["ML Kit<br/>translation, OCR,<br/>labels, QR codes, faces"]
  P --> N["Gemini Nano<br/>summaries, replies"]
```

- A small **Lua app** runs on the glasses. It draws the pixel-art screens sent by the phone, reads gestures, and streams the camera and microphone.
- The **Flutter app** on the phone does everything else, with on-device engines.
- Every change is tested by GitHub Actions in the official Halo emulator (`test_lua/`). Then the APK is built and published automatically.

```sh
flutter pub get
flutter build apk --release   # signed with the debug key unless HOLA_KEYSTORE is set
```

## 🙏 Credits

[Brilliant Labs SDK](https://github.com/brilliantlabsAR/brilliant_sdk) · [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) (Parakeet, Silero VAD) · Google ML Kit · Gemini Nano · MobileFaceNet · [Open-Meteo](https://open-meteo.com) · [TCGdex](https://tcgdex.dev) · European Central Bank · fonts Pixelify Sans and Press Start 2P (SIL OFL).

## ☕ Support

Made by **[nicostem](https://github.com/nicostem)**. If Hola is useful to you, you can buy me a coffee: **[paypal.me/nicolasstemart](https://paypal.me/nicolasstemart)**.
Bugs and ideas are welcome in the [issues](../../issues).

<p align="right"><a href="#hola">↑ top</a></p>

---

# 🇫🇷 Français

<p align="center"><img src="docs/img/fr/banner.png" alt="Hola dans les lunettes Halo"></p>

Hola transforme tes lunettes Halo en assistant de poche : **23 modes** (traduction, sous-titres en direct, notifications, appels, « c'est quoi ? », résumé de réunion, GPS et bien d'autres), le tout en pixel art.

- 🆓 **Gratuit, sans compte, sans abonnement, sans token d'IA.**
- 📱 **Tout tourne sur ton téléphone** : reconnaissance vocale, traduction, reconnaissance d'images et résumés se font sur l'appareil, la plupart sans Internet.
- 🔒 **Respect de la vie privée** : le son est traité en mémoire et jamais enregistré, rien de ce que tu dis ou vois n'est envoyé à un serveur.
- 🧩 **Juste ce qu'il te faut** : masque les modes que tu n'utilises pas, le menu des lunettes reste court.

> [!NOTE]
> Hola est un projet communautaire indépendant, encore en phase de test. Il n'est ni affilié ni soutenu par Brilliant Labs.

## 📥 Installer

1. Sur ton téléphone Android, ouvre la **[dernière version](../../releases/latest)** et touche le fichier **`Hola-v….apk`**.
2. Si Android le demande, autorise ton navigateur à installer des applis.
3. **Ferme l'app Noa** : les lunettes ne parlent qu'à une app à la fois.
4. Ouvre Hola et allume tes lunettes : Hola les trouve et s'y connecte toute seule.
5. La première fois que tu utilises un mode vocal, les modèles de voix (~500 Mo) se téléchargent une seule fois. Wi-Fi conseillé.

Les nouvelles versions s'installent par-dessus l'ancienne : tes réglages et tes données sont gardés.

**Il te faut :** des lunettes Halo · un téléphone Android 8+ 64 bits · ~1 Go d'espace libre pour les modèles de voix. Les fonctions qui utilisent Gemini Nano (résumés de réunion, réponses suggérées, Mémoire) demandent un téléphone récent compatible (par exemple un Pixel récent ou un Galaxy S24 et plus récent). Tout le reste marche sur n'importe quel téléphone.

## 🕶️ Utiliser les lunettes

Le menu des lunettes est rangé en **5 catégories**. Penche la tête pour choisir, un clic pour ouvrir.

<p align="center">
  <img src="docs/img/fr/menu.png" width="210"> &nbsp; <img src="docs/img/fr/menu_see.png" width="210"> &nbsp; <img src="docs/img/fr/home.png" width="210">
</p>

| Geste | Action |
|---|---|
| Lever / baisser la tête | se déplacer dans le menu |
| Clic | ouvrir la catégorie ou le mode, puis l'action principale du mode |
| Triple clic | retour : mode → catégorie → catégories → écran d'accueil |
| Appui long sur l'écran d'accueil | activer / couper « Ne pas déranger » |

### ⌚ Avec une montre (Wear OS)

L'**app Hola pour montre** (par exemple sur une Galaxy Watch) sert de télécommande. Elle affiche le même menu que les lunettes : le mode sélectionné en grand, les autres pictos en cercle.

| Sur la montre | Dans les lunettes |
|---|---|
| Tourner la lunette (ou la couronne), ou glisser vers la gauche / la droite | mode suivant / précédent (ou page suivante / précédente dans un mode) |
| Toucher l'écran | clic (ouvrir) |
| Appui long | appui long |
| Bouton « ↩ » en bas, glisser vers le bas ou touche Retour | retour (= triple clic) |

Tant que l'app de la montre est à l'écran, les mouvements de tête ne changent plus de mode ni de page (le réveil de l'écran par un mouvement marche toujours). Ils peuvent aussi être coupés tout le temps : Réglages → Gestes et connexion → « Naviguer avec la tête ».

Installe `Hola-montre-vX.apk` (page Releases) sur la montre, par exemple avec `adb` en Wi-Fi (options pour développeurs de la montre) ou une app d'installation depuis le téléphone. Hola doit être ouverte sur le téléphone.

L'**écran d'accueil** affiche l'heure, la batterie des lunettes et du téléphone, et ce qui tourne en fond (notifications non lues, minuteur en cours, GPS…). L'écran se met en **veille** au bout d'un moment et se rallume d'un petit mouvement de tête.

## 🧩 Les 23 modes

### ⭐ Favoris
Tes 5 modes les plus utilisés, mis à jour tout seul.

### 💬 Parler

<p align="center">
  <img src="docs/img/fr/translate.png" width="160"> <img src="docs/img/fr/subs.png" width="160"> <img src="docs/img/fr/facts.png" width="160"> <img src="docs/img/fr/memory.png" width="160"> <img src="docs/img/fr/meeting.png" width="160">
</p>

| Mode | Ce qu'il fait | Gestes |
|---|---|---|
| **Traduction** | Écoute l'une des **24 langues** et affiche la traduction dans la tienne. La traduction est aussi dite à l'oreille, avec des réponses suggérées. | Clic : répéter / couper la voix · Double clic : réponses · Appui long : pause |
| **Sous-titres** | Ce que les gens disent autour de toi, écrit en direct. | Clic : effacer · Appui long : pause |
| **Bullshit** | Vérifie ce qui se dit, avec une jauge de « vrai » à « n'importe quoi ». | Appui long : pause · Tap : dernier verdict |
| **Sujets** | Des idées de conversation : une question, une anecdote vraie, une relance. | Clic : un autre · Double clic : relance · Appui long : sujet inventé par l'IA |
| **Mémoire** | Reconnaît les visages, retient les prénoms et ce qui a été dit. Tout reste chiffré sur le téléphone. | Clic : qui est-ce ? · Appui long : poser une question |
| **Réunion** | Prend des notes pendant la réunion. À la fin, tu as un **résumé, les décisions et les choses à faire**. Seul le résumé est gardé. | Clic : démarrer · Appui long : terminer et résumer |
| **Prompteur** | Ton discours ou tes notes, page par page. | Tête baissée / clic : page suivante |
| **Vocabulaire** | Des cartes mémoire (allemand, luxembourgeois ou tes propres mots). | Clic : réponse · Double clic : à revoir |

### 👁️ Voir

<p align="center">
  <img src="docs/img/fr/look.png" width="160"> <img src="docs/img/fr/price.png" width="160"> <img src="docs/img/fr/qr.png" width="160"> <img src="docs/img/fr/read.png" width="160"> <img src="docs/img/fr/find.png" width="160">
</p>

| Mode | Ce qu'il fait | Gestes |
|---|---|---|
| **C'est quoi ?** | Un clic, et la plante, l'animal, le plat ou l'objet devant toi est nommé, sans Internet. | Clic : qu'est-ce que je regarde ? |
| **Scanner** | Lit les **QR codes** : les liens s'ouvrent sur le téléphone, les codes Wi-Fi affichent le mot de passe. Sans QR code, il convertit les **prix étrangers en euros** avec les taux du jour de la Banque centrale européenne. | Clic : scanner · Double clic : ouvrir le dernier lien |
| **Cote carte** | Regarde une carte Pokémon et clique : Hola lit son nom et son numéro et affiche sa **cote Cardmarket** (via TCGdex). Garde la liste avec le total. | Clic : estimer la carte · Double clic : autre version |
| **Lire** | Un clic lit le texte que tu regardes (menu, panneau, étiquette) et le traduit. | Clic : lire · Appui long : original / traduction |
| **Photo** | Un clic, une photo, enregistrée dans ta galerie. | Clic : photo · Double clic : la dernière |
| **Où j'ai mis… ?** | Prends une photo et dis un mot (« clés de la voiture », « parking niveau 3 »). Tu la retrouves plus tard avec la photo, l'heure et l'endroit sur une carte. | Clic : retenir · Bas : parcourir |

### 📅 Ma journée

<p align="center">
  <img src="docs/img/fr/notif.png" width="160"> <img src="docs/img/fr/call.png" width="160"> <img src="docs/img/fr/agenda.png" width="160"> <img src="docs/img/fr/list.png" width="160"> <img src="docs/img/fr/timer.png" width="160"> <img src="docs/img/fr/music.png" width="160">
</p>

| Mode | Ce qu'il fait | Gestes |
|---|---|---|
| **Notifs** | Les messages des applis que tu choisis (WhatsApp, SMS, mails…), même par-dessus les autres modes, avec un bip très léger. | Clic : effacer · Double clic : réafficher la dernière |
| **Appels** | Qui t'appelle. Décroche ou refuse sans sortir ton téléphone. | Clic : décrocher · Appui long : refuser |
| **Agenda** | Ton prochain rendez-vous, avec un rappel avant qu'il commence. | Clic : rendez-vous suivant |
| **Courses** | Listes de courses et de choses à faire, plusieurs listes, ajout à la voix. | Clic : cocher · Appui long : ajouter à la voix |
| **Minuteur** | Un compte à rebours qui finit par le décollage d'une fusée, et des minuteurs en plus. | Clic : démarrer / pause · Double clic : +1 min |
| **Musique** | Ce qui passe, lecture / pause / morceau suivant. | Clic : lecture / pause · Double clic : suivant |

### 🧭 Dehors

<p align="center">
  <img src="docs/img/fr/gps.png" width="160"> <img src="docs/img/fr/compass.png" width="160"> <img src="docs/img/fr/weather.png" width="160">
</p>

| Mode | Ce qu'il fait | Gestes |
|---|---|---|
| **GPS** | Le guidage de Google Maps recopié dans les lunettes : flèche, distance, rue, mini-carte, heure d'arrivée. | Le guidage se met à jour tout seul |
| **Boussole** | Une flèche et la distance vers tes lieux enregistrés (ta voiture, ton hôtel…). | Clic : lieu suivant · Appui long : enregistrer où je suis |
| **Météo** | Température et pluie pour les 12 prochaines heures. | Clic : actualiser |

## 📱 L'app du téléphone

<p align="center">
  <img src="docs/img/fr/p_home.png" width="200"> &nbsp; <img src="docs/img/fr/p_health.png" width="200"> &nbsp; <img src="docs/img/fr/p_scan.png" width="200">
</p>

- **Recopie en direct** de ce qui s'affiche dans les lunettes, avec des boutons pour le menu et l'écran d'accueil.
- **Une page par mode** : réglages, historique (codes scannés, résumés de réunion, objets retenus…).
- **Santé de Hola** : teste chaque composant des lunettes et du téléphone (Bluetooth, firmware, batterie, caméra, micro, haut-parleur, écran, modèles d'IA), avec une note sur 100 et la solution à chaque problème.
- **Réglages** : langue (français / anglais), menu par catégories, modes masqués, micro du téléphone ou des lunettes, veille de l'écran, « Ne pas déranger » programmable, volume…
- **Widget d'écran d'accueil** avec la batterie des lunettes et le mode en cours.

## 🔐 Autorisations

| Autorisation | Pourquoi |
|---|---|
| Bluetooth / appareils à proximité | se connecter aux lunettes |
| Accès aux notifications | Notifs, Appels, Musique et GPS lisent les notifications des applis que tu choisis |
| Micro | seulement si tu choisis le micro du téléphone plutôt que celui des lunettes |
| Agenda | mode Agenda |
| Position | Météo, Boussole et « Où j'ai mis… ? » |

Chaque autorisation est facultative et n'est demandée qu'à l'ouverture du mode qui en a besoin.

## 🔒 Vie privée

- Pas de compte, pas de statistiques, pas de pub, pas de traqueur.
- Le son est traité en mémoire et **jamais enregistré**. Le mode Réunion ne garde que le résumé final.
- Les visages et les prénoms sont **chiffrés** (Android Keystore), uniquement sur ton téléphone.
- Hola ne va sur Internet que pour : télécharger une fois les modèles de voix et de traduction, la météo (Open-Meteo), les taux de change (Banque centrale européenne), la cote des cartes (TCGdex) et les fonds de carte du GPS.

## 🛠️ En cas de souci

<details>
<summary><b>Les lunettes ne se connectent pas</b></summary>

Ferme complètement l'app Noa, éteins et rallume les lunettes, puis touche **Connecter les lunettes**. Si un message d'erreur reste affiché, touche **Réparer** : ça retire l'app de démarrage qu'une autre app a laissée dans les lunettes (Noa la remet si tu la rouvres).
</details>

<details>
<summary><b>Les modes vocaux comprennent mal</b></summary>

Dans les Réglages, essaie le **micro du téléphone** à la place de celui des lunettes, et fais le **test du micro**. Garde le téléphone assez près de la personne qui parle.
</details>

<details>
<summary><b>Quelque chose ne va pas</b></summary>

Ouvre **Réglages → Santé de Hola** : chaque problème est accompagné de sa solution. Si ça continue, ouvre une <a href="../../issues">issue</a> avec une capture de la page santé.
</details>

## ⚙️ Comment ça marche

```mermaid
flowchart LR
  G["Lunettes Halo<br/>app Lua : écran, gestes,<br/>caméra, micro"] <-- Bluetooth LE --> P["Hola sur le téléphone (Flutter)"]
  P --> A["Reconnaissance vocale<br/>Parakeet + Silero VAD"]
  P --> M["ML Kit<br/>traduction, lecture de texte,<br/>objets, QR codes, visages"]
  P --> N["Gemini Nano<br/>résumés, réponses"]
```

- Une petite **app Lua** tourne dans les lunettes. Elle dessine les écrans pixel art envoyés par le téléphone, lit les gestes, et transmet la caméra et le micro.
- L'**app Flutter** du téléphone fait tout le reste, avec des moteurs qui tournent sur l'appareil.
- Chaque modification est testée par GitHub Actions dans l'émulateur Halo officiel (`test_lua/`). L'APK est ensuite compilé et publié automatiquement.

```sh
flutter pub get
flutter build apk --release   # signé avec la clé de debug si HOLA_KEYSTORE n'est pas défini
```

## 🙏 Remerciements

[SDK Brilliant Labs](https://github.com/brilliantlabsAR/brilliant_sdk) · [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) (Parakeet, Silero VAD) · Google ML Kit · Gemini Nano · MobileFaceNet · [Open-Meteo](https://open-meteo.com) · [TCGdex](https://tcgdex.dev) · Banque centrale européenne · polices Pixelify Sans et Press Start 2P (SIL OFL).

## ☕ Soutenir

Créé par **[nicostem](https://github.com/nicostem)**. Si Hola t'est utile, tu peux m'offrir un café : **[paypal.me/nicolasstemart](https://paypal.me/nicolasstemart)**.
Bugs et idées bienvenus dans les [issues](../../issues).

<p align="right"><a href="#hola">↑ haut de page</a></p>
