#include <chrono>
#include <memory>

#include "mos550_common_cpp/sub.hpp"
#include "mos550_interfaces/msg/difference.hpp"
#include "rclcpp/rclcpp.hpp"

class DifferencePublisher : public rclcpp::Node
{
  using Difference = mos550_interfaces::msg::Difference;

public:
  DifferencePublisher()
  : Node("mos550_publisher")
  {
    publisher_ = create_publisher<Difference>("difference", 10);
    timer_ = create_wall_timer(std::chrono::seconds(1), [this]() {
      Difference msg;
      msg.value = mos550_common_cpp::sub(next_value_++, 1.0);
      publisher_->publish(msg);
      RCLCPP_INFO(get_logger(), "published=%.1f", msg.value);
    });
    RCLCPP_INFO(get_logger(), "MOS550W_ARM=%d", MOS550W_ARM);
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
