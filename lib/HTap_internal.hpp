#ifndef HTAP_INTERNAL_HPP
#define HTAP_INTERNAL_HPP

#include <cstddef>
#include <cstdint>
#include <cstring>

namespace htap_internal
{

static const std::size_t FRAME_BUFFER_SIZE = 65536u + 64u;

inline bool is_htap_name(const char *name)
{
    if(name == NULL)
    {
        return false;
    }
    if(name[0] != 'h' || name[1] != 't' || name[2] != 'a' || name[3] != 'p')
    {
        return false;
    }
    const char *digits = name + 4;
    if(digits[0] == '\0')
    {
        return false;
    }
    if(digits[0] == '0')
    {
        return digits[1] == '\0';
    }
    for(const char *p = digits; *p != '\0'; ++p)
    {
        if(*p < '0' || *p > '9')
        {
            return false;
        }
    }
    return true;
}

inline bool is_valid_unicast_mac(const std::uint8_t *mac)
{
    if(mac == NULL || (mac[0] & 0x01u) != 0)
    {
        return false;
    }
    bool nonzero = false;
    for(std::size_t i = 0; i < 6; ++i)
    {
        if(mac[i] != 0)
        {
            nonzero = true;
        }
    }
    return nonzero;
}

inline bool is_locally_administered_unicast_mac(const std::uint8_t *mac)
{
    if(!is_valid_unicast_mac(mac))
    {
        return false;
    }
    return (mac[0] & 0x02u) != 0;
}

struct frame_stage
{
    std::uint8_t data[FRAME_BUFFER_SIZE];
    std::size_t length;
    bool ready;
};

inline void frame_stage_clear(frame_stage *stage)
{
    if(stage == NULL)
    {
        return;
    }
    stage->length = 0;
    stage->ready = false;
}

inline bool frame_stage_put(frame_stage *stage, const std::uint8_t *data, std::size_t length)
{
    if(stage == NULL)
    {
        return false;
    }
    frame_stage_clear(stage);
    if(data == NULL || length == 0 || length > FRAME_BUFFER_SIZE)
    {
        return false;
    }
    std::memmove(stage->data, data, length);
    stage->length = length;
    stage->ready = true;
    return true;
}

inline std::size_t frame_stage_length(const frame_stage *stage)
{
    if(stage == NULL || !stage->ready)
    {
        return 0;
    }
    return stage->length;
}

inline std::size_t frame_stage_take(frame_stage *stage, std::uint8_t *buffer, std::size_t buffer_length)
{
    if(stage == NULL || buffer == NULL || !stage->ready || buffer_length < stage->length)
    {
        return 0;
    }
    const std::size_t length = stage->length;
    if(length != 0)
    {
        std::memcpy(buffer, stage->data, length);
    }
    frame_stage_clear(stage);
    return length;
}

} // namespace htap_internal

#endif
