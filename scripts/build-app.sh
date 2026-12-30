#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-debug}"
swift build --build-system swiftbuild --product ComponentCatalog --configuration "$configuration" --force-resolved-versions "$@"
bin=$(swift build --build-system swiftbuild --configuration "$configuration" --show-bin-path)
mkdir -p dist
stage=$(mktemp -d dist/.catalog-XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/ComponentCatalog.app"
resources="$app/Contents/Resources"
icons="$stage/AppIcon.iconset"
mkdir -p "$app/Contents/MacOS" "$resources/Licenses" "$icons"
cp Resources/Info.plist "$app/Contents/"
cp "$bin/ComponentCatalog" "$app/Contents/MacOS/"
for size in 16 32 128 256 512; do
    sips -s format png -z "$size" "$size" Resources/AppIcon.svg --out "$icons/icon_${size}x${size}.png" >/dev/null
    sips -s format png -z "$((size*2))" "$((size*2))" Resources/AppIcon.svg --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$resources/AppIcon.icns"

for bundle in ModelCatalog_ModelCatalog ModelCatalog_ModelCatalogUpdates swiftui-math_SwiftUIMath textual_Textual; do
    ditto "$bin/$bundle.bundle" "$resources/$bundle.bundle"
done
test -f "$resources/ModelCatalog_ModelCatalog.bundle/Contents/Resources/catalog-v2.sqlite"
queries="$resources/ModelCatalog_ModelCatalogUpdates.bundle/Contents/Resources"
test -f "$queries/v1.sql"
test -f "$queries/native.sql"
test -f "$queries/chat-fields.json"
cp LICENSE "$resources/Licenses/swift-component-catalog.txt"
cp Packages/Bonsplit/LICENSE "$resources/Licenses/Bonsplit.txt"
cp .build/checkouts/model-catalog/Epoch-AI.txt "$resources/Licenses/"
cp .build/checkouts/model-catalog/Kingy-AI.txt "$resources/Licenses/"
for dependency in model-catalog swift-concurrency-extras swift-forms-ui swift-settings-ui swiftui-math textual; do
    cp ".build/checkouts/$dependency/LICENSE" "$resources/Licenses/$dependency.txt"
done
cp .build/checkouts/textual/LICENSE-3rdparty.csv "$resources/Licenses/textual-3rdparty.csv"
cp .build/checkouts/swiftui-math/Sources/SwiftUIMath/mathFonts.bundle/LICENSE "$resources/Licenses/math-fonts.txt"

plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --deep "$app"
rm -rf dist/ComponentCatalog.app
mv "$app" dist/
echo "Built $PWD/dist/ComponentCatalog.app"
