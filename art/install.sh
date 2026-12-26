#!/bin/sh
# 관리자 도우미를 깐다. 앱이 맥 암호를 받아 한 번 돌린다. 사용: install.sh 앱경로
set -e
ID=com.seisalab.bank.helper; T=/Library/PrivilegedHelperTools/$ID; P=/Library/LaunchDaemons/$ID.plist; S="$1/Contents/Library/$ID"
/bin/mkdir -p /Library/PrivilegedHelperTools
/bin/rm -f "$T.new"; /bin/cp "$S" "$T.new"; /usr/sbin/chown root:wheel "$T.new"; /bin/chmod 755 "$T.new"
# 옮겨 온 다음에 우리 서명인지 본다
/usr/bin/codesign --verify --strict -R="anchor apple generic and identifier \"$ID\" and certificate leaf[subject.OU] = \"GWY5AXTX2Z\"" "$T.new"
/bin/mv -f "$T.new" "$T"
/bin/cat > "$P" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>$ID</string><key>Program</key><string>$T</string><key>MachServices</key><dict><key>$ID</key><true/></dict><key>RunAtLoad</key><true/><key>KeepAlive</key><true/><key>ProcessType</key><string>Interactive</string><key>AssociatedBundleIdentifiers</key><string>com.seisalab.bank</string></dict></plist>
X
/usr/sbin/chown root:wheel "$P"; /bin/chmod 644 "$P"
/bin/launchctl bootout system/$ID 2>/dev/null || true
/bin/launchctl enable system/$ID
/bin/launchctl bootstrap system "$P"
