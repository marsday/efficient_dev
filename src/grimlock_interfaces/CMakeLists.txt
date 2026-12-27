cmake_minimum_required(VERSION 3.8)
project(grimlock_interfaces)

option(GRIMLOCK_ARM "Build for ARM" OFF)
message(STATUS "${PROJECT_NAME}: GRIMLOCK_ARM=${GRIMLOCK_ARM}")

find_package(ament_cmake REQUIRED)
find_package(rosidl_default_generators REQUIRED)

# 在此清单中追加 msg、srv 和 action 接口文件。
rosidl_generate_interfaces(${PROJECT_NAME}
  "msg/Difference.msg"
)

ament_export_dependencies(rosidl_default_runtime)
ament_package()
