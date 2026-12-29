#include "test_support.h"

#include <cstdio>

int htap_test_checks = 0;
int htap_test_failures = 0;

void htap_test_report_failure(const char *expression, const char *file, int line)
{
    ++htap_test_failures;
    std::printf("FAIL %s:%d: %s\n", file, line, expression);
    std::fflush(stdout);
}
