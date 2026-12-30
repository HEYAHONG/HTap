/***************************************************************
 * Name:      HTap.h
 * Purpose:   HTap头文件
 * Author:    HYH (hyhsystem.cn)
 * Created:   2026-12-29
 * Copyright: HYH (hyhsystem.cn)
 * License:   MIT
 **************************************************************/
#ifndef __HTAP_H__
#define __HTAP_H__
#include "stdlib.h"
#include "stdint.h"
#include "stdbool.h"


#ifdef __cplusplus
extern "C"
{
#endif


/** \brief 枚举回调
 *
 * \param usr void * 用户参数
 * \param htap_netif_name const char* 网卡名称
 * \param is_htap_netif bool 是否符合HTap命名
 * \param is_used bool 是否已被使用（被其它应用打开）
 *
 */
typedef void (*htap_enum_callback_t)(void *usr,const char *htap_netif_name,bool is_htap_netif,bool is_used);


/** \brief 枚举
 *
 * \param cb htap_enum_callback_t 枚举回调
 * \param usr void* 用户参数
 * \return size_t tap网卡个数
 *
 */
size_t htap_enum(htap_enum_callback_t cb,void *usr);

struct htap_netif;
typedef struct htap_netif htap_netif_t;

/** \brief 获取网卡接口结构体大小
 *
 * \return size_t 大小（包含结构体首地址对齐预留的空间）
 *
 */
size_t htap_netif_size(void);


/** \brief 连接tap网卡
 *
 * \param htap_netif_name const char * tap网卡名称
 * \param htap_netif_buffer void* 存放网卡结构体的缓冲
 * \return htap_netif_t * 网卡指针，失败返回NULL
 *
 */
htap_netif_t  *htap_netif_connect(const char * htap_netif_name,void *htap_netif_buffer);


/** \brief 网卡是否有效
 *
 * \param htap_netif htap_netif_t* 网卡指针
 * \return bool 是否有效，当网卡出错无法使用时返回false
 *
 */
bool htap_netif_is_vaild(htap_netif_t * htap_netif);


/** \brief 断开tap网卡连接
 *
 * \param htap_netif htap_netif_t* 网卡指针
 *
 */
void htap_netif_disconnect(htap_netif_t * htap_netif);


/** \brief 发送mac数据
 *
 * \param htap_netif htap_netif_t* tap网卡指针
 * \param buffer const uint8_t* 缓冲
 * \param buffer_length size_t 缓冲长度
 * \return size_t 已发送的帧长度，失败返回0
 *
 */
size_t htap_netif_send(htap_netif_t * htap_netif,const uint8_t *buffer,size_t buffer_length);

/** \brief 接收mac数据
 *
 * \param htap_netif htap_netif_t* tap网卡指针
 * \param buffer uint8_t* 缓冲
 * \param buffer_length size_t 缓冲长度
 * \return size_t 已发送的帧长度，失败(无数据或者缓冲区长度不够)返回0
 *
 */
size_t htap_netif_receive(htap_netif_t * htap_netif,uint8_t *buffer,size_t buffer_length);


/** \brief 获取下一帧数据长度
 *
 * \param htap_netif htap_netif_t* 网卡指针
 * \return size_t 下一帧数据长度，无数据返回0
 *
 */
size_t htap_netif_receive_frame_length(htap_netif_t * htap_netif);


/** \brief 获取mac地址
 *
 * \param htap_netif htap_netif_t* 网卡指针
 * \param hw_mac_addr[6] uint8_t mac地址缓冲
 * \return bool 是否成功
 *
 */
bool htap_netif_get_mac_addr(htap_netif_t * htap_netif,uint8_t hw_mac_addr[6]);

/** \brief 设置mac地址
 *
 * \param htap_netif htap_netif_t* 网卡指针
 * \param hw_mac_addr[6] const uint8_t mac地址缓冲
 * \return bool 是否成功
 *
 */
bool htap_netif_set_mac_addr(htap_netif_t * htap_netif,const uint8_t hw_mac_addr[6]);

#ifdef __cplusplus
}
#endif

#endif
