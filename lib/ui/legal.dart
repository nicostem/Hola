import 'package:flutter/material.dart';

import '../about.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import 'theme.dart';

/// Mentions légales, version détendue (mais vraies).
class LegalPage extends StatelessWidget {
  const LegalPage({super.key, required this.onBack, required this.onCoffee, required this.openUrl});
  final VoidCallback onBack, onCoffee;
  final void Function(String url) openUrl;

  Widget _block(String emoji, String title, String text, {Color? tint}) => PxCard(
        tint: tint,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(emoji, style: const TextStyle(fontSize: 24)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Px.title(16)),
              const SizedBox(height: 4),
              Text(text, style: Px.body(14, color: Px.sub)),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded), padding: EdgeInsets.zero),
          ),
          Row(children: [
            PixelArtView(Mascot.happyInk, scale: 3),
            const SizedBox(width: 12),
            Expanded(child: Text(t('Mentions (pas si) légales', 'Legal(ish) notice'), style: Px.title(26))),
          ]),
          const SizedBox(height: 6),
          Text(t('Le petit texte que personne ne lit. Sauf toi. Merci, ça nous touche.', 'The small print nobody reads. Except you. We’re touched.'),
              style: Px.body(14, color: Px.sub)),
          const SizedBox(height: 16),
          _block('👋', t('Qui a fait ça ?', 'Who made this?'),
              t('Hola est développée par ${About.developer}, sur son temps libre, pour ses propres lunettes Halo. Ce n’est pas une app officielle de Brilliant Labs.',
                  'Hola is built by ${About.developer} in their spare time, for their own Halo glasses. It is not an official Brilliant Labs app.'),
              tint: const Color(0xFFFFF1CF)),
          _block('🔒', t('Tes données', 'Your data'),
              t('Aucune. Enfin si, mais elles restent chez toi : la voix, les traductions, les vérifications et les photos sont traitées sur le téléphone. Pas de compte, pas de serveur, pas de pub, pas de pisteur. Le seul trafic : télécharger les modèles une fois, les tuiles de carte OpenStreetMap pour le GPS, et ta position approximative envoyée à Open-Meteo quand tu ouvres la Météo.',
                  'None. Well, yes, but they stay with you: voice, translations, fact-checks and photos are processed on the phone. No account, no server, no ads, no tracking. The only traffic: downloading the models once, OpenStreetMap tiles for the GPS, and your approximate location sent to Open-Meteo when you open Weather.')),
          _block('🧠', t('La Mémoire', 'Memory'),
              t('Elle ne garde ni photo, ni son, ni transcription : seulement l’empreinte des visages (une suite de nombres) et de courtes phrases, chiffrées sur ton téléphone. Les gens que tu croises ont aussi droit à leur vie privée : utilise-la avec tact, et « Oublier » efface tout ce qui concerne une personne.',
                  'It keeps no photo, no sound and no transcript: only face fingerprints (a list of numbers) and short sentences, encrypted on your phone. People you meet have a right to privacy too: use it tactfully, and “Forget” erases everything about a person.')),
          _block('🤖', t('Le Bullshit-o-mètre peut se tromper', 'The Bullshit-o-meter can be wrong'),
              t('C’est une petite IA dans ton téléphone, pas un tribunal. Ne gagne pas un débat familial uniquement grâce à elle (ou alors ne dis pas d’où ça vient).',
                  'It’s a tiny AI in your phone, not a court of law. Don’t win a family argument on its word alone (or at least don’t say where it came from).')),
          _block('🧭', t('Le GPS non plus n’est pas infaillible', 'Neither is the GPS'),
              t('Regarde la route, pas tes lunettes. Si l’app te dit de tourner dans un lac, ne tourne pas dans le lac.',
                  'Watch the road, not your glasses. If the app tells you to turn into a lake, don’t turn into the lake.')),
          _block('⚖️', t('Garantie', 'Warranty'),
              t('L’app est fournie « telle quelle », sans garantie d’aucune sorte. Le développeur ne peut être tenu responsable d’un quiproquo, d’une photo ratée ou d’un café refroidi.',
                  'The app is provided “as is”, without warranty of any kind. The developer can’t be held responsible for a mix-up, a blurry photo or a coffee gone cold.')),
          _block('🙏', t('Merci à', 'Thanks to'),
              t('Brilliant Labs (SDK des lunettes) · OpenStreetMap et ses contributeurs (© OpenStreetMap, ODbL) · Google ML Kit et Gemini Nano · NVIDIA Parakeet et sherpa-onnx · Silero VAD · Open-Meteo (CC BY 4.0) · MobileFaceNet (Apache 2.0, via face_detection_tflite) · polices Sora, Inter, Press Start 2P et autres (licence SIL OFL).',
                  'Brilliant Labs (glasses SDK) · OpenStreetMap and its contributors (© OpenStreetMap, ODbL) · Google ML Kit and Gemini Nano · NVIDIA Parakeet and sherpa-onnx · Silero VAD · Open-Meteo (CC BY 4.0) · MobileFaceNet (Apache 2.0, via face_detection_tflite) · Sora, Inter, Press Start 2P and other fonts (SIL OFL).')),
          const SizedBox(height: 4),
          PxCard(
            tint: const Color(0xFFFFE7B0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t('☕ Le paragraphe intéressé', '☕ The self-interested paragraph'), style: Px.title(16)),
              const SizedBox(height: 4),
              Text(
                  t('L’app est gratuite et le restera. Si elle t’a rendu service, un café fait toujours plaisir au développeur. Aucune obligation, aucune fonction cachée derrière.',
                      'The app is free and will stay free. If it helped you, a coffee always makes the developer happy. No obligation, nothing locked behind it.'),
                  style: Px.body(14, color: Px.sub)),
              const SizedBox(height: 10),
              PxButton(t('Payer un café', 'Buy me a coffee'), icon: Icons.coffee_rounded, small: true, color: Px.gold, onPressed: onCoffee),
            ]),
          ),
          const SizedBox(height: 6),
          Center(
            child: TextButton(
              onPressed: () => openUrl(About.developerUrl),
              child: Text(About.developerUrl.replaceFirst('https://', ''), style: Px.body(13, color: Px.sub)),
            ),
          ),
          Center(child: Text('Hola v${About.appVersion}', style: Px.px(11, color: Px.faint))),
        ],
      );
}
