# Dday

Dday는 macOS, iPhone, iPad, Android에서 AI 학회 데드라인을 빠르게
확인할 수 있게 도와주는 앱입니다.

Mac에서는 상단바에 선택한 D-Day를 계속 띄우고, 모바일에서는 홈 화면
위젯으로 가장 중요한 마감을 볼 수 있습니다. iPhone은 잠금화면 위젯도
지원합니다.

[English README](README.md)

## 미리보기

<p align="center">
  <img src="docs/assets/menubar-preview.png" alt="AAAI D-62를 표시하는 Dday macOS 상단바 배지" width="320">
  <img src="docs/assets/widget-home-preview.png" alt="AAAI D-43을 표시하는 Dday iPhone 홈 화면 위젯" width="220">
  <img src="docs/assets/widget-lock-preview.png" alt="AAAI D-43을 표시하는 Dday iPhone 잠금화면 위젯" width="220">
</p>

## 플랫폼별 안내

| 경험 | 플랫폼 | 문서 |
| --- | --- | --- |
| 상단바 D-Day | macOS | [macOS 상단바 D-Day](docs/MENUBAR_DDAY.ko.md) |
| 위젯 D-Day | iPhone, iPad | [iPhone/iPad 위젯 D-Day](docs/WIDGET_DDAY.ko.md) |
| Android D-Day | Android | [Android용 Dday](Apps/Android/README.md) |

## 주요 기능

- Machine Learning, Computer Vision, NLP, General AI로 나뉜 AI 학회 데드라인 목록
- AoE 마감과 사용자 로컬 시간대 기준 D-Day 계산
- 앱과 위젯에 표시할 메인 D-Day 직접 선택
- 목록에 없는 개인 마감용 사용자 D-Day
- iPhone, iPad, Android에서 제출 마감과 여러 날에 걸친 학회 기간을
  시스템 캘린더에 추가
- iPhone과 iPad에서 선택한 마감과 사용자 D-Day를 위한 기기 내 알림
- 한국어, 영어, 시스템 언어 설정
- 로컬 우선 설정과 데이터 저장
- GitHub 공개 데이터셋 기반 학회 목록 수동 업데이트

## 1.6.0에서 달라진 점

- 홈과 학회 목록에서 약어·정식 명칭·개최지·연도·분야를 조합해 검색할 수 있습니다.
  예를 들어 \`ACL 2027 Kyoto\`를 검색하면 기존 분야 선택을 바꾸지 않고 모든 분야에서 찾습니다.
- **논문 제출만**을 선택하면 초록·등록, 본문, ARR 제출이 남습니다.
  저자 답변, 커밋먼트, 결과 발표, 최종 원고는 별도로 골라 볼 수 있습니다.
- iPhone, iPad, Mac에서는 학회 달력에서 유형과 학회 필터를 함께 적용할 수 있습니다.
  Mac에서 메뉴 막대의 학회 달력을 열고 ⌘F를 누르면 검색 결과에서 해당 날짜로 이동할 수 있습니다.
- 사용자 D-Day를 편집해도 기존 선택은 유지됩니다. 마감 시각을 생략하거나 AoE, UTC,
  기기 또는 도시 시간대를 선택하세요. 시각을 입력하면 한국과 기기 기준 시각이 함께 표시됩니다.
  웹 링크와 메모는 선택 사항입니다.
- 학회별 출처 확인일은 공식 정보를 확인한 날짜입니다. 설정 또는 Mac의 목록 업데이트 메뉴에는
  이 기기에 공개 목록을 마지막으로 내려받아 저장한 시각이 표시됩니다.
- Mac의 **로그인 시 자동 실행**은 선택 사항입니다. 시스템 승인이 필요하면 메뉴에서 시스템 설정을 열 수 있습니다.

## 배포 방식

- iPhone/iPad: App Store를 통해 배포합니다.
- macOS: 서명 및 공증된 GitHub Release로 배포합니다.
- Android: 개발 중이며 Google Play 내부 테스트를 준비하고 있습니다.

현재 macOS 릴리즈는 Apple Silicon Mac에서 실행됩니다.

macOS 앱은
[최신 GitHub Release](https://github.com/mindw96/AI-Conference-Dday/releases/latest)에서 받을 수 있습니다.

## 저장소 구조

```text
Dday/
  Apps/
    Android/                # Android 앱과 홈 화면 위젯
    Mobile/                 # iPhone/iPad 앱과 WidgetKit 확장
  Checks/
    DdayCoreChecks/          # 가벼운 검증 실행기
  Sources/
    DdayCore/                # 공통 모델, 데이터 로딩, D-Day 계산 로직
    DdayApp/                 # macOS 상단바 앱
  data/
    conferences.json         # 공개 학회 데드라인 데이터셋
  docs/
  scripts/
```

`DdayCore`는 Apple 플랫폼들이 공유하는 핵심 로직입니다. Android 앱은 같은
마감 계산 규칙을 Kotlin으로 구현하며, 모든 플랫폼은
`data/conferences.json`의 공용 학회 데이터를 사용합니다.

## 개발

Swift package 빌드:

```bash
swift build
```

공통 데이터와 계산 로직 검증:

```bash
swift build --product DdayCoreChecks
.build/debug/DdayCoreChecks
```

macOS 앱 번들 빌드:

```bash
./scripts/build_app.sh
```

iPhone/iPad 앱은 Xcode에서 엽니다.

```text
Apps/Mobile/DdayMobile.xcodeproj
```

Android 앱 빌드와 테스트:

```bash
cd Apps/Android
./scripts/build_debug.sh
```

릴리즈 관련 문서:

- [macOS 서명 및 공증](docs/MACOS_NOTARIZATION.md)
- [릴리즈 가이드](docs/RELEASE_GUIDE.md)
- [TestFlight 준비 가이드](docs/TESTFLIGHT_PREP.md)

## 데이터

공개 학회 목록은 아래 파일에서 관리합니다.

```text
data/conferences.json
```

각 학회 항목에는 출처 URL과 출처를 확인한 날짜가 포함되어야 합니다.
학회 정보를 고칠 때는 해당 학회의 `sourceCheckedAt`도 확인한 날짜(`YYYY-MM-DD`)로
갱신해 주세요. Apple과 Android는 각 목록에서 가장 늦은 확인일을 비교합니다.
앱에 포함된 목록이 더 최신이면 그 목록을 사용하고, 날짜가 같으면 캐시를
우선합니다. 따라서 최종 확인일이 같은 날의 수정은 구분할 수 없습니다.

## 개인정보

Dday는 로컬 우선 앱입니다. 계정이 필요 없고, 분석 도구나 추적 SDK를 포함하지 않습니다. 자세한 내용은 [Privacy](docs/PRIVACY.md)를 참고해 주세요.

## 라이선스

TBD.
