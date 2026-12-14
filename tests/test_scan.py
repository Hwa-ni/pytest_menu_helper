"""스캐너(scan.py)가 정의를 읽고, 제외하고, 부분 실패를 다루는지 확인한다."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

import pytest

from pytest_menu_helper import scan as scan_module
from pytest_menu_helper.scan import scan


ROOT = Path(__file__).resolve().parents[1]
SCAN_PY = ROOT / "src" / "pytest_menu_helper" / "scan.py"
MAP_DEMO = ROOT / "examples" / "map_demo"


def write(root, relative, text="", binary=None):
    path = Path(root) / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    if binary is not None:
        path.write_bytes(binary)
    else:
        path.write_text(text, encoding="utf-8")
    return path


def file_entry(result, path):
    return next(entry for entry in result["files"] if entry["path"] == path)


def node_entry(result, node_id):
    for entry in result["files"]:
        for node in entry["nodes"]:
            if node["id"] == node_id:
                return node
    raise AssertionError("node not found: %s" % node_id)


def excluded_map(result):
    return {item["path"]: item["reason"] for item in result["excluded_dirs"]}


def scanned_paths(result):
    return [entry["path"] for entry in result["files"]]


def run_scanner(script, root, *, cwd=None, isolated=True, extra_args=(), env=None, timeout=60):
    command = [sys.executable]
    if isolated:
        command += ["-I", "-B"]
    command += [*extra_args, str(script), str(root)]
    return subprocess.run(command, cwd=cwd, env=env, capture_output=True, timeout=timeout)


def run_pytest(project, *args, extra_env=None):
    """플러그인을 -p로 직접 불러 실제 pytest 프로세스를 실행한다(test_event_integration.py의 방식)."""
    env = os.environ.copy()
    env.pop("PMH_PARENT_RUN_ID", None)
    env["PYTEST_DISABLE_PLUGIN_AUTOLOAD"] = "1"
    env.pop("PYTEST_MENU_DISABLE", None)
    env.pop("PMH_ENV_ID", None)
    env["PYTEST_MENU_EVENTS_DIR"] = str(Path(project) / ".isolated-events")
    env.update(extra_env or {})
    env["PYTHONPATH"] = os.pathsep.join([str(ROOT / "src"), env.get("PYTHONPATH", "")])
    return subprocess.run(
        [sys.executable, "-m", "pytest", "--rootdir", str(project), "-p", "no:cacheprovider",
         "-p", "pytest_menu_helper.plugin", *map(str, args)],
        cwd=project, env=env, text=True, capture_output=True, timeout=60,
    )


def test_excludes_known_dirs_with_reasons(tmp_path):
    for name in [".git", ".tox", "__pycache__", "node_modules", "build", "dist", "venv",
                 "site-packages", "pkg.egg-info", ".venv"]:
        write(tmp_path, "%s/inner.py" % name, "def hidden(): pass\n")
    write(tmp_path, "keep/inner.py", "def shown(): pass\n")

    result = scan(tmp_path)

    assert scanned_paths(result) == ["keep/inner.py"]
    reasons = excluded_map(result)
    assert reasons == {
        ".git": "hidden", ".tox": "hidden", ".venv": "hidden",
        "__pycache__": "name", "node_modules": "name", "build": "name", "dist": "name",
        "venv": "name", "site-packages": "name", "pkg.egg-info": "name",
    }
    assert result["excluded_dir_count"] == len(reasons)

    # 표시 파일이 있으면 .venv도 숨김이 아니라 가상환경이다.
    write(tmp_path, ".venv/pyvenv.cfg", "home = /usr/bin\n")
    assert excluded_map(scan(tmp_path))[".venv"] == "virtualenv"


def test_custom_named_venv_detected_by_marker(tmp_path):
    write(tmp_path, "myenv/pyvenv.cfg", "home = /usr/bin\n")
    write(tmp_path, "myenv/lib/dep.py", "def dep(): pass\n")
    write(tmp_path, "conda_like/conda-meta/history", "")
    write(tmp_path, "conda_like/lib/dep.py", "def dep(): pass\n")
    write(tmp_path, "plain/dep.py", "def dep(): pass\n")

    result = scan(tmp_path)

    assert scanned_paths(result) == ["plain/dep.py"]
    assert excluded_map(result) == {"myenv": "virtualenv", "conda_like": "virtualenv"}


def test_syntax_error_is_partial_failure(tmp_path):
    write(tmp_path, "good.py", "def fine():\n    return 1\n")
    write(tmp_path, "bad.py", "x = 1\n\ndef broken(:\n    pass\n")

    completed = run_scanner(SCAN_PY, tmp_path)
    assert completed.returncode == 0, completed.stderr
    result = json.loads(completed.stdout)

    bad = file_entry(result, "bad.py")
    assert bad["status"] == "syntax_error"
    assert bad["error"]["line"] == 3
    assert bad["error"]["message"]
    assert bad["nodes"] == []
    assert bad["lines"] == 4
    good = file_entry(result, "good.py")
    assert good["status"] == "ok" and good["error"] is None
    assert [node["id"] for node in good["nodes"]] == ["good.py::fine"]


def test_nodes_kinds_lines_and_parents(tmp_path):
    source = (
        "import pytest\n"                         # 1
        "\n"                                      # 2
        "def plain():\n"                          # 3
        "    pass\n"                              # 4
        "\n"                                      # 5
        "async def waiting():\n"                  # 6
        "    pass\n"                              # 7
        "\n"                                      # 8
        "@pytest.fixture\n"                       # 9
        "@pytest.mark.parametrize('a', [1])\n"    # 10
        "def decorated(a):\n"                     # 11
        "    pass\n"                              # 12
        "\n"                                      # 13
        "class Outer:\n"                          # 14
        "    def method(self):\n"                 # 15
        "        pass\n"                          # 16
        "\n"                                      # 17
        "    class Inner:\n"                      # 18
        "        def deep(self):\n"               # 19
        "            pass\n"                      # 20
    )
    write(tmp_path, "mod.py", source)

    result = scan(tmp_path)
    nodes = file_entry(result, "mod.py")["nodes"]

    assert [node["id"] for node in nodes] == [
        "mod.py::plain", "mod.py::waiting", "mod.py::decorated", "mod.py::Outer",
        "mod.py::Outer::method", "mod.py::Outer::Inner", "mod.py::Outer::Inner::deep",
    ]
    plain = node_entry(result, "mod.py::plain")
    assert (plain["kind"], plain["parent"], plain["line"], plain["start_line"], plain["end_line"]) == (
        "function", None, 3, 3, 4)
    assert plain["is_async"] is False and plain["decorators"] == []
    assert node_entry(result, "mod.py::waiting")["is_async"] is True
    decorated = node_entry(result, "mod.py::decorated")
    assert (decorated["line"], decorated["start_line"], decorated["end_line"]) == (11, 9, 12)
    assert decorated["decorators"] == ["pytest.fixture", "pytest.mark.parametrize"]
    outer = node_entry(result, "mod.py::Outer")
    assert (outer["kind"], outer["parent"], outer["line"], outer["end_line"]) == ("class", None, 14, 20)
    method = node_entry(result, "mod.py::Outer::method")
    assert (method["kind"], method["parent"], method["line"]) == ("method", "mod.py::Outer", 15)
    inner = node_entry(result, "mod.py::Outer::Inner")
    assert (inner["kind"], inner["parent"], inner["line"]) == ("class", "mod.py::Outer", 18)
    deep = node_entry(result, "mod.py::Outer::Inner::deep")
    assert (deep["kind"], deep["parent"]) == ("method", "mod.py::Outer::Inner")
    # 파일 단위 필드
    entry = file_entry(result, "mod.py")
    assert entry["lines"] == 20 and entry["bytes"] == len(source.encode())


def test_skips_nested_functions_but_walks_compound_statements(tmp_path):
    write(tmp_path, "mod.py", (
        "def outer():\n"
        "    def inner():\n"
        "        pass\n"
        "    class Local:\n"
        "        def m(self): pass\n"
        "\n"
        "if True:\n"
        "    def in_if(): pass\n"
        "else:\n"
        "    def in_else(): pass\n"
        "\n"
        "try:\n"
        "    def in_try(): pass\n"
        "except ImportError:\n"
        "    def in_except(): pass\n"
        "finally:\n"
        "    def in_finally(): pass\n"
        "\n"
        "with open(__file__):\n"
        "    def in_with(): pass\n"
        "\n"
        "for _ in []:\n"
        "    def in_for(): pass\n"
        "\n"
        "class K:\n"
        "    if True:\n"
        "        def in_class_if(self): pass\n"
    ))

    ids = [node["id"] for node in file_entry(scan(tmp_path), "mod.py")["nodes"]]

    assert ids == [
        "mod.py::outer", "mod.py::in_if", "mod.py::in_else", "mod.py::in_try",
        "mod.py::in_except", "mod.py::in_finally", "mod.py::in_with", "mod.py::in_for",
        "mod.py::K", "mod.py::K::in_class_if",
    ]


@pytest.mark.skipif(sys.version_info < (3, 10), reason="match 문은 3.10부터")
def test_walks_match_statement_when_supported(tmp_path):
    write(tmp_path, "mod.py", (
        "match 1:\n"
        "    case 1:\n"
        "        def in_case(): pass\n"
    ))
    ids = [node["id"] for node in file_entry(scan(tmp_path), "mod.py")["nodes"]]
    assert ids == ["mod.py::in_case"]


def test_test_like_follows_default_pytest_rules(tmp_path):
    body = (
        "def test_func(): pass\n"
        "async def test_async(): pass\n"
        "def helper(): pass\n"
        "class TestOk:\n"
        "    def test_one(self): pass\n"
        "    def helper(self): pass\n"
        "    class TestInner:\n"
        "        def test_deep(self): pass\n"
        "    class Plain:\n"
        "        def test_in_plain(self): pass\n"
        "class TestWithInit:\n"
        "    def __init__(self): pass\n"
        "    def test_skipped(self): pass\n"
        "class Helper:\n"
        "    def test_in_helper(self): pass\n"
        "    class TestNested:\n"
        "        def test_nested(self): pass\n"
    )
    write(tmp_path, "test_a.py", body)
    write(tmp_path, "b_test.py", body)
    write(tmp_path, "conftest.py", body)
    write(tmp_path, "helpers.py", body)

    result = scan(tmp_path)

    def like(path):
        return {node["id"].split("::", 1)[1]: node["test_like"] for node in file_entry(result, path)["nodes"]}

    expected = {
        "test_func": True, "test_async": True, "helper": False,
        "TestOk": True, "TestOk::test_one": True, "TestOk::helper": False,
        "TestOk::TestInner": True, "TestOk::TestInner::test_deep": True,
        "TestOk::Plain": False, "TestOk::Plain::test_in_plain": False,
        "TestWithInit": False, "TestWithInit::__init__": False, "TestWithInit::test_skipped": False,
        "Helper": False, "Helper::test_in_helper": False,
        "Helper::TestNested": False, "Helper::TestNested::test_nested": False,
    }
    for path in ["test_a.py", "b_test.py"]:
        assert file_entry(result, path)["is_test_file"] is True
        assert like(path) == expected
    for path in ["conftest.py", "helpers.py"]:
        assert file_entry(result, path)["is_test_file"] is False
        assert not any(like(path).values())


def test_duplicate_ids_get_line_suffix(tmp_path):
    write(tmp_path, "mod.py", (
        "def f(): pass\n"           # 1
        "if True:\n"                # 2
        "    def f(): pass\n"       # 3
        "class C:\n"                # 4
        "    def m(self): pass\n"   # 5
        "class C:\n"                # 6
        "    def m(self): pass\n"   # 7
    ))

    nodes = file_entry(scan(tmp_path), "mod.py")["nodes"]

    ids = [node["id"] for node in nodes]
    assert ids == ["mod.py::f", "mod.py::f@3", "mod.py::C", "mod.py::C::m", "mod.py::C@6", "mod.py::C@6::m"]
    assert len(set(ids)) == len(ids)
    second_class = next(node for node in nodes if node["id"] == "mod.py::C@6")
    assert next(node for node in nodes if node["id"] == "mod.py::C@6::m")["parent"] == second_class["id"]


def test_too_large_file_not_read(tmp_path):
    write(tmp_path, "big.py", "def big_function_name(): pass\n")
    write(tmp_path, "tiny.py", "x=1\n")

    result = scan(tmp_path, max_file_bytes=10)

    big = file_entry(result, "big.py")
    assert big["status"] == "too_large"
    assert big["nodes"] == [] and big["lines"] is None
    assert big["bytes"] == len("def big_function_name(): pass\n")
    assert big["error"]["message"]
    assert file_entry(result, "tiny.py")["status"] == "ok"
    assert result["limits"]["max_file_bytes"] == 10


def test_max_files_truncates_deterministically(tmp_path):
    for name in ["e.py", "a.py", "d.py", "b.py", "c.py"]:
        write(tmp_path, name, "def f(): pass\n")
    write(tmp_path, "sub/z.py", "def f(): pass\n")

    first = scan(tmp_path, max_files=3)
    second = scan(tmp_path, max_files=3)

    assert first == second
    assert scanned_paths(first) == ["a.py", "b.py", "c.py"]
    assert first["truncated"] == "max_files"
    assert scan(tmp_path, max_files=6)["truncated"] is None
    assert scanned_paths(scan(tmp_path)) == ["a.py", "b.py", "c.py", "d.py", "e.py", "sub/z.py"]


def test_max_nodes_truncates(tmp_path):
    for name in ["a.py", "b.py", "c.py"]:
        write(tmp_path, name, "def one(): pass\ndef two(): pass\n")

    result = scan(tmp_path, max_nodes=3)

    # 한도에 닿은 파일(b.py)까지 넣고 멈춘다.
    assert scanned_paths(result) == ["a.py", "b.py"]
    assert result["truncated"] == "max_nodes"
    # 남은 파일이 없으면 한도에 닿아도 잘린 것이 아니다.
    assert scan(tmp_path, max_nodes=6)["truncated"] is None


def test_excluded_dir_list_is_capped_but_count_is_total(tmp_path):
    for index in range(scan_module.MAX_EXCLUDED_LISTED + 5):
        (tmp_path / (".hidden%03d" % index)).mkdir()

    result = scan(tmp_path)

    assert result["excluded_dir_count"] == scan_module.MAX_EXCLUDED_LISTED + 5
    assert len(result["excluded_dirs"]) == scan_module.MAX_EXCLUDED_LISTED


@pytest.mark.skipif(not hasattr(os, "symlink"), reason="symlink 필요")
def test_symlinks_not_followed(tmp_path):
    project = tmp_path / "project"
    outside = tmp_path / "outside"
    write(outside, "secret.py", "def secret(): pass\n")
    write(project, "real.py", "def real(): pass\n")
    os.symlink(outside, project / "linked_dir")
    os.symlink(outside / "secret.py", project / "linked_file.py")
    # 순환 링크로 무한 순회하지 않는다.
    os.symlink(project, project / "loop")

    result = scan(project)

    assert excluded_map(result) == {"linked_dir": "symlink", "loop": "symlink"}
    linked = file_entry(result, "linked_file.py")
    assert linked["status"] == "symlink" and linked["nodes"] == []
    assert linked["lines"] is None
    assert file_entry(result, "real.py")["status"] == "ok"
    assert "secret.py" not in " ".join(scanned_paths(result))


def test_locations_from_plugin_match_scanned_lines(tmp_path):
    project = tmp_path / "proj"
    write(project, "pytest.ini", "[pytest]\n")
    write(project, "test_locations.py", (
        "import pytest\n"                                                    # 1
        "\n"                                                                 # 2
        "def test_plain():\n"                                                # 3
        "    assert True\n"                                                  # 4
        "\n"                                                                 # 5
        "@pytest.mark.parametrize('n', [1, 2])\n"                            # 6
        "def test_param(n):\n"                                               # 7
        "    assert n\n"                                                     # 8
        "\n"                                                                 # 9
        "@pytest.mark.skipif(False, reason='x')\n"                           # 10
        "@pytest.mark.parametrize('m', [1])\n"                               # 11
        "def test_two_decorators(m):\n"                                      # 12
        "    assert m\n"                                                     # 13
        "\n"                                                                 # 14
        "class TestBox:\n"                                                   # 15
        "    def test_method(self):\n"                                       # 16
        "        assert True\n"                                              # 17
        "\n"                                                                 # 18
        "    @pytest.mark.parametrize('k', [1])\n"                           # 19
        "    def test_decorated_method(self, k):\n"                          # 20
        "        assert k\n"                                                 # 21
        "\n"                                                                 # 22
        "class TestChild(TestBox):\n"                                        # 23
        "    pass\n"                                                         # 24
    ))
    destination = project / "events.jsonl"

    completed = run_pytest(project, "--menu-events", destination, "test_locations.py")
    assert completed.returncode == 0, completed.stdout + completed.stderr
    events = [json.loads(line) for line in destination.read_text(encoding="utf-8").splitlines()]
    reports = [event for event in events if event["event"] == "test_report"]
    # 보통 4개 + parametrize 2 + 2 데코레이터 1 + 메서드 2 + 상속 2
    assert len({event["nodeid"] for event in reports}) >= 8

    result = scan(project)
    root = result["root"]
    checked = set()
    for event in reports:
        location = event["location"]
        assert os.path.dirname(location["path"]) == root
        relative = os.path.relpath(location["path"], root)
        candidates = [
            node for node in file_entry(result, relative)["nodes"]
            if location["line"] in (node["line"], node["start_line"])
        ]
        assert candidates, "no scanned node for %s %r" % (event["nodeid"], location)
        checked.add(event["nodeid"])
    # 데코레이터가 있는 정의는 pytest 위치가 첫 데코레이터 줄이다(가정 11-1).
    for event in reports:
        if event["nodeid"].startswith("test_locations.py::test_two_decorators"):
            assert event["location"]["line"] == node_entry(result, "test_locations.py::test_two_decorators")["start_line"] == 10
        if event["nodeid"].startswith("test_locations.py::test_param"):
            assert event["location"]["line"] == 6
    assert len(checked) >= 8


def test_never_imports_or_writes(tmp_path):
    marker = tmp_path / "IMPORTED"
    project = tmp_path / "project"
    write(project, "side_effect.py", "open(%r, 'w').write('x')\n\ndef f(): pass\n" % str(marker))
    write(project, "exits.py", "raise SystemExit(7)\n\ndef g(): pass\n")
    before = sorted(str(path.relative_to(project)) for path in project.rglob("*"))

    result = scan(project)
    completed = run_scanner(SCAN_PY, project, cwd="/")

    assert completed.returncode == 0
    assert not marker.exists()
    assert not list(project.rglob("__pycache__"))
    assert sorted(str(path.relative_to(project)) for path in project.rglob("*")) == before
    assert [node["id"] for node in file_entry(result, "side_effect.py")["nodes"]] == ["side_effect.py::f"]
    assert [node["id"] for node in file_entry(result, "exits.py")["nodes"]] == ["exits.py::g"]


def test_runs_standalone_copy_isolated(tmp_path):
    bundle = tmp_path / "bundle"
    bundle.mkdir()
    copy = bundle / "pmh_scan.py"
    shutil.copyfile(SCAN_PY, copy)
    project = tmp_path / "한글 프로젝트"
    write(project, "한글_test.py", "def test_이름(): pass\n")
    write(project, "plain.py", "def f(): pass\n")
    env = {"PATH": os.environ.get("PATH", ""), "LC_ALL": "C", "PYTHONIOENCODING": "ascii",
           "PYTHONPATH": str(ROOT / "src")}

    completed = run_scanner(copy, project, cwd="/", env=env)

    assert completed.returncode == 0, completed.stderr
    assert completed.stderr == b""
    assert completed.stdout.isascii()
    result = json.loads(completed.stdout.decode("ascii"))
    assert result["version"] == 1
    assert result["root"] == os.path.realpath(project)
    assert scanned_paths(result) == ["plain.py", "한글_test.py"]
    assert file_entry(result, "한글_test.py")["nodes"][0]["name"] == "test_이름"
    assert file_entry(result, "한글_test.py")["is_test_file"] is True
    # 패키지 안에서도 같은 결과가 나온다.
    module_run = subprocess.run(
        [sys.executable, "-B", "-m", "pytest_menu_helper.scan", str(project)],
        cwd="/", env={**env, "PYTHONPATH": str(ROOT / "src")}, capture_output=True, timeout=60,
    )
    assert module_run.returncode == 0, module_run.stderr
    assert json.loads(module_run.stdout) == result


def test_cli_errors(tmp_path):
    missing = tmp_path / "nope"
    completed = run_scanner(SCAN_PY, missing)
    assert completed.returncode == 2
    assert completed.stdout == b""
    assert completed.stderr.decode().strip().splitlines()[-1]
    assert "not a directory" in completed.stderr.decode()

    file_path = write(tmp_path, "a_file.py", "x = 1\n")
    assert run_scanner(SCAN_PY, file_path).returncode == 2

    no_args = subprocess.run([sys.executable, "-I", "-B", str(SCAN_PY)], capture_output=True, timeout=30)
    assert no_args.returncode == 2 and no_args.stderr


def test_main_returns_codes_in_process(tmp_path, capsys):
    write(tmp_path, "a.py", "def f(): pass\n")
    assert scan_module.main([str(tmp_path)]) == 0
    out = capsys.readouterr()
    assert json.loads(out.out)["files"][0]["path"] == "a.py"
    assert out.err == ""
    assert scan_module.main([str(tmp_path / "missing")]) == 2
    assert "pmh_scan" in capsys.readouterr().err


def test_syntax_warnings_silenced(tmp_path):
    write(tmp_path, "escapes.py", 'import re\nPATTERN = "\\d+"\nre.compile(PATTERN)\n\ndef f():\n    return "\\w"\n')

    completed = run_scanner(SCAN_PY, tmp_path, extra_args=["-W", "always"])

    assert completed.returncode == 0
    assert completed.stderr == b""
    result = json.loads(completed.stdout)
    assert file_entry(result, "escapes.py")["status"] == "ok"
    # 경고를 오류로 바꾸는 환경에서도 스캔은 이어진다.
    strict = run_scanner(SCAN_PY, tmp_path, extra_args=["-W", "error"])
    assert strict.returncode == 0 and strict.stderr == b""
    assert file_entry(json.loads(strict.stdout), "escapes.py")["status"] == "ok"


def test_null_bytes_and_bad_encoding_are_failures(tmp_path):
    write(tmp_path, "nulls.py", binary=b"x = 1\x00\ndef f(): pass\n")
    write(tmp_path, "bad_encoding.py", binary=b"# coding: utf-8\nname = '\xff\xfe'\n")
    write(tmp_path, "fine.py", "def ok(): pass\n")

    completed = run_scanner(SCAN_PY, tmp_path)
    assert completed.returncode == 0, completed.stderr
    result = json.loads(completed.stdout)

    for name in ["nulls.py", "bad_encoding.py"]:
        entry = file_entry(result, name)
        assert entry["status"] in {"syntax_error", "parse_failed"}
        assert entry["error"]["message"] and entry["nodes"] == []
    assert file_entry(result, "fine.py")["status"] == "ok"


def test_deeply_nested_source_is_failure_not_crash(tmp_path):
    write(tmp_path, "deep.py", "x = " + "(" * 5000 + "1" + ")" * 5000 + "\n")
    write(tmp_path, "fine.py", "def ok(): pass\n")

    result = scan(tmp_path)

    assert file_entry(result, "deep.py")["status"] in {"syntax_error", "parse_failed"}
    assert file_entry(result, "fine.py")["status"] == "ok"


@pytest.mark.skipif(not hasattr(os, "geteuid") or os.geteuid() == 0, reason="권한 제한은 일반 사용자에서만")
def test_unreadable_dir_is_listed_not_fatal(tmp_path):
    write(tmp_path, "ok.py", "def f(): pass\n")
    locked = tmp_path / "locked"
    write(locked, "inner.py", "def g(): pass\n")
    locked.chmod(0)
    try:
        result = scan(tmp_path)
    finally:
        locked.chmod(0o755)

    assert excluded_map(result).get("locked") == "unreadable"
    assert scanned_paths(result) == ["ok.py"]


def test_output_shape_matches_documented_version_1(tmp_path):
    write(tmp_path, "mod.py", "def f(): pass\n")

    result = scan(tmp_path)

    assert list(result) == ["version", "root", "python_version", "limits", "truncated",
                            "excluded_dir_count", "excluded_dirs", "files"]
    assert list(result["limits"]) == ["max_files", "max_file_bytes", "max_nodes", "max_excluded_listed"]
    entry = result["files"][0]
    assert list(entry) == ["path", "status", "is_test_file", "bytes", "lines", "error", "nodes"]
    assert list(entry["nodes"][0]) == ["id", "kind", "name", "parent", "line", "start_line",
                                       "end_line", "is_async", "test_like", "decorators"]
    json.dumps(result, ensure_ascii=True)


def test_map_demo_golden():
    result = scan(MAP_DEMO)

    broken = file_entry(result, "drafts/broken_syntax.py")
    assert broken["status"] == "syntax_error"
    assert broken["error"]["line"] == 4
    assert excluded_map(result)["fake_venv"] == "virtualenv"
    assert not any(path.startswith("fake_venv/") for path in scanned_paths(result))

    assert set(scanned_paths(result)) == {
        "drafts/broken_syntax.py", "shop.py", "test_inventory.py", "test_shop.py"}
    assert sum(len(entry["nodes"]) for entry in result["files"]) == 14
    assert [entry["path"] for entry in result["files"] if entry["status"] != "ok"] == ["drafts/broken_syntax.py"]

    apply_coupon = node_entry(result, "test_shop.py::test_apply_coupon")
    assert apply_coupon["start_line"] == 11 and apply_coupon["line"] == 12
    assert apply_coupon["decorators"] == ["pytest.mark.parametrize"]
    assert apply_coupon["test_like"] is True
    assert node_entry(result, "test_shop.py::TestCart::test_total")["test_like"] is True
    assert node_entry(result, "shop.py::Cart::add")["test_like"] is False
    assert node_entry(result, "test_inventory.py::stock")["decorators"] == ["pytest.fixture"]
    assert node_entry(result, "test_inventory.py::stock")["test_like"] is False


@pytest.mark.skipif(not hasattr(os, "mkfifo"), reason="mkfifo 필요")
def test_fifo_named_py_is_unreadable_and_does_not_hang(tmp_path):
    write(tmp_path, "ok.py", "def f(): pass\n")
    os.mkfifo(tmp_path / "pipe.py")

    # 열어 버리면 영원히 막히므로, 회귀하면 멈추지 않고 시간 초과로 실패하게 자식 프로세스로 돌린다.
    try:
        completed = run_scanner(SCAN_PY, tmp_path, cwd="/", timeout=15)
    except subprocess.TimeoutExpired:
        pytest.fail("스캐너가 FIFO 파일에서 멈췄다")

    assert completed.returncode == 0, completed.stderr
    result = json.loads(completed.stdout)
    pipe = file_entry(result, "pipe.py")
    assert pipe["status"] == "unreadable"
    assert pipe["nodes"] == [] and pipe["lines"] is None
    assert pipe["error"]["line"] is None and pipe["error"]["column"] is None
    assert pipe["error"]["message"]
    assert file_entry(result, "ok.py")["status"] == "ok"
