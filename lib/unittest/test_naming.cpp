#include "test_support.h"
#include "HTap_internal.hpp"

void htap_test_naming(void)
{
    const char *valid_names[] = {
        "htap0",
        "htap1",
        "htap9",
        "htap10",
        "htap12345678901234567890"
    };
    for(std::size_t i = 0; i < sizeof(valid_names) / sizeof(valid_names[0]); ++i)
    {
        HTAP_CHECK(htap_internal::is_htap_name(valid_names[i]));
    }

    const char *invalid_names[] = {
        NULL,
        "",
        "htap",
        "htapX",
        "HTAP0",
        "xhtap0",
        "hatp0",
        "htap-1",
        "htap 0",
        "htap00",
        "htap01",
        "htap10x",
        "htap_0",
        "htap000"
    };
    for(std::size_t i = 0; i < sizeof(invalid_names) / sizeof(invalid_names[0]); ++i)
    {
        HTAP_CHECK(!htap_internal::is_htap_name(invalid_names[i]));
    }
}
