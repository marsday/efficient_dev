cmake_minimum_required(VERSION 3.8)
project(mos550_publisher)

find_package(ament_cmake REQUIRED)
find_package(mos550_common_cpp REQUIRED)
find_package(mos550_interfaces REQUIRED)
find_package(rclcpp REQUIRED)
option(MOS550W_ARM "Build for ARM" OFF)

add_executable(publisher src/publisher.cpp)
target_compile_features(publisher PRIVATE cxx_std_17)
target_compile_definitions(publisher PRIVATE MOS550W_ARM=$<BOOL:${MOS550W_ARM}>)
target_link_libraries(publisher mos550_common_cpp::mos550_common_cpp)
ament_target_dependencies(publisher mos550_interfaces rclcpp)

install(TARGETS publisher DESTINATION lib/${PROJECT_NAME})
ament_package()
