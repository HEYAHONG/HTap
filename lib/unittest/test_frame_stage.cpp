#include "test_support.h"
#include "HTap_internal.hpp"

#include <cstring>
#include <vector>

void htap_test_frame_stage(void)
{
    htap_internal::frame_stage stage;
    std::memset(&stage, 0, sizeof(stage));
    htap_internal::frame_stage_clear(&stage);
    HTAP_CHECK(htap_internal::frame_stage_length(&stage) == 0);

    std::vector<std::uint8_t> data(htap_internal::FRAME_BUFFER_SIZE + 1);
    for(std::size_t i = 0; i < data.size(); ++i)
    {
        data[i] = static_cast<std::uint8_t>(i & 0xFFu);
    }

    HTAP_CHECK(htap_internal::frame_stage_put(&stage, &data[0], 100));
    HTAP_CHECK(htap_internal::frame_stage_length(&stage) == 100);

    std::uint8_t output[128];
    std::memset(output, 0, sizeof(output));
    HTAP_CHECK(htap_internal::frame_stage_take(&stage, output, 99) == 0);
    HTAP_CHECK(htap_internal::frame_stage_length(&stage) == 100);
    HTAP_CHECK(htap_internal::frame_stage_take(&stage, NULL, 128) == 0);
    HTAP_CHECK(htap_internal::frame_stage_length(&stage) == 100);

    HTAP_CHECK(htap_internal::frame_stage_take(&stage, output, sizeof(output)) == 100);
    HTAP_CHECK(std::memcmp(output, &data[0], 100) == 0);
    HTAP_CHECK(htap_internal::frame_stage_length(&stage) == 0);
    HTAP_CHECK(htap_internal::frame_stage_take(&stage, output, sizeof(output)) == 0);

    HTAP_CHECK(!htap_internal::frame_stage_put(&stage, NULL, 10));
    HTAP_CHECK(!htap_internal::frame_stage_put(&stage, &data[0], 0));
    HTAP_CHECK(!htap_internal::frame_stage_put(&stage, &data[0], htap_internal::FRAME_BUFFER_SIZE + 1));
    HTAP_CHECK(htap_internal::frame_stage_length(&stage) == 0);

    HTAP_CHECK(htap_internal::frame_stage_put(&stage, &data[0], htap_internal::FRAME_BUFFER_SIZE));
    HTAP_CHECK(htap_internal::frame_stage_length(&stage) == htap_internal::FRAME_BUFFER_SIZE);
    std::vector<std::uint8_t> exact(htap_internal::FRAME_BUFFER_SIZE);
    HTAP_CHECK(htap_internal::frame_stage_take(&stage, &exact[0], exact.size()) == exact.size());
    HTAP_CHECK(std::memcmp(&exact[0], &data[0], exact.size()) == 0);
}
