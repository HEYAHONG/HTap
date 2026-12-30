#include "HTap.h"
#include "HTap_internal.hpp"

#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cwchar>
#include <string>
#include <vector>
#include <algorithm>

#if defined(_WIN32) || defined(__CYGWIN__) || defined(__MSYS__)
#define HTAP_PLATFORM_WINDOWS 1
#elif defined(__linux__)
#define HTAP_PLATFORM_LINUX 1
#else
#error "HTap supports Windows and Linux only"
#endif

#ifdef HTAP_PLATFORM_WINDOWS

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0601
#endif

#include <windows.h>
#include <winioctl.h>
#include <setupapi.h>
#include <winreg.h>

/* dist.win7 and dist.win10 ship the same TAP-Windows IOCTL definitions. */
#include "../drv/win32/dist.win10/include/tap-windows.h"

#else

#include <cerrno>
#include <dirent.h>
#include <fcntl.h>
#include <linux/if_arp.h>
#include <linux/if.h>
#include <linux/if_tun.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/ioctl.h>
#include <unistd.h>

#endif

struct htap_netif
{
#ifdef HTAP_PLATFORM_WINDOWS
    HANDLE device_handle;
    HANDLE read_event;
    OVERLAPPED read_overlapped;
    bool read_pending;
    wchar_t device_guid[64];
#else
    int fd;
    char name[IFNAMSIZ];
#endif
    htap_internal::frame_stage rx;
};

namespace
{

static htap_netif_t *htap_align_netif(void *buffer)
{
    if(buffer == NULL)
    {
        return NULL;
    }
    const std::size_t alignment = alignof(htap_netif_t);
    std::uintptr_t address = reinterpret_cast<std::uintptr_t>(buffer);
    if(alignment > 1)
    {
        const std::uintptr_t mask = static_cast<std::uintptr_t>(alignment - 1);
        address = (address + mask) & ~mask;
    }
    return reinterpret_cast<htap_netif_t *>(address);
}

} // namespace

extern "C" std::size_t htap_netif_size(void)
{
    return sizeof(htap_netif_t) + alignof(htap_netif_t) - 1;
}

#ifdef HTAP_PLATFORM_WINDOWS

