"""테스트 단계 이벤트를 실행 단위 결과로 집계한다.

앱은 `python -I -m pytest_menu_helper.aggregate <파일>`로 결과를 JSON으로 받는다. 판정은 여기서만 한다.
"""

from __future__ import annotations

import json
from collections import Counter
from typing import Any, Iterable


SUPPORTED_SCHEMA_VERSIONS = (1, 2)
CATEGORIES = ("passed", "failed", "error", "skipped", "xfailed", "xpassed", "incomplete")
# 테스트 하나의 상태가 아니라 "수집됐는데 결과 이벤트가 없는 테스트 수"라 CATEGORIES와 따로 둔다.
# 중지나 -x로 일찍 끝났을 때 수집 수와 합계가 안 맞는 이유를 보여 준다.
COUNT_KEYS = CATEGORIES + ("not_run",)


def _not_run(collected_nodeids: list[str] | None, finish: dict[str, Any] | None,
             reported: set[str]) -> tuple[int, list[str]]:
    """수집 목록 없이 수만 알면(옛 이벤트) 목록은 비어 있다. 목록은 수집 순서를 따른다."""
    if collected_nodeids is not None:
        # 한 번이라도 단계가 보고됐으면 incomplete 쪽에서 센다(이중 집계 방지).
        missing = [node for node in collected_nodeids if node not in reported]
        return len(missing), missing
    collected = finish.get("collected") if finish else None
    if type(collected) is int:
        # 수집 목록이 없는 옛 이벤트는 수만 비교한다. 음수가 되지 않게 0으로 막는다.
        return max(0, collected - len(reported)), []
    # 수집 정보가 없으면 없는 미실행을 지어내지 않고 0으로 둔다.
    return 0, []


def _start_args(start: dict[str, Any]) -> list[str] | None:
    """실행 인수를 꺼낸다. 키가 없거나 형식이 틀리면 None.

    []는 "인수 없이 실행했다"는 사실이고 None은 "모른다"다. 둘을 섞으면 환경 비교가 다른 조건을 같다고 본다.
    형식이 틀려도 오류로 막지 않는다. 판정에 쓰지 않는 참고 정보라 결과 전체를 집계 오류로 만들 필요가 없다.
    """
    args = start.get("args")
    if isinstance(args, list) and all(isinstance(arg, str) for arg in args):
        return list(args)
    return None


def _clean_reason(value: Any) -> str | None:
    """비어 있지 않은 문자열만 이유로 본다. 손으로 만든 이벤트 때문에 집계 전체가 실패하면 안 된다."""
    if isinstance(value, str) and value:
        return value
    return None


def _xfail_reason(value: Any) -> str | None:
    """앞의 "reason: "을 한 번만 뗀다.

    pytest 8.3.5의 실행 중 pytest.xfail()은 "reason: 이유"를 주고, 8.4.2·9.2.0과 마커 xfail은 접두어가 없다.
    떼지 않으면 같은 이유가 pytest 버전에 따라 다르게 보인다. 설치 조건은 pytest>=8.4지만,
    의존성 없이(--no-deps) 설치해 예전 8.3.x가 그대로 남은 환경이 있어 접두어 제거를 방어로 둔다.
    """
    text = _clean_reason(value)
    if text is not None and text.startswith("reason: "):
        text = text[len("reason: "):]
    return text or None


def _first_skip_reason(reports: Iterable[dict[str, Any] | None]) -> str | None:
    """setup, call, teardown 순서로 처음 나오는 null 아닌 skip_reason. 키가 없는 옛 이벤트는 None으로 지나간다."""
    for report in reports:
        reason = _clean_reason(report.get("skip_reason")) if report else None
        if reason is not None:
            return reason
    return None


