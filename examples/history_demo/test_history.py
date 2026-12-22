"""실행 이력의 새 실패(통과 -> 실패)와 회복(실패 -> 통과)을 보이는 샘플.

상태 파일 .demo_state의 값(1 또는 2)이 "배포 번호"다. 1번 배포에는 재고 버그가, 2번 배포에는 쿠폰 버그가 있다.
발표 중 코드를 고치지 않고 파일 값만 바꿔 다시 돌리면 결과가 뒤바뀐다.
"""
import time
from pathlib import Path

import pytest

STATE_FILE = Path(__file__).with_name(".demo_state")


def _release() -> str:
    # 파일이 없거나 비어 있으면 1번 배포로 본다.
    try:
        return STATE_FILE.read_text(encoding="utf-8").strip() or "1"
    except FileNotFoundError:
        return "1"


def apply_coupon(total: int) -> int:
    """10% 할인 쿠폰. 2번 배포에서 할인을 두 번 적용하는 버그가 들어간다."""
    discounted = total * 9 // 10
    if _release() == "2":
        discounted = discounted * 9 // 10
    return discounted


def in_stock(quantity: int) -> bool:
    """재고가 1개 이상이면 구매할 수 있다. 1번 배포에서 마지막 1개를 품절로 보는 버그가 있다."""
    if _release() == "2":
        return quantity >= 1
    return quantity > 1


def test_cart_total():
    assert sum([1000, 2000, 3000]) == 6000


def test_coupon_takes_ten_percent_off():
    # 1번 배포 통과, 2번 배포 실패(새 실패).
    assert apply_coupon(10000) == 9000


def test_last_item_is_in_stock():
    # 1번 배포 실패, 2번 배포 통과(회복).
    assert in_stock(1)


@pytest.mark.skip(reason="선물 포장 서비스는 준비 중이라 건너뜁니다.")
def test_gift_wrapping():
    raise AssertionError("건너뛰므로 실행되지 않는다")


def test_payment_gateway_responds():
    # ■로 중지해 볼 시간을 준다.
    time.sleep(4)
