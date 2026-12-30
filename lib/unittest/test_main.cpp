#include "test_support.h"

#include <cstdio>
#include <cstring>

int main(int argc, char **argv)
{
    bool selected = false;
    if(argc <= 1)
    {
        htap_test_naming();
        htap_test_mac();
        htap_test_frame_stage();
        htap_test_api();
        selected = true;
    }
    else
    {
        if(std::strcmp(argv[1], "naming") == 0)
        {
            htap_test_naming();
            selected = true;
        }
        if(std::strcmp(argv[1], "mac") == 0)
        {
            htap_test_mac();
            selected = true;
        }
        if(std::strcmp(argv[1], "frame_stage") == 0)
        {
            htap_test_frame_stage();
            selected = true;
        }
        if(std::strcmp(argv[1], "api") == 0)
        {
            htap_test_api();
            selected = true;
        }
    }

    if(!selected)
    {
        std::printf("Usage: %s [naming|mac|frame_stage|api]\n", argc > 0 ? argv[0] : "htap_unittest");
        return 1;
    }

    std::printf("checks=%d failures=%d\n", htap_test_checks, htap_test_failures);
    return (htap_test_checks > 0 && htap_test_failures == 0) ? 0 : 1;
}
