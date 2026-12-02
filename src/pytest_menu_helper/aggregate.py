"""테스트 단계 이벤트를 실행 단위 결과로 집계한다.

입력: 한 pytest 실행의 이벤트 목록(session_start로 시작하는 JSON 객체들), 또는 JSONL 파일 경로.
출력: 실행 상태(state)·판정(verdict)·상태별 수(counts)·테스트별 결과(tests)와,
      session_start에서 옮겨 온 환경 정보(env)·실행 인수(args)를 담은 사전.
      앱은 `python -I -m pytest_menu_helper.aggregate <파일>`로 이 사전을 JSON으로 받는다.
"""

from __future__ import annotations

import json
from collections import Counter
from typing import Any, Iterable


CATEGORIES = ("passed", "failed", "error", "skipped", "xfailed", "xpassed", "incomplete")
# counts에만 들어가는 항목. 테스트 하나의 상태(status)가 아니라
# "수집됐는데 결과 이벤트가 하나도 없는 테스트 수"라서 CATEGORIES와 따로 둔다.
# 중지(Ctrl+C), -x 같은 조기 종료 때 수집 수와 합계가 안 맞는 이유를 보여 주려는 값이다.
COUNT_KEYS = CATEGORIES + ("not_run",)


def _not_run(collected_nodeids: list[str] | None, finish: dict[str, Any] | None,
             reported: set[str]) -> tuple[int, list[str]]:
    """수집됐지만 결과 이벤트가 전혀 없는 테스트의 수와 nodeid 목록을 구한다.

    매개변수:
        collected_nodeids: session_collected 이벤트의 nodeids. v1 이벤트처럼 없으면 None.
        finish: session_finish 이벤트. 아직 끝나지 않았으면 None.
        reported: setup·call·teardown 중 한 단계라도 보고된 nodeid 집합.
    반환값:
        (미실행 수, 미실행 nodeid 목록). 목록은 수집 순서를 따른다.
        수집 목록 없이 수만 알 때는 목록이 비어 있다.
    """
    if collected_nodeids is not None:
        # 같은 nodeid가 occurrence로 여러 번 돌 수 있어 nodeid 기준으로만 본다.
        # 한 번이라도 단계가 보고됐으면 미실행이 아니라 incomplete 쪽에서 센다(이중 집계 방지).
        missing = [node for node in collected_nodeids if node not in reported]
        return len(missing), missing
    collected = finish.get("collected") if finish else None
    if type(collected) is int:
        # 수집 목록이 없는 이전 이벤트는 수만 비교할 수 있다. 음수가 되지 않게 0으로 막는다.
        return max(0, collected - len(reported)), []
    # 수집 정보가 전혀 없으면 알 수 없으므로 0으로 둔다(없는 미실행을 지어내지 않는다).
    return 0, []


def _start_args(start: dict[str, Any]) -> list[str] | None:
    """session_start 이벤트의 실행 인수(args)를 집계 결과에 옮길 모양으로 꺼낸다.

    매개변수:
        start: 실행의 첫 이벤트(session_start).
    반환값:
        문자열 목록이면 그 목록의 복사본. 키가 없거나(v1 이벤트, 인수를 남기지 않은 옛 파일)
        목록이 아니거나 문자열이 아닌 원소가 섞였으면 None.
    빈 목록([])과 None을 구분하는 이유: []는 "인수 없이 실행했다"는 확인된 사실이고,
    None은 "알 수 없다"는 뜻이다. 앱의 환경 비교가 실행 조건이 같은지 판단할 때
    모르는 값을 "인수 없음"으로 보면 서로 다른 조건을 같다고 잘못 볼 수 있다.
    형식이 틀린 값을 오류(ValueError)로 막지 않는 이유: 인수는 판정에 쓰지 않는 참고 정보라
    이것 때문에 실행 결과 전체를 "집계 오류"로 만들 필요가 없다.
    """
    args = start.get("args")
    if isinstance(args, list) and all(isinstance(arg, str) for arg in args):
        return list(args)
    return None


