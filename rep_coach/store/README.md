# Publishing RepUp on Google Play

Everything the Play Console asks for, in order. Store text and graphics for
English, Hindi, Spanish, French and German are in
[`fastlane/metadata/android`](../fastlane/metadata/android) (fastlane
`supply` layout; you can also copy them in by hand).

| File | Play Console field |
| --- | --- |
| `<locale>/title.txt` | App name (30 characters) |
| `<locale>/short_description.txt` | Short description (80) |
| `<locale>/full_description.txt` | Full description (4000) |
| `<locale>/changelogs/6.txt` | Release notes for version code 6 |
| `<locale>/images/icon.png` | App icon, 512 × 512 |
| `<locale>/images/featureGraphic.png` | Feature graphic, 1024 × 500 |
| `<locale>/images/phoneScreenshots/*.jpg` | Phone screenshots, 1080 × 1920 |

## 1. Decide the package name (permanent)

The app id is `com.repcoach.rep_coach` (`android/app/build.gradle.kts`,
`applicationId`). Once an app is published its package name can never change.
If you want a different one (for example matching a domain you own), change
`applicationId` (and `namespace` plus the Kotlin package for tidiness) before
the first upload.

## 2. Create your upload key

```bash
cd rep_coach
tool/make_upload_key.sh
```

This creates `android/upload-keystore.jks` and `android/key.properties`
(both git-ignored). **Back up the keystore and its password** in a password
manager. In Play Console, keep **Play App Signing** on (the default): Google
holds the app signing key, and a lost upload key can be reset.

## 3. Build the app bundle

```bash
cd rep_coach/rust && cargo build --release && cd ..
flutter build appbundle --release
# → build/app/outputs/bundle/release/app-release.aab
```

Play only accepts app bundles (`.aab`). Without `key.properties` the bundle is
signed with the debug key, which Play rejects.

## 4. Privacy policy

Play needs a public web address for the privacy policy (required for the
camera and Health Connect). The policy is in
[`privacy-policy.md`](privacy-policy.md), with a ready-to-host page in
[`privacy-policy.html`](privacy-policy.html) (rebuild it with
`python3 tool/store/privacy_html.py`). Fill in your support email first, then
host the page (GitHub Pages, Netlify, your own site) and paste its address into
**App content → Privacy policy**.

## 5. App content answers

**Ads:** No ads.

**App access:** All functionality is available without an account or login.

**Content rating** (IARC questionnaire): category *Health & Fitness / Utility*.
No violence, sexuality, profanity, drugs, gambling or user-generated public
content. "Can users interact or exchange content?": friends can exchange names,
workouts and challenge scores directly between their own phones (Bluetooth) or
by sending a code through another app; there is no public sharing or chat.
Expected rating: Everyone / PEGI 3.

**Target audience:** 13 and older (not designed for children; RepUp should not
take part in the Designed for Families program).

**Data safety:** RepUp collects no data, by Google's definition: everything
is processed and stored on the phone, and the app has no internet permission.
- Does your app collect or share any of the required user data types? **No.**
- Is all of the user data collected by your app encrypted in transit? Not
  applicable (nothing is collected).
- Do you provide a way for users to request that their data is deleted?
  Nothing is held by the developer; on the phone, You → Privacy → Erase all
  data deletes everything.

Peer-to-peer crew sync and sharing codes are user-initiated transfers to people
the user chooses, which Google's guidance does not count as collection or
sharing. If you ever add a server, analytics or crash reporting, update this.

**Health apps declaration:** RepUp is a fitness app (exercise tracking and
coaching). It is not a medical device and makes no medical claims.

**Health Connect permissions** (the declaration form asks for each one):

| Permission | Why RepUp needs it |
| --- | --- |
| Read sleep | Sleep duration is part of the daily readiness score that chooses today's workout. |
| Read resting heart rate | Compared with your baseline for the readiness score. |
| Read heart rate variability | Compared with your baseline for the readiness score. |
| Read steps | Shown on the readiness card as today's activity. |
| Read active calories burned | Shown on the readiness card as today's activity. |
| Write exercise | Saves RepUp workouts to Health Connect when the user turns it on. |
| Write total calories burned | Saves the calories of those workouts. |

All of it is processed on the phone only. The app shows its privacy policy when
Health Connect opens it from the permissions screen (`/privacy` route).

**Foreground services:** none used by RepUp. (The `FOREGROUND_SERVICE` and
`WAKE_LOCK` permissions come from Google's WorkManager library used by ML Kit.)

**Exact alarms:** not used; reminders use inexact scheduling.

## 6. Release

1. Create the app in Play Console (default language English (United States)).
2. Fill **Main store listing** from `fastlane/metadata/android/en-US`, then add
   the Hindi, Spanish, French and German translations from their folders.
3. Upload `app-release.aab` to **Internal testing**, install it on a phone
   through the testing link, and check: camera counting, reminders arriving,
   Health Connect permissions, and Nearby sync between two phones.
4. Promote to closed testing, then production. New personal developer accounts
   must run a closed test with at least 12 testers for 14 days first.

## Regenerating the assets

```bash
python3 tool/brand/brand.py      # logo, launcher/iOS icons, Play icon
python3 tool/store/listing.py    # store text (edit it there)
# raw screens, once per language (REPUP_SHOTS_LANG = "", hi, es, fr, de):
REPUP_SHOTS=/tmp/shots REPUP_SHOTS_SCALE=3 REPUP_SHOTS_LANG=hi \
  REPUP_SHOTS_FALLBACK_FONT=/path/NotoSansDevanagari-Regular.ttf \
  flutter test test/screenshots_test.dart
python3 tool/store/graphics.py /tmp/shots /path/NotoSansDevanagari-Regular.ttf
```

The image tools need `pip install fonttools Pillow markdown` and Node with
Playwright.
