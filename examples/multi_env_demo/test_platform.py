"""운영체제 조건으로 건너뛰는(skip) 테스트 예.

입력: 없음(pytest가 수집해 실행한다).
출력: 리눅스가 아닌 곳(이 앱이 도는 macOS 포함)에서는 모든 환경에서 skip 1건이 된다.

왜 이 파일이 있는가:
    결과에 skip이 섞이면 앱은 판정을 "통과"가 아니라 "확인 필요"로 내고,
    상세 아래 "확인이 필요한 테스트" 절에 이유별로 묶어 보여 준다("skip 1 · <이유>").
    이 샘플은 그 화면을 재현하려고 둔 것이다(README 캡처, 데모 대본 4번).
    실패하는 테스트(test_version.py)와 달리 환경마다 결과가 같으므로 환경 비교에서는 "모두 같음"에 들어간다.

주의: 리눅스에서 돌리면 이 테스트는 실제로 실행되어 통과한다. 그때는 skip이 없으므로
    3.10 이상 환경의 판정이 "통과"가 된다(README의 건수는 macOS 기준이다).
"""
import os
import sys

import pytest


# skipif의 이유 문장은 앱 화면과 pmh-run의 "[확인 필요] skip 1 · ..." 줄에 그대로 나온다.
# 그래서 사용자가 읽고 바로 이해할 수 있는 한국어 문장으로 쓴다.
@pytest.mark.skipif(sys.platform != "linux", reason="리눅스에서만 확인하는 동작이라 이 운영체제에서는 건너뜁니다.")
def test_linux_proc_self_exists():
    """리눅스의 /proc/self 가상 폴더가 있는지 확인한다.

    실패 조건: 리눅스인데 /proc가 마운트되지 않은 특수한 컨테이너라면 실패한다.
    macOS·Windows에는 /proc가 없어 의미가 없으므로 위 skipif로 건너뛴다.
    """
    assert os.path.isdir("/proc/self")
