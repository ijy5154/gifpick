# GifPick

GIPHY와 Tenor에서 GIF를 검색하고, 클릭 한 번으로 복사해 LINE Mac 앱에 붙여넣는 작은 macOS 앱입니다.

> 이 프로젝트는 개인이 만든 비공식 도구이며 GIPHY, Tenor(Google), LINE(LY Corporation)과 아무런 관련이 없습니다.

## 기능

- 앱 안에서 GIPHY·Tenor 검색 (`GIPHY` / `Tenor` / `같이` 선택, `같이`는 두 사이트 결과를 나란히 표시)
- GIF 클릭 시 원본 크기 GIF를 내려받아 클립보드에 복사
- `⌥` + 클릭으로 상세 페이지 열기
- "파일만 복사" 옵션
- 앱을 시작할 때 이전에 내려받은 GIF 캐시 삭제

## 요구 사항

- macOS 12 이상
- Xcode Command Line Tools

```bash
xcode-select --install
```

## 빌드

```bash
git clone <저장소 주소> GifPick
cd GifPick
bash build.sh
```

빌드가 끝나면 `GifPick.app`이 생성되고 바로 실행됩니다. 응용 프로그램 폴더로 옮겨서 사용할 수 있습니다.

`build.sh`는 빌드한 Mac의 CPU(Apple Silicon 또는 Intel)용으로만 컴파일합니다.

## 사용법

1. 상단에서 `GIPHY` / `Tenor` / `같이` 중 하나를 고르고, 검색창에 검색어를 입력한 뒤 Enter를 누릅니다. (`⌘L`: 검색창으로 이동)
2. 원하는 GIF를 클릭합니다.
3. "복사 완료"가 표시되면 LINE 채팅창에서 `⌘V`를 누릅니다.

붙여넣기가 잘 안 되면 "파일만 복사"를 체크하고 GIF를 다시 클릭해 보세요.

## 동작 방식

1. 앱 안의 웹뷰(WKWebView)에서 클릭한 미리보기의 주소를 가져옵니다.
2. 미리보기 주소를 원본 크기 GIF 주소로 바꿉니다. (Tenor는 주소의 `AAAAM` 같은 형식 코드를 원본 GIF인 `AAAAC`로 바꿉니다)
3. GIF를 `~/Library/Caches/GifPick/`에 저장합니다.
4. 파일 위치와 GIF 데이터를 클립보드에 씁니다.

## 파일 구성

| 파일 | 설명 |
|---|---|
| `main.swift` | 앱 전체 코드 |
| `build.sh` | 컴파일 및 `.app` 생성 |
| `AppIcon.icns` | 앱 아이콘 |

## 주의 사항

- GIPHY·Tenor 웹페이지 구조나 주소 형식이 바뀌면 작동하지 않을 수 있습니다.
- Tenor 공식 API는 2026년 6월 30일에 종료되어, API 대신 Tenor 웹사이트를 그대로 띄웁니다.
- GIPHY를 이용할 때는 [GIPHY 서비스 약관](https://giphy.com/terms)을 따라야 합니다. 상업적 용도로 사용하지 마세요. Tenor도 해당 서비스 약관을 따라야 합니다.
- GIF의 저작권은 각 권리자에게 있습니다.