def _clean_reason(value: Any) -> str | None:
    """이벤트에서 꺼낸 이유 값을 화면에 보일 문자열로 다듬는다.

    매개변수:
        value: skip_reason 또는 wasxfail 값. 문자열이 아니면(없음, 숫자 등) 이유가 없는 것으로 본다.
    반환값:
        비어 있지 않은 문자열이면 그 값, 아니면 None.
    wasxfail 값을 문자열로만 받는 이유: pytest는 항상 문자열(빈 문자열 포함)을 주지만,
    손으로 만든 이벤트나 알 수 없는 형식 때문에 집계 전체가 실패하면 안 된다.
    """
    if isinstance(value, str) and value:
        return value
    return None


def _xfail_reason(value: Any) -> str | None:
    """wasxfail 값에서 xfail 이유를 구한다.

    pytest 버전에 따라 이유 앞에 "reason: "이 붙는다. 실측: pytest 8.3.5에서 실행 중
    pytest.xfail("이유")의 wasxfail은 "reason: 이유"이고 이유 없이 부르면 "reason: "이다.
    pytest 8.4.2와 9.2.0은 접두어 없이 "이유"와 ""를 준다. 마커 xfail(reason=...)과 xpass는
    세 버전 모두 접두어가 없다. 그래서 앞의 "reason: "을 한 번만 뗀다.
    이유가 없는 xfail은 빈 문자열(또는 "reason: ")이라 None이 된다. 접두어를 떼지 않으면
    같은 이유가 pytest 버전에 따라 다르게 보인다.
    """
    text = _clean_reason(value)
    if text is not None and text.startswith("reason: "):
        text = text[len("reason: "):]
    return text or None


def _skip_reason(reports: Iterable[dict[str, Any] | None]) -> str | None:
    """setup, call, teardown 순서로 처음 나오는 null 아닌 skip_reason을 돌려준다.

    매개변수:
        reports: 단계 순서대로 나열한 test_report 이벤트들(없는 단계는 None).
    skip_reason 키가 없는 예전 이벤트는 None으로 취급해 오류 없이 지나간다.
    """
    for report in reports:
        reason = _clean_reason(report.get("skip_reason")) if report else None
        if reason is not None:
            return reason
    return None


