#include "test_support.h"
#include "HTap.h"
#include "HTap_internal.hpp"

#include <cstddef>
#include <cstdint>
#include <vector>

namespace
{

struct enum_state
{
    std::size_t callbacks;
    bool invalid_name;
    bool wrong_htap_flag;
};

void enum_callback(void *usr, const char *name, bool is_htap, bool is_used)
{
    enum_state *state = static_cast<enum_state *>(usr);
    ++state->callbacks;
    if(name == NULL || name[0] == '\0')
    {
        state->invalid_name = true;
        return;
    }
    if(is_htap != htap_internal::is_htap_name(name))
    {
        state->wrong_htap_flag = true;
    }
    (void)is_used;
}

} // namespace

void htap_test_api(void)
{
    const std::size_t storage_size = htap_netif_size();
    HTAP_CHECK(storage_size > 0);
    HTAP_CHECK(htap_netif_size() == storage_size);
    HTAP_CHECK(storage_size >= sizeof(htap_internal::frame_stage));

    std::vector<unsigned char> storage(storage_size + 16);
    std::uint8_t byte = 0;
    std::uint8_t buffer[64];

    HTAP_CHECK(htap_netif_connect(NULL, &storage[0]) == NULL);
    HTAP_CHECK(htap_netif_connect("", &storage[0]) == NULL);
    HTAP_CHECK(htap_netif_connect("zzhtapmissing", &storage[0]) == NULL);
    HTAP_CHECK(htap_netif_connect("__htap_unit_test_missing_adapter__", &storage[0]) == NULL);
    HTAP_CHECK(htap_netif_connect("zzhtapmissing", NULL) == NULL);

    HTAP_CHECK(htap_netif_send(NULL, &byte, 1) == 0);
    HTAP_CHECK(htap_netif_receive(NULL, buffer, sizeof(buffer)) == 0);
    HTAP_CHECK(htap_netif_receive_frame_length(NULL) == 0);
    HTAP_CHECK(!htap_netif_is_vaild(NULL));
    std::uint8_t mac[6] = { 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 };
    HTAP_CHECK(!htap_netif_get_mac_addr(NULL, mac));
    HTAP_CHECK(!htap_netif_get_mac_addr(NULL, NULL));
    HTAP_CHECK(!htap_netif_set_mac_addr(NULL, mac));
    HTAP_CHECK(!htap_netif_set_mac_addr(NULL, NULL));
    htap_netif_disconnect(NULL);

    enum_state state = { 0, false, false };
    const std::size_t count = htap_enum(enum_callback, &state);
    HTAP_CHECK(state.callbacks == count);
    HTAP_CHECK(!state.invalid_name);
    HTAP_CHECK(!state.wrong_htap_flag);

    enum_state no_callback = { 0, false, false };
    (void)htap_enum(NULL, &no_callback);
    HTAP_CHECK(no_callback.callbacks == 0);
}
