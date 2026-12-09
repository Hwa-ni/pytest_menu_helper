"""pytest 이벤트를 JSONL로 남기는 수집기(스키마 v2).

``pytest11`` 진입점으로 자동으로 켜지고 실행마다 파일 하나를 쓴다. ``--menu-events PATH``는 그 파일에 덧붙이고,
``PYTEST_MENU_DISABLE=1``이면 끈다.

이벤트 폴더는 환경변수 ``PYTEST_MENU_EVENTS_DIR``, config.json의 ``events_dir``, 기본 폴더 순으로 정한다.
이미 열린 다른 터미널은 앱이 정한 환경변수를 받지 못해, 앱과 플러그인이 같은 설정 파일을 읽어 같은 폴더를 고른다.
다른 터미널 실행을 알아보는 필드는 docs/EVENTS.md "다른 터미널의 실행" 절에 있다.
"""

from __future__ import annotations

import hashlib
import json
import os
import platform
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import pytest


SCHEMA_VERSION = 2
# 중첩 pytest 표시용 환경변수. 바깥 실행이 자기 실행 ID를 넣고, 안쪽 pytest가 parent_run_id로 기록한다.
PARENT_RUN_VARIABLE = "PMH_PARENT_RUN_ID"


def data_home() -> Path:
    """테스트가 HOME을 바꿔 설정 파일 읽기를 확인할 수 있게 모듈 상수로 고정하지 않는다."""
    return Path.home() / "Library" / "Application Support" / "pytest-menu-helper"


def _configured_events_dir() -> Path | None:
    """config.json의 events_dir를 읽는다. 쓸 수 없는 값이면 None(기본 폴더)이고 예외를 던지지 않는다.

    설정 파일 하나 때문에 pytest가 멈추면 안 된다. 앱(AppPaths.resolve)도 같은 규칙으로 읽어야 같은 폴더를 본다.
    규칙을 바꾸면 양쪽과 docs/EVENTS.md를 함께 고친다.
    """
    try:
        with open(data_home() / "config.json", encoding="utf-8") as handle:
            config = json.load(handle)
    except (OSError, ValueError):
        return None
    value = config.get("events_dir") if isinstance(config, dict) else None
    if not isinstance(value, str) or not value.strip():
        return None
    text = value.strip()
    # "~"와 "~/..."만 푼다. os.path.expanduser는 "~user"도 풀지만 앱(Swift)은 풀지 않아
    # 두 쪽이 다른 폴더를 고르게 되므로 일부러 쓰지 않는다.
    if text == "~":
        text = str(Path.home())
    elif text.startswith("~/"):
        text = str(Path.home()) + text[1:]
    path = Path(text)
    # 상대 경로는 pytest를 실행한 폴더마다 뜻이 달라져 앱과 어긋나므로 받지 않는다.
    return path if path.is_absolute() else None


def events_dir() -> Path:
    """환경변수, 공통 설정 파일, 기본 폴더 순."""
    override = os.environ.get("PYTEST_MENU_EVENTS_DIR")
    if override:
        return Path(override)
    return _configured_events_dir() or data_home() / "events"


def _take_app_variable(name: str) -> str | None:
    """앱이 이번 실행에만 넘긴 환경변수를 읽고 os.environ에서 지운다.

    지우지 않으면 테스트가 subprocess로 띄운 자식 pytest가 같은 실행 ID로 같은 파일에 섞여 써서 집계가 틀어진다.
    수집기를 만들 때 한 번만 부른다. 지운 뒤에는 다시 읽어도 None이다.
    """
    return os.environ.pop(name, None)


def _requested_run_id(value: str | None) -> str | None:
    """정규형 UUID(소문자)만 받는다. 값이 그대로 파일 이름이 되므로 경로 조작(../)이나 다른 표기는 무시한다."""
    if not value:
        return None
    try:
        parsed = uuid.UUID(value)
    except ValueError:
        return None
    return str(parsed) if str(parsed) == value.lower() else None


def _plugin_version() -> str | None:
    try:
        from importlib.metadata import version
        return version("pytest-menu-helper")
    except Exception:
        return None


