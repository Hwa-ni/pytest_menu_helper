"""12단계 데모의 대상 코드. 맵에는 정의로만 보이고, 테스트가 이 함수를 불렀는지는 이 단계에서 보이지 않는다."""

TAX_RATE = 0.1
COUPONS = {"HALF": 0.5, "NONE": 1.0}


def price_with_tax(price):
    return round(price * (1 + TAX_RATE))


def apply_coupon(price, code):
    return round(price * COUPONS.get(code, 1.0))


class Cart:
    def __init__(self):
        self.items = []

    def add(self, name, price):
        self.items.append((name, price))

    def total(self):
        return sum(price for _, price in self.items)