namespace
{

static const GUID HTAP_GUID_DEVCLASS_NET = {
    0x4d36e972,
    0xe325,
    0x11ce,
    { 0xbf, 0xc1, 0x08, 0x00, 0x2b, 0xe1, 0x03, 0x18 }
};

struct htap_win_adapter
{
    std::string name;
    std::wstring guid;
    std::wstring device_path;
};

static bool htap_wide_to_utf8(const std::wstring &input, std::string &output)
{
    output.clear();
    if(input.empty())
    {
        return false;
    }
    const int input_length = static_cast<int>(input.size());
    const int length = WideCharToMultiByte(CP_UTF8, 0, input.c_str(), input_length, NULL, 0, NULL, NULL);
    if(length <= 0)
    {
        return false;
    }
    output.assign(static_cast<std::size_t>(length), '\0');
    if(WideCharToMultiByte(CP_UTF8, 0, input.c_str(), input_length, &output[0], length, NULL, NULL) <= 0)
    {
        output.clear();
        return false;
    }
    return true;
}

static bool htap_reg_query_string_w(HKEY key, const wchar_t *value_name, std::wstring &output)
{
    output.clear();
    DWORD type = 0;
    DWORD size = 0;
    if(RegQueryValueExW(key, value_name, NULL, &type, NULL, &size) != ERROR_SUCCESS)
    {
        return false;
    }
    if((type != REG_SZ && type != REG_EXPAND_SZ) || size == 0 || (size % sizeof(wchar_t)) != 0)
    {
        return false;
    }
    std::vector<wchar_t> buffer(size / sizeof(wchar_t) + 1, L'\0');
    if(RegQueryValueExW(key, value_name, NULL, &type, reinterpret_cast<LPBYTE>(&buffer[0]), &size) != ERROR_SUCCESS)
    {
        return false;
    }
    buffer.back() = L'\0';
    output.assign(&buffer[0]);
    return !output.empty();
}

static bool htap_reg_query_value_raw(HKEY key, const wchar_t *value_name, DWORD &type,
                                     std::vector<BYTE> &data, DWORD &query_error)
{
    data.clear();
    type = 0;
    query_error = ERROR_SUCCESS;
    DWORD size = 0;
    query_error = RegQueryValueExW(key, value_name, NULL, &type, NULL, &size);
    if(query_error != ERROR_SUCCESS)
    {
        return false;
    }
    data.resize(size);
    if(size != 0)
    {
        query_error = RegQueryValueExW(key, value_name, NULL, &type, &data[0], &size);
        if(query_error != ERROR_SUCCESS)
        {
            data.clear();
            type = 0;
            return false;
        }
        data.resize(size);
    }
    return true;
}

static bool htap_win_wchar_equal_icase(const wchar_t *left, const wchar_t *right)
{
    while(*left != L'\0' && *right != L'\0')
    {
        wchar_t l = *left;
        wchar_t r = *right;
        if(l >= L'A' && l <= L'Z') { l = static_cast<wchar_t>(l + (L'a' - L'A')); }
        if(r >= L'A' && r <= L'Z') { r = static_cast<wchar_t>(r + (L'a' - L'A')); }
        if(l != r)
        {
            return false;
        }
        ++left;
        ++right;
    }
    return *left == L'\0' && *right == L'\0';
}

static bool htap_win_wchar_prefix_icase(const wchar_t *text, const wchar_t *prefix)
{
    while(*prefix != L'\0')
    {
        wchar_t l = *text;
        wchar_t r = *prefix;
        if(l >= L'A' && l <= L'Z') { l = static_cast<wchar_t>(l + (L'a' - L'A')); }
        if(r >= L'A' && r <= L'Z') { r = static_cast<wchar_t>(r + (L'a' - L'A')); }
        if(l != r)
        {
            return false;
        }
        ++text;
        ++prefix;
    }
    return true;
}

static bool htap_win_hardware_id_is_tap(const wchar_t *hardware_id)
{
    const wchar_t *id = hardware_id;
    if(htap_win_wchar_prefix_icase(id, L"root\\"))
    {
        id += 5;
    }
    if(!htap_win_wchar_prefix_icase(id, L"tap"))
    {
        return false;
    }
    id += 3;
    if(*id == L'\0')
    {
        return false;
    }
    while(*id >= L'0' && *id <= L'9')
    {
        ++id;
    }
    return *id == L'\0';
}

static bool htap_win_hardware_ids_contain_tap(const wchar_t *ids, DWORD type)
{
    if(type == REG_SZ)
    {
        return htap_win_hardware_id_is_tap(ids);
    }
    if(type == REG_MULTI_SZ)
    {
        const wchar_t *id = ids;
        while(*id != L'\0')
        {
            if(htap_win_hardware_id_is_tap(id))
            {
                return true;
            }
            id += std::wcslen(id) + 1;
        }
    }
    return false;
}

static bool htap_win_collect_adapters(std::vector<htap_win_adapter> &adapters)
{
    adapters.clear();
    HDEVINFO devices = SetupDiGetClassDevsW(&HTAP_GUID_DEVCLASS_NET, NULL, NULL, DIGCF_PRESENT);
    if(devices == INVALID_HANDLE_VALUE)
    {
        return false;
    }

    DWORD index = 0;
    for(;;)
    {
        SP_DEVINFO_DATA device_info;
        std::memset(&device_info, 0, sizeof(device_info));
        device_info.cbSize = sizeof(device_info);
        if(!SetupDiEnumDeviceInfo(devices, index, &device_info))
        {
            if(GetLastError() == ERROR_NO_MORE_ITEMS)
            {
                break;
            }
            ++index;
            continue;
        }
        ++index;

        wchar_t hardware_ids[1024];
        DWORD property_type = 0;
        DWORD required = 0;
        std::memset(hardware_ids, 0, sizeof(hardware_ids));
        if(!SetupDiGetDeviceRegistryPropertyW(devices, &device_info, SPDRP_HARDWAREID,
                                              &property_type, reinterpret_cast<PBYTE>(hardware_ids),
                                              sizeof(hardware_ids), &required))
        {
            continue;
        }
        if(!htap_win_hardware_ids_contain_tap(hardware_ids, property_type))
        {
            continue;
        }

        HKEY driver_key = SetupDiOpenDevRegKey(devices, &device_info, DICS_FLAG_GLOBAL, 0, DIREG_DRV, KEY_READ);
        if(driver_key == INVALID_HANDLE_VALUE)
        {
            continue;
        }
        std::wstring guid;
        const bool has_guid = htap_reg_query_string_w(driver_key, L"NetCfgInstanceId", guid);
        RegCloseKey(driver_key);
        if(!has_guid || guid.empty())
        {
            continue;
        }

        const std::wstring connection_key_path =
            L"SYSTEM\\CurrentControlSet\\Control\\Network\\{4D36E972-E325-11CE-BFC1-08002BE10318}\\" +
            guid + L"\\Connection";
        HKEY connection_key = NULL;
        if(RegOpenKeyExW(HKEY_LOCAL_MACHINE, connection_key_path.c_str(), 0, KEY_READ, &connection_key) != ERROR_SUCCESS)
        {
            continue;
        }
        std::wstring connection_name;
        const bool has_name = htap_reg_query_string_w(connection_key, L"Name", connection_name);
        RegCloseKey(connection_key);
        if(!has_name || connection_name.empty())
        {
            continue;
        }

        htap_win_adapter adapter;
        if(!htap_wide_to_utf8(connection_name, adapter.name) || adapter.name.empty())
        {
            continue;
        }
        adapter.guid = guid;
        adapter.device_path = L"\\\\.\\Global\\" + guid + L".tap";
        adapters.push_back(adapter);
    }

    SetupDiDestroyDeviceInfoList(devices);
    return true;
}

static bool htap_win_utf8_name_equal(const std::string &left, const char *right)
{
    if(right == NULL || left.size() != std::strlen(right))
    {
        return false;
    }
    for(std::size_t i = 0; i < left.size(); ++i)
    {
        unsigned char l = static_cast<unsigned char>(left[i]);
        unsigned char r = static_cast<unsigned char>(right[i]);
        if(l >= 'A' && l <= 'Z') { l = static_cast<unsigned char>(l + ('a' - 'A')); }
        if(r >= 'A' && r <= 'Z') { r = static_cast<unsigned char>(r + ('a' - 'A')); }
        if(l != r)
        {
            return false;
        }
    }
    return true;
}

static bool htap_win_device_is_used(const std::wstring &device_path)
{
    HANDLE handle = CreateFileW(device_path.c_str(), GENERIC_READ | GENERIC_WRITE, 0, NULL,
                                OPEN_EXISTING, FILE_ATTRIBUTE_SYSTEM | FILE_FLAG_OVERLAPPED, NULL);
    if(handle != INVALID_HANDLE_VALUE)
    {
        CloseHandle(handle);
        return false;
    }
    return true;
}

static bool htap_win_ioctl(HANDLE device, DWORD code, void *input, DWORD input_size,
                           void *output, DWORD output_size, DWORD *returned)
{
    HANDLE event_handle = CreateEventW(NULL, TRUE, FALSE, NULL);
    if(event_handle == NULL)
    {
        return false;
    }

    OVERLAPPED overlapped;
    std::memset(&overlapped, 0, sizeof(overlapped));
    overlapped.hEvent = event_handle;
    DWORD bytes = 0;
    BOOL ok = DeviceIoControl(device, code, input, input_size, output, output_size, &bytes, &overlapped);
    if(!ok)
    {
        const DWORD error = GetLastError();
        if(error == ERROR_IO_PENDING)
        {
            if(WaitForSingleObject(event_handle, INFINITE) == WAIT_OBJECT_0)
            {
                ok = GetOverlappedResult(device, &overlapped, &bytes, FALSE);
            }
        }
    }
    CloseHandle(event_handle);
    if(ok && returned != NULL)
    {
        *returned = bytes;
    }
    return ok != FALSE;
}

static bool htap_win_set_media_status(htap_netif_t *netif, bool connected)
{
    DWORD status = connected ? 1u : 0u;
    DWORD returned = 0;
    return htap_win_ioctl(netif->device_handle, TAP_WIN_IOCTL_SET_MEDIA_STATUS,
                          &status, sizeof(status), &status, sizeof(status), &returned);
}

static void htap_win_close_connection(htap_netif_t *netif)
{
    if(netif == NULL)
    {
        return;
    }
    if(netif->device_handle != NULL)
    {
        if(netif->read_pending)
        {
            CancelIoEx(netif->device_handle, &netif->read_overlapped);
            DWORD bytes = 0;
            GetOverlappedResult(netif->device_handle, &netif->read_overlapped, &bytes, TRUE);
            netif->read_pending = false;
        }
        CloseHandle(netif->device_handle);
        netif->device_handle = NULL;
    }
    if(netif->read_event != NULL)
    {
        CloseHandle(netif->read_event);
        netif->read_event = NULL;
    }
    htap_internal::frame_stage_clear(&netif->rx);
}

static bool htap_win_open_connection(htap_netif_t *netif, const std::wstring &guid)
{
    if(netif == NULL || guid.empty())
    {
        return false;
    }
    const std::wstring device_path = L"\\\\.\\Global\\" + guid + L".tap";
    HANDLE device_handle = CreateFileW(device_path.c_str(),
                                       GENERIC_READ | GENERIC_WRITE, 0, NULL,
                                       OPEN_EXISTING, FILE_ATTRIBUTE_SYSTEM | FILE_FLAG_OVERLAPPED, NULL);
    if(device_handle == INVALID_HANDLE_VALUE)
    {
        return false;
    }

    HANDLE read_event = CreateEventW(NULL, TRUE, FALSE, NULL);
    if(read_event == NULL)
    {
        CloseHandle(device_handle);
        return false;
    }

    std::memset(netif, 0, sizeof(*netif));
    netif->device_handle = device_handle;
    netif->read_event = read_event;
    netif->read_pending = false;
    std::wcsncpy(netif->device_guid, guid.c_str(), sizeof(netif->device_guid) / sizeof(netif->device_guid[0]) - 1);
    netif->device_guid[sizeof(netif->device_guid) / sizeof(netif->device_guid[0]) - 1] = L'\0';
    htap_internal::frame_stage_clear(&netif->rx);

    if(!htap_win_set_media_status(netif, true))
    {
        CloseHandle(read_event);
        CloseHandle(device_handle);
        std::memset(netif, 0, sizeof(*netif));
        return false;
    }
    return true;
}

static int htap_win_poll_frame(htap_netif_t *netif)
{
    if(htap_internal::frame_stage_length(&netif->rx) != 0)
    {
        return 1;
    }
    if(netif->device_handle == NULL || netif->read_event == NULL)
    {
        return 0;
    }

    if(!netif->read_pending)
    {
        ResetEvent(netif->read_event);
        std::memset(&netif->read_overlapped, 0, sizeof(netif->read_overlapped));
        netif->read_overlapped.hEvent = netif->read_event;
        DWORD bytes = 0;
        const BOOL ok = ReadFile(netif->device_handle, netif->rx.data,
                                 static_cast<DWORD>(htap_internal::FRAME_BUFFER_SIZE),
                                 &bytes, &netif->read_overlapped);
        if(ok)
        {
            if(bytes == 0)
            {
                return 0;
            }
            return htap_internal::frame_stage_put(&netif->rx, netif->rx.data, bytes) ? 1 : 0;
        }
        if(GetLastError() == ERROR_IO_PENDING)
        {
            netif->read_pending = true;
        }
        return 0;
    }

    if(WaitForSingleObject(netif->read_event, 0) != WAIT_OBJECT_0)
    {
        return 0;
    }
    DWORD bytes = 0;
    const BOOL ok = GetOverlappedResult(netif->device_handle, &netif->read_overlapped, &bytes, FALSE);
    netif->read_pending = false;
    if(ok && bytes != 0)
    {
        return htap_internal::frame_stage_put(&netif->rx, netif->rx.data, bytes) ? 1 : 0;
    }
    return 0;
}

static std::wstring htap_win_mac_to_network_address(const uint8_t hw_mac_addr[6])
{
    static const wchar_t hex_digits[] = L"0123456789ABCDEF";
    wchar_t buffer[13];
    for(std::size_t i = 0; i < 6; ++i)
    {
        buffer[i * 2] = hex_digits[(hw_mac_addr[i] >> 4) & 0x0Fu];
        buffer[i * 2 + 1] = hex_digits[hw_mac_addr[i] & 0x0Fu];
    }
    buffer[12] = L'\0';
    return std::wstring(buffer);
}

static bool htap_win_find_device_by_guid(const std::wstring &guid, HDEVINFO &devices,
                                         SP_DEVINFO_DATA &device_info, HKEY &driver_key)
{
    devices = SetupDiGetClassDevsW(&HTAP_GUID_DEVCLASS_NET, NULL, NULL, DIGCF_PRESENT);
    driver_key = NULL;
    if(devices == INVALID_HANDLE_VALUE)
    {
        return false;
    }

    DWORD index = 0;
    for(;;)
    {
        SP_DEVINFO_DATA current;
        std::memset(&current, 0, sizeof(current));
        current.cbSize = sizeof(current);
        if(!SetupDiEnumDeviceInfo(devices, index, &current))
        {
            if(GetLastError() == ERROR_NO_MORE_ITEMS)
            {
                break;
            }
            ++index;
            continue;
        }
        ++index;

        HKEY key = SetupDiOpenDevRegKey(devices, &current, DICS_FLAG_GLOBAL, 0,
                                        DIREG_DRV, KEY_READ | KEY_SET_VALUE);
        if(key == INVALID_HANDLE_VALUE)
        {
            continue;
        }
        std::wstring current_guid;
        const bool match = htap_reg_query_string_w(key, L"NetCfgInstanceId", current_guid) &&
                           htap_win_wchar_equal_icase(current_guid.c_str(), guid.c_str());
        if(match)
        {
            device_info = current;
            driver_key = key;
            return true;
        }
        RegCloseKey(key);
    }
    SetupDiDestroyDeviceInfoList(devices);
    devices = INVALID_HANDLE_VALUE;
    return false;
}

static bool htap_win_restart_device(HDEVINFO devices, SP_DEVINFO_DATA *device_info)
{
    if(devices == INVALID_HANDLE_VALUE || device_info == NULL)
    {
        return false;
    }
    SP_PROPCHANGE_PARAMS change;
    std::memset(&change, 0, sizeof(change));
    change.ClassInstallHeader.cbSize = sizeof(SP_CLASSINSTALL_HEADER);
    change.ClassInstallHeader.InstallFunction = DIF_PROPERTYCHANGE;
    change.StateChange = DICS_PROPCHANGE;
    change.Scope = DICS_FLAG_CONFIGSPECIFIC;
    change.HwProfile = 0;
    if(!SetupDiSetClassInstallParams(devices, device_info, &change.ClassInstallHeader, sizeof(change)))
    {
        return false;
    }
    return SetupDiCallClassInstaller(DIF_PROPERTYCHANGE, devices, device_info) != FALSE;
}

static bool htap_win_restore_network_address(HKEY driver_key, bool had_value, DWORD type,
                                             const std::vector<BYTE> &data)
{
    if(driver_key == NULL)
    {
        return false;
    }
    LONG result = ERROR_SUCCESS;
    if(had_value)
    {
        const BYTE *data_pointer = data.empty() ? NULL : &data[0];
        result = RegSetValueExW(driver_key, L"NetworkAddress", 0, type, data_pointer,
                                static_cast<DWORD>(data.size()));
    }
    else
    {
        result = RegDeleteValueW(driver_key, L"NetworkAddress");
    }
    return result == ERROR_SUCCESS;
}

} // namespace