def _environment(env_id: str | None) -> dict[str, Any]:
    # 이름과 버전만으로는 환경을 가릴 수 없고 prefix 경로로 가린다.
    prefix = os.path.realpath(sys.prefix)
    return {
        "id": env_id or hashlib.sha256(prefix.encode()).hexdigest()[:12],
        # 앱이 터미널 실행을 등록한 환경에 연결할 때 쓴다.
        # python_path는 실제 경로라 가상환경이 기반 Python으로 풀려 환경 구분에 쓸 수 없다.
        "prefix": prefix,
        "python_path": os.path.realpath(sys.executable),
        "python_version": platform.python_version(),
        "pytest_version": pytest.__version__,
        "plugin_version": _plugin_version(),
    }


def pytest_addoption(parser: pytest.Parser) -> None:
    parser.getgroup("menu helper").addoption(
        "--menu-events", metavar="PATH", default=None,
        help="append pytest events as JSON lines to PATH",
    )


def pytest_configure(config: pytest.Config) -> None:
    if os.environ.get("PYTEST_MENU_DISABLE") == "1":
        return
    # xdist 워커는 컨트롤러에 보고하므로 컨트롤러만 기록한다.
    if hasattr(config, "workerinput") or getattr(config.option, "help", False):
        return
    config.pluginmanager.register(_Collector(config, config.getoption("--menu-events")), "menu-helper-collector")


