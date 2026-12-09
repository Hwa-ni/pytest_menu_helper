# pytest Menu Helper

FastAPI 프로젝트의 pytest 실행 상황과 결과를 macOS 메뉴 막대와 여우 캐릭터로 보여 주는 테스트 보조 도구입니다.

테스트가 끝났는지 보려고 터미널을 계속 들여다보지 않아도 되게 하고, 실패한 테스트와 원인을 빨리 찾게 하는 것이 목적입니다. pytest 플러그인이 실행 이벤트를 파일에 남기고, 메뉴 막대 앱이 그 파일을 읽어 결과를 보여 줍니다.

<p align="center">
  <img src="docs/images/popover.png" width="620" alt="결과 팝오버: 왼쪽은 프로젝트와 환경 목록, 오른쪽은 진행 링, 건수, 실패한 테스트, 확인이 필요한 테스트, 환경 비교">
  &nbsp;&nbsp;
  <img src="docs/images/character-batch-pass.png" width="168" alt="여우 캐릭터: 13개 환경 통과">
</p>

## 기능

- 앱에서 pytest 실행·중지: 메뉴 막대의 여우 아이콘을 누르면 팝오버가 열립니다. 프로젝트와 Python 가상환경을 등록하고 환경마다 ▶·■로 실행하고 멈춥니다.
- 결과와 실패 원인: 환경별 진행 바, 진행·통과율·소요 시간 링, 상태별 건수(통과·실패·오류·skip·xfail·xpass·미실행·미완료), 실패한 테스트의 파일·줄 번호·오류 메시지와 traceback을 보여 줍니다.
- 실패 위치를 VS Code에서 열기: 실패한 테스트의 "파일:줄"을 누르면 VS Code가 그 파일 그 줄로 열립니다. 열 수 없으면 이유를 그 줄에 보여 줍니다.
- 여러 가상환경 동시 실행과 비교: [모두 실행]으로 등록한 환경을 한꺼번에 돌립니다(앱 전체 최대 10개, 넘치면 차례를 기다립니다). "환경 비교"는 환경마다 결과가 다른 테스트를 먼저 보여 줍니다.
- 다른 터미널의 pytest 감지: 플러그인을 설치한 환경이면 터미널에서 돌린 pytest도 같은 환경 행에 "터미널"로 보입니다.
- 캐릭터: 화면 구석의 여우가 실행 중에는 달리고, 모두 통과면 점프하고, 실패가 있으면 넘어집니다. 확인이 필요한 결과(중단·미완료 등)는 갸웃합니다. 캐릭터를 누르면 팝오버가 열립니다.
- 완료 알림: 실행이 끝나면 알림 1건을 보냅니다. 여러 환경을 함께 돌렸으면 다 끝난 뒤 요약 1건입니다. 알림을 누르면 그 결과로 팝오버가 열립니다.

### 팝오버 구성

두 단은 따로 스크롤합니다.

- 왼쪽 위: 프로젝트 고르기, [+ 프로젝트], "⋯" 메뉴, 폴더 경로.
- 왼쪽 환경 목록: 환경마다 이름, Python 버전, 진행 바, 상태, ▶·■가 있습니다. "환경 N" 줄에 [모두 실행]이 있고, 실행 중에는 [모두 중지]가 그 자리에 나옵니다. 준비가 안 된 환경은 "실행 불가"와 이유를 보이고, 필요하면 설치 명령과 [명령 복사]를 함께 보입니다.
- 오른쪽 상세: 고른 환경의 Python 경로와 pytest·플러그인 버전, 진행·통과율·소요 시간 링, 상태별 건수, 실패한 테스트 목록(눌러서 traceback 펼침), "확인이 필요한 테스트"(skip·xfail·xpass를 이유별로 묶은 줄, 눌러서 테스트 이름 펼침).
- 오른쪽 환경 비교: 결과가 있는 환경이 2개 이상이면 상세 아래에 보입니다. 결과가 다른 테스트가 위에 오고, 모두 같은 테스트는 "모두 같음 N건"으로 접힙니다.
- 아래: [캐릭터 보이기], [완료 알림]. 앱 종료는 메뉴 막대 아이콘을 오른쪽 클릭(또는 control+클릭)한 메뉴의 "종료"입니다.

### 캐릭터 포즈