extern "C" std::size_t htap_enum(htap_enum_callback_t cb, void *usr)
{
    std::vector<htap_win_adapter> adapters;
    if(!htap_win_collect_adapters(adapters))
    {
        return 0;
    }
    for(std::size_t i = 0; i < adapters.size(); ++i)
    {
        if(cb != NULL)
        {
            const bool is_used = htap_win_device_is_used(adapters[i].device_path);
            cb(usr, adapters[i].name.c_str(),
               htap_internal::is_htap_name(adapters[i].name.c_str()), is_used);
        }
    }
    return adapters.size();
}

extern "C" htap_netif_t *htap_netif_connect(const char *htap_netif_name, void *htap_netif_buffer)
{
    if(htap_netif_name == NULL || htap_netif_name[0] == '\0' || htap_netif_buffer == NULL)
    {
        return NULL;
    }

    std::vector<htap_win_adapter> adapters;
    if(!htap_win_collect_adapters(adapters))
    {
        return NULL;
    }

    for(std::size_t i = 0; i < adapters.size(); ++i)
    {
        if(!htap_win_utf8_name_equal(adapters[i].name, htap_netif_name))
        {
            continue;
        }

        htap_netif_t *netif = htap_align_netif(htap_netif_buffer);
        if(htap_win_open_connection(netif, adapters[i].guid))
        {
            return netif;
        }
    }
    return NULL;
}

