#include "HTap.h"

#include <stddef.h>

int main(void)
{
    (void)htap_enum(NULL, NULL);
    (void)htap_netif_size();
    (void)htap_netif_connect(NULL, NULL);
    (void)htap_netif_is_vaild(NULL);
    htap_netif_disconnect(NULL);
    (void)htap_netif_send(NULL, NULL, 0);
    (void)htap_netif_receive(NULL, NULL, 0);
    (void)htap_netif_receive_frame_length(NULL);
    (void)htap_netif_get_mac_addr(NULL, NULL);
    (void)htap_netif_set_mac_addr(NULL, NULL);
    return 0;
}
