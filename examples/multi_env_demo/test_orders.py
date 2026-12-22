"""여러 환경 비교용 샘플. Python 3.9에서만 1건 실패하고, 3.10 이상에서는 모두 통과한다. skip 1건은 환경과 무관하다.

테스트마다 약 0.5초 걸려 환경을 함께 돌릴 때 진행 바가 움직이는 것이 보인다.
"""
import time

import pytest


def test_order_total():
    time.sleep(0.5)
    prices = [1200, 3500, 800]
    assert sum(prices) == 5500


def test_coupon_code_is_normalized():
    time.sleep(0.5)
    assert "  save10 ".strip().upper() == "SAVE10"


def test_items_and_prices_must_match_in_length():
    # zip의 strict 인수는 3.10에서 생겼다. 3.9에서는 TypeError가 나고 pytest.raises(ValueError)는
    # 그 예외를 잡지 못해 테스트 실패가 된다. import 시점에 쓰면 수집 오류가 되므로 함수 안에서만 쓴다.
    time.sleep(0.5)
    items = ["사과", "배", "귤"]
    prices = [1200, 3500]
    with pytest.raises(ValueError):
        list(zip(items, prices, strict=True))


def test_receipt_lines():
    time.sleep(0.5)
    lines = [f"{name} {price}원" for name, price in zip(["사과", "배"], [1200, 3500])]
    assert lines == ["사과 1200원", "배 3500원"]


@pytest.mark.skip(reason="결제 대행사 연동이 아직 준비되지 않아 건너뜁니다.")
def test_payment_gateway_refund():
    raise AssertionError("건너뛰므로 실행되지 않는다")