extern "C" bool htap_netif_is_vaild(htap_netif_t *htap_netif)
{
    if(htap_netif == NULL)
    {
        return false;
    }
    return htap_netif->device_handle != NULL &&
           htap_netif->device_handle != INVALID_HANDLE_VALUE &&
           htap_netif->read_event != NULL &&
           htap_netif->device_guid[0] != L'\0';
}

extern "C" void htap_netif_disconnect(htap_netif_t *htap_netif)
{
    if(htap_netif == NULL)
    {
        return;
    }
    htap_win_close_connection(htap_netif);
    htap_netif->device_guid[0] = L'\0';
}

extern "C" bool htap_netif_get_mac_addr(htap_netif_t *htap_netif, uint8_t hw_mac_addr[6])
{
    if(htap_netif == NULL || hw_mac_addr == NULL || !htap_netif_is_vaild(htap_netif))
    {
        return false;
    }
    uint8_t buffer[6] = { 0, 0, 0, 0, 0, 0 };
    DWORD returned = 0;
    if(!htap_win_ioctl(htap_netif->device_handle, TAP_WIN_IOCTL_GET_MAC,
                       buffer, sizeof(buffer), buffer, sizeof(buffer), &returned))
    {
        return false;
    }
    if(returned < sizeof(buffer))
    {
        return false;
    }
    std::memcpy(hw_mac_addr, buffer, sizeof(buffer));
    return true;
}

