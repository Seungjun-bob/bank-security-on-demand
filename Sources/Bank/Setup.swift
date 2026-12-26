/// 관리자 도우미를 까는 명령. 파일로 두면 다른 프로그램이 바꿔 놓은 것을 관리자 권한으로 돌릴 수 있어서 앱 안에 넣어 둔다.
/// 시험용 판에만 build.sh가 여기서 뽑아 install.sh로 넣는다
enum Setup {
  static let script = #"""
#!/bin/sh
# 관리자 도우미를 깐다. 앱이 맥 암호를 받아 한 번 돌린다. $1은 앱 경로
set -e
ID=com.seisalab.bank.helper; T=/Library/PrivilegedHelperTools/$ID; P=/Library/LaunchDaemons/$ID.plist; S="$1/Contents/Library/$ID"
/bin/mkdir -p /Library/PrivilegedHelperTools
/bin/rm -f "$T.new"; /bin/cp "$S" "$T.new"; /usr/sbin/chown root:wheel "$T.new"; /bin/chmod 755 "$T.new"
# 옮겨 온 다음에 우리 서명인지 본다
/usr/bin/codesign --verify --strict --all-architectures -R="anchor apple generic and identifier \"$ID\" and certificate leaf[subject.OU] = \"GWY5AXTX2Z\"" "$T.new"
/bin/mv -f "$T.new" "$T"
/bin/cat > "$P" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>$ID</string><key>Program</key><string>$T</string><key>MachServices</key><dict><key>$ID</key><true/></dict><key>RunAtLoad</key><true/><key>KeepAlive</key><true/><key>ProcessType</key><string>Interactive</string><key>AssociatedBundleIdentifiers</key><string>com.seisalab.bank</string></dict></plist>
X
/usr/sbin/chown root:wheel "$P"; /bin/chmod 644 "$P"
/bin/launchctl bootout system/$ID 2>/dev/null || true
# 옛 도우미는 꺼 둔 프로그램을 켜고 끝나느라 몇 초 걸린다. 다 끝난 다음에 올려야 한다
n=0; while [ $n -lt 100 ] && /bin/launchctl print system/$ID >/dev/null 2>&1; do /bin/sleep 0.2; n=$((n+1)); done
/bin/launchctl enable system/$ID
/bin/launchctl bootstrap system "$P"
"""#
}
