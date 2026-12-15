# 12단계 설계: 프로젝트를 스캔해 파일·테스트 맵 만들기

상태: 설계(2026-12-14). 범위의 원본은 `IMPLEMENTATION_PLAN.md`의 "12. 프로젝트를 스캔해 파일·테스트 맵 만들기"다. 13단계(실제 함수 실행 경로 추적)와의 경계는 1.4에 적는다. 형식은 `docs/STEP11_DESIGN.md`를 따른다.

완료 기준: 샘플 파일·테스트가 맵에 나타나고, 결과와 일치하는 재생을 확인한다. 이 단계의 맵을 실제 함수 호출 경로라고 표시하지 않는다.

이 문서는 두 사람이 서로 묻지 않고 동시에 구현할 수 있게 쓴다. Python 쪽은 `src/pytest_menu_helper/**`, `tests/**`, `examples/map_demo/**`만, Swift 쪽은 `app/**`만 고친다. 두 쪽이 공유하는 것은 2.3의 JSON 형식 하나다. 문서(`docs/`, `README.md`, `IMPLEMENTATION_PLAN.md`)는 코디네이터가 맡는다.

## 1. 목표와 범위

### 1.1 MVP(발표 2026-12-17까지)

1. 스캐너: 표준 라이브러리 `ast`만 쓰는 Python 스크립트 하나가 프로젝트 폴더의 `.py` 파일, 클래스, 함수·메서드 정의를 JSON으로 낸다. 프로젝트 코드를 import하거나 실행하지 않는다. 가상환경·빌드·숨김 폴더는 건너뛴다. 구문 오류 파일은 "부분 스캔 실패"로 따로 적고 나머지는 계속 스캔한다.
2. 맞추기: 마지막으로 끝난 실행 하나(고른 환경)의 테스트 결과를 스캔한 정의 노드에 맞춘다. 위치(path+line)로 먼저 맞추고, 안 되면 nodeid 이름으로 맞춘다. 끝내 못 맞춘 테스트는 이유와 함께 "맵에 없는 테스트"로 보인다.
3. 화면: 팝오버에서 여는 별도 창 "프로젝트 맵"을 둔다. 왼쪽 열은 정적 정의(회색), 오른쪽 열은 관측한 실행(색, 실행 순서 번호, 보고된 단계 순서)이다. 맨 위에는 "실제 함수 호출 경로가 아닙니다" 띠를 늘 보인다.
4. 재생: [캐릭터로 재생]을 누르면 캐릭터 창이 테스트를 실행된 순서대로 하나씩 보여 준다. 기존 5개 포즈만 쓴다. 맵 창은 지금 테스트의 노드를 강조하고 그쪽으로 스크롤한다. ■로 멈추고 [건너뛰기]로 끝으로 간다. 실제 실행이 시작되면 재생은 바로 멈춘다.
5. `pmh-run --map <scan.py>`가 `[맵 …]` 줄을 찍는다(화면 없는 통합 검증용).
6. 샘플 `examples/map_demo/`: 통과·실패·skip, parametrize, 클래스 테스트, 구문 오류 초안 파일, 가짜 가상환경 폴더를 담는다.

### 1.2 선택(MVP 밖)

| 항목 | 권장 | 이유 |
|---|---|---|
| 노드를 누르면 VS Code로 열기(10단계 `EditorOpener` 재사용) | 시간이 남으면 | 쉽지만 발표 요점이 아니다 |
| 재생 일시정지·속도 조절 | 발표 뒤 | 13단계 체크리스트("재생 속도·일시정지")에 있는 항목이다. 12단계는 멈춤과 건너뛰기면 충분하다 |
| 앱 재시작 뒤 `history.json` 기록으로 관측 정보 겹치기 | 발표 뒤 | 기록에는 위치·단계가 없어 이름으로만 맞출 수 있다. 문구와 규칙을 따로 정해야 한다 |
| 스캔 결과를 파일로 저장 | 하지 않음 | 스캔은 빠르고, 저장하면 낡은 맵이 남는다. 관측 결과도 메모리에만 있어 얻는 것이 적다 |
| 파일 변경 감시(FSEvents)로 자동 다시 스캔 | 발표 뒤 | [다시 스캔] 버튼으로 충분하다 |
| 파일 사이 정적 import 관계 선 | 하지 않음(12단계) | 화살표가 호출 경로로 읽히기 쉽다. 13단계 맵과 섞인다 |
| 2차원 그래프 배치 | 하지 않음 | 3일 안에 SwiftUI로 읽기 좋은 배치를 만들기 어렵다. 9.1 A5 참고 |

시간이 모자라면 빼는 순서: 1) 파일 접기·펴기(모두 펼친 채로 둔다) 2) [건너뛰기](■만 남긴다) 3) "테스트로 보이지만 수집되지 않음" 안내 4) 데코레이터 태그.

### 1.3 바꾸지 않는 것

- 플러그인 0.3.0의 동작, 이벤트 형식 v2(`plugin.py`), 집계기(`aggregate.py`), `history.json` 형식. 스캐너 파일 하나를 패키지에 더할 뿐이며 pytest가 불러오는 entry point는 그대로 `pytest_menu_helper.plugin` 하나다(`pyproject.toml` 18~19행). 그래서 플러그인 버전은 0.3.0으로 둔다(9.2-6).
- `pyproject.toml`은 바꿀 필요가 없다. `packages.find`가 `src` 아래 새 모듈을 자동으로 담는다(12~13행).
- PMHCore의 `ResultPresentation`, `CharacterPresentation`, `EnvComparison`, `HistoryComparison`, `NotificationPresentation`. 재생용 `CharacterState`는 새 파일이 만들고, 캐릭터 창은 이미 key로 다시 재생할지를 정한다(`CharacterWindow.apply`, CharacterWindow.swift 123~135행).
- 기존 테스트(Swift 317개, Python 59개)는 고치지 않고 그대로 통과해야 한다.

### 1.4 이 단계가 말하지 않는 것(13단계와의 경계)

- 맵의 들여쓰기는 "이 정의가 이 파일·클래스 안에 있다"는 정적 포함 관계일 뿐이다. 함수 사이에 선이나 화살표를 그리지 않는다.
- 재생은 "테스트가 실행된 순서와 판정"이다. 테스트가 `shop.py`의 어느 함수를 불렀는지는 알 수 없고 보이지 않는다(`IMPLEMENTATION_PLAN.md` 122행: 현재 JSONL로 함수 호출 경로를 복원할 수 있다고 가정하지 않는다).
- 맵 창, 재생 버튼 도움말, 캐릭터 도움말에 "실제 함수 호출 경로가 아닙니다" 또는 "(호출 경로 아님)"을 넣는다. 테스트 P-2가 이것을 고정한다.

## 2. 스캐너와 출력 형식

### 2.1 어디에 두고 어떤 Python으로 돌리나(결정 9.1 A1·A2)

- 원본 파일은 하나다: `src/pytest_menu_helper/scan.py`. Python 개발자가 맡고 pytest로 테스트한다.
- 앱은 이 파일을 빌드할 때 번들로 복사해 쓴다: `app/build.sh`가 `$REPO/src/pytest_menu_helper/scan.py`를 `$APP/Contents/Resources/pmh_scan.py`로 복사한다. SVG 포즈를 복사하는 방식과 같다(build.sh 20~25행).
- 실행은 고른 등록 환경의 Python으로 한다: `<env python> -I -B <번들>/pmh_scan.py <프로젝트 폴더>`, 작업 폴더는 `/`다. 환경 검사(EnvironmentChecker.swift 89·111~112행)와 집계 호출(ExternalRuns.swift 270~273행)과 같은 방식이다.

이렇게 고른 이유:

- 플러그인 0.3.0을 이미 설치한 사용자도 다시 설치할 필요가 없다. 앱은 설치된 패키지의 `scan` 모듈을 쓰지 않는다. `-m pytest_menu_helper.scan`으로 돌리면 git 태그로 설치한(편집 불가) 사용자는 "No module named"가 나고, 버전을 가르는 새 검사 규칙이 필요해진다.
- Release 앱은 `PMHRepoPath`에 저장소 경로가 아니라 git 주소를 기록한다(build.sh 17~19행, ci.yml 40~51행, docs/APP.md 44행). 그래서 실행할 때 저장소에서 파일을 찾을 수 없다. 번들 복사는 저장소가 없어도 된다.
- 앱은 셸 설정 없이 Python을 실행한다. PATH에서 `python3`를 찾지 않고 등록한 절대 경로를 쓴다. `-I`는 `PYTHONPATH` 등 환경변수와 사용자 site, 스크립트 폴더를 `sys.path`에서 뺀다. `-B`는 `.pyc`를 쓰지 않게 한다.
- 시스템 Python(`/usr/bin/python3`)은 쓰지 않는다. Command Line Tools 설치 창이 뜰 수 있다. 또 프로젝트가 실제로 쓰는 문법 버전과 다를 수 있다. 예를 들어 3.10의 `match` 문은 3.9로 파싱하면 구문 오류다. 환경의 Python으로 파싱해야 pytest가 보는 것과 같다.
- 스캔에는 플러그인과 pytest가 필요 없다. Python 3.9 이상인 환경이면 된다.

주의(Python 개발자):

- `scan.py`는 표준 라이브러리만 import한다(ast, json, os, sys, warnings, fnmatch, platform). 패키지 안 상대 import나 pytest import를 넣으면 번들 복사본이 깨진다. 테스트 S-14가 패키지 밖에 복사한 파일로 돌려 이를 확인한다.
- Python 3.9 문법만 쓴다(`match`, `X | Y` 실행 시 타입 금지). 맨 위에 `from __future__ import annotations`를 둔다.
- 두 방식 모두 돌아가야 한다: `python -I path/pmh_scan.py ROOT`, `python -m pytest_menu_helper.scan ROOT`.

### 2.2 실행 규칙

| 항목 | 규칙 |
|---|---|
| 인수 | 위치 인수 하나: 스캔할 폴더. 옵션은 없다(한도는 상수, 테스트는 함수 인자로 바꾼다) |
| 표준 출력 | JSON 객체 하나. `json.dumps(…, ensure_ascii=True)`. 앱이 띄운 Python은 로캘이 없어 표준 출력 인코딩이 ASCII일 수 있다. 한글 경로를 `\uXXXX`로 내보내면 인코딩 오류가 나지 않는다(플러그인 plugin.py 180행과 같은 선택) |
| 표준 오류 | 정상일 때는 비어 있어야 한다. 파싱 중 SyntaxWarning(잘못된 `\d` 등)은 `warnings.catch_warnings()` + `simplefilter("ignore")`로 막는다 |
| 종료 코드 | 0: 스캔함(부분 실패가 있어도 0). 2: 폴더 없음·폴더 아님·Python 3.9 미만. 이때 표준 오류 마지막 줄에 이유를 적는다 |
| 쓰기 | 프로젝트 폴더에 아무것도 쓰지 않는다. 파일을 바이트로 읽고 `ast.parse`만 한다 |
| 결정적 출력 | 같은 폴더면 같은 출력이다. 폴더·파일을 이름순(파이썬 문자열 순서)으로 돈다. 시각 필드를 넣지 않는다(스캔 시각은 앱이 기록한다) |

공개 함수:

```python
SCAN_FORMAT_VERSION = 1
MAX_FILES = 3000
MAX_FILE_BYTES = 1_000_000
MAX_NODES = 30000
MAX_EXCLUDED_LISTED = 200

def scan(root, *, max_files=MAX_FILES, max_file_bytes=MAX_FILE_BYTES, max_nodes=MAX_NODES) -> dict: ...
def main(argv=None) -> int: ...
if __name__ == "__main__":
    sys.exit(main())
```

### 2.3 JSON 모양(version 1)

