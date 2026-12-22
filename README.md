# pytest Menu Helper

FastAPI 프로젝트의 pytest 실행 상황과 결과를 macOS 메뉴 막대와 여우 캐릭터로 보여 주는 테스트 보조 도구입니다.

터미널을 계속 보지 않아도 테스트 진행을 알 수 있고, 실패한 테스트와 원인을 빨리 찾게 하는 것이 목적입니다. pytest 플러그인이 실행 이벤트를 파일에 남기고, 메뉴 막대 앱이 그 파일을 읽어 보여 줍니다.

<p align="center">
  <img src="docs/images/popover.png" width="620" alt="결과 팝오버: 왼쪽은 프로젝트와 환경 목록, 오른쪽은 진행 링, 건수, 실패한 테스트, 확인이 필요한 테스트, 환경 비교">
  &nbsp;&nbsp;
  <img src="docs/images/character-batch-pass.png" width="168" alt="여우 캐릭터: 13개 환경 통과">
</p>

## 기능

- 실행·중지: 메뉴 막대의 여우 아이콘을 누르면 팝오버가 열립니다. 프로젝트와 Python 가상환경을 등록하고 환경마다 ▶·■로 실행하고 멈춥니다.
- 결과와 실패 원인: 진행·통과율·소요 시간, 상태별 건수(통과·실패·오류·skip·xfail·xpass·미실행·미완료), 실패한 테스트의 파일·줄 번호·오류 메시지·traceback.
- VS Code로 이동: 실패한 테스트의 "파일:줄"을 누르면 VS Code가 그 줄로 열립니다. 열 수 없으면 이유를 보여 줍니다.
- 여러 환경 동시 실행과 비교: [모두 실행]으로 등록한 환경을 한꺼번에 돌립니다. "환경 비교"는 환경마다 결과가 다른 테스트를 먼저 보여 줍니다.
- 프로젝트 맵: [프로젝트 맵]은 프로젝트의 파일·클래스·함수 정의(코드를 실행하지 않고 읽음)와 마지막 실행의 테스트 결과를 겹쳐 보여 주고, [캐릭터로 재생]은 테스트를 실행된 순서대로 캐릭터가 보여 줍니다. 실제 함수 호출 경로는 아닙니다(`examples/map_demo`).
- 실행 이력: 끝난 실행을 환경마다 저장하고, 같은 조건의 지난 실행과 비교해 새 실패(통과 → 실패)와 회복(실패 → 통과)을 보여 줍니다. 앱을 다시 켜도 남습니다(`examples/history_demo`).
- 터미널 실행 감지: 플러그인을 설치한 환경이면 터미널에서 돌린 pytest도 같은 환경 행에 "터미널"로 보입니다.
- 완료 알림: 실행이 끝나면 알림 1건을 보냅니다. 여러 환경을 함께 돌렸으면 요약 1건입니다. 누르면 그 결과로 팝오버가 열립니다.

화면 구성과 동작 상세는 [docs/APP.md](docs/APP.md)에 있습니다. 앱 종료는 메뉴 막대 아이콘을 오른쪽 클릭(또는 control+클릭)한 메뉴의 "종료"입니다.

### 캐릭터 포즈

| 실행 중 | 통과 | 실패 | 확인 필요 |
|:---:|:---:|:---:|:---:|
| <img src="assets/mascot-fox-animated.svg" width="110" alt="달리기"> | <img src="assets/mascot-fox-success.svg" width="110" alt="점프"> | <img src="assets/mascot-fox-error.svg" width="110" alt="넘어짐"> | <img src="assets/mascot-fox-attention.svg" width="110" alt="갸웃"> |

화면 구석의 여우를 누르면 팝오버가 열립니다. 상태 대응은 [docs/CHARACTER.md](docs/CHARACTER.md)에 있습니다.

### 프로젝트 맵

<p align="center">
  <img src="docs/images/project-map.png" width="760" alt="프로젝트 맵 창: 왼쪽은 스캔한 파일·클래스·함수 정의, 오른쪽은 실행 순서 번호와 판정 칩, 아래는 부분 스캔 실패와 제외 폴더">
</p>

## 요구 사항

