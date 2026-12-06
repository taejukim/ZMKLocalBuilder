# ZMK Local Builder

SliceMK ErgoDox Wireless용 키맵을 편집하고, ZMK 펌웨어를 **Mac에서 직접 빌드**하는 SwiftUI 앱입니다.
[SliceMK 웹 구성기](https://config.slicemk.com/zmk/)를 분석해 같은 JSON 형식과 같은 변환 규칙을 따르도록 만들었습니다.
Docker나 서버는 필요 없습니다. SliceMK와는 관계없는 개인 프로젝트입니다.

## 설치

1. [Releases](https://github.com/taejukim/ZMKLocalBuilder/releases)에서 `ZMKLocalBuilder-<버전>.dmg`를 받아 엽니다.
2. `ZMK Local Builder`를 `Applications`로 끌어다 놓습니다. Apple Silicon과 Intel을 모두 지원하는 universal 빌드입니다.
3. 처음 실행할 때 확인이 필요합니다. Apple Developer ID로 서명·공증하지 않은 앱이라 macOS가 "확인할 수 없음"이라며 실행을 막습니다. 다음 중 하나로 허용합니다.
   - **시스템 설정 > 개인정보 보호 및 보안**에서 ZMK Local Builder의 **그래도 열기**를 누릅니다.
   - 또는 터미널에서 `/usr/bin/xattr -dr com.apple.quarantine "/Applications/ZMK Local Builder.app"`를 실행합니다. pyenv나 pip로 설치한 `xattr`가 먼저 잡히면 `-r` 옵션이 없어 실패하므로 전체 경로로 실행합니다.

## 직접 빌드

```bash
scripts/bundle-app.sh            # build/ZMK Local Builder.app 생성 (release, 이 Mac 아키텍처)
open "build/ZMK Local Builder.app"
VERSION=0.1.0 scripts/make-dmg.sh   # universal 앱 + build/ZMKLocalBuilder-0.1.0.dmg
swift test                       # Core 단위 테스트
```

요구 사항: macOS 15 이상, Xcode(또는 Command Line Tools), Python 3.10–3.13(`brew install python@3.13`).

첫 빌드 때 앱이 확인을 받은 뒤 아래 항목을 `~/.zmklocal`에 설치합니다. 시스템 전역에는 아무것도 설치하지 않습니다.

| 항목 | 크기 |
|---|---|
| Python venv (west, CMake 3.x, Ninja) | ~160 MB |
| Zephyr SDK 0.16.8 (ARM, sha256 고정) | ~900 MB |
| 리비전별 ZMK + Zephyr 소스 (`slicemk/zmk`) | ~750 MB |

빌드 시간은 클린 빌드 20–30초, 증분 빌드 10초 안팎입니다(Apple Silicon 기준).

## 기능

- **편집**: 레이어 추가·복제·이름 변경·삭제·순서 변경, 키별 behavior와 인자 지정, 맥 키보드로 키 감지, Custom DeviceTree, Kconfig, Advanced(로깅·KRO·마우스 속도·BT 파라미터)
- **키맵 등록**: 처음 실행하면 시작 화면에서 키맵을 추가합니다. 이후에는 마지막에 쓰던 키맵으로 바로 열립니다.
  - 추가 방법: "Add Keymap File…"(⌘O), 창에 끌어다 놓기, Dock 아이콘에 끌어다 놓기, 레이아웃 프리셋
  - `slicemk_keymap.json` (웹 구성기의 "Download Keymap Without Building")
  - 웹 구성기 빌드 묶음 `slicemk-YYYYMMDD-HHMMSS.zip` (압축은 풀지 않고 읽음)
  - 압축을 푼 묶음 폴더, 또는 묶음 여러 개가 든 상위 폴더 (최신순 선택창 표시)
  - 여러 키맵을 등록해 두고 툴바 왼쪽 키맵 메뉴에서 전환·이름 변경·삭제합니다.
- **저장**: 등록할 때 앱이 사본을 만들어 자동 저장합니다(`~/Library/Application Support/ZMK Local Builder/Keymaps`). 추가한 원본 파일은 수정하지 않습니다.
  - 웹 구성기용 파일은 `File > Export as slicemk_keymap.json…`(⌘⇧E)으로 내보냅니다.
- **빌드**: ⌘B. 생성된 `.keymap`/`.conf`는 "Generated Keymap" 탭에서 미리 볼 수 있습니다.
- **플래시**: 보드를 부트로더 모드(리셋 버튼 두 번)로 두면 나타나는 UF2 드라이브에 복사합니다.
- **CLI**: `zmklocal-cli import|validate|generate|build|preset|status` (앱 번들 `Contents/MacOS/`에도 포함)

## 변환 규칙

웹 구성기가 내려준 실제 빌드 묶음 5개로 검증했습니다. 바인딩 231개 × 5개 묶음과 매크로 내용이 모두 일치합니다.

- 위치 0(보드 버튼)은 dongleless 왼쪽 반쪽이면 `&sys_off`, 동글이면 `&bootloader`입니다.
- 위치 1–76은 구성기 키 순서와 같습니다(`slicemk_ergodox.dtsi`의 matrix transform 순서).
- 레이어는 `#define LAYER_<NAME> <index>`로 정의하고, 레이어 키는 이 이름을 참조합니다.
- 문자열 behavior는 `ZMK_MACRO(m_xxxxxxxx, wait-ms = <10>; tap-ms = <10>; …)`로 만듭니다.
  - US 배열로 칠 수 있는 문자는 `&kp`로 바로 입력합니다.
  - 그 밖의 문자는 OS별 유니코드 입력으로 보냅니다(Linux Ctrl+Shift+U, WinCompose, Windows Alt 코드).
- JSON의 `Kconfig` 맵(`{"CONFIG_X": "값"}`)은 `<shield>.conf`에 그대로 들어갑니다.
- Advanced 설정은 다음과 같이 대응합니다.
  - KRO: `ZMK_HID_REPORT_TYPE_HKRO`(+`REPORT_SIZE=12`) 또는 `ZMK_HID_REPORT_TYPE_NKRO`
  - BT 파라미터: `ZMK_SPLIT_BLE_PREF_INT/LATENCY/TIMEOUT`
  - 마우스 속도: `ZMK_POINTING_DEFAULT_MOVE_VAL/SCRL_VAL` define
  - USB 로깅: `-S zmk-usb-logging` snippet(+`ZMK_LOGGING_MINIMAL`)

## 제한 사항

- 웹 구성기의 펌웨어 버전 `v20251223`(2f28b9f) 등은 공개되지 않은 커밋입니다. 이 앱은 공개 `slicemk/zmk`의 `main`(기본값)과 태그 `v20250120`, 또는 직접 입력한 ref로 빌드합니다.
- 반쪽(peripheral) 펌웨어는 SliceMK가 별도로 배포합니다. 빌드하지 않습니다([다운로드](https://docs.slicemk.com/keyboard/ergodox/peripheral/)).
- 실물 키보드에 플래시하는 과정은 아직 검증하지 않았습니다.
- 위치 0의 동글 바인딩(`&bootloader`)은 SliceMK 공식 GitHub 설정을 따른 것입니다. 웹 구성기의 동글 빌드 묶음으로는 확인하지 않았습니다.
- 비ASCII 문자의 유니코드 입력 시퀀스는 호스트 OS에서 확인하지 않았습니다.

## 구조

```
Sources/ZMKLocalCore/   모델(JSON 호환), 키코드 표(keys.h에서 생성), 레이아웃, 검증, 변환기, 가져오기, 툴체인 실행, UF2
Sources/ZMKLocal/       SwiftUI 앱 (DocumentGroup)
Sources/ZMKLocalCLI/    zmklocal-cli
Resources/zmk-toolchain.sh   설치·빌드 스크립트 (앱과 CLI가 공통으로 호출)
scripts/                bundle-app.sh, make-icon.swift, gen-keycodes.py
```

키코드 표를 다시 생성하려면 다음을 실행합니다.
`python3 -I scripts/gen-keycodes.py ~/.zmklocal/workspaces/main/zmk/app/include/dt-bindings/zmk/keys.h Sources/ZMKLocalCore/Generated/KeyCodes+Generated.swift`
