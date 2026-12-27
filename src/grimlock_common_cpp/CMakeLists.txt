cmake_minimum_required(VERSION 3.8)
project(grimlock_common_cpp LANGUAGES CXX)

find_package(ament_cmake REQUIRED)
option(GRIMLOCK_ARM "Build for ARM" OFF)

add_library(${PROJECT_NAME} SHARED src/sub.cpp)
target_compile_definitions(${PROJECT_NAME} PRIVATE GRIMLOCK_ARM=$<BOOL:${GRIMLOCK_ARM}>)
target_include_directories(${PROJECT_NAME} PUBLIC
  $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
  $<INSTALL_INTERFACE:include/${PROJECT_NAME}>
)

install(DIRECTORY include/ DESTINATION include/${PROJECT_NAME})
install(TARGETS ${PROJECT_NAME}
  EXPORT export_${PROJECT_NAME}
  LIBRARY DESTINATION lib
)
ament_export_targets(export_${PROJECT_NAME} HAS_LIBRARY_TARGET)

if(BUILD_TESTING)
  find_package(ament_cmake_gtest REQUIRED)
  ament_add_gtest(test_sub test/test_sub.cpp)
  target_link_libraries(test_sub ${PROJECT_NAME})
endif()

ament_package()