def aggregate(events: Iterable[dict[str, Any]], *, process_running: bool = False) -> dict[str, Any]:
    """한 실행의 이벤트를 집계한다. 미완료 실행은 호출자가 프로세스 상태를 전달한다."""
    rows = list(events)
    if not rows:
        # args 키를 None으로 둬야 앱의 디코드가 상태마다 달라지지 않는다.
        return {"state": "waiting", "verdict": None, "run_id": None, "args": None,
                "counts": dict.fromkeys(COUNT_KEYS, 0), "tests": [], "not_run": [],
                "collection_errors": []}
    first = rows[0]
    run_id, root = first.get("run_id"), first.get("project_root")
    if not run_id or not root or first.get("event") != "session_start":
        raise ValueError("실행 시작 이벤트가 필요합니다")
    reports: dict[tuple[str, int], dict[str, dict[str, Any]]] = {}
    errors = []
    finish = None
    interrupted = False
    seen_collected = False
    collected_nodeids: list[str] | None = None
    for index, row in enumerate(rows):
        if row.get("schema_version") not in SUPPORTED_SCHEMA_VERSIONS or row.get("run_id") != run_id or row.get("project_root") != root:
            raise ValueError("서로 다른 실행 또는 지원하지 않는 이벤트가 섞였습니다")
        kind = row.get("event")
        if (index and kind == "session_start") or finish is not None:
            raise ValueError("이벤트 순서가 올바르지 않습니다")
        if kind == "test_report":
            node, phase, outcome = row.get("nodeid"), row.get("phase"), row.get("outcome")
            if not isinstance(node, str) or phase not in ("setup", "call", "teardown") or outcome not in ("passed", "failed", "skipped"):
                raise ValueError("유효하지 않은 테스트 결과입니다")
            occurrence = row.get("occurrence", 1)
            if type(occurrence) is not int or occurrence < 1:
                raise ValueError("유효하지 않은 테스트 실행 번호입니다")
            phases = reports.setdefault((node, occurrence), {})
            if phase in phases:
                raise ValueError("중복된 테스트 단계입니다")
            phases[phase] = row
        elif kind == "collection_error":
            errors.append(row)
        elif kind == "session_interrupted":
            interrupted = True
        elif kind == "session_finish":
            finish = row
        elif kind == "session_collected":
            if seen_collected:
                raise ValueError("수집 목록 이벤트가 중복되었습니다")
            seen_collected = True
            nodeids = row.get("nodeids")
            # 목록 형식이 아니면 미실행 계산에 쓰지 않고 finish.collected로 대신 센다.
            if isinstance(nodeids, list) and all(isinstance(n, str) for n in nodeids):
                collected_nodeids = nodeids
        elif kind != "session_start":
            raise ValueError("지원하지 않는 이벤트 종류입니다")

    tests = []
    for (node, occurrence), phases in reports.items():
        # reason은 skipped, xfailed, xpassed에만 넣는 선택 값이다.
        reason = None
        stages = setup, call, teardown = tuple(phases.get(k) for k in ("setup", "call", "teardown"))
        xreport = next((r for r in stages if r and r.get("wasxfail") is not None), None)
        phase_error = any(r and r["outcome"] == "failed" for r in (setup, teardown))
        if setup is None or teardown is None:
            status = "incomplete"
        elif phase_error:
            status = "error"
        elif call and call["outcome"] == "failed":
            # strict xpass도 call 단계가 failed로 온다. pytest가 failed로 세고 종료 코드 1로 끝내므로 집계기도 failed로 둔다.
            # xpassed나 incomplete로 두면 pytest의 "N failed"와 건수·verdict가 어긋난다.
            # strict xpass는 위치(path/line)를 주지 않아 failure가 null일 수 있다.
            status = "failed"
        elif xreport is not None:
            status = "xpassed" if xreport["outcome"] == "passed" else "xfailed"
            # 이유는 판정에 쓴 바로 그 report의 wasxfail에서 얻는다.
            reason = _xfail_reason(xreport.get("wasxfail"))
        elif any(r and r["outcome"] == "skipped" for r in stages):
            status = "skipped"
            reason = _first_skip_reason(stages)
        elif setup and call and teardown and all(r["outcome"] == "passed" for r in stages):
            status = "passed"
        else:
            status = "incomplete"
        tests.append({"nodeid": node, "occurrence": occurrence, "status": status, "reason": reason,
                      "phases": phases})
    counts = dict.fromkeys(COUNT_KEYS, 0)
    counts.update(Counter(test["status"] for test in tests))
    counts["not_run"], not_run = _not_run(collected_nodeids, finish, {node for node, _ in reports})
    if finish is None:
        state = "running" if process_running else "incomplete"
    elif errors:
        state = "collection_error"
    elif interrupted:
        state = "interrupted"
    elif finish.get("exit_code") == 5:
        state = "no_tests"
    elif finish.get("exit_code") not in (0, 1):
        state = "incomplete"
    # 일부 단계만 보고된 테스트가 있으면 실패가 함께 있어도 미완료다. 기록이 끊겼을 수 있어 실패라고 단정할 근거가 없다.
    # 이 검사는 아래 조기 종료 규칙보다 먼저 와야 한다. 순서를 바꾸면 끊긴 기록이 실패 판정으로 덮인다.
    elif counts["incomplete"]:
        state = "incomplete"
    # -x, --maxfail처럼 실패 때문에 pytest가 스스로 멈춘 실행은 실패로 끝난 완료 실행이다. 남은 테스트는 not_run에 남는다.
    # 종료 코드 1을 꼭 확인한다. 0이면 이벤트와 어긋나고, 조건을 명시해 두면 분기 순서가 바뀌어도 안전하다.
    elif finish.get("exit_code") == 1 and (counts["failed"] or counts["error"]):
        state = "completed"
    # 실패·오류 없이 미실행만 남았으면 기록 누락일 수 있어 완료로 보지 않는다. 수집 수와 결과 수가 달라도 미완료다.
    elif counts["not_run"] or finish.get("collected") != len(tests):
        state = "incomplete"
    else:
        state = "completed"
    verdict = None
    if state == "completed":
        if counts["failed"] or counts["error"]:
            verdict = "failed"
        elif finish["exit_code"] != 0:
            verdict = "attention"
        elif counts["passed"] and not any(counts[k] for k in CATEGORIES if k != "passed"):
            verdict = "passed"
        else:
            verdict = "attention"
    return {"state": state, "verdict": verdict, "run_id": run_id, "project_root": root,
            "env": first.get("env"),
            # 명령줄 인수만 담기고 addopts는 빠진다. 환경 비교가 실행 조건이 달라 일부 테스트가 빠졌을 수 있음을 알린다.
            "args": _start_args(first),
            "exit_code": finish.get("exit_code") if finish else None,
            "counts": counts, "tests": tests, "not_run": not_run, "collection_errors": errors}


def read_jsonl(path: str) -> dict[str, Any]:
    """여러 실행이 이어진 JSONL의 마지막 실행을 읽는다."""
    rows = []
    with open(path, encoding="utf-8") as stream:
        for line in stream:
            if not line.strip():
                continue
            row = json.loads(line)
            if not isinstance(row, dict):
                raise ValueError("이벤트는 JSON 객체여야 합니다")
            if row.get("event") == "session_start":
                rows = []
            rows.append(row)
    return aggregate(rows)


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description="마지막 pytest 실행 결과를 집계합니다")
    parser.add_argument("path", help="수집된 JSONL 파일")
    args = parser.parse_args()
    print(json.dumps(read_jsonl(args.path), ensure_ascii=False, indent=2))
