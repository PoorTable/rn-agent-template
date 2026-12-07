#!/usr/bin/env bash
# Builds the app for the iOS simulator in the Release configuration (JS bundled into the app, no
# Metro), unsigned, into ios/build/Build/Products/Release-iphonesimulator/<App>.app. Used by ci.yml's
# `ios` job before the Maestro flows; run it locally after `bundle exec pod install` in ios/.
set -euo pipefail
cd "$(dirname "$0")/.."
app=$(node -p "require('./app.json').name")
version=$(node -p "require('./package.json').version")
build=$(node -p "require('./package.json').buildNumber")

set -x
xcodebuild \
  -workspace "ios/$app.xcworkspace" \
  -scheme "$app" \
  -configuration Release \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/build \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
  CODE_SIGNING_ALLOWED=NO \
  build | if command -v xcbeautify >/dev/null; then xcbeautify; else cat; fi