extern "C" bool htap_netif_set_mac_addr(htap_netif_t *htap_netif, const uint8_t hw_mac_addr[6])
{
    if(htap_netif == NULL || hw_mac_addr == NULL || !htap_netif_is_vaild(htap_netif))
    {
        return false;
    }

    uint8_t current_mac[6];
    if(htap_netif_get_mac_addr(htap_netif, current_mac) &&
       std::memcmp(current_mac, hw_mac_addr, 6) == 0)
    {
        return true;
    }
    if(!htap_internal::is_locally_administered_unicast_mac(hw_mac_addr))
    {
        return false;
    }

    const std::wstring guid(htap_netif->device_guid);
    if(guid.empty())
    {
        return false;
    }

    HDEVINFO devices = INVALID_HANDLE_VALUE;
    SP_DEVINFO_DATA device_info;
    std::memset(&device_info, 0, sizeof(device_info));
    HKEY driver_key = NULL;
    if(!htap_win_find_device_by_guid(guid, devices, device_info, driver_key))
    {
        return false;
    }

    DWORD previous_network_type = 0;
    DWORD previous_network_query_error = ERROR_SUCCESS;
    std::vector<BYTE> previous_network_data;
    const bool had_previous = htap_reg_query_value_raw(driver_key, L"NetworkAddress",
                                                       previous_network_type, previous_network_data,
                                                       previous_network_query_error);
    if(!had_previous && previous_network_query_error != ERROR_FILE_NOT_FOUND)
    {
        RegCloseKey(driver_key);
        SetupDiDestroyDeviceInfoList(devices);
        return false;
    }
    const std::wstring network_address = htap_win_mac_to_network_address(hw_mac_addr);
    const DWORD network_address_size = static_cast<DWORD>((network_address.size() + 1) * sizeof(wchar_t));
    bool result = false;

    if(RegSetValueExW(driver_key, L"NetworkAddress", 0, REG_SZ,
                      reinterpret_cast<const BYTE *>(network_address.c_str()),
                      network_address_size) == ERROR_SUCCESS)
    {
        htap_win_close_connection(htap_netif);
        if(htap_win_restart_device(devices, &device_info))
        {
            for(int attempt = 0; attempt < 100; ++attempt)
            {
                if(htap_win_open_connection(htap_netif, guid))
                {
                    uint8_t readback[6];
                    if(htap_netif_get_mac_addr(htap_netif, readback) &&
                       std::memcmp(readback, hw_mac_addr, 6) == 0)
                    {
                        result = true;
                        break;
                    }
                    htap_win_close_connection(htap_netif);
                }
                Sleep(100);
            }
        }
        if(!result)
        {
            const bool restored = htap_win_restore_network_address(driver_key, had_previous,
                                                                   previous_network_type,
                                                                   previous_network_data);
            if(restored)
            {
                htap_win_restart_device(devices, &device_info);
            }
            for(int attempt = 0; attempt < 100; ++attempt)
            {
                if(htap_win_open_connection(htap_netif, guid))
                {
                    break;
                }
                Sleep(100);
            }
        }
    }

    RegCloseKey(driver_key);
    SetupDiDestroyDeviceInfoList(devices);
    return result;
}

