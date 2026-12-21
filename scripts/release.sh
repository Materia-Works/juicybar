#!/bin/zsh
# Builds a release: tests, universal build, Developer ID signature, Apple notarization, zip and Sparkle appcast.
# It does NOT publish: it leaves the files in build/release/<version>/ and prints the publish command.
#   scripts/release.sh            from a clean main
#   scripts/release.sh --test     from any state, to try the pipeline; its output is not for publishing
set -euo pipefail
cd "$(dirname "$0")/.."
identity="Developer ID Application: Fabio Cingolani (564GNZ95ST)"
profile=juicybar          # notarytool keychain profile
key_account=juicybar      # Sparkle signing key in the login keychain
repo=Materia-Works/juicybar
version=$(sed -n 's/^    MARKETING_VERSION: "\(.*\)"$/\1/p' project.yml)
build=$(sed -n 's/^    CURRENT_PROJECT_VERSION: "\(.*\)"$/\1/p' project.yml)
[[ -n "$version" && -n "$build" ]] || { echo "no version in project.yml"; exit 1; }
test_run=false; [[ "${1:-}" == "--test" ]] && test_run=true
# Without these nobody could buy or unlock the app. Polar answers "not valid" to every key if the id is wrong.
polar_ok() {
  grep -qE '^ *JuicyPolarOrganization: "[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}"$' project.yml ||
    { echo "JuicyPolarOrganization in project.yml is not an organization id (a UUID)"; return 1; }
  grep -qE '^ *JuicyCheckoutURL: "https://[^"]+"$' project.yml || { echo "JuicyCheckoutURL in project.yml is not an https address"; return 1; }
}
polar_ok || $test_run || exit 1
commit=$(git rev-parse HEAD)   # read once: the tag must name what was built, whatever happens meanwhile
if ! $test_run; then
  [[ "$(git branch --show-current)" == main ]] || { echo "not on main"; exit 1; }
  # Untracked files count: XcodeGen compiles whatever is in the source folders. (.hades is the owner's terminal.)
  [[ -z "$(git status --porcelain -- . ':!.hades')" ]] || { echo "uncommitted or untracked files"; exit 1; }
  git fetch -q origin main --tags
  [[ "$commit" == "$(git rev-parse origin/main)" ]] || { echo "main is not level with origin/main"; exit 1; }
  [[ -z "$(git tag -l "v$version")" ]] || { echo "v$version is already released: raise the version in project.yml"; exit 1; }
  # Sparkle compares only the build number: one that does not grow is never offered to anyone.
  last=$(git tag -l 'v*' --sort=-v:refname | head -1)
  if [[ -n "$last" ]]; then
    last_build=$(git show "$last:project.yml" | sed -n 's/^    CURRENT_PROJECT_VERSION: "\(.*\)"$/\1/p')
    (( build > last_build )) || { echo "build $build is not higher than $last_build ($last): raise CURRENT_PROJECT_VERSION"; exit 1; }
  fi
fi
out="build/release/$version"; $test_run && out="build/release/test-$version"
derived="build/release/derived"
rm -rf "$out" "$derived/Build"; mkdir -p "$out"

echo "== JuicyBar $version ($build): tests and build"
(cd JuicyCore && swift test --parallel) >"$out/tests.log" 2>&1 & tests=$!
{ xcodegen -q && xcodebuild -project JuicyBar.xcodeproj -scheme JuicyBar -configuration Release \
    -destination "generic/platform=macOS" -derivedDataPath "$derived" build; } >"$out/build.log" 2>&1 & compile=$!
wait $tests || { echo "tests failed: $out/tests.log"; kill $compile 2>/dev/null; exit 1; }
wait $compile || { echo "build failed: $out/build.log"; grep "error:" "$out/build.log" | sort -u | head; exit 1; }

app="$out/JuicyBar.app"
mv "$derived/Build/Products/Release/JuicyBar.app" "$app"
# macOS registers every copy it sees; a second one would take over the installed app's widgets.
forget_copies() {
  local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$lsregister" -u "$PWD/$derived/Build/Products/Release/JuicyBar.app" >/dev/null 2>&1 || true
  "$lsregister" -u "$PWD/$app" >/dev/null 2>&1 || true
}
trap forget_copies EXIT
for binary in "$app/Contents/MacOS/JuicyBar" "$app/Contents/PlugIns/JuicyWidget.appex/Contents/MacOS/JuicyWidget"; do
  archs=" $(lipo -archs "$binary") "
  [[ "$archs" == *" arm64 "* && "$archs" == *" x86_64 "* ]] || { echo "not universal:$archs$binary"; exit 1; }
done

echo "== signature"
# Xcode signs the framework but not the helpers inside it; notarization needs ours on each, inside out.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
sign() {
  codesign --force --timestamp --options runtime --sign "$identity" "$@" 2>>"$out/sign.log" ||
    { echo "signing failed: $out/sign.log"; forget_copies; exit 1; }
}
sign "$sparkle/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$sparkle/Versions/B/XPCServices/Downloader.xpc"
sign "$sparkle/Versions/B/Autoupdate"
sign "$sparkle/Versions/B/Updater.app"
sign "$sparkle"
sign --preserve-metadata=entitlements "$app"
codesign --verify --deep --strict "$app"

echo "== notarization (Apple usually answers in a few minutes)"
ditto -c -k --keepParent "$app" "$out/submit.zip"
xcrun notarytool submit "$out/submit.zip" --keychain-profile "$profile" --wait --timeout 30m | tee "$out/notary.log"
grep -q "status: Accepted" "$out/notary.log" || {
  id=$(sed -n 's/^ *id: //p' "$out/notary.log" | head -1)
  xcrun notarytool log "$id" --keychain-profile "$profile"; exit 1; }
rm "$out/submit.zip"
xcrun stapler staple -q "$app"
spctl --assess --type execute --verbose "$app"

echo "== archive and appcast"
mkdir "$out/publish"
ditto -c -k --keepParent "$app" "$out/publish/JuicyBar-$version.zip"
"$derived/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast" --account "$key_account" --maximum-deltas 0 \
  --download-url-prefix "https://github.com/$repo/releases/download/v$version/" --link "https://github.com/$repo" "$out/publish"
grep -q "sparkle:edSignature" "$out/publish/appcast.xml" || { echo "the appcast is not signed"; exit 1; }

if $test_run; then
  mv "$out/publish" "$out/do-not-publish"
  echo; echo "TEST BUILD, do not publish: $out"; exit 0
fi
echo; echo "Ready, NOT published: $out/publish"
echo "To publish:"
echo "  gh release create v$version -R $repo --target $commit --title \"JuicyBar $version\" --notes-file <notes> $out/publish/*"
