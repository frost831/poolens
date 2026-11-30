#!/bin/bash
# Run only in a trusted one-shot macOS GitHub runner checkout. No distribution
# identity, provisioning profile, keychain setup, store call or network upload.
set -eu -o pipefail
expected=5bb949da551f9d693904453cd836f358d6a9784f
[[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_REPOSITORY:-}" == frost831/poolens ]]
[[ "${RUNNER_OS:-}" == macOS && -n "${RUNNER_TEMP:-}" && -d "$RUNNER_TEMP" ]]
git diff --exit-code "$expected" HEAD -- ios SplashLens.xcodeproj project.yml
for item in ios SplashLens.xcodeproj project.yml; do
  test "$(git rev-parse "$expected:$item")" = "$(git rev-parse "HEAD:$item")"
done
work=$(mktemp -d "$RUNNER_TEMP/fieldtools-release.XXXXXXXX")
archive="$work/SplashLens.xcarchive"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
xcodebuild -project SplashLens.xcodeproj -scheme SplashLens -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$work/derived" \
  -archivePath "$archive" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  COMPILER_INDEX_STORE_ENABLE=NO DEBUG_INFORMATION_FORMAT=dwarf-with-dsym archive
python3 qa/native/release/inspect_archive.py "$archive" "$expected" "$work/manifest.json"
cert=qa/native/release/transfer-recipient.pem
expected_pem=79de912b1ab2302ff90d29b386870319b2c3abf8caeaa45b5b3061f3a10d8bf4
test "$(shasum -a 256 "$cert" | cut -d' ' -f1)" = "$expected_pem"
ssl="$(brew --prefix openssl@3)/bin/openssl"
"$ssl" x509 -in "$cert" -noout -checkend 1800
test "$(jq -er '.totalBytes' "$work/manifest.json")" -le 67108864
/usr/bin/ditto -c -k --norsrc --noextattr --noqtn --keepParent "$archive" "$work/unsigned.zip"
safe="$RUNNER_TEMP/fieldtools-encrypted-transfer"
mkdir -m 700 "$safe"
"$ssl" cms -encrypt -binary -aes-256-gcm -outform DER -in "$work/unsigned.zip" \
  -out "$safe/archive.cms" -recip "$cert" -keyopt rsa_padding_mode:oaep -keyopt rsa_oaep_md:sha256
ziphash="$(shasum -a 256 "$work/unsigned.zip" | cut -d' ' -f1)"
cmshash="$(shasum -a 256 "$safe/archive.cms" | cut -d' ' -f1)"
jq --arg z "$ziphash" --arg c "$cmshash" --arg r "$GITHUB_RUN_ID" --arg h "$GITHUB_SHA" \
  '. + {zipSHA256:$z,ciphertextSHA256:$c,run:$r,runnerCheckout:$h}' "$work/manifest.json" > "$safe/manifest.json"
test "$(find "$safe" -type f | wc -l | tr -d ' ')" = 2
printf 'Unsigned archive verified. Only ciphertext and manifest selected for transfer. No store submission.\n'
