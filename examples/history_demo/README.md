# history_demo

실행 이력의 "새 실패(통과 → 실패)"와 "회복(실패 → 통과)"을 보여 주는 샘플입니다. 상태 파일 `.demo_state`의 값이 "배포 번호"이고, 파일 값만 바꿔 다시 돌리면 두 테스트의 결과가 맞바뀝니다. 테스트 5개, 약 4초.

| 테스트 | 상태 1(파일 없음 또는 `1`) | 상태 2(`2`) |
|---|---|---|
| `test_cart_total` | 통과 | 통과 |
| `test_coupon_takes_ten_percent_off` | 통과 | **실패**(새 실패) |
| `test_last_item_is_in_stock` | **실패** | 통과(회복) |
| `test_gift_wrapping` | skip | skip |
| `test_payment_gateway_responds` | 통과(4초 대기) | 통과(4초 대기) |

두 상태 모두 "실패 1"이라 건수만 보면 같지만, 이력은 무엇이 바뀌었는지 보여 줍니다. skip은 통과·실패 전환으로 세지 않아 "비교 제외"로 남습니다.

`.demo_state`는 git에 넣지 않습니다(`.gitignore`). 시연을 마치면 지웁니다.

## 발표 순서

1. 앱에서 이 폴더를 프로젝트로 등록하고 환경을 추가합니다. `rm -f examples/history_demo/.demo_state`로 상태 1에서 시작합니다.
2. ▶ 실행: 실행 이력에 "비교하지 않음: 이 환경의 첫 기록입니다."
3. 터미널에서 `echo 2 > examples/history_demo/.demo_state` 후 ▶: 새 실패 1(`test_coupon_takes_ten_percent_off`), 회복 1(`test_last_item_is_in_stock`), "비교한 테스트 4건 · 비교 제외 1".
4. ▶ 후 4초 안에 ■(중지): "비교하지 않음: 이번 실행이 정상 완료되지 않았습니다(중단됨)". 회복 목록이 없습니다.
5. 터미널에서 `cd examples/history_demo && ~/.venvs/<이름>/bin/python -m pytest -k last_item`: 통과해도 "실행 조건이 같은 지난 실행이 없습니다"라 회복으로 보이지 않습니다.
6. 다시 ▶(전체): 기준은 3번 실행, "건너뛴 지난 실행: 정상 완료 아님 1건 · 조건 다름 1건", "새 실패와 회복이 없습니다."
7. 앱을 종료하고 다시 열어 같은 환경을 고릅니다. 상세는 "아직 실행하지 않았습니다"이고, 실행 이력의 마지막 기록·비교·최근 기록은 그대로입니다.

화면 없이 확인하려면 개발용 `pmh-run --data-dir`(docs/APP.md "개발용 통합 검증")로 같은 상태 전환을 돌립니다.
