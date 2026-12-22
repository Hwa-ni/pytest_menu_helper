# status_demo

통과가 아닌 판정을 한 번에 보여 주는 샘플입니다. 실패가 없어 판정은 "확인 필요"입니다. 테스트 5개, 1초 미만.

| 테스트 | 판정 |
|---|---|
| `test_normal_pass_1`, `test_normal_pass_2` | 통과 2 |
| `test_overseas_shipping_fee` | skip 1(이유가 화면에 보임) |
| `test_points_keep_decimals` | 예상 실패(xfail) 1 |
| `test_coupon_rounding_fixed` | 엄격하지 않은 xpass 1 |

결과: `2 passed, 1 skipped, 1 xfailed, 1 xpassed`, 종료 코드 0. 확인이 필요한 테스트 3건과 각 이유가 상세에 나옵니다.

엄격한(strict) xpass와 오류(error)는 pytest처럼 "실패"로 세어 판정이 "실패"가 되므로 이 샘플에는 넣지 않았습니다. 판정 규칙은 README "결과 판정 규칙"에 있습니다.
