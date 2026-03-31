#ifndef KAIROS_H_
#define KAIROS_H_

#include <vulkan/vulkan.h>

extern void VKAPI_CALL Kairos_DestroyInstance(
    VkInstance pInstance,
    VkAllocationCallbacks *pAllocator);

extern PFN_vkVoidFunction Kairos_GetDeviceProcAddr(
    VkDevice pDevice,
    const char* name);

extern VkResult VKAPI_CALL Kairos_CreateDevice(
          VkPhysicalDevice       physicalDevice,
    const VkDeviceCreateInfo*    pCreateInfo,
    const VkAllocationCallbacks* pAllocator,
          VkDevice*              pDevice);

extern void VKAPI_CALL Kairos_DestroyDevice(
    VkDevice pDevice,
    const VkAllocationCallbacks* pAllocator);

extern VkResult VKAPI_CALL Kairos_EnumerateInstanceLayerProperties(
  uint32_t *pPropertyCount,
  VkLayerProperties *pProperties);

extern VkResult VKAPI_CALL Kairos_EnumerateDeviceLayerProperties(
    VkPhysicalDevice physicalDevice,
    uint32_t *pPropertyCount,
    VkLayerProperties *pProperties);
extern VkResult VKAPI_CALL Kairos_EnumerateInstanceExtensionProperties(
    const char *pLayerName,
    uint32_t *pPropertyCount,
    VkExtensionProperties *pProperties);

extern VkResult VKAPI_CALL Kairos_EnumerateDeviceExtensionProperties(
  VkPhysicalDevice physicalDevice,
  const char *pLayerName,
  uint32_t *pPropertyCount,
  VkExtensionProperties *pProperties);

extern VkResult VKAPI_CALL Kairos_QueuePresentKHR(
    VkQueue pQueue,
    VkPresentInfoKHR *pPresentInfo);

#endif // KAIROS_H_
