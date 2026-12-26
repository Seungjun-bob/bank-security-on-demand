# 보안 프로그램 필요할 때만

은행과 관공서 사이트 때문에 설치한 보안 프로그램을 평소에는 꺼 두고, 사이트를 열면 켜 주는 맥 앱입니다. macOS 13 이상에서 씁니다.

설치는 [seisalab.com/ko/bank](https://seisalab.com/ko/bank/)에서 합니다.

## 하는 일

- "모두 끄기"를 누르면 보안 프로그램을 끄고, 맥을 켤 때 자동으로 실행되지 않게 합니다.
- 사이트가 보안 프로그램을 찾으면(127.0.0.1로 연결하면) 그 프로그램을 켜고 연결을 넘겨줍니다.
- 사이트를 닫고 10분쯤 지나면 다시 끕니다.
- 고른 프로그램을 삭제합니다. 삭제하기 전에 이름을 보여 주고 한 번 더 묻습니다.
- 앱을 지우거나 앱이 꺼진 채로 있으면 꺼 둔 프로그램을 모두 다시 켭니다. 시스템 설정에서 이 앱의 백그라운드 실행을 꺼도 그렇습니다.

이름을 알고 다루는 프로그램은 AhnLab Safe Transaction, INISAFE CrossWeb EX, IPinside, AnySign4PC, Veraport, Delfino, CrossEX, MagicLine4NX, UniSign, nProtect Online Security, TouchEn nxKey입니다. 목록은 [Table.swift](Sources/BankCore/Table.swift)에 있습니다. 여기 없는 프로그램을 찾으면 끌지 먼저 물어봅니다.

## 하지 않는 일

- 보안 프로그램을 설치해 주지 않습니다.
- 어느 사이트를 열었는지 알 수 없고, 주고받는 내용을 저장하지 않습니다. 켜지고 꺼진 시각만 맥에 남깁니다.
- 맥 기본 보안(XProtect, Gatekeeper)과, 네트워크 확장이나 보안 확장을 쓰는 회사 VPN과 백신은 끄지 않습니다.
- 프로그램 폴더에 공동인증서가 들어 있으면 그 프로그램은 삭제하지 않습니다.
- 새 버전을 확인할 때 말고는 인터넷에 연결하지 않습니다.

은행, 관공서, 보안 프로그램 회사와 제휴하지 않았습니다.

## 코드 구조

| 폴더 | 내용 |
|---|---|
| `Sources/BankCore` | 프로그램 목록, 찾기, 연결 넘겨주기, 삭제할 파일 목록 |
| `Sources/Bank` | 메뉴 막대 앱과 창. 도우미를 까는 명령은 `Setup.swift` |
| `Sources/BankHelper` | 관리자 권한으로 도는 도우미. 우리가 서명한 앱의 부탁만 받습니다 |
| `Tests` | 단위 테스트 |
| `art` | 아이콘 |
| `vendor` | 자동 업데이트에 쓰는 Sparkle 2.11.1 |

## 직접 빌드하기

macOS 13 이상과 Xcode가 필요합니다.

```sh
./build.sh              # dist/BankKeeper.app
swift test
```

앱과 도우미는 서명한 팀이 `GWY5AXTX2Z`일 때만 서로 연결됩니다. 직접 빌드해서 쓰려면 `Sources/BankCore/Talk.swift`와 `Sources/Bank/Setup.swift`에 있는 팀 번호를 자기 것으로 바꾸고 자기 인증서로 서명해야 합니다.

앱이 설치되어 있지 않으면 테스트 몇 개는 건너뜁니다.

`release.sh`는 배포용 인증서와 업데이트 서명 열쇠가 있는 맥에서만 됩니다.

## 보안 문제를 찾았을 때

이슈에 바로 올리지 말고 [help@seisalab.com](mailto:help@seisalab.com)으로 먼저 알려 주세요.

## 라이선스

코드는 [MIT](LICENSE)입니다. 앱 이름과 아이콘(`art`), Seisa 이름은 빼고입니다. 고쳐서 나눠 줄 때는 다른 이름과 아이콘을 써 주세요. 우리가 만든 앱은 [seisalab.com](https://seisalab.com/ko/bank/)에서만 나눠 줍니다.

`vendor`에 있는 [Sparkle](https://sparkle-project.org)은 [Sparkle 라이선스](vendor/Sparkle-LICENSE)를 따릅니다.
