# map_demo

12단계(프로젝트 파일·테스트 맵)용 샘플이다. 통과·실패·skip, parametrize, 클래스 테스트, 구문 오류 초안 파일, 가짜 가상환경 폴더를 담는다.

`pytest.ini`가 이 폴더를 rootdir로 고정한다. 앱 실행과 이 폴더에서 돌리는 터미널 실행이 같은 nodeid가 되게 하려는 것이다.

## 기대 결과

실행 순서, 총 8건, "실패 1".

| 순서 | nodeid | 판정 |
|---|---|---|
| 1 | test_inventory.py::test_stock_lookup | 통과 |
| 2 | test_shop.py::test_price_with_tax | 통과 |
| 3 | test_shop.py::test_apply_coupon[HALF-50] | 통과 |
| 4 | test_shop.py::test_apply_coupon[NONE-100] | 통과 |
| 5 | test_shop.py::test_apply_coupon[BROKEN-0] | 실패 |
| 6 | test_shop.py::TestCart::test_add_item | 통과 |
| 7 | test_shop.py::TestCart::test_total | 통과 |
| 8 | test_shop.py::test_refund | skip |

스캔 기대값(pytest를 돌리기 전): 파일 4(`drafts/broken_syntax.py`, `shop.py`, `test_inventory.py`, `test_shop.py`), 정의 14(shop 6, inventory 2, test_shop 6), 부분 실패 1, 제외 폴더 1(`fake_venv`).

pytest를 한 번 돌리면 제외 폴더에 `__pycache__`(빌드·캐시)와 `.pytest_cache`(숨김)가 더해진다.

## 구성

- `drafts/broken_syntax.py`: 4행이 일부러 구문 오류다. 이름이 `test_`로 시작하지 않아 pytest는 모으지 않으므로 실행 결과는 깨지지 않고, 스캔만 이 파일을 부분 실패로 알린다.
- `fake_venv/`: `pyvenv.cfg`가 있어 스캐너가 가상환경으로 보고 건너뛴다. 실제 가상환경을 저장소 안에 만들지 않으려고 표시 파일만 둔 가짜 폴더다(가상환경은 `~/.venvs`에만 둔다). pytest도 이 표시 파일 때문에 이 폴더를 모으지 않는다.
- `shop.py`: 테스트 대상 코드. 맵에는 정의로만 보이고 테스트가 이 함수를 불렀는지는 12단계에서 알 수 없다(13단계의 몫).
- `test_shop.py`의 줄 번호(예: `test_apply_coupon`의 데코레이터 11행, def 12행)는 `tests/test_scan.py`와 `docs/STEP12_DESIGN.md` 2.3 예시가 쓴다. 바꾸면 함께 고친다.

## 확인

```bash
# 스캔만(코드를 실행하지 않는다)
python -I -B ../../src/pytest_menu_helper/scan.py .

# 실행 순서 비교
python -m pytest -v -p no:cacheprovider
```