아래 예시는 `examples/map_demo`(8절)를 pytest 실행 전에 스캔한 결과를 줄인 것이다. `bytes`와 `column` 값은 예시다. Swift 테스트 W-1은 이 블록을 그대로 픽스처로 쓴다.

```json
{
  "version": 1,
  "root": "/Users/me/work/pytest_menu_helper/examples/map_demo",
  "python_version": "3.13.1",
  "limits": {"max_files": 3000, "max_file_bytes": 1000000, "max_nodes": 30000, "max_excluded_listed": 200},
  "truncated": null,
  "excluded_dir_count": 1,
  "excluded_dirs": [
    {"path": "fake_venv", "reason": "virtualenv"}
  ],
  "files": [
    {"path": "drafts/broken_syntax.py", "status": "syntax_error", "is_test_file": false,
     "bytes": 212, "lines": 5,
     "error": {"line": 4, "column": 16, "message": "invalid syntax"},
     "nodes": []},
    {"path": "shop.py", "status": "ok", "is_test_file": false, "bytes": 520, "lines": 24, "error": null,
     "nodes": [
       {"id": "shop.py::price_with_tax", "kind": "function", "name": "price_with_tax", "parent": null,
        "line": 8, "start_line": 8, "end_line": 9, "is_async": false, "test_like": false, "decorators": []},
       {"id": "shop.py::Cart", "kind": "class", "name": "Cart", "parent": null,
        "line": 16, "start_line": 16, "end_line": 24, "is_async": false, "test_like": false, "decorators": []},
       {"id": "shop.py::Cart::add", "kind": "method", "name": "add", "parent": "shop.py::Cart",
        "line": 20, "start_line": 20, "end_line": 21, "is_async": false, "test_like": false, "decorators": []}
     ]},
    {"path": "test_shop.py", "status": "ok", "is_test_file": true, "bytes": 870, "lines": 32, "error": null,
     "nodes": [
       {"id": "test_shop.py::test_apply_coupon", "kind": "function", "name": "test_apply_coupon", "parent": null,
        "line": 12, "start_line": 11, "end_line": 14, "is_async": false, "test_like": true,
        "decorators": ["pytest.mark.parametrize"]},
       {"id": "test_shop.py::TestCart", "kind": "class", "name": "TestCart", "parent": null,
        "line": 17, "start_line": 17, "end_line": 27, "is_async": false, "test_like": true, "decorators": []},
       {"id": "test_shop.py::TestCart::test_add_item", "kind": "method", "name": "test_add_item",
        "parent": "test_shop.py::TestCart", "line": 18, "start_line": 18, "end_line": 21,
        "is_async": false, "test_like": true, "decorators": []}
     ]}
  ]
}
```

최상위 필드:

| 필드 | 타입 | 필수 | 뜻 |
|---|---|---|---|
| `version` | Int | 예 | 1. Swift는 이 값만 먼저 읽고, 1보다 크면 전체를 디코드하지 않고 "형식이 더 새롭다"로 처리한다(11단계 `HistoryStore`가 버전을 먼저 보는 것과 같은 이유, STEP11 11절 3번) |
| `root` | String | 예 | `os.path.realpath(인수)`. 플러그인의 `location.path`도 실제 경로라(plugin.py 190~196행 `resolve()`) 같은 기준으로 비교된다 |
| `python_version` | String | 예 | `platform.python_version()`. 화면에 "Python 3.13.1로 스캔"으로 보인다 |
| `limits` | 객체 | 예 | 이번 스캔에 쓴 한도 네 개 |
| `truncated` | String? | 예(null 가능) | `null`, `"max_files"`, `"max_nodes"`. 한도에 닿아 멈췄으면 그 이유 |
| `excluded_dir_count` | Int | 예 | 건너뛴 폴더 전체 수(목록은 앞의 200개까지만) |
| `excluded_dirs` | 배열 | 예 | `{path, reason}`. path는 root 기준 상대 POSIX 경로. 건너뛴 맨 위 폴더만 적는다(그 안으로 들어가지 않는다) |
| `files` | 배열 | 예 | `.py` 파일마다 하나, 경로 이름순 |

`files[]`:

| 필드 | 타입 | 뜻 |
|---|---|---|
| `path` | String | root 기준 상대 POSIX 경로 |
| `status` | String | `ok`, `syntax_error`, `parse_failed`(널 바이트·재귀 깊이·메모리 등 SyntaxError가 아닌 실패), `unreadable`(OSError), `too_large`(`max_file_bytes` 초과, 읽지 않음), `symlink`(심볼릭 링크 파일, 읽지 않음) |
| `is_test_file` | Bool | 이름이 `test_*.py` 또는 `*_test.py`(pytest 기본 `python_files`). 정적 추정이다 |
| `bytes` | Int | `os.lstat` 크기 |
| `lines` | Int? | 읽은 파일만. 줄바꿈 수, 마지막 줄이 줄바꿈 없이 끝나면 +1 |
| `error` | 객체? | `ok`가 아니면 `{line, column, message}`. `line`·`column`은 null일 수 있다(1부터). `message`는 `SyntaxError.msg` 또는 예외 문자열(200자까지) |
| `nodes` | 배열 | `ok`일 때만 채운다. 소스 순서 |

`nodes[]`:

| 필드 | 타입 | 뜻 |
|---|---|---|
| `id` | String | `"<path>::<이름>[::<이름>…]"`. 클래스 안은 `::`로 잇는다(pytest nodeid와 같은 꼴이라 이름 맞추기에 쓴다). 같은 파일에서 같은 id가 다시 나오면 뒤의 것에 `"@<line>"`을 붙여 유일하게 한다 |
| `kind` | String | `class`, `function`(모듈 수준), `method`(클래스 바로 안) |
| `name` | String | 정의 이름 |
| `parent` | String? | 감싸는 클래스의 id. 모듈 수준이면 null |
| `line` | Int | `def`/`class` 줄(`node.lineno`) |
| `start_line` | Int | 첫 데코레이터 줄. 데코레이터가 없으면 `line`. pytest의 `location.line`은 데코레이터가 있으면 이 줄을 가리킨다(3.3, 가정 11-1) |
| `end_line` | Int? | `end_lineno` |
| `is_async` | Bool | `async def` |
| `test_like` | Bool | pytest 기본 규칙에 따른 정적 추정(2.5). 실제 수집 여부가 아니다 |
| `decorators` | [String] | 데코레이터의 점 이름(`pytest.mark.parametrize`, `pytest.fixture`). 호출이면 호출 대상 이름. 이름으로 못 바꾸면 뺀다. 5개까지 |

### 2.4 제외 규칙

폴더마다 아래 순서로 본다. 맞으면 그 폴더 안으로 들어가지 않고 `excluded_dirs`에 적는다. 스캔 루트 자체에는 적용하지 않는다(루트가 숨김 폴더 안에 있어도 스캔한다).

| 순서 | 조건 | reason | 화면 이름 |
|---|---|---|---|
| 1 | 심볼릭 링크 폴더(`os.walk(followlinks=False)`, 순환·프로젝트 밖 읽기 방지) | `symlink` | 심볼릭 링크 |
| 2 | 안에 `pyvenv.cfg` 파일 또는 `conda-meta/history`가 있음 | `virtualenv` | 가상환경 |
| 3 | 이름이 `__pycache__`, `node_modules`, `build`, `dist`, `venv`, `site-packages`, `_darcs`, `CVS`, `{arch}`, `htmlcov`이거나 `*.egg`, `*.egg-info`에 맞음 | `name` | 빌드·캐시·의존성 폴더 |
| 4 | 이름이 `.`으로 시작(`.git`, `.venv`, `.tox`, `.nox`, `.pytest_cache`, `.mypy_cache` 등) | `hidden` | 숨김 폴더 |
| 5 | 목록을 읽지 못함(`os.walk(onerror=…)`) | `unreadable` | 읽지 못한 폴더 |

이유: pytest 기본 `norecursedirs`(`*.egg`, `.*`, `_darcs`, `build`, `CVS`, `dist`, `node_modules`, `venv`, `{arch}`)와 가상환경 판정(`pyvenv.cfg` 또는 `conda-meta/history`)에 맞췄다(로컬 pmh-3.13 환경의 `_pytest/main.py` 232~242·419~437행). 그래야 "맵에는 있는데 pytest는 안 모으는 폴더"가 줄어든다. 이름이 `env`처럼 흔한 가상환경도 2번 표시 파일로 잡는다. 2번을 4번보다 먼저 봐서 `.venv`는 "가상환경"으로 보인다.

### 2.5 정의 노드 규칙

- 모듈 본문과 클래스 본문의 `FunctionDef`, `AsyncFunctionDef`, `ClassDef`를 노드로 만든다.
- 함수 본문 안의 정의(중첩 함수, 함수 안 클래스)는 넣지 않는다. pytest가 모으지 않고 맵만 복잡해진다.
- 모듈·클래스 본문의 복합문(`if`, `try`, `with`, `for`, `while`, `match`) 안의 정의는 넣는다. 문 노드의 필드 중 "문 목록"인 것을 모두 재귀로 돈다. 버전별 문법(3.10 `match`)을 따로 다루지 않아도 된다.
- 클래스 안 클래스는 넣는다(`kind: class`, parent 있음). pytest는 `Test` 클래스 안의 `Test` 클래스도 모은다.
- `test_like`(pytest 기본 설정 기준 추정):
  - 파일: `is_test_file`이 참이어야 한다. `conftest.py`는 아니다.
  - 모듈 수준 함수: 이름이 `test`로 시작.
  - 클래스: 이름이 `Test`로 시작하고 본문에 `__init__` 정의가 없으며, 바깥 클래스가 있으면 그것도 `test_like`.
  - 메서드: 이름이 `test`로 시작하고 감싸는 클래스가 `test_like`.
  - `python_files` 같은 사용자 설정은 읽지 않는다. 그래서 이 값은 힌트일 뿐이다. 실제로 테스트인지는 관측(3절)이 정한다.

### 2.6 한도

| 한도 | 값 | 닿으면 |
|---|---|---|
| 파일 수 `max_files` | 3000 | 이름순 3000번째에서 멈추고 `truncated: "max_files"` |
| 파일 크기 `max_file_bytes` | 1,000,000바이트 | 그 파일만 `status: "too_large"`, 읽지 않음 |
| 노드 수 `max_nodes` | 30000 | 그 파일까지 넣고 멈춤, `truncated: "max_nodes"` |
| 제외 폴더 목록 `max_excluded_listed` | 200 | 목록만 자른다. `excluded_dir_count`는 전체 수 |
| 앱의 대기 시간 | 20초 | 프로세스를 끝내고 "20초 안에 끝나지 않았습니다" |

출력 크기는 최악일 때 약 7MB(3000파일 × 노드 10개 × 약 250바이트)다. 값은 측정 전 추정이고, 통합 I-4에서 시간을 재서 고친다(가정 11-4).

### 2.7 부분 실패

- 파일 하나의 실패(`syntax_error`, `parse_failed`, `unreadable`)는 스캔 전체를 멈추지 않는다. 종료 코드는 0이고 그 파일만 `status`와 `error`를 가진다.
- `SyntaxError`의 `lineno`·`offset`·`msg`를 그대로 담는다. 3.12 이상은 널 바이트도 `SyntaxError`, 3.9~3.11은 `ValueError`다. 버전마다 status가 다를 수 있지만 둘 다 "부분 실패"로 보인다. 그래서 테스트는 "실패로 분류됨"만 확인한다.
- `RecursionError`, `MemoryError`도 잡아 `parse_failed`로 둔다(괄호가 아주 깊게 중첩된 생성 코드).
- `too_large`, `symlink`는 실패가 아니라 "읽지 않은 파일"로 따로 보인다.
- UTF-8로 바꿀 수 없는 파일 이름은 JSON에 넣지 않고 건너뛴다. `ensure_ascii`로 외짝 서러게이트가 나가면 Swift 디코더가 전체를 거부할 수 있다.

