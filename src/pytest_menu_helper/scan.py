"""프로젝트 폴더의 .py 파일과 정의(클래스, 함수, 메서드)를 코드 실행 없이 읽어 JSON으로 낸다.

앱은 이 파일을 번들에 pmh_scan.py로 복사해 `python -I -B pmh_scan.py ROOT`로 돌리고,
개발 중에는 `python -m pytest_menu_helper.scan ROOT`로도 돌린다.
주의: 표준 라이브러리만 import한다. 패키지 안 상대 import나 pytest import를 넣으면 번들 복사본이 깨진다.
Python 3.9 문법만 쓴다.
"""

from __future__ import annotations

import ast
import fnmatch
import json
import os
import platform
import stat
import sys
import warnings

SCAN_FORMAT_VERSION = 1
MAX_FILES = 3000
MAX_FILE_BYTES = 1_000_000
MAX_NODES = 30000
MAX_EXCLUDED_LISTED = 200

MAX_DECORATORS = 5
MAX_MESSAGE_CHARS = 200

# pytest 기본 norecursedirs에서 이름으로 맞추는 것들. 숨김 폴더(.으로 시작)는 따로 본다.
_EXCLUDED_NAMES = frozenset(
    ["__pycache__", "node_modules", "build", "dist", "venv", "site-packages",
     "_darcs", "CVS", "{arch}", "htmlcov"]
)
_EXCLUDED_PATTERNS = ("*.egg", "*.egg-info")


def _is_virtualenv(path: str) -> bool:
    return os.path.isfile(os.path.join(path, "pyvenv.cfg")) or os.path.isfile(
        os.path.join(path, "conda-meta", "history")
    )


def _exclusion_reason(path: str, name: str) -> str | None:
    # 순서가 의미를 가진다: .venv는 숨김이 아니라 가상환경으로 보여야 한다.
    if os.path.islink(path):
        return "symlink"
    if _is_virtualenv(path):
        return "virtualenv"
    if name in _EXCLUDED_NAMES or any(fnmatch.fnmatchcase(name, p) for p in _EXCLUDED_PATTERNS):
        return "name"
    if name.startswith("."):
        return "hidden"
    return None


def _is_test_file_name(name: str) -> bool:
    return fnmatch.fnmatchcase(name, "test_*.py") or fnmatch.fnmatchcase(name, "*_test.py")


def _relative(root: str, path: str) -> str:
    return os.path.relpath(path, root).replace(os.sep, "/")


def _encodable(text: str) -> bool:
    # UTF-8로 못 바꾸는 이름은 외짝 서러게이트로 나가 Swift 디코더가 전체를 거부할 수 있다.
    try:
        text.encode("utf-8")
    except UnicodeEncodeError:
        return False
    return True


def _walk(root: str) -> tuple[list[str], list[dict]]:
    """(상대 경로 정렬된 .py 파일 목록, 정렬된 제외 폴더 전체 목록)."""
    files: list[str] = []
    excluded: list[dict] = []

    def on_error(exc: OSError) -> None:
        # 하위 폴더를 못 읽을 때만 온다. 루트는 scan()이 미리 읽어 본다.
        name = getattr(exc, "filename", None)
        if isinstance(name, str):
            rel = _relative(root, name)
            if rel != "." and _encodable(rel):
                excluded.append({"path": rel, "reason": "unreadable"})

    for current, dirnames, filenames in os.walk(root, topdown=True, onerror=on_error, followlinks=False):
        kept = []
        for name in sorted(dirnames):
            full = os.path.join(current, name)
            reason = _exclusion_reason(full, name)
            if reason is None:
                kept.append(name)
                continue
            rel = _relative(root, full)
            if _encodable(rel):
                excluded.append({"path": rel, "reason": reason})
        dirnames[:] = kept
        for name in filenames:
            if not name.endswith(".py"):
                continue
            rel = _relative(root, os.path.join(current, name))
            if _encodable(rel):
                files.append(rel)

    files.sort()
    excluded.sort(key=lambda item: item["path"])
    return files, excluded


def _dotted_name(node: ast.AST) -> str | None:
    parts = []
    while isinstance(node, ast.Attribute):
        parts.append(node.attr)
        node = node.value
    if isinstance(node, ast.Name):
        parts.append(node.id)
        return ".".join(reversed(parts))
    return None