- Apple Silicon Mac, macOS 13 이상
- 테스트 대상 환경: Python 3.9 이상, pytest 8.4 이상
- 플러그인 설치: pip 또는 [uv](https://docs.astral.sh/uv/), 그리고 git
- 직접 빌드할 때만: Swift 도구 모음(Command Line Tools로 충분합니다)

## 설치와 실행

### 1. Release에서 받기

1. [Releases](https://github.com/Hwa-ni/pytest_menu_helper/releases)에서 `PytestMenuHelper.zip`을 받아 풀고, `PytestMenuHelper.app`을 응용 프로그램 폴더로 옮겨 엽니다.
2. 처음 열 때 "확인되지 않은 개발자" 경고가 뜨면 시스템 설정 > 개인정보 보호 및 보안에서 [그래도 열기]를 누릅니다(macOS 14 이하는 Finder에서 우클릭 > [열기]). ad-hoc 서명이라 공증을 받지 않았기 때문입니다.
3. 결과를 볼 프로젝트의 가상환경에 플러그인을 설치합니다. 환경을 등록하면 앱이 같은 명령을 [명령 복사]로 보여 줍니다.

```sh
# pip이 있는 환경(venv, conda, poetry, pipenv, virtualenvwrapper, pyenv)
<환경>/bin/python -m pip install git+https://github.com/Hwa-ni/pytest_menu_helper@v0.4.0
# pip이 없는 환경(uv venv 등)
uv pip install --python <환경>/bin/python git+https://github.com/Hwa-ni/pytest_menu_helper@v0.4.0
```

pip도 uv도 없으면 `<환경>/bin/python -m ensurepip --upgrade`로 pip을 넣을 수 있습니다.

플러그인을 설치하면 그 환경의 모든 pytest 실행이 `~/Library/Application Support/pytest-menu-helper/events/`에 기록됩니다. `PYTEST_MENU_DISABLE=1`을 주면 기록하지 않습니다.

### 2. 직접 빌드하기

저장소 루트에서 실행합니다. 가상환경은 저장소 밖 `~/.venvs/`에 만듭니다.

```sh
uv venv --python 3.13 ~/.venvs/<이름>
uv pip install --python ~/.venvs/<이름>/bin/python -e '.[dev]'
app/build.sh
open ~/.pmh-build/PytestMenuHelper.app
```

- `.[dev]`는 플러그인에 pytest, FastAPI, httpx를 더해 설치합니다. 결과만 볼 다른 프로젝트 환경에는 `-e .`로 플러그인만 설치합니다.
- `app/build.sh`는 `~/.pmh-build/PytestMenuHelper.app`을 만듭니다. 알림이 뜨려면 .app을 `open`으로 실행해야 합니다.
- 빌드할 때 저장소 경로를 앱에 기록해 플러그인 설치 명령에 씁니다. 저장소를 옮기면 다시 빌드합니다.

### 3. 프로젝트와 환경 등록

1. 메뉴 막대의 여우 아이콘을 눌러 팝오버를 엽니다. 알림 권한 창이 뜨면 [허용]을 누릅니다.
2. [+ 프로젝트]로 폴더를 고르고, 열리는 "환경 추가" 폼에서 그 프로젝트를 실행할 Python(예: `~/.venvs/<이름>/bin/python`)을 골라 [추가]를 누릅니다.
   - 후보는 프로젝트의 `.venv`·`venv`·`env`, `~/.venvs`, conda, poetry, pipenv, virtualenvwrapper(`~/.virtualenvs`), pyenv(`~/.pyenv/versions`)에서 찾습니다. 도구의 기본 위치만 보며(conda는 `~/.conda/environments.txt`), 위치를 바꿨거나 목록에 없으면 "다른 파일 선택..."으로 고릅니다.
3. 환경 행이 "실행 전"이고 ▶가 켜져 있으면 준비 끝입니다. "조치 필요"면 [명령 복사]로 설치 명령을 복사해 터미널에서 실행한 뒤 "⋯ > 이 환경 다시 검사"를 누릅니다.

환경 비교를 보려면 같은 프로젝트에 Python 버전이 다른 환경을 둘 이상 추가합니다. 시연용 샘플은 `examples/`(`slow_demo`, `fastapi_demo`, `multi_env_demo`, `history_demo`, `status_demo`, `map_demo`)에 있습니다.

### 4. 테스트 실행(개발)

```sh
~/.venvs/<이름>/bin/python -m pytest   # 플러그인과 집계기 테스트
app/test.sh                            # Swift 테스트(추가 인자는 swift test로 전달)
```

`scripts/check_markdown_bold.py`는 한글 Markdown에서 닫는 `**` 뒤에 글자가 붙어 굵게 표시가 깨지는 곳을 찾습니다. CI에는 없으니 문서를 고친 뒤 직접 실행합니다. `v`로 시작하는 태그를 push하면 CI가 모든 테스트를 통과한 뒤 앱 zip을 Releases에 올립니다.

앱 없이 수집과 집계만 돌려 볼 수도 있습니다. 예상 결과는 통과 1건, 실패 1건, pytest 종료 코드 1입니다. 화면 없이 앱의 실행 로직을 돌리는 `pmh-run`은 [docs/APP.md](docs/APP.md)를 봅니다.

```sh
mkdir -p .menu-events
~/.venvs/<이름>/bin/python -m pytest -p pytest_menu_helper.plugin \
  --menu-events .menu-events/demo.jsonl examples/fastapi_demo
~/.venvs/<이름>/bin/python -m pytest_menu_helper.aggregate .menu-events/demo.jsonl
```

## 결과 판정 규칙

성공·실패는 pytest의 테스트 판정이 기준입니다. API가 정상 응답해도 테스트 검증을 통과하지 못하면 실패입니다.

- 실패·오류가 있는 정상 종료는 미실행이 남아도 "실패"입니다.
- 일부 단계만 기록됐거나 `kill -9`로 끝나면 "미완료", Ctrl+C나 ■로 멈추면 "중단됨"입니다. 전체 성공으로 보지 않습니다.
- skip·예상 실패·테스트 없음은 전체 성공과 구분해 표시합니다. strict xfail이 통과한 테스트(strict xpass)는 pytest처럼 "실패"로 세고, 엄격하지 않은 xpass는 "확인 필요"입니다.
- 여러 환경을 함께 돌린 묶음: 모두 통과면 "N개 환경 통과"(점프), 하나라도 실패면 "F/N 환경 실패"(넘어짐), 실패 없이 확인 필요가 섞이면 "N개 환경 중 P개 통과"(갸웃)입니다. 준비가 안 된 환경은 [모두 실행]에서 건너뜁니다.

집계 규칙은 [docs/EVENTS.md](docs/EVENTS.md)에 있습니다.

## 지원 범위와 제한

- ad-hoc 서명이라 공증은 받지 않았습니다.
- 설치 조건이 `pytest>=8.4`라서 8.3.x 이하로 고정한 프로젝트에는 설치되지 않습니다.
- 앱에서 띄운 pytest는 `.zshrc` 등의 환경변수와 PATH를 받지 않습니다. 고른 Python이 있는 폴더만 PATH 앞에 넣고 가상환경은 활성화하지 않아 `VIRTUAL_ENV`, `CONDA_PREFIX`, conda의 `activate.d`는 적용되지 않습니다. 환경변수나 그 폴더 밖의 외부 명령에 기대는 테스트는 앱에서만 실패할 수 있습니다.
- 플러그인을 설치한 환경만 결과를 볼 수 있습니다.
- 앱 실행은 한 환경에 1개, 앱 전체 10개까지 동시에 돕니다(넘치면 [모두 실행]은 차례를 기다리고 낱개 ▶는 꺼집니다. 터미널 실행은 따로 셉니다). 동시에 돌리면 프로젝트의 `.pytest_cache`를 같이 써서 `--lf` 목록은 마지막에 끝난 환경 것이 남습니다.
- 실패 메시지 같은 상세 결과는 메모리에만 있어 앱을 다시 켜면 사라집니다. 끝난 실행의 요약은 실행 이력으로 남습니다. 앱을 켜기 전에 끝난 터미널 실행은 보이지 않고 이력에도 남지 않습니다.
- 알림은 Bundle ID가 있는 .app을 `open`으로 실행해야 뜨고, 집중 모드(방해 금지)에서는 뜨지 않습니다. 권한이 없어도 팝오버와 캐릭터로 결과를 볼 수 있습니다.
- `-k` 등으로 고른 테스트가 통과한 것은 그 선택 범위의 성공입니다.
- 환경 비교는 nodeid로 테스트를 짝짓는데, pytest 버전에 따라 긴 parametrize id가 달라질 수 있습니다. 버전이 다른 환경끼리 비교하면 같은 테스트가 "다름"으로 보일 수 있습니다.
- 프로젝트 맵은 테스트가 어느 함수를 불렀는지 알지 못합니다. 관측 정보는 앱을 켠 뒤 끝난 마지막 결과만 쓰므로 앱을 다시 켜면 비어 있습니다. 스캔은 고른 환경의 Python 문법으로 읽어, 3.9 환경에서는 `match` 문 같은 3.10 이상 문법이 구문 오류로 보입니다.
- 테스트 중 별도 프로세스로 띄운 API 서버의 내부 동작은 알 수 없습니다. 결과는 pytest 프로세스가 보고한 것만 반영합니다.

## 폴더 구성

- `src/pytest_menu_helper/`: pytest 플러그인, 집계기, 프로젝트 맵 스캐너(Python)
- `app/`: macOS 메뉴 막대 앱(Swift, SwiftPM). `build.sh`와 `test.sh`가 있습니다.
- `assets/`: 여우 캐릭터 SVG와 메뉴 아이콘
- `examples/`: 시연용 샘플 프로젝트
- `tests/`: Python 테스트
- `docs/`: 아래 문서와 스크린샷

## 문서

| 문서 | 내용 |
|---|---|
| [메뉴 막대 앱](docs/APP.md) | 구조, 빌드, 화면 동작, 검증 방법, 알려진 제한 |
| [캐릭터](docs/CHARACTER.md) | 상태와 포즈 대응, 창 동작 |
| [이벤트 명세](docs/EVENTS.md) | JSONL 필드, 집계 규칙 |
| [데모 대본](docs/DEMO.md) | 약 4분 시연 순서 |
| [알림용 앱 번들](docs/NOTIFICATION_BUNDLE.md) | 알림이 표시되는 빌드·실행 조건 |
| [구현 가능성 검토](docs/FEASIBILITY.md) | 실험 근거와 미검증 범위 |
| 설계 기록 | [8단계](docs/STEP8_DESIGN.md), [9단계](docs/STEP9_DESIGN.md), [11단계](docs/STEP11_DESIGN.md), [12단계](docs/STEP12_DESIGN.md) |
| 샘플 README | [slow_demo](examples/slow_demo/README.md), [multi_env_demo](examples/multi_env_demo/README.md), [history_demo](examples/history_demo/README.md), [status_demo](examples/status_demo/README.md), [map_demo](examples/map_demo/README.md) |