## 3. 관측 정보와 맞추기

### 3.1 입력

- 관측 정보는 고른 환경의 마지막 결과 `RunSnapshot.results[envID]`가 `.finished(RunSummary)`일 때만 쓴다(RunModels.swift 240~241·338~341행). 앱 실행과 터미널 실행 모두 같은 집계기 결과라 같게 다룬다(ExternalRuns.swift 270~282행). 출처는 `snapshot.sources[envID]`로 보인다.
- `.finished`에는 state가 `interrupted`, `collection_error`, `incomplete`인 집계도 들어간다. 이때도 보고된 테스트까지는 겹쳐 보인다. 그 밖의 outcome(종료 이벤트 없는 미완료, 수집 실패, 집계 오류, 실행 오류)은 테스트별 결과가 없어 관측 정보를 겹치지 않고 이유만 보인다.
- 쓰는 값: `summary.tests[]`(nodeid, occurrence, status, phases의 location·outcome·duration), `summary.notRun`, `summary.collectionErrors`, `summary.projectRoot`, `summary.args`.
- 한 맵에는 한 환경의 한 실행만 겹친다. 여러 환경의 결과를 하나로 섞지 않는다(`IMPLEMENTATION_PLAN.md` 132행: 맵 재생에 선택된 환경과 실행을 명시).

### 3.2 맞추는 순서

테스트(`nodeid`, `occurrence`)마다 아래 순서로 본다. 결과는 `matched(nodeID, method)` 또는 `unmatched(reason)`다.

1. 위치가 있으면(`TestResult.location`, RunModels.swift 90~92행): `path`를 `scan.root` 기준 상대 경로로 바꾼다.
   - root 아래가 아니면 이름 맞추기(2)로 넘어간다. 거기서도 못 맞추면 `outsideRoot`.
   - 상대 경로가 `excluded_dirs`의 어느 폴더 아래면 `excludedDir(폴더)`.
   - `files`에 없으면 2로 넘어간다. 못 맞추면 `fileNotScanned`.
   - 파일 status가 `ok`가 아니면 `fileNotRead(status)`.
   - 그 파일 노드 중 `kind`가 function·method이고 `line == location.line` 또는 `start_line == location.line`인 것. 있으면 `matched(.location)`.
2. 이름 맞추기: nodeid에서 처음 나오는 `[` 앞까지만 쓴다(parametrize id 제거). `::`로 나눠 첫 조각은 파일, 나머지는 이름이다. 파일 경로는 `summary.projectRoot`(없으면 `scan.root`) + `/` + 첫 조각이다. 점 구간(`.`, `..`)을 정리한 뒤 root 기준 상대 경로로 바꾼다. 노드 id `"<상대 경로>::<이름들>"`과 같은 노드가 있으면 `matched(.name)`.
3. 위치도 없고 이름도 못 맞추면 `noLocation`. 위치는 있는데 파일 안에서 못 찾으면 `definitionNotFound`.

경로 처리 주의(Swift):

- 경로 정리는 순수 문자열 처리로 점 구간만 없앤다. 심볼릭 링크는 풀지 않는다. `NSString.standardizingPath`는 쓰지 않는다. 이 함수는 `/private/tmp`를 `/tmp`로 바꿔, 실제 경로끼리 비교하는 이 규칙을 깬다.
- 양쪽 값이 이미 실제 경로다. scan의 root는 realpath이고, 플러그인 location·project_root는 `Path.resolve()` 값이다(plugin.py 132·190~196행).

### 3.3 parametrize, 클래스, 상속, 반복

- 데코레이터가 붙은 함수(parametrize, skip, fixture를 쓰는 테스트 등): pytest의 위치 줄은 `co_firstlineno - 1`이다(로컬 pmh-3.13 환경 `_pytest/_code/code.py` 79~80행, `python.py` 346~350행). CPython은 데코레이터가 있으면 `co_firstlineno`를 첫 데코레이터 줄로 둔다(가정 11-1). 그래서 `start_line`으로도 맞춘다. Python 교차 테스트 S-12로 확인한다.
- parametrize: `test_apply_coupon[HALF-50]`, `[NONE-100]`, `[BROKEN-0]`은 위치가 같아 한 노드에 사례 3개로 붙는다. 사례는 실행 순서로 둔다.
- 클래스 메서드: 위치는 메서드 정의 줄이다. nodeid는 `test_shop.py::TestCart::test_add_item`.
- 상속한 테스트(`class TestB(TestA)`에서 물려받은 `test_x`): 위치가 `TestA.test_x` 정의를 가리킨다. 그 노드에 `TestB::test_x` 사례가 붙고, 칩의 이름은 nodeid 뒤쪽(`TestB::test_x`)이라 어느 클래스로 돈 것인지 보인다.
- 같은 nodeid가 두 번 실행되면(occurrence 2) 사례가 따로 생긴다. 사례 id는 `"nodeid#occurrence"`로 `EnvComparison`·이력과 같은 키다(STEP11 3.4).
- 미실행(`summary.notRun`)은 위치가 없어 이름으로만 맞춘다. 실행 순서 번호가 없고 회색 "미실행"으로 보인다.
- 수집 오류(`summary.collectionErrors`): `failure.path`가 root 아래면 그 파일, 아니면 nodeid(파일 경로)로 파일을 찾아 파일 행에 "수집 오류"를 관측 표시로 붙인다.

### 3.4 맞추지 못한 테스트

맵 아래 "맵에 없는 테스트 n" 목록에 nodeid와 이유를 적는다. 재생에서는 빼지 않는다(4.1). 맞춘 노드가 없을 뿐, 그 테스트가 실행된 것은 사실이기 때문이다.

| 이유 | 문구 |
|---|---|
| `noLocation` | 위치 정보가 없음 |
| `outsideRoot` | 프로젝트 폴더 밖의 파일 |
| `excludedDir(p)` | 제외한 폴더(p) 안의 파일 |
| `fileNotScanned` | 스캔에 없는 파일(스캔 뒤 새로 생겼을 수 있습니다. [다시 스캔]) |
| `fileNotRead(s)` | 스캔 때 읽지 못한 파일(구문 오류 등) |
| `definitionNotFound` | 파일은 있지만 같은 정의를 찾지 못함(스캔 뒤 코드가 바뀌었을 수 있습니다) |

### 3.5 실행 순서와 단계 순서

- 실행 순서는 `summary.tests`의 순서다. 집계기는 (nodeid, occurrence)를 처음 보고된 순서대로 dict에 넣고 그 순서로 `tests`를 만든다(aggregate.py 86·105·127행, RunModels.swift 160~161행 "보고된 순서"). 순차 실행에서는 이것이 곧 실행 순서다. xdist는 지원 범위가 아니다(docs/EVENTS.md 99행).
- 사례마다 보고된 단계를 setup → call → teardown 순으로, 단계별 outcome과 함께 보인다(예: "setup 통과 → call 실패 → teardown 통과 · 0.01초"). 없는 단계는 빠진다(skip이면 setup만 있을 수 있다).
- 이벤트 파일을 다시 읽지 않는다. 집계 결과로 충분하고, Swift에 이벤트 해석 규칙을 늘리지 않는다(EVENTS.md 127행: Swift는 진행률만 센다).

### 3.6 정적과 관측을 나누는 규칙

- 데이터: 정적 정보는 `ProjectScan`(스캐너가 만든 것), 관측 정보는 `RunSummary`(집계기가 만든 것)이고, 둘을 잇는 것은 `MapMatch`뿐이다. 관측 값을 `ScanNode`나 스캔 캐시에 써 넣지 않는다. 화면 모델 `MapNodeRow`도 정적 필드(`title`, `lineText`, `staticTags`, `fileProblem`)와 관측 필드(`observed`, `observedNote`)를 따로 둔다.
- 화면: 두 열로 나누고 머리글을 "정적 정의(스캔)"와 "관측한 실행"으로 단다. 정적 열은 `.secondary` 회색과 테두리 아이콘, 관측 열은 상태 색 칩과 "#실행 순서"다. 맨 위 띠 아래에 범례 한 줄을 둔다.
- 정적 열의 문구에는 판정 단어(통과, 실패 등)를 쓰지 않는다. 구문 오류는 판정이 아니라 "읽기 실패"라 정적 열에 둔다. pytest의 수집 오류는 관측 열에 둔다. 같은 파일이 두 열에 다른 이유로 보이면 둘이 다른 출처라는 것이 드러난다.

## 4. 캐릭터 재생

### 4.1 재생 순서

- 단계(step)는 `MapMatch.runOrder`, 곧 실행한 테스트를 실행 순서대로 늘어놓은 것이다. 미실행은 넣지 않는다(실행되지 않았다). 끝 단계의 도움말에 "미실행 n건은 재생하지 않았습니다"를 적는다.
- 맞추지 못한 테스트도 단계에 넣는다. 맵에서 강조할 노드만 없고(`nodeID == nil`), 맵 창의 재생 줄에 "맵에 없는 테스트"라고 적는다.
- 테스트가 0건이면(수집 오류, 테스트 없음) 재생 버튼을 끄고 "재생할 테스트 결과가 없습니다."를 보인다.

### 4.2 포즈, 글씨, key

| 프레임 | 포즈 | 글씨(168pt 안) | key |
|---|---|---|---|
| `moving(i)` | running(제자리 달리기) | `재생 3/8` | `replay:<run_id>:3:move` |
| `showing(i)` | passed → success, failed·error → failure, skipped·xfailed·xpassed·incomplete·기타 → attention | `재생 3/8 · 통과` | `replay:<run_id>:3:show` |
| `ending` | `CharacterPresentation.pose(for: outcome)` | `재생 끝 · ` + `ResultPresentation.resultStatusText(outcome, source:)` | `replay:<run_id>:end` |
| `finished` | 재생 없음. 실제 상태로 돌아간다 | | |

- 판정 글씨는 `ComparisonCell(status:).label`(EnvComparison.swift 22~49행)을 그대로 쓴다.
- 성공 포즈는 passed에서만 나온다(docs/CHARACTER.md 74행의 원칙과 같다).
- 단계마다 key가 바뀐다. 그래서 넘어지는 동작과 점프가 테스트마다 처음부터 다시 재생된다(CharacterWindow.swift 123~135행, docs/CHARACTER.md 93행).
- `envID`는 그 환경 id다. 재생 중 캐릭터를 누르면 그 환경을 고른 팝오버가 열린다(AppDelegate.swift 264~277행).
- 도움말(help): `"{환경 이름} · {nodeid} · {판정} · 실행 순서 재생(호출 경로 아님)"`. 환경 이름을 늘 넣는다(`IMPLEMENTATION_PLAN.md` 132행).

### 4.3 속도, 멈춤, 건너뛰기

- 기본: 이동 0.5초 + 보여 주기 1.2초 = 테스트당 1.7초. 끝 프레임은 2.5초 보인 뒤 `finished`가 된다. 샘플 8건이면 약 16초다.
- 길면 줄인다: `n × 1.7 > 60`이면 테스트당 시간을 `max(0.4, 60 / n)`으로 줄이고 3:7로 나눈다. 300건이면 120초다(0.4초 하한). [건너뛰기]가 있으므로 상한을 더 낮추지 않는다.
- ■: 바로 `finished`. [건너뛰기]: `ending`으로 간다.
- 시계는 순수 계산이다. `ReplayPlan.frame(at: 경과 초)`가 프레임을 돌려준다. 앱은 0.1초 타이머로 경과 시간만 넘긴다. 타이머는 메인 런루프 `.common` 모드에 건다. 기본 모드면 팝오버 안 메뉴가 열려 있는 동안 멈춘다(MainRunLoop.swift 4~5행과 같은 이유).

