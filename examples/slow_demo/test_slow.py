"""성공과 중단(■) 시연용 샘플. 테스트 5개, 모두 통과, 전체 약 10초.

주문 처리 5단계를 테스트 하나씩으로 나눴다. 단계마다 2초씩 걸려 "실행 중 n/5"가 천천히 올라가고,
그동안 팝오버를 열어 보거나 ■로 멈춰 볼 수 있다.
"""
import time

# 단계마다 기다리는 시간(초). 5단계 합계가 약 10초가 되게 맞춘 값이다.
STEP_SECONDS = 2.0


def _process(step: str) -> str:
    # 외부 시스템(재고·결제·배송)을 기다리는 느린 작업을 흉내 낸다.
    time.sleep(STEP_SECONDS)
    return f"{step} 완료"


def test_1_cart_checked():
    assert _process("장바구니 확인") == "장바구니 확인 완료"


def test_2_stock_reserved():
    assert _process("재고 확보") == "재고 확보 완료"


def test_3_payment_approved():
    assert _process("결제 승인") == "결제 승인 완료"


def test_4_receipt_issued():
    assert _process("영수증 발행") == "영수증 발행 완료"


def test_5_delivery_requested():
    assert _process("배송 접수") == "배송 접수 완료"