| 실행 중 | 통과 | 실패 | 확인 필요 |
|:---:|:---:|:---:|:---:|
| <img src="assets/mascot-fox-animated.svg" width="110" alt="달리기"> | <img src="assets/mascot-fox-success.svg" width="110" alt="점프"> | <img src="assets/mascot-fox-error.svg" width="110" alt="넘어짐"> | <img src="assets/mascot-fox-attention.svg" width="110" alt="갸웃"> |

포즈 아래에 팝오버 행과 같은 상태 글씨("실행 중 3/5", "1/2 환경 실패" 등)가 붙습니다.

## 요구 사항

- macOS 13 이상. 이 Mac에서만 확인했습니다.
- 앱 빌드: Swift 도구 모음(Command Line Tools로 충분하며 Xcode 프로젝트는 쓰지 않습니다).
- 테스트 대상 환경: Python 3.9 이상, pytest 8.4 이상.
- 이 저장소의 개발 환경 구성: [uv](https://docs.astral.sh/uv/). FastAPI 샘플을 돌리는 환경에는 FastAPI와 httpx도 필요합니다.

## 설치와 실행

모든 명령은 저장소 루트에서 실행합니다.

### 1. 가상환경과 플러그인 설치

시스템 Python을 바꾸지 않도록 저장소 밖 `~/.venvs/`에 uv로 가상환경을 만듭니다. `<이름>`은 원하는 이름으로 바꿉니다.

```sh
uv venv --python 3.13 ~/.venvs/<이름>
uv pip install --python ~/.venvs/<이름>/bin/python -e '.[dev]'
```

`.[dev]`는 플러그인에 pytest, FastAPI, httpx를 더해 설치합니다. 결과를 보고 싶은 프로젝트의 환경에는 플러그인만 설치해도 됩니다.

```sh
uv pip install --python <환경>/bin/python -e .
```

설치하면 `pytest11` entry point로 그 환경의 모든 pytest 실행이 `~/Library/Application Support/pytest-menu-helper/events/`에 기록됩니다. 환경변수 `PYTEST_MENU_DISABLE=1`을 주면 기록하지 않습니다.

### 2. 앱 빌드와 실행

```sh
app/build.sh
open ~/.pmh-build/PytestMenuHelper.app
```

`app/build.sh`는 release로 빌드하고 `~/.pmh-build/PytestMenuHelper.app`을 만듭니다(ad-hoc 서명). 알림이 뜨려면 .app을 `open`으로 실행해야 합니다. 앱을 다시 시작하려면 다음을 실행합니다.

```sh
pkill -x PMHApp; sleep 1.5; open ~/.pmh-build/PytestMenuHelper.app
```

첫 실행 때 알림 권한 창이 뜨면 [허용]을 누릅니다. 창이 안 보이고 팝오버 맨 아래에 "알림이 꺼져 있습니다…"가 보이면 [설정 열기]로 시스템 설정 > 알림 > pytest Menu Helper에서 허용합니다.

직접 빌드한 경우 저장소를 옮기거나 이름을 바꾸면 다시 빌드합니다. 빌드할 때 저장소 경로를 앱의 `Info.plist`(`PMHRepoPath`)에 기록하고, 앱이 보여 주는 플러그인 설치 명령이 그 경로를 쓰기 때문입니다.

### 3. GitHub Actions가 만든 .app 받기

직접 빌드하지 않고 CI가 만든 .app을 받을 수도 있습니다(`.github/workflows/ci.yml`).

- 모든 브랜치 push마다 Python 테스트(3.9·3.12·3.13)와 Swift 테스트를 돌립니다. Swift 테스트가 통과하면 `PytestMenuHelper.zip`을 그 실행의 Artifacts에 14일간 올립니다.
- `v`로 시작하는 태그(예: `v0.1.0`)를 push하면 모든 테스트가 통과한 뒤 같은 zip을 Releases에도 붙입니다.
- 이 .app은 저장소 경로 대신 git 주소로 플러그인 설치 명령을 보여 줍니다. 주소 끝은 태그 빌드면 그 태그, 브랜치 빌드면 그 커밋입니다.
- 앱이 보여 주는 설치 명령은 [uv](https://docs.astral.sh/uv/)와 git을 씁니다. 저장소를 받지 않은 Mac에도 이 둘은 있어야 합니다.
- Apple Silicon(arm64) 전용이고 ad-hoc 서명입니다. 다른 Mac에서는 Gatekeeper(macOS 실행 차단 기능)가 막을 수 있습니다. 시스템 설정 > 개인정보 보호 및 보안에서 [그래도 열기]로 허용합니다(macOS 14 이하는 Finder에서 우클릭 > [열기]). 받은 .app을 다른 Mac에서 실행해 보지는 않았습니다.

직접 빌드한 .app을 다른 Mac으로 복사해 가는 것도 같은 이유로 권하지 않습니다. 그 Mac에서 직접 빌드합니다.

### 4. 프로젝트와 환경 등록

1. 메뉴 막대의 여우 아이콘을 왼쪽 클릭해 팝오버를 엽니다.
2. [+ 프로젝트]로 프로젝트 폴더를 고릅니다(저장소를 받았다면 예: `examples/slow_demo`). 이어서 열리는 "환경 추가" 폼에서 그 프로젝트를 실행할 Python(예: `~/.venvs/<이름>/bin/python`)을 고르고 [추가]를 누릅니다.
3. 환경 행이 "실행 전"이고 ▶가 켜져 있으면 준비 끝입니다. "조치 필요"면 [명령 복사]로 설치 명령을 복사해 터미널에서 실행한 뒤 "⋯ > 이 환경 다시 검사"를 누릅니다.

여러 환경 비교를 보려면 같은 프로젝트에 Python 버전이 다른 환경을 둘 이상 추가합니다(샘플은 `examples/multi_env_demo`). 프로젝트 폴더를 옮기거나 이름을 바꾸면 "프로젝트 폴더가 없습니다"와 [폴더 다시 지정]이 보입니다. 새 폴더를 고르면 등록한 환경은 그대로 두고 경로만 바뀝니다.

시연 순서는 [데모 대본](docs/DEMO.md)에 있습니다.

### 5. 테스트 실행

```sh
~/.venvs/<이름>/bin/python -m pytest   # 플러그인 수집기와 집계기 테스트
app/test.sh                            # Swift 테스트
```

`app/test.sh`의 추가 인자는 `swift test`에 넘어갑니다(예: `app/test.sh --filter RunTests`). 중간 산출물은 `~/.pmh-build/swiftpm`에 만들어 저장소 안에는 남지 않습니다.

### 수집과 집계만 확인하기

앱 없이 플러그인과 집계기만 돌려 볼 수 있습니다. `.[dev]`를 설치한 환경의 Python으로 실행합니다(`.menu-events/`는 git이 무시합니다).

```sh
mkdir -p .menu-events
~/.venvs/<이름>/bin/python -m pytest -p pytest_menu_helper.plugin \
  --menu-events .menu-events/demo.jsonl examples/fastapi_demo
~/.venvs/<이름>/bin/python -m pytest_menu_helper.aggregate .menu-events/demo.jsonl
```

이 샘플의 예상 결과는 통과 1건, 실패 1건이고 pytest 종료 코드는 1입니다. 플러그인을 설치한 환경이면 `-p`와 `--menu-events` 없이도 자동으로 기록합니다. 화면 없이 앱의 실행 로직을 돌려 보는 `pmh-run`은 [docs/APP.md](docs/APP.md)의 "개발용 통합 검증" 절에 있습니다.

### 앱에서 실행한 pytest의 환경

`open`으로 띄운 앱은 `.zshrc` 등의 환경변수와 PATH를 받지 않고 가상환경도 활성화하지 않습니다. 환경변수나 외부 명령에 기대는 테스트는 앱에서만 실패할 수 있습니다.

## 결과 판정 규칙

성공·실패는 pytest의 테스트 판정이 기준입니다. API가 정상 응답해도 테스트의 검증 조건을 만족하지 않으면 실패입니다.

- 실패·오류가 있는 정상 종료는 미실행이 남아도 "실패"입니다.
- 일부 단계만 기록됐거나 외부에서 `kill -9`로 끝나면 "미완료", Ctrl+C나 ■로 멈추면 "중단됨"입니다. 이런 실행은 전체 성공으로 보지 않습니다.
- skip·예상 실패·테스트 없음은 전체 성공과 구분해 표시합니다. 엄격한(strict) xfail이 통과한 테스트(strict xpass)는 pytest처럼 "실패"로 세고, 엄격하지 않은 xpass는 "확인 필요"로 표시합니다.
- 여러 환경을 함께 돌린 묶음은 이렇게 판정합니다.
  - 모두 통과: "N개 환경 통과"(점프)
  - 하나라도 실패: "F/N 환경 실패"(넘어짐)
  - 실패는 없지만 중단·실행 오류 같은 확인 필요 결과가 섞임: "N개 환경 중 P개 통과"(갸웃)
  - 준비가 안 된 환경(플러그인 없음 등)은 [모두 실행]에서 건너뛰며 묶음에 들어가지 않습니다.

자세한 집계 규칙은 [docs/EVENTS.md](docs/EVENTS.md)에 있습니다.

## 지원 범위와 제한

- macOS 13 이상. ad-hoc 서명이라 다른 Mac 배포와 공증은 하지 않았습니다.
- Python 3.9 이상, pytest 8.4 이상. pytest 8.4 미만은 지원이 확인되지 않았습니다(공식 지원 아님). 설치 조건이 `pytest>=8.4`라서 pytest를 8.3.x로 고정한 프로젝트에는 일반 설치가 막힙니다. pytest 8.3.5로 고정된 FastAPI 프로젝트 한 곳에서 플러그인을 `--no-deps`로 강제 설치해 돌렸을 때 집계 결과가 pytest 요약과 같았습니다. 한 프로젝트·한 버전 사례입니다.
- 플러그인을 설치한 환경만 결과를 볼 수 있습니다. 없는 환경은 "조치 필요"와 설치 명령을 보이고 ▶를 끕니다.
- 앱 실행은 한 환경에 1개, 앱 전체 10개까지 동시에 돕니다(터미널 실행은 따로 셉니다). 동시에 돌리면 프로젝트의 `.pytest_cache`를 같이 써서 `--lf`(직전 실패만 다시) 목록은 마지막에 끝난 환경 것이 남습니다.
- 결과는 메모리에만 있어 앱을 다시 켜면 사라집니다. 앱을 켜기 전에 끝난 터미널 실행은 보이지 않습니다.
- 알림은 Bundle ID가 있는 .app을 `open`으로 실행해야 뜹니다. 집중 모드(방해 금지)에서는 화면에 뜨지 않습니다. 권한이 없어도 팝오버와 캐릭터로 결과를 볼 수 있습니다.
- `-k` 등으로 고른 테스트가 통과한 것은 그 선택 범위의 성공입니다. 환경 비교는 실행 인수가 다르면 경고를 보입니다.
- 환경 비교는 nodeid로 테스트를 짝짓는데, pytest 버전에 따라 긴 parametrize id가 달라질 수 있습니다. pytest 버전이 다른 환경끼리 비교하면 둘 다 통과한 테스트가 한쪽 "없음", 한쪽 "통과"로 "다름"에 보일 수 있습니다.
- 테스트 중 별도 프로세스로 띄운 API 서버의 내부 동작은 알 수 없습니다. 결과는 pytest 프로세스가 보고한 것만 반영합니다.

## 폴더 구성

- `src/pytest_menu_helper/`: pytest 플러그인과 집계기(Python)
- `app/`: macOS 메뉴 막대 앱(Swift, AppKit·SwiftUI, SwiftPM). `build.sh`와 `test.sh`가 있습니다.
- `assets/`: 여우 캐릭터 SVG와 메뉴 아이콘
- `examples/`: 시연용 샘플 프로젝트(`slow_demo`, `fastapi_demo`, `multi_env_demo`)
- `tests/`: 플러그인과 집계기의 Python 테스트
- `docs/`: 아래 문서와 스크린샷
- `scripts/`: 문서 검사 스크립트(`check_markdown_bold.py`)

## 문서

| 문서 | 내용 |
|---|---|
| [메뉴 막대 앱](docs/APP.md) | 구조, 빌드, 실행 방식, 검증 방법, 알려진 제한 |
| [캐릭터](docs/CHARACTER.md) | 상태와 포즈 대응, 창 동작 |
| [이벤트 명세](docs/EVENTS.md) | JSONL 필드, 집계 규칙과 제한 |
| [데모 대본](docs/DEMO.md) | 약 4분 시연 순서 |
| [알림·견고성 설계](docs/STEP8_DESIGN.md) | 알림과 오류 처리의 결정 |
| [여러 환경 동시 실행 설계](docs/STEP9_DESIGN.md) | 동시 실행과 비교의 결정과 위험 |
| [알림용 앱 번들](docs/NOTIFICATION_BUNDLE.md) | 알림이 표시되는 빌드·실행 조건 |
| [구현 가능성 검토](docs/FEASIBILITY.md) | 실험 근거와 아직 검증하지 않은 범위 |
| [multi_env_demo](examples/multi_env_demo/README.md) | 환경별로 결과가 갈리는 샘플과 공유 자원 충돌 예 |
