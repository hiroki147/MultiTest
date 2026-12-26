#!/bin/sh
# iOS 6 - 26 用 (armv7 + arm64) の IPA を作る。macOS + Xcode で実行
set -e
cd "$(dirname "$0")"

if [ ! -d sdks ]; then
    git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks.git
fi
(cd sdks && git sparse-checkout set iPhoneOS9.3.sdk iPhoneOS10.3.sdk)
# 10.3 の libobjc 定義には armv7 用の関数が抜けているので 9.3 のものに差し替える
cp sdks/iPhoneOS9.3.sdk/usr/lib/libobjc.A.tbd sdks/iPhoneOS10.3.sdk/usr/lib/libobjc.A.tbd

# SDK のバージョンをアプリに記録させる (無いと iOS 15 以降で落ちる)
echo '{"Version":"10.3","MaximumDeploymentTarget":"10.3.99","CanonicalName":"iphoneos10.3"}' > sdks/iPhoneOS10.3.sdk/SDKSettings.json

# iOS 6 より前向けの起動コードは 10.3 に無いので 9.3 からコピー
cp sdks/iPhoneOS9.3.sdk/usr/lib/crt1*.o sdks/iPhoneOS10.3.sdk/usr/lib/

rm -rf build
APP=build/Payload/MultiTest.app
mkdir -p "$APP"

compile() {
    minimum="$1"
    shift
    xcrun clang "$@" \
        -isysroot "$PWD/sdks/iPhoneOS10.3.sdk" \
        -miphoneos-version-min="$minimum" \
        -fno-objc-arc -fno-modules -Os \
        -Wl,-ld_classic \
        -framework UIKit -framework Foundation -framework CoreGraphics -framework AVFoundation -framework AudioToolbox -weak_framework CoreMotion -framework CoreLocation -framework QuartzCore \
        main.m files.m
}
# armv7 は iOS 3 とクラスの置き場所が違うので flat namespace でリンクする
compile 3.0 -arch armv7 -Wl,-flat_namespace -Wl,-no_pie -o build/armv7
compile 7.0 -arch arm64 -o build/arm64
lipo -create build/armv7 build/arm64 -output "$APP/MultiTest"

cp Info.plist Default-568h@2x.png "$APP/"
codesign -f -s - --digest-algorithm=sha1,sha256 "$APP"

lipo -info "$APP/MultiTest"
otool -l -arch all "$APP/MultiTest" | grep -A4 -E 'LC_VERSION_MIN|LC_BUILD'
if ! otool -l -arch all "$APP/MultiTest" | grep -qE '^ +sdk 10\.3'; then
    echo "NG: SDK のバージョンが記録されていません"; exit 1
fi
rm -f MultiTest.ipa
(cd build && zip -qr ../MultiTest.ipa Payload)
# TrollStore・脱獄用 (本体ファイルが見られる権限つき)
codesign -f -s - --digest-algorithm=sha1,sha256 --entitlements full.entitlements "$APP"
rm -f MultiTest-Full.tipa
(cd build && zip -qr ../MultiTest-Full.tipa Payload)
echo "OK: MultiTest.ipa / MultiTest-Full.tipa"