### 4.4 실제 실행과의 우선순위

- `MapReplay.resolve(live:replay:)` 규칙: 실제 상태(`CharacterPresentation.state`)의 포즈가 `.running`이면 실제 상태를 쓰고 재생을 멈춘다(`stopReplay: true`). 그 밖에는 재생 상태가 있으면 그것을 쓴다.
- 이유: 앱 ▶와 터미널 실행(pid 확인)이 모두 running 포즈를 낸다(CharacterPresentation.swift 99~145행). 지금 도는 실행을 지난 실행의 재생이 가리면 안 된다.
- 재생 시작 버튼도 실행 중에는 꺼 둔다("실행 중에는 재생할 수 없습니다.").
- 맵 창의 환경을 바꾸거나, 다시 스캔하거나, 관측 결과의 run_id가 바뀌거나, 창을 닫으면 재생을 멈춘다.
- 캐릭터를 숨겨도 재생은 맵 창에서 돈다. 버튼 도움말에 "캐릭터가 숨겨져 있어 맵에서만 재생 위치가 보입니다."를 덧붙인다.

## 5. 연결 지점

### 5.1 코드에서 확인한 흐름

- 캐릭터 갱신은 한 곳이다: `AppDelegate.pushPopoverState()` 187행 `character?.apply(CharacterPresentation.state(registry:snapshot: merged))`. merged는 170행 `runSnapshot.merged(external:)`다.
- 환경 검사 결과는 `AppDelegate.checks`(36행)에 있고 `recheck`(462~471행)가 채운다. 스캔에 쓸 Python 버전은 `EnvCheck.report?.pythonVersion`(CheckResult.swift 34~68행)이다.
- 팝오버 콜백은 `PopoverViewModel`의 클로저(43~65행)이고 `AppDelegate.setupPopover`(134~166행)에서 연결한다.
- 팝오버는 다른 창이 키 창이 되면 닫힌다(AppDelegate.swift 333~347행). 맵 창을 열면 팝오버가 닫히는 것은 의도한 동작이다.
- 이 SDK와 Command Line Tools에서는 `@State`가 컴파일되지 않는다(PopoverViewModel.swift 1~3행). 맵 창의 화면 상태도 `ObservableObject`의 `@Published`에 둔다.
- 메뉴 막대 여우 그림은 `menuBarImage()`(AppDelegate.swift 441~456행)처럼 번들에서 읽는다. 맵의 "지금 재생 위치" 표시에 같은 그림을 쓴다.

### 5.2 Python 새 파일(Python 개발자)

| 파일 | 내용 |
|---|---|
| `src/pytest_menu_helper/scan.py` | 2절 전부. 표준 라이브러리만 쓴다 |
| `tests/test_scan.py` | 7.1의 S-1~S-18. 교차 테스트(S-12)의 pytest 실행 도우미는 `tests/test_event_integration.py` 15~41행의 `run_pytest`와 같은 방식으로 이 파일 안에 작게 다시 쓴다. 테스트 모듈끼리 import하지 않는다(패키지가 아닌 `tests/`라 깨지기 쉽다) |
| `examples/map_demo/**` | 8절 |

`pyproject.toml`은 고치지 않는다(1.3).

### 5.3 Swift 새 파일(Swift 개발자)

`app/Sources/PMHCore/ProjectScan.swift`(형식, 실행, 실행 가능 여부):

```swift
public enum ScanNodeKind: String, Decodable, Equatable { case classDef = "class", function, method }
public struct ScanNode: Decodable, Equatable, Identifiable {
    public var id: String; public var kind: ScanNodeKind; public var name: String; public var parent: String?
    public var line: Int; public var startLine: Int; public var endLine: Int?
    public var isAsync: Bool; public var testLike: Bool; public var decorators: [String]
}
/// 모르는 문자열은 .other로 받아 부분 실패로 본다(디코드 전체가 깨지지 않게).
public enum ScanFileStatus: Equatable, Decodable {
    case ok, syntaxError, parseFailed, unreadable, tooLarge, symlink, other(String)
    public var isFailure: Bool   // syntaxError, parseFailed, unreadable, other
}
public struct ScanFileError: Decodable, Equatable { public var line: Int?; public var column: Int?; public var message: String }
public struct ScannedFile: Decodable, Equatable, Identifiable {
    public var id: String { path }
    public var path: String; public var status: ScanFileStatus; public var isTestFile: Bool
    public var bytes: Int?; public var lines: Int?; public var error: ScanFileError?; public var nodes: [ScanNode]
}
public struct ExcludedDir: Decodable, Equatable { public var path: String; public var reason: String }
public struct ScanLimits: Decodable, Equatable { public var maxFiles, maxFileBytes, maxNodes, maxExcludedListed: Int }
public struct ProjectScan: Decodable, Equatable {
    public static let supportedVersion = 1
    public var version: Int; public var root: String; public var pythonVersion: String
    public var limits: ScanLimits; public var truncated: String?
    public var excludedDirCount: Int; public var excludedDirs: [ExcludedDir]; public var files: [ScannedFile]
    // CodingKeys는 2.3의 snake_case
}
public enum ScanOutcome: Equatable { case scanned(ProjectScan), failed(String) }
public enum MapScanState: Equatable {
    case notScanned
    case scanning(envName: String)
    case scanned(ProjectScan, at: Date, envName: String)
    case failed(message: String, at: Date)
}
public enum ProjectScanner {
    public static let timeout: TimeInterval = 20
    public static let scriptName = "pmh_scan"      // 확장자 py, build.sh가 복사하는 이름
    /// ["-I", "-B", scriptPath, root]. pytest를 부르지 않는다.
    public static func arguments(scriptPath: String, root: String) -> [String]
    /// 작업 폴더 "/". 메인 스레드에서 부르지 않는다.
    public static func run(runner: ProcessRunning, pythonPath: String, scriptPath: String, root: String) -> ScanOutcome
    /// 순수 함수. version만 먼저 읽고, 1보다 크면 전체 디코드 없이 실패로 둔다.
    public static func interpret(exitCode: Int32, stdout: Data, stderr: String, timedOut: Bool) -> ScanOutcome
    /// nil이면 스캔할 수 있다. 플러그인·pytest 없음은 막지 않는다.
    public static func unavailableReason(check: EnvCheck?) -> String?
}
```

`app/Sources/PMHCore/ProjectMap.swift`(맞추기와 화면 값, 순수 코드):

```swift
public struct PhaseStep: Equatable { public var phase: String; public var outcome: String? }
public struct ObservedCase: Equatable, Identifiable {
    public var id: String            // "nodeid#occurrence"
    public var nodeid: String; public var occurrence: Int
    public var cell: ComparisonCell  // 미실행은 .notRun
    public var order: Int?           // 실행 순서(1부터). 미실행은 nil
    public var phases: [PhaseStep]   // setup, call, teardown 중 보고된 것만, 그 순서
    public var duration: Double?
}
public enum MatchMethod: Equatable { case location, name }
public enum UnmatchedReason: Equatable {
    case noLocation, outsideRoot, excludedDir(String), fileNotScanned, fileNotRead(ScanFileStatus), definitionNotFound
}
public struct UnmatchedCase: Equatable { public var observed: ObservedCase; public var reason: UnmatchedReason }
public struct MapMatch: Equatable {
    public var nodeCases: [String: [ObservedCase]]      // 노드 id → 실행 순서, 미실행은 뒤
    public var methods: [String: MatchMethod]           // 사례 id → 맞춘 방법
    public var caseNode: [String: String]               // 사례 id → 노드 id
    public var unmatched: [UnmatchedCase]               // 실행 순서, 미실행은 뒤
    public var fileCollectionErrors: [String: [String]] // 상대 경로 → 메시지
    public var runOrder: [ObservedCase]                 // 실행한 것만, 실행 순서
}
public enum MapMatching {
    public static func match(scan: ProjectScan, summary: RunSummary) -> MapMatch
    static func normalize(_ path: String) -> String                   // 점 구간만 정리
    static func relativePath(_ absolute: String, root: String) -> String?
    static func nodeidParts(_ nodeid: String) -> (file: String, names: [String])
}
public struct ObservedChip: Equatable, Identifiable {
    public var id: String; public var text: String   // "#5 실패 [BROKEN-0]", "미실행 [x]"
    public var tone: StatusTone; public var help: String  // 단계 순서 · 시간 · 맞춘 방법
}
public enum MapRowKind: Equatable { case file, classDef, function, method }
public struct MapNodeRow: Equatable, Identifiable {
    public var id: String; public var fileID: String; public var depth: Int; public var kind: MapRowKind
    public var title: String; public var lineText: String?; public var staticTags: [String]
    public var fileProblem: String?        // 파일 행만. 정적(읽기 실패)
    public var observed: [ObservedChip]    // 관측
    public var observedNote: String?       // 관측. 예: "테스트로 보이지만 이 실행에서 수집되지 않음"
}
public struct ReplayAvailability: Equatable { public var enabled: Bool; public var help: String }
public struct MapInput: Equatable {
    public var projectName: String; public var projectPath: String; public var folderMissing: Bool
    public var scanState: MapScanState
    public var envID: String?; public var envName: String?
    public var outcome: RunOutcome?; public var runID: String?; public var source: RunSource?; public var finishedAt: Date?
    public var liveRunning: Bool; public var characterVisible: Bool
}
public struct ProjectMapModel: Equatable {
    public var title: String; public var bannerText: String; public var legendText: String
    public var scanText: String; public var scanTone: StatusTone
    public var resultText: String?; public var resultEmptyText: String?
    public var rows: [MapNodeRow]
    public var partialFailures: [String]; public var unreadFiles: [String]
    public var truncatedText: String?; public var excludedText: String?
    public var unmatched: [String]; public var notes: [String]
    public var replay: ReplayAvailability
    public var defaultExpandedFiles: Set<String>   // 테스트 파일, 관측·문제가 있는 파일, 최대 50개
    public var match: MapMatch?                    // 재생 계획을 만들 때 다시 맞추지 않으려고 둔다
}
public enum MapPresentation {
    // 6.2의 문구 상수들
    public static func build(_ input: MapInput, now: Date = Date(), timeZone: TimeZone = .current) -> ProjectMapModel
    /// 테스트 P-2가 쓰는 고정 문구 목록.
    static var fixedTexts: [String] { get }
}
```

시각 문구는 `EnvComparison.finishedText`(EnvComparison.swift 167행, 같은 모듈)를 다시 쓴다. 이름은 `ComparisonView.rowView`처럼 가운데를 줄이고 마우스를 올리면 전체를 보인다(STEP11 5절 끝).

`app/Sources/PMHCore/MapReplay.swift`(재생 계획과 캐릭터 상태, 순수 코드):

```swift
public struct ReplayStep: Equatable {
    public var index: Int; public var caseID: String; public var nodeid: String
    public var nodeID: String?; public var cell: ComparisonCell; public var pose: CharacterPose
}
public enum ReplayFrame: Equatable { case moving(Int), showing(Int), ending, finished }  // Int는 steps 배열 위치
public struct ReplayPlan: Equatable {
    public var runID: String; public var envID: String; public var envName: String
    public var steps: [ReplayStep]; public var notRunCount: Int
    public var endPose: CharacterPose; public var endLabel: String
    public var moveDuration: TimeInterval; public var showDuration: TimeInterval; public var endHold: TimeInterval
    public var endingStart: TimeInterval; public var totalDuration: TimeInterval
    public func frame(at elapsed: TimeInterval) -> ReplayFrame
}
public enum MapReplay {
    public static let moveDuration: TimeInterval = 0.5, showDuration: TimeInterval = 1.2, endHold: TimeInterval = 2.5
    public static let maxTotal: TimeInterval = 60, minStep: TimeInterval = 0.4
    public static let stoppedByRunText = "실행이 시작되어 재생을 멈췄습니다."
    /// outcome이 .finished가 아니거나 실행한 테스트가 0건이면 nil.
    public static func plan(runID: String, envID: String, envName: String, outcome: RunOutcome,
                            source: RunSource?, match: MapMatch) -> ReplayPlan?
    public static func pose(for cell: ComparisonCell) -> CharacterPose
    /// .finished면 nil.
    public static func characterState(plan: ReplayPlan, frame: ReplayFrame) -> CharacterState?
    public static func resolve(live: CharacterState, replay: CharacterState?) -> (state: CharacterState, stopReplay: Bool)
}
```

