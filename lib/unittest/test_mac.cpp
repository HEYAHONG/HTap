#include "test_support.h"
#include "HTap_internal.hpp"

void htap_test_mac(void)
{
    const std::uint8_t locally_administered_a[6] = { 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 };
    const std::uint8_t locally_administered_b[6] = { 0xCA, 0xC2, 0xA9, 0x95, 0xFE, 0x97 };
    const std::uint8_t globally_administered[6] = { 0x00, 0x11, 0x22, 0x33, 0x44, 0x55 };
    const std::uint8_t multicast[6] = { 0x01, 0x00, 0x00, 0x00, 0x00, 0x01 };
    const std::uint8_t broadcast[6] = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };
    const std::uint8_t all_zero[6] = { 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };

    HTAP_CHECK(htap_internal::is_valid_unicast_mac(locally_administered_a));
    HTAP_CHECK(htap_internal::is_valid_unicast_mac(locally_administered_b));
    HTAP_CHECK(htap_internal::is_valid_unicast_mac(globally_administered));
    HTAP_CHECK(!htap_internal::is_valid_unicast_mac(NULL));
    HTAP_CHECK(!htap_internal::is_valid_unicast_mac(multicast));
    HTAP_CHECK(!htap_internal::is_valid_unicast_mac(broadcast));
    HTAP_CHECK(!htap_internal::is_valid_unicast_mac(all_zero));

    HTAP_CHECK(htap_internal::is_locally_administered_unicast_mac(locally_administered_a));
    HTAP_CHECK(htap_internal::is_locally_administered_unicast_mac(locally_administered_b));
    HTAP_CHECK(!htap_internal::is_locally_administered_unicast_mac(globally_administered));
    HTAP_CHECK(!htap_internal::is_locally_administered_unicast_mac(NULL));
    HTAP_CHECK(!htap_internal::is_locally_administered_unicast_mac(multicast));
    HTAP_CHECK(!htap_internal::is_locally_administered_unicast_mac(broadcast));
    HTAP_CHECK(!htap_internal::is_locally_administered_unicast_mac(all_zero));
}
