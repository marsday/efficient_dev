#include <gtest/gtest.h>

#include "grimlock_common_cpp/sub.hpp"

TEST(Sub, PreservesOperandOrder)
{
  EXPECT_DOUBLE_EQ(grimlock_common_cpp::sub(2.0, 5.0), -3.0);
}

TEST(Sub, SubtractsNegativeFractions)
{
  EXPECT_DOUBLE_EQ(grimlock_common_cpp::sub(0.25, -1.5), 1.75);
}