`app/Sources/PMHApp/MapWindow.swift`(창, 뷰 모델, 재생 타이머, 화면만):

```swift
final class MapWindowController: NSObject, NSWindowDelegate {
    init(scriptURL: URL?)   // Bundle.main.url(forResource: "pmh_scan", withExtension: "py")
    func show(projectID: UUID, envID: String?)
    func update(registry: Registry, checks: [String: EnvCheck], snapshot: RunSnapshot,
                missingFolders: Set<UUID>, liveRunning: Bool, characterVisible: Bool)
    var replayCharacterState: CharacterState? { get }
    var onReplayFrame: () -> Void
    func stopReplay(note: String?)
}
final class MapWindowModel: ObservableObject { /* @Published model, expandedFiles, replayNodeID, replayLine, selectedEnvID */ }
final class MapReplayPlayer { /* Timer 0.1초, RunLoop.main .common 모드, frame이 바뀔 때만 콜백 */ }
struct MapRootView: View { /* 6.1 배치 */ }
```

- 창: `NSWindow`, styleMask `[.titled, .closable, .miniaturizable, .resizable]`, 기본 900×640, `isReleasedWhenClosed = false`, 보통 레벨, 제목 "프로젝트 맵". 열 때 `NSApp.activate(ignoringOtherApps: true)` 다음 `makeKeyAndOrderFront`. Dock 없는 앱이라 활성화하지 않으면 뒤에 뜬다.
- 스캔 캐시: `[UUID: (path: String, state: MapScanState)]`로 메모리에만 둔다. 등록 경로가 바뀌면(폴더 다시 지정) `notScanned`로 본다.
- 스캔은 `DispatchQueue.global(qos: .userInitiated)`에서 하고, 결과는 `MainRunLoop.perform`으로 메인에 넘긴다.
- `build` 다시 부르기: 입력(스캔 상태, 환경 id, 결과 run_id와 끝난 시각, liveRunning, characterVisible)이 같으면 다시 계산하지 않는다. `pushPopoverState`는 진행 갱신마다 불리므로(0.25초) 11단계 `HistorySectionCache`와 같은 이유다.
- 로그: `Logger(subsystem: "dev.yohwan.pytest-menu-helper", category: "map")`. `[맵 스캔] 파일 n · 정의 m · 제외 폴더 j · 부분 실패 k · 시간 x초 · Python v · root=…`(부분 실패는 0이면 빠진다. 앞부분은 `MapPresentation.scanCountsText`), `[맵 재생] run=… 3/8 node=… 판정=…`, `[맵 재생 멈춤] 이유`. 화면 자동화가 없어 로그로 확인한다(AppDelegate.swift 7행).
- 빌드 결과에 빌드한 컴퓨터 경로를 남기지 않는다. `#filePath`를 쓰지 않는다. CI가 바이너리에서 `/Users/`를 찾는다(ci.yml 52~53행). SwiftPM `resources:`와 `Bundle.module`도 쓰지 않는다. 생성 코드에 빌드 경로가 들어간다.

새 테스트 파일: `app/Tests/PMHCoreTests/ProjectMapTests.swift`(W·M·P), `app/Tests/PMHCoreTests/MapReplayTests.swift`(R). swift-testing의 `@Suite`/`@Test`와 `Fixtures.swift`의 `tempDir()`, `t(_:)`를 쓴다(Fixtures.swift 4·10행).

### 5.4 고치는 파일

| 파일 | 맡는 쪽 | 바꿀 것 |
|---|---|---|
| `app/build.sh` | Swift | 25행 다음: `cp "$REPO/src/pytest_menu_helper/scan.py" "$APP/Contents/Resources/pmh_scan.py"`. 없으면 `set -e`로 빌드가 멈춘다(22행 주석과 같은 이유) |
| `app/Sources/PMHApp/PopoverViewModel.swift` | Swift | 콜백 `var onOpenMap: (UUID, String) -> Void = { _, _ in }`(프로젝트 id, 환경 id) |
| `app/Sources/PMHApp/PopoverRootView.swift` | Swift | `selectedTitle`(199~206행)의 HStack 끝에 `Spacer()`와 `Button { model.onOpenMap(projectID, row.id) } label: { Label("프로젝트 맵", systemImage: "map") }`, `.controlSize(.small)`, 도움말 "파일·테스트 맵 창을 엽니다. 실제 함수 호출 경로가 아닙니다." |
| `app/Sources/PMHApp/AppDelegate.swift` | Swift | `mapWindow: MapWindowController?`를 `applicationDidFinishLaunching`에서 만든다. `setupPopover`에서 `onOpenMap` 연결(팝오버 `performClose` 뒤 `mapWindow.show`). `pushPopoverState`는 5.5 순서. `onReplayFrame`은 `updateCharacter(runSnapshot.merged(external: externalSnapshot))` |
| `app/Sources/pmh-run/main.swift` | Swift | `--map <scan.py 경로>`(단일 환경 모드만). 결과를 찍은 뒤 같은 python으로 스캔하고, 화면과 같은 `MapPresentation`·`MapReplay` 값을 7.3의 줄로 찍는다. 사용법 문자열(69~72행)과 머리 주석에 더한다 |
| 문서 | 코디네이터 | `docs/APP.md` "12단계" 절과 사용자 확인 목록, `docs/CHARACTER.md` 상태표에 "맵 재생" 행, `README.md` 기능 목록, `IMPLEMENTATION_PLAN.md` 12절, 이 문서 |

`.gitignore`는 바꿀 필요가 없다. 샘플의 `__pycache__/`, `.pytest_cache/`는 이미 무시한다(.gitignore 2·4행).

### 5.5 pushPopoverState 안의 순서

```swift
let merged = runSnapshot.merged(external: externalSnapshot)
// (11단계 이력 기록, popoverModel.update, notifier.process는 그대로)
updateCharacter(merged)   // 187행을 바꾼다
mapWindow?.update(registry: registry, checks: checks, snapshot: merged, missingFolders: missingFolders,
                  liveRunning: CharacterPresentation.state(registry: registry, snapshot: merged).pose == .running,
                  characterVisible: character?.isVisible ?? false)

private func updateCharacter(_ merged: RunSnapshot) {
    let live = CharacterPresentation.state(registry: registry, snapshot: merged)
    let r = MapReplay.resolve(live: live, replay: mapWindow?.replayCharacterState)
    // 실제 실행이 시작되면 재생을 멈춘다. 지금 도는 실행을 지난 재생이 가리면 안 된다.
    if r.stopReplay { mapWindow?.stopReplay(note: MapReplay.stoppedByRunText) }
    character?.apply(r.state)
}
```

`CharacterPresentation.state`를 두 번 부르지 않도록 `live`를 한 번 계산해 둘 다에 넘겨도 된다. 구현자가 정한다.

### 5.6 스캔 시점과 새로 고침(결정 9.1 A6)

- 맵 창을 열 때, 그 프로젝트가 이번 앱 실행에서 아직 스캔되지 않았고 고른 환경이 스캔 가능하면 한 번 자동으로 스캔한다.
- 그 뒤에는 [다시 스캔] 버튼으로만 한다. 실행이 끝날 때 자동으로 다시 스캔하지 않는다. 코드가 그사이 바뀌면 3.4의 이유 문구가 보이고, 두 시각(스캔, 결과)을 함께 보인다.
- 스캔에 쓰는 Python은 맵 창에서 고른 환경의 것이다. 환경을 바꿔도 다시 스캔하지 않는다. 스캔 줄에 "Python 3.13.1로 스캔"을 보여 어느 문법으로 읽었는지 알린다.
- 스캔 결과는 앱이 끝나면 사라진다.

## 6. 화면

### 6.1 배치(별도 창, 결정 9.1 A4·A5)

```
┌ 프로젝트 맵 · map_demo ───────────────────────────────────────────────┐
│ (i) 이 맵은 파일·정의를 스캔한 결과(정적)와 한 실행에서 관측한 테스트 결과를 겹쳐 보입니다.   │
│     들여쓰기는 정의가 들어 있는 위치일 뿐이고, 실제 함수 호출 경로가 아닙니다.             │
│ 회색 = 코드를 실행하지 않고 읽은 정의 · 색 = 이 실행에서 관측한 결과                         │
│ 스캔: 14:02:11 · Python 3.13.1 · 파일 4 · 정의 14 · 제외 폴더 1 · 부분 실패 1 [다시 스캔]     │
│ 관측한 실행 [pmh-3.13 ▾] 14:05:10 끝남 · 앱 · 실패 1 · 실행 순서 8건                         │
│ [▶ 캐릭터로 재생]   재생 중 5/8 · test_shop.py::test_apply_coupon[BROKEN-0] · 실패  [■] [건너뛰기] │
├──────────── 정적 정의(스캔) ─────────────┬──────────── 관측한 실행 ────────────────┤
│ ▾ drafts/broken_syntax.py  구문 오류 4행    │                                          │
│ ▸ shop.py  정의 6                            │                                          │
│ ▾ test_inventory.py  테스트 파일             │                                          │
│     ƒ stock  7행  fixture                    │                                          │
│     ƒ test_stock_lookup  11행                │ #1 통과                                  │
│ ▾ test_shop.py  테스트 파일                  │                                          │
│     ƒ test_price_with_tax  7행               │ #2 통과                                  │
│ (여우) ƒ test_apply_coupon  12행  parametrize│ #3 통과 [HALF-50] #4 통과 [NONE-100] #5 실패 [BROKEN-0] │
│     C TestCart  17행                         │                                          │
│       ƒ test_add_item  18행                  │ #6 통과                                  │
│       ƒ test_total  23행                     │ #7 통과                                  │
│     ƒ test_refund  31행                      │ #8 skip                                  │
├────────────────────────────────────────────────────────────────────┤
│ 부분 스캔 실패 1: drafts/broken_syntax.py · 구문 오류 4행 16열: invalid syntax            │
│ 제외한 폴더 1: fake_venv(가상환경)                                                     │
│ 맵에 없는 테스트 0                                                                    │
└────────────────────────────────────────────────────────────────────┘
```

- 아이콘: 파일 `doc.text`, 클래스 `c.square`, 함수·메서드 `function`(SF Symbols). 정적 열은 전부 `.secondary`다.
- 관측 칩: `toneColor`(PopoverRootView.swift 10~19행)의 색. 칩 도움말에 "setup 통과 → call 실패 → teardown 통과 · 0.01초 · 위치로 맞춤"을 적는다.
- 재생 중인 노드 행은 배경을 강조하고 왼쪽에 여우 그림(메뉴 막대 그림)을 둔다. 그 파일이 접혀 있으면 펼친다. `ScrollViewReader.scrollTo(노드 id)`로 따라간다.
- 행은 `LazyVStack`으로 그린다. 파일 접기 상태는 `MapWindowModel.expandedFiles`에 둔다(`@State` 금지, 5.1). 기본값은 `defaultExpandedFiles`다.
- 실행 버튼(▶)은 맵에 두지 않는다. 실행은 팝오버에서 한다. 결과가 생기면 맵이 저절로 갱신된다.

