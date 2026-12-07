#!/usr/bin/env bash
# One-time setup for a repo created from this template: renames the app, sets the bundle id, and
# points the workflows' remote actions at the new repo. Run it once, from the repo root, on a clean
# working tree, then commit the result.
#
#   scripts/init-template.sh --repo <owner/name> --name <AppName> --bundle-id <com.company.app> [--display-name "My App"]
#
#   --repo          the new GitHub repo. Workflows use `<owner/name>/.github/actions/...@main`, so the
#                   jobs that hold write tokens run main's copy of the scripts (see .github/README.md).
#   --name          PascalCase, letters and digits only: the Xcode project, scheme, and RN module name.
#   --bundle-id     iOS bundle identifier and Android applicationId (reverse DNS, lowercase).
#   --display-name  the name under the app icon (default: --name).
set -euo pipefail
cd "$(dirname "$0")/.."

OLD_NAME=RNAgentTemplate
OLD_ID=com.example.rnagenttemplate
# The slug the workflows use now (the template's own, PoorTable/rn-agent-template, in a fresh copy).
OLD_REPO=$(sed -nE 's#^[[:space:]]*uses: ([^/]+/[^/]+)/\.github/actions/agent-prep@main.*#\1#p' .github/workflows/ci.yml | head -n1)
[ -n "$OLD_REPO" ] || { echo "Can't find the agent-prep action in .github/workflows/ci.yml" >&2; exit 1; }

repo="" name="" bundle_id="" display=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo=$2; shift 2 ;;
    --name) name=$2; shift 2 ;;
    --bundle-id) bundle_id=$2; shift 2 ;;
    --display-name) display=$2; shift 2 ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
display=${display:-$name}

[[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || { echo "--repo must be owner/name" >&2; exit 2; }
[[ $name =~ ^[A-Z][A-Za-z0-9]+$ ]] || { echo "--name must be PascalCase letters and digits" >&2; exit 2; }
[[ $bundle_id =~ ^[a-z][a-z0-9]*(\.[a-z][a-z0-9_]*)+$ ]] || { echo "--bundle-id must look like com.company.app" >&2; exit 2; }
[[ $display != *[\"\\\<\>\&]* ]] || { echo "--display-name can't contain \" \\ < > &" >&2; exit 2; }
if [ ! -d "ios/$OLD_NAME" ]; then echo "Already initialized (ios/$OLD_NAME is gone)." >&2; exit 1; fi
if git rev-parse --git-dir >/dev/null 2>&1 && [ -n "$(git status --porcelain)" ]; then
  echo "Commit or stash your changes first: this script edits many files." >&2; exit 1
fi

# Text files that carry the old names (no dependencies, build output or binaries).
files() {
  grep -rIl --exclude-dir=node_modules --exclude-dir=Pods --exclude-dir=.git --exclude-dir=build \
    --exclude-dir=vendor --exclude=init-template.sh -e "$1" . || true
}
replace() {   # <literal old> <literal new>
  local f
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    OLD=$1 NEW=$2 perl -pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/g' "$f"
  done < <(files "$1")
}

echo "Repo:       $OLD_REPO -> $repo"
replace "$OLD_REPO" "$repo"

echo "Bundle id:  $OLD_ID -> $bundle_id"
replace "$OLD_ID" "$bundle_id"

echo "App name:   $OLD_NAME -> $name"
# Display name first (app.json displayName, Info.plist, strings.xml), then the module name.
perl -0pi -e "s/(\"displayName\":\\s*)\"[^\"]*\"/\$1\"$display\"/" app.json
perl -0pi -e "s|(<key>CFBundleDisplayName</key>\\s*<string>)[^<]*(</string>)|\${1}$display\${2}|" "ios/$OLD_NAME/Info.plist"
perl -0pi -e "s|(<string name=\"app_name\">)[^<]*(</string>)|\${1}$display\${2}|" android/app/src/main/res/values/strings.xml
replace "$OLD_NAME" "$name"
schemes="ios/$OLD_NAME.xcodeproj/xcshareddata/xcschemes"
mv "$schemes/$OLD_NAME.xcscheme" "$schemes/$name.xcscheme"
mv "ios/$OLD_NAME.xcodeproj" "ios/$name.xcodeproj"
mv "ios/$OLD_NAME" "ios/$name"
rm -rf "ios/$OLD_NAME.xcworkspace"
rm -rf ios/Pods ios/build
# npm's package name (lowercase) in package.json and the lockfile; app.json keeps the module name.
lower=$(tr '[:upper:]' '[:lower:]' <<<"$name")
for f in package.json package-lock.json; do
  [ -f "$f" ] && OLD="\"name\": \"$name\"" NEW="\"name\": \"$lower\"" perl -pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/g' "$f"
done

echo "Android:    namespace com.rnagenttemplate -> $bundle_id"
src=android/app/src/main/java
mkdir -p "$src/${bundle_id//.//}"
git mv -k "$src/com/rnagenttemplate/"* "$src/${bundle_id//.//}/" 2>/dev/null || mv "$src/com/rnagenttemplate/"* "$src/${bundle_id//.//}/"
rmdir "$src/com/rnagenttemplate" 2>/dev/null || true
rmdir "$src/com" 2>/dev/null || true
replace "com.rnagenttemplate" "$bundle_id"

echo
echo "Done. Next:"
echo "  1. npm install && (cd ios && bundle install && bundle exec pod install)"
echo "  2. npm run verify, then run the app: npm run ios / npm run android"
echo "  3. Commit, push, and follow .github/README.md (\"Setting up a new repo\"): secrets, labels, ruleset."
