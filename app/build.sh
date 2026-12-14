#!/bin/bash
# 사용법: ./build.sh
# 빌드 중간물과 .app은 저장소 밖 ~/.pmh-build/ 에만 만든다.
set -euo pipefail
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$APP_DIR/.." && pwd)"
OUT="$HOME/.pmh-build"
APP="$OUT/PytestMenuHelper.app"

swift build -c release --package-path "$APP_DIR" --scratch-path "$OUT/swiftpm" --product PMHApp
BIN="$(swift build -c release --package-path "$APP_DIR" --scratch-path "$OUT/swiftpm" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/PMHApp" "$APP/Contents/MacOS/PMHApp"
cp "$APP_DIR/Info.plist" "$APP/Contents/Info.plist"
# 플러그인 설치 명령에 넣을 대상. 배포용 빌드(CI)는 PMH_PLUGIN_SOURCE에 git 주소를 넘겨 빌드한 컴퓨터의 경로가 앱에 남지 않게 한다.
PLUGIN_SOURCE="${PMH_PLUGIN_SOURCE:-$REPO}"
/usr/libexec/PlistBuddy -c "Add :PMHRepoPath string $PLUGIN_SOURCE" "$APP/Contents/Info.plist"
cp "$REPO/assets/mascot-fox-menubar.svg" "$APP/Contents/Resources/"
cp "$REPO/assets/mascot-fox-menubar@2x.png" "$APP/Contents/Resources/"
# 포즈 SVG가 하나라도 없으면 cp가 실패해 빌드가 멈춘다(set -e). 빠진 채로 만들면 앱이 그 포즈가 될 때까지 알 수 없다.
for name in mascot-fox mascot-fox-animated mascot-fox-success mascot-fox-error mascot-fox-attention; do
  cp "$REPO/assets/$name.svg" "$APP/Contents/Resources/"
done
# 12단계 맵 스캐너. 원본은 Python 패키지의 파일 하나이고 앱은 번들 복사본을 쓴다(Release 앱에는 저장소가 없다).
# 없으면 cp가 실패해 빌드가 멈춘다(set -e). 빠진 채로 만들면 맵 창이 "스캐너 파일이 앱에 없습니다"만 보인다.
cp "$REPO/src/pytest_menu_helper/scan.py" "$APP/Contents/Resources/pmh_scan.py"
codesign --force --sign - "$APP"
echo "built: $APP"
codesign -dv "$APP" 2>&1 | grep -E "Identifier|Signature|flags" || true
echo "실행: open \"$APP\""