### 6.2 문구(상수로 두고 테스트가 찾는다)

| 경우 | 문구 |
|---|---|
| 띠(늘 보임) | "이 맵은 파일·정의를 스캔한 결과(정적)와 한 실행에서 관측한 테스트 결과를 겹쳐 보입니다. 들여쓰기는 정의가 들어 있는 위치일 뿐이고, 실제 함수 호출 경로가 아닙니다." |
| 범례 | "회색 = 코드를 실행하지 않고 읽은 정의 · 색 = 이 실행에서 관측한 결과" |
| 열 머리 | "정적 정의(스캔)", "관측한 실행" |
| 스캔 전 | "아직 스캔하지 않았습니다. [스캔]을 누르면 파일을 읽기만 하고 실행하지 않습니다." |
| 스캔 중 | "스캔 중… ({환경 이름})" |
| 스캔함 | "스캔: {시각} · Python {버전} · 파일 {n} · 정의 {m} · 제외 폴더 {k}" + " · 부분 실패 {f}"(0이 아닐 때) |
| 스캔 실패 | "스캔하지 못했습니다: {이유}" |
| 스캔 불가: 검사 전 | "환경 검사 중입니다. 검사가 끝나면 스캔할 수 있습니다." |
| 스캔 불가: Python 실행 불가 | "이 환경의 Python을 실행할 수 없어 스캔하지 못합니다: {검사의 첫 오류}" |
| 스캔 불가: 3.9 미만 | "Python {버전}은 스캔을 지원하지 않습니다. 3.9 이상인 환경을 고르세요." |
| 스캔 불가: 스크립트 없음 | "스캐너 파일(pmh_scan.py)이 앱에 없습니다. app/build.sh로 만든 앱에서 쓰세요." |
| 스캔 불가: 폴더 없음 | `ProjectFolderCheck.missingMessage`를 그대로 |
| 시간 초과 | "스캔이 20초 안에 끝나지 않았습니다. 폴더가 너무 크거나 느린 디스크일 수 있습니다." |
| 종료 코드 오류 | "스캔하지 못했습니다(종료 코드 {n}): {표준 오류 마지막 줄}" |
| JSON 오류 | "스캔 결과를 해석하지 못했습니다." |
| 형식 버전 | "스캔 결과 형식(버전 {n})을 이 앱이 읽지 못합니다. 앱을 다시 빌드하세요." |
| 부분 실패 머리 | "부분 스캔 실패 {n}: 아래 파일은 정의를 읽지 못해 맵에서 빠졌습니다." |
| 부분 실패 줄 | "{경로} · 구문 오류 {line}행 {column}열: {message}" / "{경로} · 해석하지 못함: {message}" / "{경로} · 읽지 못함: {message}" |
| 읽지 않은 파일 | "{경로} · 1MB가 넘어 읽지 않음" / "{경로} · 심볼릭 링크라 읽지 않음" |
| 잘림 | "파일이 {n}개를 넘어 앞의 {n}개만 스캔했습니다(경로 이름순)." / "정의가 {n}개를 넘어 거기서 멈췄습니다." |
| 제외 | "제외한 폴더 {k}: {경로}({이유}), …"(10개까지, 넘으면 " 외 {r}개") |
| 결과 | "관측한 실행: {환경} · {끝난 시각} 끝남 · {앱/터미널} · {resultStatusText} · 실행 순서 {n}건" + " · 미실행 {m}"(0이 아닐 때) |
| 결과 없음 | "이 환경은 이번 앱 실행 중 끝난 결과가 없습니다. 팝오버에서 ▶로 실행하면 결과가 겹쳐 보입니다." |
| 테스트별 결과 없음 | "마지막 결과({resultStatusText})에는 테스트별 결과가 없어 관측 정보를 겹치지 않습니다." |
| 수집되지 않음(노드) | "테스트로 보이지만 이 실행에서 수집되지 않음" + args가 `[]`가 아니면 "(실행 조건 {args})" |
| 맵에 없는 테스트 | "맵에 없는 테스트 {n}" + 줄마다 "{nodeid} · {3.4 이유}" |
| 재생 가능 | "고른 실행의 테스트를 실행된 순서대로 캐릭터가 하나씩 보여 줍니다(호출 경로 아님)." |
| 재생 불가 | "실행 중에는 재생할 수 없습니다." / "재생할 테스트 결과가 없습니다." / "먼저 스캔하세요." |
| 캐릭터 숨김 | " 캐릭터가 숨겨져 있어 맵에서만 재생 위치가 보입니다." |
| 재생 줄 | "재생 중 {i}/{n} · {nodeid} · {판정}" + 노드가 없으면 " · 맵에 없는 테스트" |
| 재생 멈춤 | `MapReplay.stoppedByRunText` |

문구에 "호출 경로"가 들어가면 반드시 "호출 경로가 아닙니다" 또는 "(호출 경로 아님)" 꼴이다(P-2).

## 7. 테스트 목록

P1은 반드시, P2는 시간이 되면 쓴다.

### 7.1 Python(`tests/test_scan.py`)

1. S-1 P1 `excludes_known_dirs_with_reasons`: `.git`, `.venv`, `.tox`, `__pycache__`, `node_modules`, `build`, `dist`, `venv`, `site-packages`, `pkg.egg-info` 안의 `.py`는 없고, `excluded_dirs`의 reason이 2.4표와 같다. `.venv`는 `virtualenv`가 아니라 표시 파일이 있을 때만 `virtualenv`(없으면 `hidden`).
2. S-2 P1 `custom_named_venv_detected_by_marker`: 이름이 `myenv`이고 `pyvenv.cfg`가 있는 폴더는 `virtualenv`. `conda-meta/history`도 같다.
3. S-3 P1 `syntax_error_is_partial_failure`: 깨진 파일은 `syntax_error`, `error.line` 맞음, 다른 파일의 노드는 그대로, 종료 코드 0.
4. S-4 P1 `nodes_kinds_lines_and_parents`: 함수, async 함수, 클래스, 메서드, 클래스 안 클래스의 `kind`, `line`, `start_line`(데코레이터 2개면 첫 줄), `end_line`, `parent`, `id`.
5. S-5 P1 `skips_nested_functions_but_walks_compound_statements`: 함수 안 `def`는 없고, 모듈의 `if`/`try`/`with` 안 `def`는 있다.
6. S-6 P1 `test_like_follows_default_pytest_rules`: `test_*.py`·`*_test.py`, `conftest.py` 아님, `__init__` 있는 `Test` 클래스의 메서드는 아님, 일반 파일의 `test_` 함수는 아님.
7. S-7 P1 `duplicate_ids_get_line_suffix`.
8. S-8 P1 `too_large_file_not_read`(함수 인자 `max_file_bytes=10`).
9. S-9 P1 `max_files_truncates_deterministically`, S-10 P2 `max_nodes_truncates`.
10. S-11 P1 `symlinks_not_followed`: 폴더 링크는 `symlink` 제외, 파일 링크는 `status: symlink`.
11. S-12 P1 `locations_from_plugin_match_scanned_lines`: 임시 프로젝트(보통 함수, `parametrize`, 데코레이터 2개, 클래스 메서드)를 플러그인과 함께 pytest로 돌린다. 모든 `test_report.location`에 대해 `root + path`가 같고 `line`이 그 노드의 `line` 또는 `start_line`과 같다. 가정 11-1을 확인하는 테스트다.
12. S-13 P1 `never_imports_or_writes`: import하면 표시 파일을 만드는 모듈과 `raise SystemExit`가 든 모듈을 스캔해도 표시 파일이 없고, 프로젝트 안에 `__pycache__`가 생기지 않는다.
13. S-14 P1 `runs_standalone_copy_isolated`: `scan.py`를 `tmp/pmh_scan.py`로 복사하고 `sys.executable -I -B` + 작업 폴더 `/`로 돌려 JSON을 받는다(번들 실행 흉내). 한글 파일 이름이 들어가도 표준 출력이 ASCII이고 다시 읽으면 같은 이름이다.
14. S-15 P1 `cli_errors`: 없는 폴더면 종료 코드 2, 표준 오류에 이유.
15. S-16 P1 `syntax_warnings_silenced`: `"\d"` 같은 잘못된 escape가 든 파일을 스캔해도 표준 오류가 비어 있다.
16. S-17 P2 `null_bytes_and_bad_encoding_are_failures`: 종료하지 않고 `syntax_error` 또는 `parse_failed`.
17. S-18 P1 `map_demo_golden`: `examples/map_demo`를 스캔하면 `drafts/broken_syntax.py`가 `syntax_error`(line 4), `fake_venv`가 `virtualenv`, `test_shop.py::test_apply_coupon`의 `start_line == 11`, `line == 12`. `bytes`와 `column`은 보지 않는다.

### 7.2 Swift

`ProjectMapTests.swift`

- W-1 P1 `decodesDocumentedSample`: 2.3의 JSON 블록을 그대로 디코드한다. `kind`, `status`, `start_line`, `excluded_dir_count`.
- W-2 P1 `interpretFailures`: 시간 초과, 종료 코드 2와 표준 오류 마지막 줄, JSON 아님, `version: 2`(전체 디코드 없이 형식 버전 문구).
- W-3 P1 `scannerArgumentsNeverRunPytest`: 가짜 runner가 받은 인수가 `["-I","-B",script,root]`, 작업 폴더 `/`, "pytest" 문자열 없음(`NoTestExecutionTests`와 같은 취지).
- W-4 P1 `unavailableReasons`: 검사 nil, report nil(경로 없음), Python 3.8은 이유가 있다. 플러그인 없음·pytest 없음은 nil.
- W-5 P2 `unknownStatusIsFailureAndUnknownKindSkipped`.
- M-1 P1 `matchesByDefinitionLine`
- M-2 P1 `matchesDecoratedTestByStartLine`
- M-3 P1 `parametrizeCasesShareNodeInRunOrder`
- M-4 P1 `classMethodAndInheritedMethodMapToDefinition`: `TestB::test_x`가 `TestA::test_x` 노드에 붙는다.
- M-5 P1 `nameFallbackStripsParamsAndUsesProjectRoot`: location 없음 → `.name`.
- M-6 P1 `notRunMatchedByNameWithoutOrder`
- M-7 P1 `unmatchedReasons`: 6가지 이유를 각각 하나씩.
- M-8 P1 `dotSegmentsNormalizedWithoutResolvingPrivate`: `../`가 든 nodeid, `/private/tmp`가 그대로 남는다.
- M-9 P1 `repeatedNodeidKeepsSeparateCases`(occurrence 2).
- M-10 P1 `collectionErrorAttachedToFileRow`
- M-11 P1 `runOrderFollowsSummaryTestsOrder`
- P-1 P1 `bannerInEveryState`: 스캔 전·중·실패·스캔함(결과 없음·있음·테스트별 결과 없음) 모두 `bannerText`가 같다.
- P-2 P1 `noTextClaimsCallPath`: `fixedTexts`와 샘플로 만든 모델의 모든 문자열(행·칩·도움말·안내)에서 "호출 경로"가 나오면 "호출 경로가 아닙니다" 또는 "(호출 경로 아님)" 꼴이다. "경로 재생", "호출 순서" 같은 말이 없다.
- P-3 P1 `staticAndObservedStaySeparate`: 결과 없이 만든 행의 `observed`가 모두 비고, 결과를 넣어도 `title`·`lineText`·`staticTags`·`fileProblem`이 바뀌지 않는다. 정적 필드에 판정 단어가 없다.
- P-4 P1 `partialFailureAndUnreadLines`
- P-5 P1 `excludedTextCapsAtTen`
- P-6 P2 `testLikeNotCollectedNoteMentionsArgs`
- P-7 P1 `nonFinishedOutcomeShowsReasonNotObserved`(`.incomplete`, `.launchFailed`)
- P-8 P1 `resultTextNamesEnvSourceAndOrderCount`
- P-9 P2 `truncatedText`
- P-10 P2 `defaultExpandedFilesCapped`

