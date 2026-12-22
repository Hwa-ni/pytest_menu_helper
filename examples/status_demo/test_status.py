"""통과가 아닌 판정을 한 번에 보이는 샘플. 실패는 없고 판정은 "확인 필요"가 된다.

통과 2, skip 1, 예상 실패(xfail) 1, 엄격하지 않은 xpass 1.
엄격한(strict) xpass와 오류(error)는 pytest처럼 "실패"로 세어 판정이 "실패"가 되므로 일부러 넣지 않았다.
"""
import pytest


def test_normal_pass_1():
    assert 1 + 1 == 2


def test_normal_pass_2():
    assert "pytest".upper() == "PYTEST"


@pytest.mark.skip(reason="해외 배송 요금표가 아직 없어 건너뜁니다.")
def test_overseas_shipping_fee():
    raise AssertionError("건너뛰므로 실행되지 않는다")


@pytest.mark.xfail(reason="알려진 버그: 포인트 적립이 소수점을 버린다.")
def test_points_keep_decimals():
    assert 10 * 0.15 == 1.4


@pytest.mark.xfail(reason="버그를 고쳤는데 표식이 남아 있다. 엄격하지 않아 실패는 아니다.")
def test_coupon_rounding_fixed():
    assert round(2.5) == 2