class _Collector:
    def __init__(self, config: pytest.Config, path: str | None) -> None:
        self.config = config
        self.root = Path(config.rootpath).resolve()
        # 자식 pytest가 물려받지 않게 앱 변수는 여기서 한 번에 꺼내 지운다.
        self.env_id = _take_app_variable("PMH_ENV_ID")
        self.run_id = _requested_run_id(_take_app_variable("PMH_RUN_ID")) or str(uuid.uuid4())
        # 바깥 pytest가 남긴 실행 ID가 있으면 이 실행은 중첩 pytest다. 앱은 이런 실행을 터미널 실행으로 보이지 않는다.
        self.previous_parent = os.environ.get(PARENT_RUN_VARIABLE)
        self.parent_run_id = _requested_run_id(self.previous_parent)
        # pytest_unconfigure에서 원래 값으로 되돌린다. 같은 프로세스에서 pytest.main을 여러 번 부르면
        # 다음 실행이 중첩으로 오인된다.
        os.environ[PARENT_RUN_VARIABLE] = self.run_id
        self.occurrences: dict[str, int] = {}
        self.seq = 0
        self.stream = None
        try:
            if path is None:
                folder = events_dir()
                folder.mkdir(mode=0o700, parents=True, exist_ok=True)
                path = str(folder / f"{self.run_id}.jsonl")
            self.stream = open(path, "a", encoding="utf-8", buffering=1)
        except (OSError, ValueError) as exc:
            self._warn(exc)

    def _warn(self, exc: Exception) -> None:
        # Python 경고가 오류로 바뀔 수 있는데, 그래도 pytest 판정을 바꾸면 안 된다.
        message = f"pytest-menu-helper: event collection disabled: {exc}"
        try:
            reporter = self.config.pluginmanager.get_plugin("terminalreporter")
            if reporter is not None:
                reporter.write_line(message, red=True)
            else:
                print(message, file=sys.stderr)
        except Exception:
            pass

    def _write(self, event: str, **fields: Any) -> None:
        if self.stream is None:
            return
        self.seq += 1
        payload = {
            "schema_version": SCHEMA_VERSION,
            "seq": self.seq,
            "event": event,
            "run_id": self.run_id,
            "project_root": str(self.root),
            "timestamp": datetime.now(timezone.utc).isoformat(),
            **fields,
        }
        try:
            self.stream.write(json.dumps(payload, ensure_ascii=True) + "\n")
            self.stream.flush()
        except Exception as exc:
            try:
                self.stream.close()
            except Exception:
                pass
            self.stream = None
            self._warn(exc)

    def _absolute(self, path: str | os.PathLike[str] | None) -> str | None:
        if path is None:
            return None
        candidate = Path(path)
        if not candidate.is_absolute():
            candidate = self.root / candidate
        return str(candidate.resolve())

    def _failure(self, report: Any) -> dict[str, Any] | None:
        if not report.failed:
            return None
        representation = report.longrepr
        crash = getattr(representation, "reprcrash", None)
        return {
            "path": self._absolute(getattr(crash, "path", None)),
            "line": getattr(crash, "lineno", None),
            "message": str(getattr(crash, "message", None) or representation),
            "detail": str(representation),
        }

    @staticmethod
    def _skip_reason(report: Any) -> str | None:
        """skip 이유를 꺼낸다. 예상과 다른 모양이면 예외 없이 None이다(이유 때문에 이벤트 기록이 끊기면 안 된다).

        실행 중 pytest.skip()은 "Skipped: 이유"로 오고 마커 skip은 이유만 온다. 같은 이유가 다르게 보이지 않게 접두어를 뗀다.
        xfail 이유는 wasxfail에서 얻는다. 실행 중 pytest.xfail()은 skipped로 오지만 longrepr가 튜플이 아니라 None이 된다.
        """
        if report.outcome != "skipped":
            return None
        representation = report.longrepr
        # 튜플이 아니거나 원소가 3개가 아니면 알 수 없는 형식이므로 이유를 짐작하지 않는다.
        if not isinstance(representation, tuple) or len(representation) != 3:
            return None
        message = representation[2]
        if not isinstance(message, str):
            return None
        if message.startswith("Skipped: "):
            message = message[len("Skipped: "):]
        return message or None

    def pytest_sessionstart(self, session: pytest.Session) -> None:
        self._write(
            "session_start", env=_environment(self.env_id),
            args=[str(arg) for arg in self.config.invocation_params.args],
            # 다른 터미널의 실행을 알아보는 필드.
            # 종료 이벤트 없이 끝난 실행을 "미완료"로 확정하려면 프로세스 생존을 확인해야 한다.
            pid=os.getpid(),
            # rootdir는 상위 폴더의 설정 파일 때문에 프로젝트보다 위가 될 수 있어 프로젝트 매칭은 이 값을 먼저 본다.
            invocation_dir=os.path.realpath(str(self.config.invocation_params.dir)),
            parent_run_id=self.parent_run_id,
        )

    def pytest_collection_finish(self, session: pytest.Session) -> None:
        self._write("session_collected", nodeids=[item.nodeid for item in session.items])

    def pytest_runtest_logstart(self, nodeid: str, location: Any) -> None:
        self.occurrences[nodeid] = self.occurrences.get(nodeid, 0) + 1

    @pytest.hookimpl(hookwrapper=True)
    def pytest_runtest_makereport(self, item: pytest.Item, call: Any) -> Any:
        result = yield
        report = result.get_result()
        # pytest의 strict XPASS는 failed report와 전용 longrepr로 전달된다.
        report.menu_strict_xpass = (
            report.when == "call" and report.failed
            and isinstance(report.longrepr, str)
            and report.longrepr.startswith("[XPASS(strict)] ")
            and item.get_closest_marker("xfail") is not None
        )

    def pytest_runtest_logreport(self, report: pytest.TestReport) -> None:
        path, line, _ = report.location
        self._write(
            "test_report", nodeid=report.nodeid, occurrence=self.occurrences.get(report.nodeid, 1), phase=report.when,
            outcome=report.outcome, wasxfail=getattr(report, "wasxfail", None),
            strict_xpass=getattr(report, "menu_strict_xpass", False),
            # skip_reason: 선택 필드(스키마·플러그인 버전은 그대로). skip이 아니면 null.
            skip_reason=self._skip_reason(report),
            duration=report.duration,
            location={"path": self._absolute(path), "line": line + 1 if line is not None else None},
            failure=self._failure(report),
        )

    def pytest_collectreport(self, report: pytest.CollectReport) -> None:
        if report.failed:
            self._write("collection_error", nodeid=report.nodeid, failure=self._failure(report))

    def pytest_keyboard_interrupt(self, excinfo: Any) -> None:
        self._write("session_interrupted", reason="keyboard_interrupt")

    def pytest_sessionfinish(self, session: pytest.Session, exitstatus: int) -> None:
        self._write("session_finish", exit_code=int(exitstatus), collected=session.testscollected)

    def pytest_unconfigure(self, config: pytest.Config) -> None:
        # 중첩 표시 변수를 이 실행 전 값으로 되돌린다(없었으면 지운다).
        if self.previous_parent is None:
            os.environ.pop(PARENT_RUN_VARIABLE, None)
        else:
            os.environ[PARENT_RUN_VARIABLE] = self.previous_parent
        if self.stream is not None:
            try:
                self.stream.close()
            except Exception as exc:
                self._warn(exc)
            self.stream = None