def aggregate(events: Iterable[dict[str, Any]], *, process_running: bool = False) -> dict[str, Any]:
    """한 실행의 이벤트를 집계한다. 미완료 실행은 호출자가 프로세스 상태를 전달한다."""
    rows = list(events)
    if not rows:
        # 이벤트가 하나도 없으면 실행 인수도 알 수 없다. 키 모양을 다른 상태와 같게 두려고 None으로 넣는다.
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
    collected = False
    collected_nodeids: list[str] | None = None
    for index, row in enumerate(rows):
        if row.get("schema_version") not in (1, 2) or row.get("run_id") != run_id or row.get("project_root") != root:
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
            if collected:
                raise ValueError("수집 목록 이벤트가 중복되었습니다")
            collected = True
            nodeids = row.get("nodeids")
            # 목록 형식이 아니면 미실행 계산에 쓰지 않고 finish.collected로 대신 센다.
            if isinstance(nodeids, list) and all(isinstance(n, str) for n in nodeids):
                collected_nodeids = nodeids
        elif kind != "session_start":
            raise ValueError("지원하지 않는 이벤트 종류입니다")

    tests = []
    for (node, occurrence), phases in reports.items():
        # reason: 앱이 "확인 필요" 원인을 이유와 함께 보여 주는 데 쓰는 선택 값(skipped, xfailed, xpassed만).
        reason = None
        setup, call, teardown = (phases.get(k) for k in ("setup", "call", "teardown"))
        phase_error = any(r and r["outcome"] == "failed" for r in (setup, teardown))
        if setup is None or teardown is None:
            status = "incomplete"
        elif phase_error:
            status = "error"
        elif call and call["outcome"] == "failed":
            # 엄격한(strict) xfail이 통과한 테스트(strict xpass)도 call 단계가 failed로 온다.
            # pytest는 이것을 "failed"로 세고 종료 코드 1로 끝내므로 집계기도 똑같이 failed로 둔다.
            # (2026-12-02 변경: 예전에는 strict_xpass 필드로 xpassed로 따로 세어 verdict가 attention이 됐고,
            # pytest가 실패라고 한 실행을 화면이 "확인 필요"로 보여 주는 판정 불일치가 있었다.)
            # strict_xpass 필드가 없는 v1 이벤트에서 "[XPASS(strict)]" 메시지인 경우도 같다.
            # 필드가 있든 없든 call 단계 outcome이 failed이면 pytest 기준으로 실패이므로
            # 예전의 "모호하니 incomplete" 분기는 필요 없어졌다. 여기서 xpassed로 되돌리거나
            # incomplete로 두면 pytest의 "N failed"와 건수·verdict가 어긋난다.
            # 실패 메시지와 위치는 pytest가 준 failure를 그대로 phases에 담아 두고 가공하지 않는다
            # (strict xpass는 위치(path/line)를 주지 않아 null일 수 있다).
            status = "failed"
        elif any(r and r.get("wasxfail") is not None for r in (setup, call, teardown)):
            xreport = next(r for r in (setup, call, teardown) if r and r.get("wasxfail") is not None)
            status = "xpassed" if xreport["outcome"] == "passed" else "xfailed"
            # 이유는 판정에 쓴 바로 그 report의 wasxfail에서 얻는다(새 필드를 만들지 않는다).
            reason = _xfail_reason(xreport.get("wasxfail"))
        elif any(r and r["outcome"] == "skipped" for r in (setup, call, teardown)):
            status = "skipped"
            reason = _skip_reason((setup, call, teardown))
        elif setup and call and teardown and all(r["outcome"] == "passed" for r in (setup, call, teardown)):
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
    # 일부 단계만 보고된 테스트가 있으면 실패가 함께 있어도 미완료로 둔다.
    # 이런 테스트는 판정 자체가 확정되지 않았고(teardown 누락 등)
    # 이벤트 기록이 중간에 끊겼을 가능성도 있어 "실패로 끝난 실행"이라고 단정할 근거가 없다.
    # 이 검사를 아래 조기 종료 규칙보다 먼저 두어야 한다. 순서를 바꾸면 끊긴 기록이 실패 판정으로 덮인다.
    elif counts["incomplete"]:
        state = "incomplete"
    # -x, --maxfail처럼 실패 때문에 pytest가 스스로 멈춘 실행은 실패로 끝난 완료 실행으로 본다.
    # 조건: 정상 종료(session_finish 있음, 중단·수집 오류 아님은 위 분기에서 이미 걸렀다),
    # 종료 코드 1, 실패 또는 오류가 1건 이상(strict xpass도 failed로 세므로 포함된다). 이때 남은 테스트는 counts.not_run과 not_run 목록에
    # 그대로 남아 화면이 "몇 건이 실행되지 않았는지" 보여 줄 수 있다.
    # 종료 코드 1을 꼭 확인하는 이유: 0이면 pytest가 실패를 보고하지 않았다는 뜻이라 이벤트와 어긋나고,
    # 그 밖의 코드는 위에서 이미 미완료로 처리했지만 조건을 명시해 두면 분기 순서가 바뀌어도 안전하다.
    elif finish.get("exit_code") == 1 and (counts["failed"] or counts["error"]):
        state = "completed"
    # 실패·오류 없이 미실행만 남았다면 pytest가 실패로 멈춘 것이 아니므로(기록 누락 등) 완료로 보지 않는다.
    # 수집 수와 결과 수가 다르면(재실행 occurrence가 우연히 맞춘 경우 제외) 역시 미완료다.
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
            # args: session_start의 pytest 실행 인수(명령줄에 준 것만, 설정 파일 addopts는 빠짐).
            # 환경 비교가 "-k·경로 지정 등 실행 조건이 달라 일부 테스트가 빠졌을 수 있음"을 알리는 데 쓴다.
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
