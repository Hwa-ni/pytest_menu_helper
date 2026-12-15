"""Swift 쪽이 같은 값으로 따로 들고 있는 약속(집계 어휘, 스캔 nodeid)이 Python 출력과 어긋나지 않는지 본다.

같은 fixture를 app/Tests/PMHCoreTests/ContractTests.swift가 읽는다. 값을 바꾸면 양쪽을 함께 고친다.
"""

import hashlib
import json
import os
import shutil
import subprocess
import sys

from _helpers import FIXTURES, MAP_DEMO, normalized_scan
from pytest_menu_helper import aggregate as aggregate_module
from pytest_menu_helper.aggregate import aggregate
from pytest_menu_helper.plugin import _environment
from pytest_menu_helper.scan import scan


def load(name):
    return json.loads((FIXTURES / name).read_text(encoding="utf-8"))


def _events(*reports, exit_code=0, collected=None, extra_start=None, finish=True):
    base = {"schema_version": 2, "run_id": "r", "project_root": "/p"}
    rows = [dict(base, event="session_start", **(extra_start or {}))]
    for nodeid, outcomes in reports:
        for phase, outcome, extra in outcomes:
            rows.append(dict(base, event="test_report", nodeid=nodeid, phase=phase, outcome=outcome,
                             wasxfail=extra.get("wasxfail"), **{k: v for k, v in extra.items() if k != "wasxfail"}))
    if finish:
        rows.append(dict(base, event="session_finish", exit_code=exit_code,
                         collected=len(reports) if collected is None else collected))
    return rows


def _full(call, setup="passed", teardown="passed", wasxfail=None):
    extra = {"wasxfail": wasxfail}
    return [("setup", setup, {}), ("call", call, extra), ("teardown", teardown, {})]


def test_aggregate_vocab_fixture_matches_what_aggregate_produces():
    """집계기가 만들 수 있는 status, state, verdict를 실제로 만들어 fixture와 맞춘다."""
    statuses, states, verdicts = set(), set(), set()

    def take(rows, **kwargs):
        result = aggregate(rows, **kwargs)
        statuses.update(t["status"] for t in result["tests"])
        states.add(result["state"])
        if result["verdict"] is not None:
            verdicts.add(result["verdict"])

    take(_events(("t::passed", _full("passed"))))
    take(_events(("t::failed", _full("failed")), exit_code=1))
    take(_events(("t::error", _full("passed", setup="failed")), exit_code=1))
    take(_events(("t::skipped", [("setup", "skipped", {}), ("teardown", "passed", {})]), exit_code=0))
    take(_events(("t::xfailed", _full("skipped", wasxfail="why")), exit_code=0))
    take(_events(("t::xpassed", _full("passed", wasxfail="why")), exit_code=0))
    take(_events(("t::incomplete", [("setup", "passed", {})]), exit_code=0))
    take(_events(("t::passed", _full("passed")), finish=False), process_running=True)
    take(_events(("t::passed", _full("passed")), finish=False))
    take(_events(exit_code=5))
    take(_events(("t::passed", _full("passed")), exit_code=0, collected=2))
    take(_events(("t::passed", _full("passed")), exit_code=0))
    rows = _events(exit_code=2, collected=0)
    rows.insert(1, dict(rows[0], event="collection_error", nodeid="t.py", failure={"path": None, "line": None,
                                                                                    "message": "m", "detail": "d"}))
    take(rows)
    rows = _events(("t::passed", _full("passed")), exit_code=2)
    rows.insert(-1, dict(rows[0], event="session_interrupted"))
    take(rows)

    vocab = load("aggregate_vocab.json")
    assert statuses == set(vocab["statuses"])
    assert set(vocab["statuses"]) == set(aggregate_module.CATEGORIES)
    assert states == set(vocab["states"])
    assert verdicts == set(vocab["verdicts"])


def test_default_env_id_is_sha256_prefix_hash_fixed_vector():
    """Swift ExternalMatching.defaultEnvID와 같은 고정값. 해시 방식이 바뀌면 앱의 환경 연결이 끊긴다."""
    # ExternalRunTests.swift의 예시 prefix(점검 규칙상 경로 문자열을 통째로 쓰지 않고 조립한다).
    prefix = "/".join(["", "Users", "me", ".venvs", "a"])
    assert hashlib.sha256(prefix.encode()).hexdigest()[:12] == "19162d683eb2"
    env = _environment(None)
    assert env["id"] == hashlib.sha256(os.path.realpath(sys.prefix).encode()).hexdigest()[:12]
    assert _environment("explicit")["id"] == "explicit"


def test_map_demo_scan_matches_golden(tmp_path):
    # 저장소의 map_demo에는 로컬 실행이 남긴 __pycache__·.pytest_cache(git 추적 밖)가 있을 수 있어
    # 제외 폴더 목록이 달라진다. 캐시를 뺀 복사본을 스캔한다.
    copy = tmp_path / "map_demo"
    shutil.copytree(MAP_DEMO, copy, ignore=shutil.ignore_patterns("__pycache__", ".pytest_cache"))
    assert normalized_scan(scan(copy)) == load("map_demo_scan.json")


def test_map_demo_golden_node_ids_match_pytest_collection():
    """스캔 노드 id(파일::이름)가 pytest의 nodeid에서 [매개변수]를 뗀 것과 같은지 실제 수집으로 확인한다."""
    env = dict(os.environ, PYTEST_DISABLE_PLUGIN_AUTOLOAD="1", PYTHONDONTWRITEBYTECODE="1")
    result = subprocess.run(
        [sys.executable, "-m", "pytest", "--collect-only", "-q", "-p", "no:cacheprovider",
         "--rootdir", str(MAP_DEMO)], cwd=MAP_DEMO, env=env, capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stdout + result.stderr
    collected = [line for line in result.stdout.splitlines() if "::" in line]
    assert collected == load("map_demo_nodeids.json")
    golden = load("map_demo_scan.json")
    scanned = {node["id"] for entry in golden["files"] for node in entry["nodes"]
               if entry["is_test_file"] and node["test_like"] and node["kind"] != "class"}
    assert scanned == {nodeid.split("[", 1)[0] for nodeid in collected}
