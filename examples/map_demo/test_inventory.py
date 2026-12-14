"""파일이 둘이면 재생이 파일을 옮겨 다니는 모습이 보인다. pytest는 파일 이름순으로 이 파일을 먼저 돈다."""
import pytest


@pytest.fixture
def stock():
    return {"apple": 3}


def test_stock_lookup(stock):
    assert stock["apple"] == 3
