#!/usr/bin/env python3
"""Writes the Play Store listing text (fastlane/metadata/android/<locale>/).

    cd rep_coach && python3 tool/store/listing.py

Edit the texts here and re-run; it checks Play's length limits.
"""
import os

VERSION_CODE = 6

LISTING = {
    'en-US': {
        'title': 'RepUp: Rep Counter & Coach',
        'short': 'Counts every rep with your camera and coaches your form. Private by design.',
        'full': """RepUp is a private training coach that lives on your phone. Prop it up, step back and move: RepUp counts every full rep, ignores half reps, and tells you how to make the next one better.

COUNTS EVERY REP
• 16 movements, including squats, push-ups, lunges, burpees, sit-ups, jumping jacks, curls and planks
• Sets with rest timers, AMRAP and Tabata intervals
• Guided programs, and a one-tap session chosen for the day
• Form score, range of motion and tempo for every rep

COACHES YOUR FORM
• Spoken and on-screen cues: go deeper, chest up, keep your hips level, slow down
• The joints to fix are highlighted on your skeleton
• Targets that grow with you, based on your last session

SMART REMINDERS
• Sips of water at the right moment during a workout, a breather when your form fades, and a nudge to ease off when your heart rate runs too high
• After training: how much to drink, and a reminder to refuel
• Through the day: water, meals, movement breaks and training, planned around what you did

HEART RATE AND READINESS
• Live heart rate from Bluetooth chest straps and watches, with zones and calories
• Sleep, resting heart rate and HRV from Health Connect give you a daily readiness score: push, steady or recover

TRAIN WITH FRIENDS
• Challenges and one-on-one duels with your crew
• Phones sync directly over Bluetooth when you are together; no account needed
• Share elegant result cards to your stories

PRIVATE BY DESIGN
• No account, no server, no ads and no tracking
• The camera is analysed on your phone and never recorded
• Everything RepUp knows stays on your phone, and you can erase it any time

SPEAKS YOUR LANGUAGE
English, हिन्दी, Español, Français and Deutsch, including the voice coach.

RepUp is for general fitness. Readiness, calories and reminders are estimates and guidance, not medical advice.""",
        'changes': 'A new look: the RepUp logo, a dark launch screen and refined details throughout. A clear privacy screen under You. Smart reminders for water, meals and breaks, and five languages.',
    },
    'hi-IN': {
        'title': 'RepUp: रेप काउंटर और कोच',
        'short': 'कैमरे से हर रेप गिनता है और आपकी फ़ॉर्म सुधारता है। पूरी तरह निजी।',
        'full': """RepUp एक निजी ट्रेनिंग कोच है जो आपके फ़ोन में रहता है। फ़ोन टिकाइए, थोड़ा पीछे हटिए और शुरू कीजिए: RepUp हर पूरा रेप गिनता है, अधूरे रेप छोड़ देता है, और बताता है कि अगला रेप बेहतर कैसे हो।

हर रेप की गिनती
• 16 एक्सरसाइज़, जैसे स्क्वाट, पुश-अप, लंज, बर्पी, सिट-अप, जंपिंग जैक, कर्ल और प्लैंक
• आराम के टाइमर के साथ सेट, AMRAP और टबाटा इंटरवल
• गाइडेड प्रोग्राम, और दिन के हिसाब से चुना गया एक-टैप सेशन
• हर रेप के लिए फ़ॉर्म स्कोर, रेंज और रफ़्तार

फ़ॉर्म पर कोचिंग
• बोलकर और स्क्रीन पर सुझाव: और नीचे जाइए, सीना ऊपर, कूल्हे सीधे, धीरे कीजिए
• जिन जोड़ों को सुधारना है, वे स्केलेटन पर हाइलाइट होते हैं
• पिछले सेशन के आधार पर आपके साथ बढ़ने वाले लक्ष्य

स्मार्ट रिमाइंडर
• वर्कआउट के दौरान सही समय पर पानी, फ़ॉर्म ढीली पड़ने पर थोड़ा आराम, और हार्ट रेट बहुत बढ़ने पर धीमे होने की सलाह
• ट्रेनिंग के बाद: कितना पानी पिएँ, और खाने की याद
• दिन भर: पानी, भोजन, मूव ब्रेक और ट्रेनिंग, आपके दिन के हिसाब से

हार्ट रेट और रेडीनेस
• ब्लूटूथ चेस्ट स्ट्रैप और घड़ियों से लाइव हार्ट रेट, ज़ोन और कैलोरी के साथ
• Health Connect से नींद, आराम की हार्ट रेट और HRV से रोज़ का रेडीनेस स्कोर

दोस्तों के साथ ट्रेनिंग
• अपनी क्रू के साथ चैलेंज और आमने-सामने के मुकाबले
• साथ होने पर फ़ोन सीधे ब्लूटूथ से सिंक होते हैं; कोई अकाउंट नहीं चाहिए
• अपनी स्टोरी पर खूबसूरत रिज़ल्ट कार्ड शेयर करें

पूरी तरह निजी
• न अकाउंट, न सर्वर, न विज्ञापन, न ट्रैकिंग
• कैमरा आपके फ़ोन पर ही विश्लेषित होता है और कभी रिकॉर्ड नहीं होता
• RepUp जो कुछ भी जानता है, वह आपके फ़ोन पर ही रहता है, और आप उसे कभी भी मिटा सकते हैं

आपकी भाषा में
English, हिन्दी, Español, Français और Deutsch, वॉइस कोच समेत।

RepUp सामान्य फ़िटनेस के लिए है। रेडीनेस, कैलोरी और रिमाइंडर अनुमान और सलाह हैं, चिकित्सा सलाह नहीं।""",
        'changes': 'नया रूप: RepUp लोगो, डार्क लॉन्च स्क्रीन और हर जगह बारीक सुधार। \'आप\' में साफ़ गोपनीयता स्क्रीन। पानी, भोजन और ब्रेक के स्मार्ट रिमाइंडर, और पाँच भाषाएँ।',
    },
    'es-ES': {
        'title': 'RepUp: contador y entrenador',
        'short': 'Cuenta cada repetición con la cámara y corrige tu técnica. Privado por diseño.',
        'full': """RepUp es un entrenador privado que vive en tu teléfono. Apóyalo, aléjate un poco y muévete: RepUp cuenta cada repetición completa, ignora las medias y te dice cómo mejorar la siguiente.

CUENTA CADA REPETICIÓN
• 16 ejercicios, como sentadillas, flexiones, zancadas, burpees, abdominales, saltos de tijera, curls y planchas
• Series con temporizador de descanso, AMRAP e intervalos Tabata
• Programas guiados y una sesión de un toque elegida para el día
• Técnica, rango de movimiento y ritmo de cada repetición

CORRIGE TU TÉCNICA
• Indicaciones habladas y en pantalla: baja más, pecho arriba, cadera recta, más despacio
• Las articulaciones que corregir se resaltan en tu esqueleto
• Objetivos que crecen contigo, según tu última sesión

RECORDATORIOS INTELIGENTES
• Sorbos de agua en el momento justo durante el entrenamiento, un respiro cuando tu técnica decae y un aviso para bajar el ritmo si tu pulso sube demasiado
• Después de entrenar: cuánto beber y un recordatorio para comer
• Durante el día: agua, comidas, pausas activas y entrenamiento, según lo que hayas hecho

PULSO Y PREPARACIÓN
• Frecuencia cardiaca en directo de bandas de pecho y relojes Bluetooth, con zonas y calorías
• El sueño, el pulso en reposo y la VFC de Health Connect te dan una puntuación diaria de preparación

ENTRENA CON AMIGOS
• Retos y duelos uno contra uno con tu grupo
• Los teléfonos se sincronizan por Bluetooth cuando estáis juntos; sin cuentas
• Comparte elegantes tarjetas de resultados en tus historias

PRIVADO POR DISEÑO
• Sin cuenta, sin servidor, sin anuncios y sin rastreo
• La cámara se analiza en tu teléfono y nunca se graba
• Todo lo que RepUp sabe se queda en tu teléfono, y puedes borrarlo cuando quieras

HABLA TU IDIOMA
English, हिन्दी, Español, Français y Deutsch, entrenador de voz incluido.

RepUp es para el fitness general. La preparación, las calorías y los recordatorios son estimaciones y consejos, no consejo médico.""",
        'changes': 'Nuevo aspecto: el logo de RepUp, una pantalla de inicio oscura y detalles pulidos en toda la app. Una pantalla de privacidad clara en Tú. Recordatorios inteligentes de agua, comidas y pausas, y cinco idiomas.',
    },
    'fr-FR': {
        'title': 'RepUp : compteur et coach',
        'short': 'Compte chaque répétition avec la caméra et corrige votre forme. Privé.',
        'full': """RepUp est un coach privé qui vit dans votre téléphone. Posez-le, reculez et bougez : RepUp compte chaque répétition complète, ignore les demi-répétitions et vous dit comment améliorer la suivante.

COMPTE CHAQUE RÉPÉTITION
• 16 mouvements, dont squats, pompes, fentes, burpees, abdos, jumping jacks, curls et planches
• Séries avec minuteur de repos, AMRAP et intervalles Tabata
• Programmes guidés, et une séance en un geste choisie pour la journée
• Score de forme, amplitude et tempo pour chaque répétition

CORRIGE VOTRE FORME
• Conseils à voix haute et à l'écran : descendez plus bas, poitrine haute, hanches alignées, ralentissez
• Les articulations à corriger sont mises en évidence sur votre squelette
• Des objectifs qui progressent avec vous, d'après votre dernière séance

RAPPELS INTELLIGENTS
• Une gorgée d'eau au bon moment pendant la séance, une pause quand la forme faiblit, et un conseil pour ralentir quand le cœur s'emballe
• Après l'entraînement : combien boire, et un rappel pour manger
• Au fil de la journée : eau, repas, pauses actives et entraînement, selon ce que vous avez fait

FRÉQUENCE CARDIAQUE ET FORME DU JOUR
• Fréquence cardiaque en direct depuis les ceintures et montres Bluetooth, avec zones et calories
• Le sommeil, la fréquence au repos et la VFC de Health Connect donnent un score de forme quotidien

ENTRAÎNEZ-VOUS ENTRE AMIS
• Défis et duels en tête-à-tête avec votre équipe
• Les téléphones se synchronisent par Bluetooth quand vous êtes ensemble ; sans compte
• Partagez d'élégantes cartes de résultats dans vos stories

PRIVÉ PAR CONCEPTION
• Pas de compte, pas de serveur, pas de publicité ni de pistage
• La caméra est analysée sur votre téléphone et jamais enregistrée
• Tout ce que RepUp sait reste sur votre téléphone, et vous pouvez l'effacer à tout moment

PARLE VOTRE LANGUE
English, हिन्दी, Español, Français et Deutsch, coach vocal compris.

RepUp est destiné à la forme physique en général. La forme du jour, les calories et les rappels sont des estimations et des conseils, pas un avis médical.""",
        'changes': 'Un nouveau look : le logo RepUp, un écran de lancement sombre et des détails affinés partout. Un écran de confidentialité clair dans Vous. Des rappels intelligents pour l\'eau, les repas et les pauses, et cinq langues.',
    },
    'de-DE': {
        'title': 'RepUp: Wiederholungen & Coach',
        'short': 'Zählt jede Wiederholung per Kamera und korrigiert deine Haltung. Ganz privat.',
        'full': """RepUp ist ein privater Trainingscoach auf deinem Handy. Aufstellen, zurücktreten, loslegen: RepUp zählt jede volle Wiederholung, ignoriert halbe und sagt dir, wie die nächste besser wird.

ZÄHLT JEDE WIEDERHOLUNG
• 16 Übungen, darunter Kniebeugen, Liegestütze, Ausfallschritte, Burpees, Sit-ups, Hampelmänner, Curls und Unterarmstütz
• Sätze mit Pausentimer, AMRAP und Tabata-Intervalle
• Geführte Programme und eine Einheit für den Tag mit einem Tipp
• Haltungswert, Bewegungsumfang und Tempo für jede Wiederholung

KORRIGIERT DEINE HALTUNG
• Gesprochene und eingeblendete Hinweise: tiefer, Brust raus, Hüfte gerade, langsamer
• Die Gelenke, die du korrigieren solltest, werden am Skelett markiert
• Ziele, die mit dir wachsen, basierend auf deiner letzten Einheit

SMARTE ERINNERUNGEN
• Ein Schluck Wasser im richtigen Moment, eine Atempause, wenn die Haltung nachlässt, und ein Hinweis, langsamer zu machen, wenn der Puls zu hoch ist
• Nach dem Training: wie viel du trinken solltest, und eine Erinnerung ans Essen
• Über den Tag: Wasser, Mahlzeiten, Bewegungspausen und Training, passend zu deinem Tag

PULS UND BEREITSCHAFT
• Live-Puls von Bluetooth-Brustgurten und Uhren, mit Zonen und Kalorien
• Schlaf, Ruhepuls und HRV aus Health Connect ergeben einen täglichen Bereitschaftswert

TRAINIERE MIT FREUNDEN
• Challenges und Duelle mit deiner Crew
• Handys synchronisieren direkt per Bluetooth, wenn ihr zusammen seid; kein Konto nötig
• Teile elegante Ergebniskarten in deinen Stories

PRIVAT VON GRUND AUF
• Kein Konto, kein Server, keine Werbung, kein Tracking
• Die Kamera wird auf deinem Handy ausgewertet und nie aufgezeichnet
• Alles, was RepUp weiß, bleibt auf deinem Handy, und du kannst es jederzeit löschen

SPRICHT DEINE SPRACHE
English, हिन्दी, Español, Français und Deutsch, auch der Sprachcoach.

RepUp ist für allgemeine Fitness gedacht. Bereitschaft, Kalorien und Erinnerungen sind Schätzungen und Empfehlungen, keine medizinische Beratung.""",
        'changes': 'Neuer Look: das RepUp-Logo, ein dunkler Startbildschirm und verfeinerte Details überall. Ein klarer Datenschutzbereich unter Du. Smarte Erinnerungen an Wasser, Mahlzeiten und Pausen, und fünf Sprachen.',
    },
}

LIMITS = {'title': 30, 'short': 80, 'full': 4000, 'changes': 500}
FILES = {'title': 'title.txt', 'short': 'short_description.txt', 'full': 'full_description.txt'}


def main():
    for locale, texts in LISTING.items():
        base = f'fastlane/metadata/android/{locale}'
        os.makedirs(f'{base}/changelogs', exist_ok=True)
        for key, limit in LIMITS.items():
            n = len(texts[key])
            assert n <= limit, f'{locale} {key}: {n} > {limit}'
        for key, name in FILES.items():
            with open(f'{base}/{name}', 'w', encoding='utf-8') as f:
                f.write(texts[key] + '\n')
        with open(f'{base}/changelogs/{VERSION_CODE}.txt', 'w', encoding='utf-8') as f:
            f.write(texts['changes'] + '\n')
        print(locale, {k: len(texts[k]) for k in LIMITS})


if __name__ == '__main__':
    main()
