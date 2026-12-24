#!/bin/zsh
# AltStore Classic / Feather用の未署名IPAを作る。
# 使い方: scripts/build-ipa.sh [出力先（省略時は build/）]
#
# 再署名ツールはアプリの署名に埋め込まれたエンタイトルメントを見てApp Groupを設定する。
# 完全に未署名だとApp Groupが失われるため、エンタイトルメント付きのアドホック署名を付ける。
set -euo pipefail
cd "${0:A:h}/.."
out="${1:-build}"
mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

project=(-project UniversalStickerManager.xcodeproj -scheme UniversalStickerManager -configuration Release)
xcodebuild -quiet "${project[@]}" -destination 'generic/platform=iOS' -derivedDataPath "${DERIVED_DATA:-$work/dd}" \
  -clonedSourcePackagesDirPath "${PACKAGES:-$work/packages}" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO SYMROOT="$work/products" build

settings=$(xcodebuild "${project[@]}" -clonedSourcePackagesDirPath "${PACKAGES:-$work/packages}" -showBuildSettings 2>/dev/null)
setting() { awk -v key="$1" '$1 == key { print $3; exit }' <<< "$settings" }
group=$(setting USM_APP_GROUP) version=$(setting MARKETING_VERSION)
[[ -n "$group" && -n "$version" ]] || { print -u2 "USM_APP_GROUPかMARKETING_VERSIONを取得できませんでした"; exit 1; }
sed "s/\$(USM_APP_GROUP)/$group/" Config/App.entitlements > "$work/app.entitlements"

mkdir "$work/Payload"
cp -R "$work/products/Release-iphoneos/UniversalStickerManager.app" "$work/Payload/"
app="$work/Payload/UniversalStickerManager.app"
for target in "$app"/PlugIns/*.appex "$app"; do
  codesign --force --sign - --entitlements "$work/app.entitlements" --generate-entitlement-der "$target"
done
codesign --verify --deep --strict "$app"

ipa="${out:A}/StickerStudio-$version.ipa"
rm -f "$ipa"
(cd "$work" && zip -qry "$ipa" Payload)
print "作成しました: $ipa"
print "App Group: $group"
