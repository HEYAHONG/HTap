#ifndef HTAP_TEST_SUPPORT_H
#define HTAP_TEST_SUPPORT_H

extern int htap_test_checks;
extern int htap_test_failures;

void htap_test_report_failure(const char *expression, const char *file, int line);

#define HTAP_CHECK(expression) \
    do { \
        ++htap_test_checks; \
        if(!(expression)) { htap_test_report_failure(#expression, __FILE__, __LINE__); } \
    } while(0)

void htap_test_naming(void);
void htap_test_mac(void);
void htap_test_frame_stage(void);
void htap_test_api(void);

#endif
