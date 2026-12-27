cmake_minimum_required(VERSION 3.8)
project(grimlock_publisher)

find_package(ament_cmake REQUIRED)
find_package(grimlock_common_cpp REQUIRED)
find_package(grimlock_interfaces REQUIRED)
find_package(rclcpp REQUIRED)
option(GRIMLOCK_ARM "Build for ARM" OFF)

add_executable(publisher src/publisher.cpp)
target_compile_features(publisher PRIVATE cxx_std_17)
target_compile_definitions(publisher PRIVATE GRIMLOCK_ARM=$<BOOL:${GRIMLOCK_ARM}>)
target_link_libraries(publisher grimlock_common_cpp::grimlock_common_cpp)
ament_target_dependencies(publisher grimlock_interfaces rclcpp)

install(TARGETS publisher DESTINATION lib/${PROJECT_NAME})
ament_package()
