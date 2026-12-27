from collections import deque

from grimlock_subscriber.subscriber import update_products


def test_product_and_moving_mean():
    products = deque(maxlen=5)
    assert update_products(products, -10.0) == (-20.0, -20.0)
    for value in range(1, 5):
        update_products(products, value)
    # The first sample has left the window, leaving 2, 4, 6, 8 and 10.
    assert update_products(products, 5.0) == (10.0, 6.0)