`MapReplayTests.swift`

- R-1 P1 `stepsFollowRunOrderWithVerdictPoses`: 샘플 8건의 순서와 포즈(success ×6, failure ×1, attention ×1).
- R-2 P1 `frameTimelineBoundaries`: 0초 moving(0), 0.5초 showing(0), 1.7초 moving(1), `endingStart` ending, `totalDuration` 뒤 finished.
- R-3 P1 `longRunScalesToMaxTotalWithFloor`: 100건은 총 60초 + 끝, 300건은 0.4초 하한.
- R-4 P1 `characterStateTextKeyAndHelp`: 글씨 "재생 3/8 · 통과", key 형식, help에 환경 이름과 "(호출 경로 아님)", envID.
- R-5 P1 `keyChangesEveryFrameKind`: 연속 통과 두 건이어도 key가 다르다.
- R-6 P1 `liveRunWinsAndStopsReplay`: `resolve`에 running 포즈 → live, stop true. attention·success 포즈 → replay, stop false. replay nil → live, stop false.
- R-7 P1 `endingUsesRunPoseAndRowText`: 끝 포즈가 `CharacterPresentation.pose(for:)`, 글씨가 `resultStatusText`와 같다(터미널이면 " · 터미널").
- R-8 P1 `noPlanWithoutTestsOrFinished`
- R-9 P1 `unmatchedStepsStillPlayed`: `nodeID == nil`인 단계가 순서대로 들어 있다.
- R-10 P2 `notRunExcludedButCountedInEndHelp`

### 7.3 통합(실제 가상환경, 자동 아님)

`BIN`은 `swift build`로 만든 `pmh-run`이다. Python은 `~/.venvs/pmh-3.13/bin/python`과 `~/.venvs/pmh-3.9/bin/python`이다.

1. I-1 스캐너 단독: `~/.venvs/pmh-3.13/bin/python -I -B src/pytest_menu_helper/scan.py examples/map_demo`. JSON에 `drafts/broken_syntax.py`가 `syntax_error`(line 4)로 있고 `fake_venv`가 `virtualenv`로 제외된다. 3.9로도 같다.
2. I-2 재생과 pytest 비교: `$BIN ~/.venvs/pmh-3.13/bin/python examples/map_demo --map src/pytest_menu_helper/scan.py`. 아래 줄이 나온다.
   - `[맵 안내] 이 맵은 …실제 함수 호출 경로가 아닙니다.`
   - `[맵 스캔] 파일 4 · 정의 14 · 제외 폴더 k · 부분 실패 1`
   - `[맵 부분 실패] drafts/broken_syntax.py · 구문 오류 4행 …`
   - `[맵 노드] test_shop.py::test_apply_coupon ← #3 통과 [HALF-50] · #4 통과 [NONE-100] · #5 실패 [BROKEN-0]`
   - `[맵 재생] 1/8 test_inventory.py::test_stock_lookup · 통과 · 노드 test_inventory.py::test_stock_lookup` … `8/8 test_shop.py::test_refund · skip`
   - `[맵 재생 끝] 실패 1`
   - `[맵 없음]` 줄 없음

   그다음 `cd examples/map_demo && ~/.venvs/pmh-3.13/bin/python -m pytest -v -p no:cacheprovider`의 PASSED/FAILED/SKIPPED 순서가 `[맵 재생]` 8줄과 같은지 비교한다. 완료 기준 "결과와 일치하는 재생"의 근거다.
3. I-3 같은 것을 3.9 환경으로 한다. 3.9에서도 데코레이터 위치가 `start_line`으로 맞는지 확인한다.
4. I-4 크기 측정: `time … scan.py ~/.venvs/pmh-3.13/lib/python3.13/site-packages`. 20초 안인지와 `truncated`를 기록하고, 필요하면 2.6의 값을 고친다.
5. I-5 쓰기 없음: 스캔 전후 `git status --porcelain examples/map_demo`가 같다(pytest를 돌리기 전에 확인).

### 7.4 사용자 확인(화면)

1. U-1 팝오버에서 환경을 고르고 [프로젝트 맵] → 창이 앞에 뜨고 자동 스캔된다.
2. U-2 띠와 범례가 늘 보이고, 두 열이 회색·색으로 구분된다.
3. U-3 부분 스캔 실패와 제외 폴더가 보인다.
4. U-4 [캐릭터로 재생] → 캐릭터가 달리기 → 판정 포즈를 8번 하고 "재생 끝 · 실패 1". 맵의 강조와 여우 그림이 같은 노드를 따라간다. 순서가 터미널 `pytest -v`와 같다.
5. U-5 재생 중 ■는 바로 멈추고, [건너뛰기]는 끝 포즈로 간다.
6. U-6 재생 중 팝오버 ▶ → 재생이 멈추고 캐릭터가 달린다. 맵에 "실행이 시작되어 재생을 멈췄습니다."가 보인다.
7. U-7 실행이 끝나면 맵의 관측 열이 새 결과로 바뀐다. 다른 환경을 고르면 그 환경 결과만 보인다.
8. U-8 [다시 스캔] 뒤 스캔 시각이 바뀐다.

### 7.5 체크리스트·완료 기준과 규칙·테스트 대응

| 항목 | 규칙 | 테스트 |
|---|---|---|
| 파일·함수 정의와 수집된 테스트를 노드로 | 2.3, 2.5, 3.2, 3.3 | S-4, S-5, S-6, S-18, M-1~M-6, M-9, I-1, I-2 |
| 가상환경·빌드 제외, 구문 오류는 부분 실패로 안내 | 2.4, 2.7, 6.2 | S-1, S-2, S-3, S-8, S-11, S-17, P-4, P-5, I-1, U-3 |
| 판정과 관측된 단계 순서 표시, 캐릭터 재생 | 3.5, 4 | M-11, P-8, R-1~R-10, I-2, U-4, U-5 |
| 정적 정의 관계와 관측 실행 정보 구분 | 3.6, 6.1 | P-1, P-3, U-2 |
| 완료 기준: 샘플이 맵에 나타나고 결과와 일치하는 재생 | 8절 샘플, 3.5 순서 | S-18, R-1, I-2, I-3, U-4 |
| 완료 기준: 호출 경로라고 표시하지 않음 | 1.4, 6.2 | P-2, R-4, U-2 |
| 9단계 규칙: 맵 재생에 환경과 실행 명시, 섞지 않음 | 3.1, 4.2 | P-8, R-4, U-7 |

## 8. 데모 샘플

### 8.1 `examples/map_demo/`

- `pytest.ini`: `[pytest]` 한 줄. 이 폴더를 rootdir로 고정한다. 없으면 저장소 `pyproject.toml`의 `testpaths = ["tests"]`가 끼어든다(STEP11 7.1과 같은 이유).
- `shop.py`:

```python
"""12단계 데모의 대상 코드. 맵에는 정의로만 보이고, 테스트가 이 함수를 불렀는지는 이 단계에서 보이지 않는다."""

TAX_RATE = 0.1
COUPONS = {"HALF": 0.5, "NONE": 1.0}


def price_with_tax(price):
    return round(price * (1 + TAX_RATE))


def apply_coupon(price, code):
    return round(price * COUPONS.get(code, 1.0))


class Cart:
    def __init__(self):
        self.items = []

    def add(self, name, price):
        self.items.append((name, price))

    def total(self):
        return sum(price for _, price in self.items)
```

- `test_inventory.py`:

```python
"""파일이 둘이면 재생이 파일을 옮겨 다니는 모습이 보인다. pytest는 파일 이름순으로 이 파일을 먼저 돈다."""
import pytest


@pytest.fixture
def stock():
    return {"apple": 3}


def test_stock_lookup(stock):
    assert stock["apple"] == 3
```

- `test_shop.py`(줄 번호가 2.3 예시와 S-18에 쓰인다. 바꾸면 둘 다 고친다):

```python
"""12단계 데모: 통과·실패·skip과 parametrize, 클래스 테스트를 한 번에 보인다."""
import pytest

from shop import Cart, apply_coupon, price_with_tax


def test_price_with_tax():
    assert price_with_tax(100) == 110


@pytest.mark.parametrize("code, expected", [("HALF", 50), ("NONE", 100), ("BROKEN", 0)])
def test_apply_coupon(code, expected):
    # BROKEN은 없는 쿠폰이라 100이 나와 일부러 실패한다. 한 정의에 통과와 실패가 함께 붙는 모습을 보인다.
    assert apply_coupon(100, code) == expected


class TestCart:
    def test_add_item(self):
        cart = Cart()
        cart.add("apple", 30)
        assert cart.items == [("apple", 30)]

    def test_total(self):
        cart = Cart()
        cart.add("apple", 30)
        cart.add("pear", 20)
        assert cart.total() == 50


@pytest.mark.skip(reason="데모: 환불 기능은 아직 없어 건너뜁니다.")
def test_refund():
    assert False
```

- `drafts/broken_syntax.py`(4행이 구문 오류. 이름이 `test_`로 시작하지 않아 pytest는 모으지 않는다. 그래서 실행 결과는 깨지지 않고 스캔만 부분 실패를 보고한다):

```python
"""12단계 데모: 일부러 구문 오류를 둔 초안 파일. 스캔이 이 파일만 부분 실패로 알리는지 보인다."""


def unfinished(:
    return 1
```

- `fake_venv/pyvenv.cfg`(내용 `home = /usr/bin` 한 줄)와 `fake_venv/lib/hidden_dependency.py`(함수 하나). 가상환경 표시 파일로 폴더를 건너뛰는지 보이는 가짜 폴더다. 실제 가상환경을 저장소 안에 만들지 않기 위해서다(가상환경은 `~/.venvs`에만 둔다). pytest도 이 표시 파일 때문에 이 폴더를 모으지 않는다.
- `README.md`: 아래 기대 결과, 8.3 순서, 가짜 가상환경 폴더의 이유, "제외 폴더 수는 pytest를 한 번 돌리면 `__pycache__`(빌드·캐시)와 `.pytest_cache`(숨김)가 더해진다".

기대 결과(실행 순서, 총 8건, "실패 1"):

| 순서 | nodeid | 판정 |
|---|---|---|
| 1 | test_inventory.py::test_stock_lookup | 통과 |
| 2 | test_shop.py::test_price_with_tax | 통과 |
| 3 | test_shop.py::test_apply_coupon[HALF-50] | 통과 |
| 4 | test_shop.py::test_apply_coupon[NONE-100] | 통과 |
| 5 | test_shop.py::test_apply_coupon[BROKEN-0] | 실패 |
| 6 | test_shop.py::TestCart::test_add_item | 통과 |
| 7 | test_shop.py::TestCart::test_total | 통과 |
| 8 | test_shop.py::test_refund | skip |

스캔 기대값: 파일 4(`drafts/broken_syntax.py`, `shop.py`, `test_inventory.py`, `test_shop.py`), 정의 14(shop 6, inventory 2, test_shop 6), 부분 실패 1, 제외 폴더 1(첫 실행 전).

### 8.2 미리 할 것

1. `app/build.sh` 후 `open ~/.pmh-build/PytestMenuHelper.app`.
2. `examples/map_demo`를 프로젝트로 등록하고 `pmh-3.13` 환경을 추가한다.

### 8.3 발표 순서

