# multi_env_demo

여러 환경 비교 시연용 샘플입니다. 테스트 5개, 전체 약 2초(테스트마다 0.5초, skip 제외).

| 테스트 | Python 3.9 | Python 3.10 이상 |
|---|---|---|
| `test_order_total` | 통과 | 통과 |
| `test_coupon_code_is_normalized` | 통과 | 통과 |
| `test_items_and_prices_must_match_in_length` | **실패** | 통과 |
| `test_receipt_lines` | 통과 | 통과 |
| `test_payment_gateway_refund` | skip | skip |

- 실패 원인: `zip(..., strict=True)`는 3.10에서 생겼습니다. 3.9에서는 `TypeError: zip() takes no keyword arguments`가 나서 테스트 실패로 보입니다(수집 오류가 아님).
- skip 이유 "결제 대행사 연동이 아직 준비되지 않아 건너뜁니다."가 앱 화면에 그대로 나옵니다. 환경과 무관해 모든 환경의 판정이 "확인 필요"입니다.

실행 결과:

```sh
cd examples/multi_env_demo
~/.venvs/<3.9 환경>/bin/python -m pytest -q    # 1 failed, 3 passed, 1 skipped
~/.venvs/<3.13 환경>/bin/python -m pytest -q   # 4 passed, 1 skipped
```

앱에서는 같은 프로젝트에 Python 3.9 환경과 3.13 환경을 추가하고 [모두 실행]을 누릅니다. 환경 비교에서 `test_items_and_prices_must_match_in_length`가 3.9 실패, 3.13 통과로 보입니다.
