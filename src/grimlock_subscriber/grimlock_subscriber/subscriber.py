from collections import deque

import numpy as np
import rclpy
from rclpy.executors import ExternalShutdownException
from rclpy.node import Node

from grimlock_common_py import multi
from grimlock_interfaces.msg import Difference


def update_products(products: deque, value: float):
    """Double the latest difference and average the current window."""
    product = multi(value, 2)
    products.append(product)
    return product, np.mean(products)


class DifferenceSubscriber(Node):
    def __init__(self):
        super().__init__('grimlock_subscriber')
        self.products = deque(maxlen=5)
        self.create_subscription(Difference, 'difference', self.on_difference, 10)
        self.get_logger().info(f'numpy={np.__version__} path={np.__file__}')

    def on_difference(self, message: Difference) -> None:
        product, mean = update_products(self.products, message.value)
        self.get_logger().info(
            f'received={message.value} product={product} mean={mean}'
        )


def main(args=None):
    rclpy.init(args=args)
    node = DifferenceSubscriber()
    try:
        rclpy.spin(node)
    except (KeyboardInterrupt, ExternalShutdownException):
        pass
    finally:
        node.destroy_node()
        if rclpy.ok():
            rclpy.shutdown()