1. 팝오버에서 pmh-3.13 → [프로젝트 맵]. 창이 뜨고 자동 스캔된다. 띠 "실제 함수 호출 경로가 아닙니다", 부분 스캔 실패(`drafts/broken_syntax.py` 4행), 제외 폴더(`fake_venv`, 가상환경)를 짚는다. 관측 열은 "결과가 없습니다".
2. 팝오버 ▶ → "실패 1". 맵 관측 열에 #1~#8이 붙는다. `test_apply_coupon` 한 정의에 #3·#4 통과와 #5 실패가 함께 보인다.
3. [캐릭터로 재생] → 캐릭터가 8번 달리고 멈춰 판정 포즈를 보이며 "재생 끝 · 실패 1". 맵 강조가 파일을 옮겨 다닌다. 터미널 `pytest -v` 출력과 순서가 같다.
4. `shop.py`에는 관측 표시가 없다는 점을 짚는다. 테스트가 어느 함수를 불렀는지는 이 단계에서 알 수 없고 13단계의 몫이다.
5. 다시 재생하고 도중에 팝오버 ▶ → 재생이 멈추고 캐릭터가 달린다.

## 9. 위험, 결정 기록, 정할 것

### 9.1 결정 기록(ADR)

| # | 선택지 | 고른 것과 이유 | 다시 볼 조건 |
|---|---|---|---|
| A1 스캐너 위치 | (a) 플러그인 모듈을 `-m`으로 / (b) Swift 문자열로 `-c` / (c) 패키지의 파일 하나를 빌드 때 앱 번들로 복사 | (c). 원본이 하나라 Python 쪽이 pytest로 테스트한다. 설치한 플러그인 버전과 상관없고, Release 앱에 저장소가 없어도 된다. (a)는 0.3.0 사용자에게 재설치를 요구하고 새 버전 검사 규칙이 필요하다. (b)는 250줄 Python이 Swift 안에 묻혀 테스트·소유가 어렵다. 비용: build.sh 한 줄, 3.9 문법 규율 | 스캐너가 플러그인 기능(수집 결과 등)에 기대야 할 때 |
| A2 실행 Python | (a) 고른 등록 환경 / (b) 시스템 python3 / (c) PATH의 python | (a). 프로젝트가 실제로 쓰는 문법으로 파싱하고, 이미 검사한 절대 경로다. (b)는 설치 창 위험과 문법 불일치, (c)는 앱에 셸 PATH가 없다 | 환경이 하나도 없는 프로젝트도 맵을 원할 때 |
| A3 맞추기 키 | (a) 위치(def·데코레이터 줄) 다음 이름 / (b) nodeid 이름만 / (c) 위치만 | (a). 위치는 상속·parametrize에 강하고, 이름은 미실행·위치 없는 사례를 살린다. (b)는 상속 테스트를 못 맞추고 rootdir 차이에 약하다 | S-12가 실패하면(데코레이터 줄 가정이 틀리면) start_line 규칙을 고친다 |
| A4 화면 자리 | (a) 별도 창 / (b) 팝오버 절 / (c) 캐릭터 창 | (a). 팝오버 오른쪽 단은 460pt 고정이고(PopoverRootView.swift 28행) 이미 상세·이력·비교가 있다. `.transient`라 재생을 보는 동안 닫힌다. 비용: 창 관리 코드 | 사용자가 팝오버 안을 원하면 요약 한 줄만 팝오버에 둔다 |
| A5 맵 모양 | (a) 두 열 트리 표 / (b) 2차원 그래프 | (a). 3일 안에 되고, 긴 이름이 읽히며, 선이 없어 호출 경로로 오해되지 않는다 | 13단계에서 호출 관계를 그릴 때 |
| A6 캐시 | (a) 메모리, 첫 열기 자동 1회 + 버튼 / (b) 파일 저장 / (c) 파일 감시 자동 | (a). 새 저장 형식과 깨짐 처리가 필요 없고, 낡은 맵이 남지 않는다 | 큰 프로젝트에서 스캔이 수 초를 넘으면 (b) |
| A7 재생 출처 | (a) 메모리의 `RunSummary.tests` 순서 / (b) 이벤트 JSONL의 seq / (c) history.json | (a). 순차 실행에서 순서가 같고, Swift에 이벤트 해석을 늘리지 않는다. (c)는 위치·단계가 없다 | xdist나 병렬 실행을 지원할 때 (b) |
| A8 캐릭터 동작 | (a) 기존 5포즈, 단계마다 key, 실제 실행이 이김 / (b) 새 에셋·화면 위 이동 | (a). 에셋 작업이 없고 7단계 규칙을 그대로 쓴다. "방문"은 맵 강조와 여우 표시로 보인다 | 사용자가 캐릭터가 맵 위를 걷기를 원하면 |

### 9.2 정할 것(추천 기본값)

1. 맵 자리. 추천: 별도 창. 대안: 팝오버 절.
2. 재생 속도. 추천: 테스트당 1.7초, 최대 60초, 0.4초 하한.
3. 자동 스캔. 추천: 창을 처음 열 때 1회. 대안: 버튼으로만.
4. 샘플의 가짜 가상환경 폴더(`pyvenv.cfg` 커밋). 추천: 넣는다. 대안: 단위 테스트로만 보이고 샘플에서는 뺀다.
5. 재시작 뒤 이력으로 관측 겹치기. 추천: 발표 뒤.
6. 플러그인 버전. 추천: 0.3.0 유지. 대안: 0.3.1로 올려 "scan 모듈 포함"을 표시한다(앱은 쓰지 않는다).

### 9.3 위험

| # | 위험 | 근거 | 대응 |
|---|---|---|---|
| 1 | 데코레이터 테스트의 위치 줄이 예상과 다르다 | 가정 11-1(pytest 쪽은 코드로 확인, CPython 쪽은 확인 안 함) | `line`·`start_line` 둘 다로 맞추고, 실패하면 이름 맞추기로 넘어간다. S-12·I-3으로 확인 |
| 2 | 3.9 환경으로 3.10 문법 프로젝트를 스캔하면 구문 오류로 보인다 | 코드에서 확인: 스캐너는 실행한 Python의 문법으로 파싱한다 | 스캔 줄에 Python 버전을 보인다. pytest도 같은 환경에서 같은 오류를 낸다 |
| 3 | 실행과 스캔 사이 코드가 바뀌면 어긋난다 | 설계상 | 3.4 이유 문구, 두 시각 표시, [다시 스캔] |
| 4 | 큰 저장소에서 20초를 넘거나 출력이 크다 | 가정 11-4 | 한도와 잘림 안내. I-4에서 재고 고친다 |
| 5 | build.sh가 scan.py를 못 찾으면 앱 빌드가 멈춘다 | 코드에서 확인: `set -euo pipefail`(build.sh 4행) | 의도한 동작이다. Python 패키지가 먼저 들어와야 앱을 빌드할 수 있다(10절 의존) |
| 6 | 재생이 실제 실행 상태를 가린다 | 설계상 | 4.4 `resolve`, R-6, U-6 |
| 7 | 발표 전 기존 동작 회귀 | 코드에서 확인: `CharacterPresentation`·`ResultPresentation`은 고치지 않는다. `AppDelegate` 187행만 함수로 바뀐다 | 기존 317·59개 테스트가 그대로 통과해야 한다 |
| 8 | 맵 창이 열리면 팝오버가 닫힌다 | 코드에서 확인: AppDelegate.swift 340~346행 | 의도한 동작. 맵이 팝오버를 대신한다 |
| 9 | `swift run PMHApp`(번들 없이)에서는 스캐너가 없다 | 코드에서 확인: `Bundle.main` 자원은 build.sh가 넣는다 | 6.2 "스캐너 파일이 앱에 없습니다" 문구. pmh-run은 `--map` 경로를 직접 받는다 |
| 10 | 스캔 결과에 파일·함수 이름(프로젝트 정보)이 들어간다 | 설계상 | 메모리에만 두고 파일로 쓰지 않는다. 로그는 이벤트·이력과 같은 로컬 수준이다 |

## 10. 작업 순서(두 사람 병렬, 약 1.5일)

| 순서 | 작업 | 맡는 사람·파일 | 앞선 결과가 필요한가 | 시간 |
|---|---|---|---|---|
| PY1 | 샘플 `examples/map_demo/**`(8.1) | Python. `examples/map_demo/**` | 없음 | 0.5시간 |
| PY2 | `scan.py`와 `tests/test_scan.py`(S-1~S-18) | Python. src/pytest_menu_helper/scan.py, tests/test_scan.py | S-18만 PY1 | 3.5시간 |
| SW1 | `ProjectScan.swift`, W-1~W-5 | Swift. PMHCore/ProjectScan.swift, Tests/ProjectMapTests.swift | 없음(2.3 형식만) | 1시간 |
| SW2 | `ProjectMap.swift`(맞추기·화면 값), M·P 테스트 | Swift. PMHCore/ProjectMap.swift, Tests/ProjectMapTests.swift | SW1 | 3시간 |
| SW3 | `MapReplay.swift`, R 테스트 | Swift. PMHCore/MapReplay.swift, Tests/MapReplayTests.swift | SW2(`MapMatch`) | 1.5시간 |
| SW4 | 창과 연결: MapWindow, AppDelegate, PopoverViewModel·RootView 버튼, build.sh 복사 | Swift. PMHApp/*, app/build.sh | SW3. build.sh로 앱을 실제로 빌드하려면 PY2의 scan.py | 3.5시간 |
| SW5 | `pmh-run --map` | Swift. pmh-run/main.swift | SW3 | 0.5시간 |
| INT | 통합 I-1~I-5 | Swift 개발자(pmh-run 주인) | PY1, PY2, SW5 | 1시간 |
| DOC | APP.md 12단계 절·사용자 확인 목록, CHARACTER.md 재생 행, README, IMPLEMENTATION_PLAN 12절, 이 문서 | 코디네이터 | INT 결과 | 0.5시간 |
| USER | 7.4 사용자 확인 | 사용자 | SW4, INT | |

- 동시에 해도 안전한 묶음: {PY1, PY2}와 {SW1 → SW2 → SW3 → SW4/SW5}. 두 사람이 같은 파일을 만지지 않는다.
- 두 쪽의 유일한 접점은 2.3 형식이다. 형식을 바꾸고 싶으면 혼자 바꾸지 말고 코디네이터에게 먼저 알린다. 이 문서와 W-1 픽스처를 함께 고쳐야 한다.
- Swift 단위 테스트는 실제 Python 없이 돈다(가짜 runner와 2.3의 JSON 문자열).

## 11. 확인하지 않은 가정

1. (가정) CPython 3.9~3.13은 데코레이터가 있는 함수의 `co_firstlineno`를 첫 데코레이터 줄로 둔다. 그래서 플러그인 `location.line` = `start_line`이다. pytest가 `co_firstlineno - 1`을 쓰는 것은 코드로 확인했다(로컬 pmh-3.13의 `_pytest/_code/code.py` 79~80행, `python.py` 346~350행). 확인 방법: S-12, I-3.
2. (코드에서 확인) 집계기 `tests`의 순서는 처음 보고된 순서이고, 순차 실행에서 실행 순서와 같다(aggregate.py 86·105·127행). 확인 방법: I-2를 `pytest -v`와 비교.
3. (코드에서 확인) 플러그인 location 경로와 project_root는 `resolve()`한 실제 경로다(plugin.py 132·190~196·261~269행).
4. (가정) 3000개 파일은 20초 안에 스캔된다. 확인 방법: I-4.
5. (가정) `-I` 모드의 표준 출력이 ASCII여도 `ensure_ascii=True` JSON은 깨지지 않는다. 확인 방법: S-14.
6. (가정) 맵 창(보통 레벨)과 캐릭터 패널(`.floating`)이 함께 보여도 캐릭터가 맵을 가리지 않게 사용자가 옮길 수 있다. 확인 방법: U-4.
7. (확인하지 않음) 900×640 창에서 긴 nodeid의 가운데 줄임과 두 열 폭. 사용자가 화면에서 확인한다.