extern "C" std::size_t htap_netif_send(htap_netif_t *htap_netif, const uint8_t *buffer, size_t buffer_length)
{
    if(htap_netif == NULL || htap_netif->device_handle == NULL || buffer == NULL ||
       buffer_length == 0 || buffer_length > 0xFFFFFFFFu)
    {
        return 0;
    }
    HANDLE event_handle = CreateEventW(NULL, TRUE, FALSE, NULL);
    if(event_handle == NULL)
    {
        return 0;
    }

    OVERLAPPED overlapped;
    std::memset(&overlapped, 0, sizeof(overlapped));
    overlapped.hEvent = event_handle;
    DWORD written = 0;
    BOOL ok = WriteFile(htap_netif->device_handle, buffer, static_cast<DWORD>(buffer_length),
                        &written, &overlapped);
    if(!ok)
    {
        const DWORD error = GetLastError();
        if(error == ERROR_IO_PENDING)
        {
            if(WaitForSingleObject(event_handle, INFINITE) == WAIT_OBJECT_0)
            {
                ok = GetOverlappedResult(htap_netif->device_handle, &overlapped, &written, FALSE);
            }
        }
    }
    CloseHandle(event_handle);
    return ok ? static_cast<std::size_t>(written) : 0;
}

extern "C" std::size_t htap_netif_receive_frame_length(htap_netif_t *htap_netif)
{
    if(htap_netif == NULL)
    {
        return 0;
    }
    htap_win_poll_frame(htap_netif);
    return htap_internal::frame_stage_length(&htap_netif->rx);
}

extern "C" std::size_t htap_netif_receive(htap_netif_t *htap_netif, uint8_t *buffer, size_t buffer_length)
{
    if(htap_netif == NULL || buffer == NULL || buffer_length == 0)
    {
        return 0;
    }
    if(htap_internal::frame_stage_length(&htap_netif->rx) == 0)
    {
        htap_win_poll_frame(htap_netif);
    }
    return htap_internal::frame_stage_take(&htap_netif->rx, buffer, buffer_length);
}

#else

