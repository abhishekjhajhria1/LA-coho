#!/usr/bin/env bash
# Creates a Play Store upload key and android/key.properties.
#   cd rep_coach && tool/make_upload_key.sh
# Keep android/upload-keystore.jks and its password somewhere safe (a password
# manager): Play needs every update signed with it. Both files are git-ignored.
set -euo pipefail
cd "$(dirname "$0")/../android"
if [[ -e upload-keystore.jks || -e key.properties ]]; then
  echo "android/upload-keystore.jks or android/key.properties already exists." >&2
  exit 1
fi
read -r -s -p "Choose a keystore password (6+ characters): " pass; echo
read -r -s -p "Repeat it: " again; echo
if [[ "$pass" != "$again" || ${#pass} -lt 6 ]]; then
  echo "Passwords differ or are too short." >&2
  exit 1
fi
read -r -p "Your name or company (for the certificate): " owner
keytool -genkeypair -v -keystore upload-keystore.jks -storetype PKCS12 \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload \
  -storepass "$pass" -keypass "$pass" -dname "CN=${owner:-RepUp}"
umask 077
cat > key.properties <<PROPS
storeFile=upload-keystore.jks
storePassword=$pass
keyAlias=upload
keyPassword=$pass
PROPS
echo "Created android/upload-keystore.jks and android/key.properties."
echo "Back up the keystore and password: you need them for every update."