def _decorator_names(node: ast.AST) -> list[str]:
    names = []
    for decorator in getattr(node, "decorator_list", []):
        target = decorator.func if isinstance(decorator, ast.Call) else decorator
        name = _dotted_name(target)
        if name:
            names.append(name)
        if len(names) >= MAX_DECORATORS:
            break
    return names


def _statement_lists(node: ast.AST):
    """복합문(if, try, with, for, while, match 등)이 가진 문 목록을 소스 순서로 낸다.

    필드를 일반적으로 훑어 버전별 문법(3.10 match, 3.11 TryStar)을 따로 다루지 않는다.
    """
    for field in node._fields:
        value = getattr(node, field, None)
        if not isinstance(value, list):
            continue
        statements = [item for item in value if isinstance(item, ast.stmt)]
        if statements:
            yield statements
        # ExceptHandler, match_case는 문이 아니지만 본문에 문 목록이 있다.
        for item in value:
            if isinstance(item, ast.AST) and not isinstance(item, ast.stmt):
                yield from _statement_lists(item)


def _collect(statements: list) -> list[tuple[ast.AST, list]]:
    """정의 노드와 그 아래 정의를 (ast 노드, 자식 목록) 트리로 모은다. 함수 본문 안은 보지 않는다."""
    found: list[tuple[ast.AST, list]] = []
    for statement in statements:
        if isinstance(statement, (ast.FunctionDef, ast.AsyncFunctionDef)):
            found.append((statement, []))
        elif isinstance(statement, ast.ClassDef):
            found.append((statement, _collect(statement.body)))
        else:
            for inner in _statement_lists(statement):
                found.extend(_collect(inner))
    found.sort(key=lambda pair: pair[0].lineno)
    return found


def _extract_nodes(tree: ast.Module, path: str, is_test_file: bool) -> list[dict]:
    nodes: list[dict] = []
    seen: set[str] = set()

    def emit(entries: list, parent: dict | None, parent_test_like: bool) -> None:
        for node, children in entries:
            is_class = isinstance(node, ast.ClassDef)
            base = parent["id"] if parent else path
            node_id = "%s::%s" % (base, node.name)
            if node_id in seen:
                node_id = "%s@%d" % (node_id, node.lineno)
            seen.add(node_id)

            if is_class:
                has_init = any(
                    isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef)) and child.name == "__init__"
                    for child, _ in children
                )
                test_like = (
                    is_test_file and node.name.startswith("Test") and not has_init
                    and (parent is None or parent_test_like)
                )
                kind = "class"
            else:
                if parent is None:
                    test_like = is_test_file and node.name.startswith("test")
                    kind = "function"
                else:
                    test_like = parent_test_like and node.name.startswith("test")
                    kind = "method"

            decorator_lines = [d.lineno for d in node.decorator_list]
            entry = {
                "id": node_id,
                "kind": kind,
                "name": node.name,
                "parent": parent["id"] if parent else None,
                "line": node.lineno,
                "start_line": min(decorator_lines + [node.lineno]),
                "end_line": getattr(node, "end_lineno", None),
                "is_async": isinstance(node, ast.AsyncFunctionDef),
                "test_like": bool(test_like),
                "decorators": _decorator_names(node),
            }
            nodes.append(entry)
            if is_class:
                emit(children, entry, bool(test_like))

    emit(_collect(tree.body), None, False)
    return nodes


def _short(message: object) -> str:
    return str(message)[:MAX_MESSAGE_CHARS]


def _error(line, column, message) -> dict:
    return {"line": line, "column": column, "message": _short(message)}


def _count_lines(data: bytes) -> int:
    if not data:
        return 0
    return data.count(b"\n") + (0 if data.endswith(b"\n") else 1)


