#!/bin/bash
# 내놓을 설치 파일과 업데이트 목록을 dist/site/ 에 만들고 애플 인증까지 받는다. 어디에도 올리지는 않는다. 사용: ./release.sh
# dist/site/ 의 두 파일을 https://seisalab.com/bank/ 아래에 그대로 올리면, 깔려 있는 앱이 하루 안에 스스로 바뀐다
# 앱 암호(seisa)와 업데이트 서명 열쇠(seisa-hangulkeeper)는 키체인에 있는 지킴이 것을 같이 쓴다
set -euo pipefail
cd "$(dirname "$0")"; V=$(cat VERSION); APP=dist/BankKeeper.app; O=dist/site; DMG="$O/BankKeeper-$V.dmg"; P=seisa; WEB=https://seisalab.com/bank
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
xcrun notarytool history --keychain-profile $P >/dev/null 2>&1 || { echo "앱 암호가 없거나 맞지 않아요"; exit 1; }
K() { vendor/bin/sign_update --account seisa-hangulkeeper "$@"; }
echo ok >"$T/try"; K "$T/try" >/dev/null || { echo "업데이트 서명 열쇠를 쓸 수 없어요"; exit 1; }
send() { # 애플에 보내고 답을 기다린다. 통과가 아니면 까닭을 보여 주고 멈춘다
  xcrun notarytool submit "$1" --keychain-profile $P --wait --timeout 1h --output-format json >"$T/r.json" || { cat "$T/r.json"; exit 1; }
  local id st; id=$(plutil -extract id raw "$T/r.json"); st=$(plutil -extract status raw "$T/r.json"); echo "애플 답: $st ($(basename "$1"))"
  [ "$st" = Accepted ] || { xcrun notarytool log "$id" --keychain-profile $P; exit 1; }
}
RELEASE=1 FEED="$WEB/appcast.xml" EDKEY="$(cat vendor/update-key.pub)" ./build.sh; rm -rf "$O"; mkdir -p "$O"
ditto -c -k --keepParent "$APP" "$T/BankKeeper.zip"; send "$T/BankKeeper.zip"; xcrun stapler staple -q "$APP"
mkdir "$T/dmg"; ditto "$APP" "$T/dmg/BankKeeper.app"; ln -s /Applications "$T/dmg/Applications"
hdiutil create -quiet -volname "BankKeeper" -srcfolder "$T/dmg" -fs HFS+ -format UDZO "$DMG"; codesign --sign "Developer ID Application" --timestamp "$DMG"
send "$DMG"; xcrun stapler staple -q "$DMG"; xcrun stapler validate -q "$APP"; xcrun stapler validate -q "$DMG"
spctl -a -t exec -vv "$APP" 2>&1 | sed 's/(.*)//'; spctl -a -t open --context context:primary-signature "$DMG" && echo "설치 파일도 맥이 통과시킴"
cat >"$O/appcast.xml" <<F
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><title>보안 프로그램 필요할 때만</title><link>https://seisalab.com/ko/bank/</link><language>ko</language>
<item><title>$V</title><pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate><sparkle:version>$V</sparkle:version><sparkle:shortVersionString>$V</sparkle:shortVersionString><sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
<enclosure url="$WEB/BankKeeper-$V.dmg" type="application/octet-stream" $(K "$DMG")/></item></channel></rss>
F
xmllint --noout "$O/appcast.xml"; K --verify "$DMG" "$(sed -n 's/.*edSignature="\([^"]*\)".*/\1/p' "$O/appcast.xml")" && echo "업데이트 서명 정상"
echo "만듦: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
