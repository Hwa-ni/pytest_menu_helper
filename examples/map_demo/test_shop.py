"""12단계 데모: 통과·실패·skip과 parametrize, 클래스 테스트를 한 번에 보인다."""
import pytest

from shop import Cart, apply_coupon, price_with_tax


def test_price_with_tax():
    assert price_with_tax(100) == 110


@pytest.mark.parametrize("code, expected", [("HALF", 50), ("NONE", 100), ("BROKEN", 0)])
def test_apply_coupon(code, expected):
    # BROKEN은 없는 쿠폰이라 100이 나와 일부러 실패한다. 한 정의에 통과와 실패가 함께 붙는 모습을 보인다.
    assert apply_coupon(100, code) == expected


class TestCart:
    def test_add_item(self):
        cart = Cart()
        cart.add("apple", 30)
        assert cart.items == [("apple", 30)]

    def test_total(self):
        cart = Cart()
        cart.add("apple", 30)
        cart.add("pear", 20)
        assert cart.total() == 50


@pytest.mark.skip(reason="데모: 환불 기능은 아직 없어 건너뜁니다.")
def test_refund():
    assert False