namespace
{

static bool htap_linux_read_tun_flags(const char *name, unsigned int &flags)
{
    char path[64];
    const int written = std::snprintf(path, sizeof(path), "/sys/class/net/%s/tun_flags", name);
    if(written <= 0 || static_cast<std::size_t>(written) >= sizeof(path))
    {
        return false;
    }
    FILE *file = std::fopen(path, "r");
    if(file == NULL)
    {
        return false;
    }
    char line[64];
    const bool ok = std::fgets(line, sizeof(line), file) != NULL;
    std::fclose(file);
    if(!ok)
    {
        return false;
    }
    char *end = NULL;
    errno = 0;
    const unsigned long value = std::strtoul(line, &end, 0);
    if(end == line || errno != 0)
    {
        return false;
    }
    flags = static_cast<unsigned int>(value);
    return true;
}

static bool htap_linux_flags_are_tap(unsigned int flags)
{
    return (flags & static_cast<unsigned int>(TUN_TYPE_MASK)) ==
           static_cast<unsigned int>(TUN_TAP_DEV);
}

static bool htap_linux_tap_in_use(const char *name, unsigned int device_flags)
{
    int open_flags = O_RDWR | O_NONBLOCK;
#ifdef O_CLOEXEC
    open_flags |= O_CLOEXEC;
#endif
    int fd = open("/dev/net/tun", open_flags);
    if(fd < 0)
    {
        return false;
    }

    struct ifreq ifr;
    std::memset(&ifr, 0, sizeof(ifr));
    std::strncpy(ifr.ifr_name, name, IFNAMSIZ - 1);
    int request_flags = IFF_TAP;
    if(device_flags & IFF_NO_PI) { request_flags |= IFF_NO_PI; }
    if(device_flags & IFF_MULTI_QUEUE) { request_flags |= IFF_MULTI_QUEUE; }
    if(device_flags & IFF_VNET_HDR) { request_flags |= IFF_VNET_HDR; }
    if(device_flags & IFF_ONE_QUEUE) { request_flags |= IFF_ONE_QUEUE; }
    ifr.ifr_flags = static_cast<short>(request_flags);

    const int result = ioctl(fd, TUNSETIFF, &ifr);
    const int saved_errno = errno;
    close(fd);
    if(result == 0)
    {
        return false;
    }
    return saved_errno == EBUSY;
}

static int htap_linux_poll_frame(htap_netif_t *netif)
{
    if(htap_internal::frame_stage_length(&netif->rx) != 0)
    {
        return 1;
    }
    if(netif->fd < 0)
    {
        return 0;
    }
    ssize_t received = -1;
    do
    {
        received = read(netif->fd, netif->rx.data, htap_internal::FRAME_BUFFER_SIZE);
    } while(received < 0 && errno == EINTR);
    if(received <= 0)
    {
        return 0;
    }
    return htap_internal::frame_stage_put(&netif->rx, netif->rx.data, static_cast<std::size_t>(received)) ? 1 : 0;
}

} // namespace

extern "C" std::size_t htap_enum(htap_enum_callback_t cb, void *usr)
{
    DIR *directory = opendir("/sys/class/net");
    if(directory == NULL)
    {
        return 0;
    }

    std::vector<std::string> tap_names;
    struct dirent *entry = NULL;
    while((entry = readdir(directory)) != NULL)
    {
        if(std::strcmp(entry->d_name, ".") == 0 || std::strcmp(entry->d_name, "..") == 0)
        {
            continue;
        }
        if(std::strlen(entry->d_name) >= IFNAMSIZ)
        {
            continue;
        }
        unsigned int flags = 0;
        if(!htap_linux_read_tun_flags(entry->d_name, flags) || !htap_linux_flags_are_tap(flags))
        {
            continue;
        }
        tap_names.push_back(entry->d_name);
    }
    closedir(directory);

    std::sort(tap_names.begin(), tap_names.end());
    for(std::size_t i = 0; i < tap_names.size(); ++i)
    {
        if(cb != NULL)
        {
            unsigned int flags = 0;
            htap_linux_read_tun_flags(tap_names[i].c_str(), flags);
            const bool is_used = htap_linux_tap_in_use(tap_names[i].c_str(), flags);
            cb(usr, tap_names[i].c_str(),
               htap_internal::is_htap_name(tap_names[i].c_str()), is_used);
        }
    }
    return tap_names.size();
}

extern "C" htap_netif_t *htap_netif_connect(const char *htap_netif_name, void *htap_netif_buffer)
{
    if(htap_netif_name == NULL || htap_netif_name[0] == '\0' || htap_netif_buffer == NULL)
    {
        return NULL;
    }
    if(std::strlen(htap_netif_name) >= IFNAMSIZ)
    {
        return NULL;
    }

    unsigned int device_flags = 0;
    if(!htap_linux_read_tun_flags(htap_netif_name, device_flags) ||
       !htap_linux_flags_are_tap(device_flags))
    {
        return NULL;
    }

    int open_flags = O_RDWR | O_NONBLOCK;
#ifdef O_CLOEXEC
    open_flags |= O_CLOEXEC;
#endif
    int fd = open("/dev/net/tun", open_flags);
    if(fd < 0)
    {
        return NULL;
    }

    struct ifreq ifr;
    std::memset(&ifr, 0, sizeof(ifr));
    std::strncpy(ifr.ifr_name, htap_netif_name, IFNAMSIZ - 1);
    int request_flags = IFF_TAP | IFF_NO_PI;
    if(device_flags & IFF_MULTI_QUEUE)
    {
        request_flags |= IFF_MULTI_QUEUE;
    }
    ifr.ifr_flags = static_cast<short>(request_flags);
    if(ioctl(fd, TUNSETIFF, &ifr) < 0)
    {
        close(fd);
        return NULL;
    }

    htap_netif_t *netif = htap_align_netif(htap_netif_buffer);
    std::memset(netif, 0, sizeof(*netif));
    netif->fd = fd;
    std::strncpy(netif->name, htap_netif_name, sizeof(netif->name) - 1);
    netif->name[sizeof(netif->name) - 1] = '\0';
    htap_internal::frame_stage_clear(&netif->rx);
    return netif;
}

