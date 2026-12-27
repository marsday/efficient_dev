#include <chrono>
#include <memory>

#include "grimlock_common_cpp/sub.hpp"
#include "grimlock_interfaces/msg/difference.hpp"
#include "rclcpp/rclcpp.hpp"

class DifferencePublisher : public rclcpp::Node
{
  using Difference = grimlock_interfaces::msg::Difference;

public:
  DifferencePublisher()
  : Node("grimlock_publisher")
  {
    publisher_ = create_publisher<Difference>("difference", 10);
    timer_ = create_wall_timer(std::chrono::seconds(1), [this]() {
      Difference msg;
      msg.value = grimlock_common_cpp::sub(next_value_++, 1.0);
      publisher_->publish(msg);
      RCLCPP_INFO(get_logger(), "published=%.1f", msg.value);
    });
    RCLCPP_INFO(get_logger(), "GRIMLOCK_ARM=%d", GRIMLOCK_ARM);
  }

private:
  double next_value_{1.0};
  rclcpp::Publisher<Difference>::SharedPtr publisher_;
  rclcpp::TimerBase::SharedPtr timer_;
};

int main(int argc, char ** argv)
{
  rclcpp::init(argc, argv);
  rclcpp::spin(std::make_shared<DifferencePublisher>());
  rclcpp::shutdown();
  return 0;
}
