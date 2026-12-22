# slow_demo

성공과 중단(■) 시연용 샘플입니다. 테스트 5개(주문 처리 5단계), 모두 통과, 전체 약 10초입니다. 테스트마다 2초씩 걸려 "실행 중 n/5"가 천천히 올라갑니다.

| 테스트 | 하는 일 |
|---|---|
| `test_1_cart_checked` | 장바구니 확인 |
| `test_2_stock_reserved` | 재고 확보 |
| `test_3_payment_approved` | 결제 승인 |
| `test_4_receipt_issued` | 영수증 발행 |
| `test_5_delivery_requested` | 배송 접수 |

- 성공: ▶를 누르고 끝까지 기다리면 "통과 5"입니다.
- 중단: ▶ 후 2~3초 뒤 ■를 누르면 "중단됨"입니다.
- 터미널: `cd examples/slow_demo && ~/.venvs/<이름>/bin/python -m pytest`

환경변수나 외부 명령에 기대지 않으므로 앱에서 띄워도 같은 결과입니다.