def _scan_file(root: str, rel: str, max_file_bytes: int) -> dict:
    full = os.path.join(root, rel.replace("/", os.sep))
    is_test_file = _is_test_file_name(rel.rsplit("/", 1)[-1])
    entry = {
        "path": rel, "status": "ok", "is_test_file": is_test_file,
        "bytes": None, "lines": None, "error": None, "nodes": [],
    }
    try:
        info = os.lstat(full)
    except OSError as exc:
        entry["status"] = "unreadable"
        entry["error"] = _error(None, None, exc.strerror or exc)
        return entry
    entry["bytes"] = info.st_size

    # 심볼릭 링크 파일은 프로젝트 밖을 읽을 수 있어 읽지 않는다.
    if os.path.islink(full):
        entry["status"] = "symlink"
        entry["error"] = _error(None, None, "symbolic link file is not read")
        return entry
    # FIFO·소켓·장치 파일은 open이 영원히 막힐 수 있어 열지 않는다.
    if not stat.S_ISREG(info.st_mode):
        entry["status"] = "unreadable"
        entry["error"] = _error(None, None, "not a regular file")
        return entry
    if info.st_size > max_file_bytes:
        entry["status"] = "too_large"
        entry["error"] = _error(None, None, "file is larger than %d bytes and was not read" % max_file_bytes)
        return entry

    try:
        with open(full, "rb") as handle:
            data = handle.read()
    except OSError as exc:
        entry["status"] = "unreadable"
        entry["error"] = _error(None, None, exc.strerror or exc)
        return entry
    entry["lines"] = _count_lines(data)

    try:
        tree = ast.parse(data, filename=rel)
        entry["nodes"] = _extract_nodes(tree, rel, is_test_file)
    except SyntaxError as exc:
        entry["status"] = "syntax_error"
        entry["error"] = _error(exc.lineno, exc.offset, exc.msg if exc.msg else exc)
    except Exception as exc:
        # 널 바이트(3.9~3.11), 재귀 깊이, 메모리 등. 스캔 전체를 멈추지 않는다.
        entry["status"] = "parse_failed"
        entry["error"] = _error(None, None, "%s: %s" % (type(exc).__name__, exc))
    return entry


def scan(root, *, max_files=MAX_FILES, max_file_bytes=MAX_FILE_BYTES, max_nodes=MAX_NODES) -> dict:
    real_root = os.path.realpath(os.fspath(root))
    if not os.path.isdir(real_root):
        raise NotADirectoryError("not a directory: %s" % real_root)
    os.listdir(real_root)

    with warnings.catch_warnings():
        # 잘못된 \d 같은 escape의 SyntaxWarning이 표준 오류를 채우지 않게 한다.
        warnings.simplefilter("ignore")
        paths, excluded = _walk(real_root)

        truncated = None
        if len(paths) > max_files:
            paths = paths[:max_files]
            truncated = "max_files"

        files = []
        node_total = 0
        for index, rel in enumerate(paths):
            entry = _scan_file(real_root, rel, max_file_bytes)
            files.append(entry)
            node_total += len(entry["nodes"])
            if node_total >= max_nodes and index + 1 < len(paths):
                truncated = "max_nodes"
                break

    return {
        "version": SCAN_FORMAT_VERSION,
        "root": real_root,
        "python_version": platform.python_version(),
        "limits": {
            "max_files": max_files,
            "max_file_bytes": max_file_bytes,
            "max_nodes": max_nodes,
            "max_excluded_listed": MAX_EXCLUDED_LISTED,
        },
        "truncated": truncated,
        "excluded_dir_count": len(excluded),
        "excluded_dirs": excluded[:MAX_EXCLUDED_LISTED],
        "files": files,
    }


def _fail(message: str) -> int:
    sys.stderr.write("pmh_scan: %s\n" % message)
    return 2


def main(argv=None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    if sys.version_info < (3, 9):
        return _fail("Python 3.9 or newer is required (running %s)" % platform.python_version())
    if len(args) != 1:
        return _fail("usage: pmh_scan.py <project folder>")
    if not _encodable(args[0]):
        return _fail("folder path is not valid UTF-8")
    try:
        result = scan(args[0])
    except OSError as exc:
        return _fail("cannot scan folder: %s" % (exc.strerror or exc))
    # 앱이 띄운 Python은 로캘이 없어 표준 출력이 ASCII일 수 있어 항상 ASCII로 낸다.
    sys.stdout.write(json.dumps(result, ensure_ascii=True) + "\n")
    sys.stdout.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main())
