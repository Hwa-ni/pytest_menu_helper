"""플러그인을 -p로 직접 불러 pytest 프로세스를 돌리는 테스트들이 같이 쓰는 환경 구성과 실행기."""

import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def plugin_env(project, *, extra_env=None, drop_env=(), isolate_events=True):
    """플러그인이 설치되지 않은 환경에서 -p로 불러 쓰기 위한 환경변수를 만든다.

    매개변수 drop_env: 기본으로 넣는 변수 중 지울 이름들. 공통 설정 파일(config.json) 확인처럼
    PYTEST_MENU_EVENTS_DIR이 없어야 하는 테스트가 쓴다.
    """
    env = os.environ.copy()
    # 이 테스트 자체를 플러그인이 설치된 환경에서 돌리면 바깥 pytest가 아래 변수들을 넣는다.
    # 지우지 않으면 안쪽 실행이 모두 "중첩 실행"(parent_run_id)이거나 비활성·다른 환경 id로 기록된다.
    for name in ("PMH_PARENT_RUN_ID", "PYTEST_MENU_DISABLE", "PMH_ENV_ID", "PMH_RUN_ID"):
        env.pop(name, None)
    env["PYTEST_DISABLE_PLUGIN_AUTOLOAD"] = "1"
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    if isolate_events:
        # 테스트가 실제 이벤트 폴더에 쓰면 안 된다.
        env["PYTEST_MENU_EVENTS_DIR"] = str(Path(project) / ".isolated-events")
    env.update(extra_env or {})
    for name in drop_env:
        env.pop(name, None)
    env["PYTHONPATH"] = os.pathsep.join([str(ROOT / "src"), env.get("PYTHONPATH", "")])
    return env


def run_plugin_pytest(project, *args, use_project_root=True, extra_env=None, drop_env=(),
                      isolate_events=True, timeout=30):
    env = plugin_env(project, extra_env=extra_env, drop_env=drop_env, isolate_events=isolate_events)
    root_option = ["--rootdir", str(project)] if use_project_root else []
    return subprocess.run(
        [sys.executable, "-m", "pytest", *root_option, "-p", "no:cacheprovider",
         "-p", "pytest_menu_helper.plugin", *map(str, args)],
        cwd=project, env=env, text=True, capture_output=True, timeout=timeout,
    )


FIXTURES = ROOT / "tests" / "fixtures"
MAP_DEMO = ROOT / "examples" / "map_demo"


def normalized_scan(data):
    """스캔 JSON에서 컴퓨터·파이썬 버전마다 달라지는 값을 고정값으로 바꾼다.

    구문 오류의 message·column은 파이썬 버전마다 문구가 달라 줄 번호만 남긴다.
    """
    data = json.loads(json.dumps(data))
    data["root"] = "<ROOT>"
    data["python_version"] = "<PYTHON>"
    for entry in data["files"]:
        if entry["error"] is not None:
            entry["error"] = {"line": entry["error"]["line"]}
    return data