extern "C" bool htap_netif_is_vaild(htap_netif_t *htap_netif)
{
    return htap_netif != NULL && htap_netif->fd >= 0 && htap_netif->name[0] != '\0';
}

extern "C" void htap_netif_disconnect(htap_netif_t *htap_netif)
{
    if(htap_netif == NULL)
    {
        return;
    }
    if(htap_netif->fd >= 0)
    {
        close(htap_netif->fd);
        htap_netif->fd = -1;
    }
    htap_netif->name[0] = '\0';
    htap_internal::frame_stage_clear(&htap_netif->rx);
}

extern "C" std::size_t htap_netif_send(htap_netif_t *htap_netif, const uint8_t *buffer, size_t buffer_length)
{
    if(htap_netif == NULL || htap_netif->fd < 0 || buffer == NULL || buffer_length == 0)
    {
        return 0;
    }
    for(;;)
    {
        const ssize_t sent = write(htap_netif->fd, buffer, buffer_length);
        if(sent == static_cast<ssize_t>(buffer_length))
        {
            return buffer_length;
        }
        if(sent < 0 && errno == EINTR)
        {
            continue;
        }
        if(sent < 0 && (errno == EAGAIN || errno == EWOULDBLOCK))
        {
            struct pollfd descriptor;
            descriptor.fd = htap_netif->fd;
            descriptor.events = POLLOUT;
            descriptor.revents = 0;
            const int ready = poll(&descriptor, 1, -1);
            if(ready < 0 && errno == EINTR)
            {
                continue;
            }
            if(ready <= 0 || (descriptor.revents & (POLLERR | POLLHUP | POLLNVAL)) != 0)
            {
                return 0;
            }
            continue;
        }
        return 0;
    }
}

extern "C" std::size_t htap_netif_receive_frame_length(htap_netif_t *htap_netif)
{
    if(htap_netif == NULL)
    {
        return 0;
    }
    htap_linux_poll_frame(htap_netif);
    return htap_internal::frame_stage_length(&htap_netif->rx);
}

extern "C" std::size_t htap_netif_receive(htap_netif_t *htap_netif, uint8_t *buffer, size_t buffer_length)
{
    if(htap_netif == NULL || buffer == NULL || buffer_length == 0)
    {
        return 0;
    }
    if(htap_internal::frame_stage_length(&htap_netif->rx) == 0)
    {
        htap_linux_poll_frame(htap_netif);
    }
    return htap_internal::frame_stage_take(&htap_netif->rx, buffer, buffer_length);
}

extern "C" bool htap_netif_get_mac_addr(htap_netif_t *htap_netif, uint8_t hw_mac_addr[6])
{
    if(htap_netif == NULL || hw_mac_addr == NULL || htap_netif->fd < 0 || htap_netif->name[0] == '\0')
    {
        return false;
    }

    int socket_handle = socket(AF_INET, SOCK_DGRAM, 0);
    if(socket_handle < 0)
    {
        return false;
    }
    struct ifreq ifr;
    std::memset(&ifr, 0, sizeof(ifr));
    std::strncpy(ifr.ifr_name, htap_netif->name, IFNAMSIZ - 1);
    const int result = ioctl(socket_handle, SIOCGIFHWADDR, &ifr);
    close(socket_handle);
    if(result < 0 || ifr.ifr_hwaddr.sa_family != ARPHRD_ETHER)
    {
        return false;
    }
    std::memcpy(hw_mac_addr, ifr.ifr_hwaddr.sa_data, 6);
    return true;
}

extern "C" bool htap_netif_set_mac_addr(htap_netif_t *htap_netif, const uint8_t hw_mac_addr[6])
{
    if(htap_netif == NULL || hw_mac_addr == NULL || htap_netif->fd < 0 || htap_netif->name[0] == '\0')
    {
        return false;
    }
    if(!htap_internal::is_valid_unicast_mac(hw_mac_addr))
    {
        return false;
    }

    int socket_handle = socket(AF_INET, SOCK_DGRAM, 0);
    if(socket_handle < 0)
    {
        return false;
    }
    struct ifreq ifr;
    std::memset(&ifr, 0, sizeof(ifr));
    std::strncpy(ifr.ifr_name, htap_netif->name, IFNAMSIZ - 1);
    ifr.ifr_hwaddr.sa_family = ARPHRD_ETHER;
    std::memcpy(ifr.ifr_hwaddr.sa_data, hw_mac_addr, 6);
    const int result = ioctl(socket_handle, SIOCSIFHWADDR, &ifr);
    close(socket_handle);
    if(result < 0)
    {
        return false;
    }

    uint8_t readback[6];
    if(!htap_netif_get_mac_addr(htap_netif, readback))
    {
        return false;
    }
    return std::memcmp(readback, hw_mac_addr, 6) == 0;
}

#endif
