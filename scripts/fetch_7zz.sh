#!/usr/bin/env bash
# Downloads the official 7-Zip console binary (7zz) for macOS arm64 into Vendor/.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${SEVENZIP_VERSION:-26.06}"
COMPACT="${VERSION//./}"
URL="https://github.com/ip7z/7zip/releases/download/${VERSION}/7z${COMPACT}-mac.tar.xz"

mkdir -p Vendor
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading 7-Zip ${VERSION} from ${URL} ..."
curl -fL --retry 3 --max-time 180 -o "$TMP/7zip.tar.xz" "$URL"
tar -xf "$TMP/7zip.tar.xz" -C "$TMP" 7zz License.txt readme.txt
cp "$TMP/7zz" Vendor/7zz
cp "$TMP/License.txt" Vendor/License.txt
cp "$TMP/readme.txt" Vendor/readme.txt
chmod +x Vendor/7zz

echo "Installed Vendor/7zz:"
./Vendor/7zz | head -2
