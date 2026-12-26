#!/bin/bash
# 앱을 만들어 dist/에 둔다. 사용: ./build.sh
# 남에게 내놓을 판은 ./release.sh
# 업데이트를 넣으려면 FEED(새 판 목록 주소)와 EDKEY(업데이트 공개 열쇠)를 준다. 없으면 업데이트 없는 판이 나온다
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(cat VERSION); APP="dist/BankKeeper.app"
# TRY=1이면 시험용(명령으로 지우기 시험). 내놓지 않는다
# 내놓는 판(RELEASE=1)이 아니면 DEV. 시험 스크립트가 누르는 것을 흉내 낼 수 있다(-do)
X=(); if [ -n "${TRY:-}" ]; then X=(-Xswiftc -DTRY --scratch-path .build/try); APP="dist/try/BankKeeper.app"; elif [ -z "${RELEASE:-}" ]; then X=(-Xswiftc -DDEV --scratch-path .build/dev); fi
swift build -c release --arch arm64 --arch x86_64 ${X[@]+"${X[@]}"} 2>&1 | grep -E 'error|warning|Compiling|Build' | tail -5
BIN=$(swift build -c release --arch arm64 --arch x86_64 ${X[@]+"${X[@]}"} --show-bin-path)/Bank
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"; cp "$BIN" "$APP/Contents/MacOS/BankKeeper"
# 관리자 도우미
mkdir -p "$APP/Contents/Library"; cp "$(dirname "$BIN")/BankHelper" "$APP/Contents/Library/com.seisalab.bank.helper"
# 보이는 이름은 한글, 디스크에 적히는 이름은 영어
R="$APP/Contents/Resources"; mkdir -p "$R/ko.lproj"; cp art/AppIcon.icns "$R/"
[ -n "${RELEASE:-}" ] || sed -n '/^  static let script = /,/^"""#/p' Sources/Bank/Setup.swift | sed '1d;$d' > "$R/install.sh" # 가상 맥에서 암호 창 없이 깔 때 쓴다
printf '"CFBundleDisplayName" = "보안 프로그램 필요할 때만";\n"CFBundleName" = "보안 프로그램 필요할 때만";\n' > "$R/ko.lproj/InfoPlist.strings"
UP=""
if [ -n "${FEED:-}" ]; then
  mkdir -p "$APP/Contents/Frameworks"; ditto vendor/Sparkle.framework "$APP/Contents/Frameworks/Sparkle.framework"
  cp vendor/Sparkle-LICENSE "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Resources/LICENSE"
  UP="<key>SUFeedURL</key><string>$FEED</string><key>SUPublicEDKey</key><string>$EDKEY</string><key>SUEnableAutomaticChecks</key><true/><key>SUAutomaticallyUpdate</key><true/>"
fi
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.seisalab.bank</string>
<key>CFBundleName</key><string>BankKeeper</string>
<key>CFBundleDisplayName</key><string>BankKeeper</string>
<key>LSHasLocalizedDisplayName</key><true/>
<key>CFBundleExecutable</key><string>BankKeeper</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>ko</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
$UP
</dict></plist>
P
# 평소에는 개발용으로, 내놓는 판(RELEASE=1, release.sh가 줌)은 배포용으로 서명한다. 애플 인증에는 서명 시각이 있어야 하고 인터넷이 필요하다
if [ -n "${RELEASE:-}" ]; then WHO='Developer ID Application'; TS=--timestamp; else WHO='Apple Development'; TS=--timestamp=none; fi
ID=$(security find-identity -v -p codesigning | grep "$WHO" | head -1 | awk '{print $2}' || true)
[ -n "$ID" ] || [ -z "${RELEASE:-}" ] || { echo "배포용 인증서가 이 맥에 없어요"; exit 1; }
S() { codesign --force --options runtime $TS --sign "${ID:--}" "$@"; }
K="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$K" ]; then # 안쪽 것부터 서명한다
  S "$K/Versions/B/XPCServices/Installer.xpc"; S --preserve-metadata=entitlements "$K/Versions/B/XPCServices/Downloader.xpc"; S "$K/Versions/B/Autoupdate"; S "$K/Versions/B/Updater.app"; S "$K"
fi
S --identifier com.seisalab.bank.helper "$APP/Contents/Library/com.seisalab.bank.helper"
S "$APP"
codesign --verify --strict --deep "$APP" && echo "만듦: $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/BankKeeper"), $(du -sh "$APP" | cut -f1))"
