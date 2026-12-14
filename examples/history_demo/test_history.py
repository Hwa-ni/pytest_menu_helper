"""11단계 데모: 상태 파일 하나로 두 테스트의 결과를 맞바꿔 새 실패와 회복을 한 번에 보인다."""
import sys
import time
from pathlib import Path

import pytest

STATE_FILE = Path(__file__).with_name(".demo_state")


def _state() -> str:
    # 발표 중 테스트 코드를 고치지 않고 결과를 바꾸려고 파일을 읽는다. 파일이 없으면 상태 1.
    try:
        return STATE_FILE.read_text(encoding="utf-8").strip() or "1"
    except FileNotFoundError:
        return "1"


def test_always_passes():
    assert 1 + 1 == 2


def test_breaks_in_state_2():
    assert _state() != "2", "상태 2에서 실패하도록 만든 테스트"


def test_fixed_in_state_2():
    assert _state() == "2", "상태 1에서 실패하도록 만든 테스트"


@pytest.mark.skipif(sys.platform != "linux", reason="리눅스에서만 확인하는 동작이라 이 운영체제에서는 건너뜁니다.")
def test_linux_only():
    assert Path("/proc/self").is_dir()


def test_waits_four_seconds():
    # ■로 중지해 볼 시간을 준다.
    time.sleep(4)
