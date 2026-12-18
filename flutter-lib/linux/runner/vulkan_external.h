#ifndef RUNNER_VULKAN_EXTERNAL_H_
#define RUNNER_VULKAN_EXTERNAL_H_
// The part of the Vulkan 1.1 API shared_frame.cc uses, declared here so that building needs no Vulkan headers.
// libvulkan.so.1 is opened at run time. Names, values and layouts are the Vulkan specification's (64-bit only).
#include <cstddef>
#include <cstdint>

static_assert(sizeof(void *) == 8, "handles are pointers on 64-bit targets");

#define VK_NULL_HANDLE nullptr
typedef struct VkInstance_T *VkInstance;
typedef struct VkPhysicalDevice_T *VkPhysicalDevice;
typedef struct VkDevice_T *VkDevice;
typedef struct VkImage_T *VkImage;
typedef struct VkDeviceMemory_T *VkDeviceMemory;
typedef struct VkBuffer_T *VkBuffer;
typedef uint64_t VkDeviceSize;
typedef uint32_t VkFlags;
typedef int32_t VkResult;
typedef int32_t VkStructureType;
typedef void (*PFN_vkVoidFunction)();

constexpr uint32_t VK_API_VERSION_1_1 = (1u << 22) | (1u << 12);
constexpr int32_t VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT = 1;
constexpr int32_t VK_FORMAT_R8G8B8A8_UNORM = 37;
constexpr int32_t VK_IMAGE_TYPE_2D = 1;
constexpr int32_t VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT = 16;
constexpr int32_t VK_IMAGE_USAGE_SAMPLED_BIT = 4;
constexpr int32_t VK_IMAGE_USAGE_TRANSFER_DST_BIT = 2;
constexpr int32_t VK_IMAGE_USAGE_TRANSFER_SRC_BIT = 1;
constexpr int32_t VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT = 1;
constexpr int32_t VK_SAMPLE_COUNT_1_BIT = 1;
constexpr int32_t VK_STRUCTURE_TYPE_APPLICATION_INFO = 0;
constexpr int32_t VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO = 3;
constexpr int32_t VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO = 2;
constexpr int32_t VK_STRUCTURE_TYPE_EXPORT_MEMORY_ALLOCATE_INFO = 1000072002;
constexpr int32_t VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_IMAGE_CREATE_INFO = 1000072001;
constexpr int32_t VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO = 14;
constexpr int32_t VK_STRUCTURE_TYPE_IMAGE_MEMORY_REQUIREMENTS_INFO_2 = 1000146001;
constexpr int32_t VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO = 1;
constexpr int32_t VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO = 5;
constexpr int32_t VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO = 1000127001;
constexpr int32_t VK_STRUCTURE_TYPE_MEMORY_DEDICATED_REQUIREMENTS = 1000127000;
constexpr int32_t VK_STRUCTURE_TYPE_MEMORY_GET_FD_INFO_KHR = 1000074002;
constexpr int32_t VK_STRUCTURE_TYPE_MEMORY_REQUIREMENTS_2 = 1000146003;
constexpr int32_t VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ID_PROPERTIES = 1000071004;
constexpr int32_t VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2 = 1000059001;
constexpr int32_t VK_SUCCESS = 0;
struct VkApplicationInfo {
    VkStructureType    sType;
    const void*        pNext;
    const char*        pApplicationName;
    uint32_t           applicationVersion;
    const char*        pEngineName;
    uint32_t           engineVersion;
    uint32_t           apiVersion;
};
struct VkInstanceCreateInfo {
    VkStructureType             sType;
    const void*                 pNext;
    uint32_t       flags;
    const VkApplicationInfo*    pApplicationInfo;
    uint32_t                    enabledLayerCount;
    const char* const*          ppEnabledLayerNames;
    uint32_t                    enabledExtensionCount;
    const char* const*          ppEnabledExtensionNames;
};
struct VkDeviceQueueCreateInfo {
    VkStructureType             sType;
    const void*                 pNext;
    uint32_t    flags;
    uint32_t                    queueFamilyIndex;
    uint32_t                    queueCount;
    const float*                pQueuePriorities;
};
struct VkDeviceCreateInfo {
    VkStructureType                    sType;
    const void*                        pNext;
    uint32_t                flags;
    uint32_t                           queueCreateInfoCount;
    const VkDeviceQueueCreateInfo*     pQueueCreateInfos;
    // enabledLayerCount is legacy and not used
    uint32_t                           enabledLayerCount;
    // ppEnabledLayerNames is legacy and not used
    const char* const*                 ppEnabledLayerNames;
    uint32_t                           enabledExtensionCount;
    const char* const*                 ppEnabledExtensionNames;
    const void*    pEnabledFeatures;
};
struct VkExternalMemoryImageCreateInfo {
    VkStructureType                    sType;
    const void*                        pNext;
    uint32_t    handleTypes;
};
struct VkExtent3D {
    uint32_t    width;
    uint32_t    height;
    uint32_t    depth;
};
struct VkImageCreateInfo {
    VkStructureType          sType;
    const void*              pNext;
    uint32_t       flags;
    uint32_t              imageType;
    uint32_t                 format;
    VkExtent3D               extent;
    uint32_t                 mipLevels;
    uint32_t                 arrayLayers;
    uint32_t    samples;
    uint32_t            tiling;
    uint32_t        usage;
    uint32_t            sharingMode;
    uint32_t                 queueFamilyIndexCount;
    const uint32_t*          pQueueFamilyIndices;
    uint32_t            initialLayout;
};
struct VkMemoryDedicatedRequirements {
    VkStructureType    sType;
    void*              pNext;
    uint32_t           prefersDedicatedAllocation;
    uint32_t           requiresDedicatedAllocation;
};
struct VkMemoryRequirements {
    VkDeviceSize    size;
    VkDeviceSize    alignment;
    uint32_t        memoryTypeBits;
};
struct VkMemoryRequirements2 {
    VkStructureType         sType;
    void*                   pNext;
    VkMemoryRequirements    memoryRequirements;
};
struct VkImageMemoryRequirementsInfo2 {
    VkStructureType    sType;
    const void*        pNext;
    VkImage            image;
};
struct VkMemoryType {
    uint32_t    propertyFlags;
    uint32_t                 heapIndex;
};
struct VkMemoryHeap {
    VkDeviceSize         size;
    uint32_t    flags;
};
struct VkPhysicalDeviceMemoryProperties {
    uint32_t        memoryTypeCount;
    VkMemoryType    memoryTypes[32];
    uint32_t        memoryHeapCount;
    VkMemoryHeap    memoryHeaps[16];
};
struct VkMemoryDedicatedAllocateInfo {
    VkStructureType    sType;
    const void*        pNext;
    VkImage            image;
    VkBuffer           buffer;
};
struct VkExportMemoryAllocateInfo {
    VkStructureType                    sType;
    const void*                        pNext;
    uint32_t    handleTypes;
};
struct VkMemoryAllocateInfo {
    VkStructureType    sType;
    const void*        pNext;
    VkDeviceSize       allocationSize;
    uint32_t           memoryTypeIndex;
};
struct VkMemoryGetFdInfoKHR {
    VkStructureType                       sType;
    const void*                           pNext;
    VkDeviceMemory                        memory;
    uint32_t    handleType;
};
struct VkPhysicalDeviceIDProperties {
    VkStructureType    sType;
    void*              pNext;
    uint8_t            deviceUUID[16];
    uint8_t            driverUUID[16];
    uint8_t            deviceLUID[8];
    uint32_t           deviceNodeMask;
    uint32_t           deviceLUIDValid;
};
struct VkPhysicalDeviceLimits {
    uint32_t              maxImageDimension1D;
    uint32_t              maxImageDimension2D;
    uint32_t              maxImageDimension3D;
    uint32_t              maxImageDimensionCube;
    uint32_t              maxImageArrayLayers;
    uint32_t              maxTexelBufferElements;
    uint32_t              maxUniformBufferRange;
    uint32_t              maxStorageBufferRange;
    uint32_t              maxPushConstantsSize;
    uint32_t              maxMemoryAllocationCount;
    uint32_t              maxSamplerAllocationCount;
    VkDeviceSize          bufferImageGranularity;
    VkDeviceSize          sparseAddressSpaceSize;
    uint32_t              maxBoundDescriptorSets;
    uint32_t              maxPerStageDescriptorSamplers;
    uint32_t              maxPerStageDescriptorUniformBuffers;
    uint32_t              maxPerStageDescriptorStorageBuffers;
    uint32_t              maxPerStageDescriptorSampledImages;
    uint32_t              maxPerStageDescriptorStorageImages;
    uint32_t              maxPerStageDescriptorInputAttachments;
    uint32_t              maxPerStageResources;
    uint32_t              maxDescriptorSetSamplers;
    uint32_t              maxDescriptorSetUniformBuffers;
    uint32_t              maxDescriptorSetUniformBuffersDynamic;
    uint32_t              maxDescriptorSetStorageBuffers;
    uint32_t              maxDescriptorSetStorageBuffersDynamic;
    uint32_t              maxDescriptorSetSampledImages;
    uint32_t              maxDescriptorSetStorageImages;
    uint32_t              maxDescriptorSetInputAttachments;
    uint32_t              maxVertexInputAttributes;
    uint32_t              maxVertexInputBindings;
    uint32_t              maxVertexInputAttributeOffset;
    uint32_t              maxVertexInputBindingStride;
    uint32_t              maxVertexOutputComponents;
    uint32_t              maxTessellationGenerationLevel;
    uint32_t              maxTessellationPatchSize;
    uint32_t              maxTessellationControlPerVertexInputComponents;
    uint32_t              maxTessellationControlPerVertexOutputComponents;
    uint32_t              maxTessellationControlPerPatchOutputComponents;
    uint32_t              maxTessellationControlTotalOutputComponents;
    uint32_t              maxTessellationEvaluationInputComponents;
    uint32_t              maxTessellationEvaluationOutputComponents;
    uint32_t              maxGeometryShaderInvocations;
    uint32_t              maxGeometryInputComponents;
    uint32_t              maxGeometryOutputComponents;
    uint32_t              maxGeometryOutputVertices;
    uint32_t              maxGeometryTotalOutputComponents;
    uint32_t              maxFragmentInputComponents;
    uint32_t              maxFragmentOutputAttachments;
    uint32_t              maxFragmentDualSrcAttachments;
    uint32_t              maxFragmentCombinedOutputResources;
    uint32_t              maxComputeSharedMemorySize;
    uint32_t              maxComputeWorkGroupCount[3];
    uint32_t              maxComputeWorkGroupInvocations;
    uint32_t              maxComputeWorkGroupSize[3];
    uint32_t              subPixelPrecisionBits;
    uint32_t              subTexelPrecisionBits;
    uint32_t              mipmapPrecisionBits;
    uint32_t              maxDrawIndexedIndexValue;
    uint32_t              maxDrawIndirectCount;
    float                 maxSamplerLodBias;
    float                 maxSamplerAnisotropy;
    uint32_t              maxViewports;
    uint32_t              maxViewportDimensions[2];
    float                 viewportBoundsRange[2];
    uint32_t              viewportSubPixelBits;
    size_t                minMemoryMapAlignment;
    VkDeviceSize          minTexelBufferOffsetAlignment;
    VkDeviceSize          minUniformBufferOffsetAlignment;
    VkDeviceSize          minStorageBufferOffsetAlignment;
    int32_t               minTexelOffset;
    uint32_t              maxTexelOffset;
    int32_t               minTexelGatherOffset;
    uint32_t              maxTexelGatherOffset;
    float                 minInterpolationOffset;
    float                 maxInterpolationOffset;
    uint32_t              subPixelInterpolationOffsetBits;
    uint32_t              maxFramebufferWidth;
    uint32_t              maxFramebufferHeight;
    uint32_t              maxFramebufferLayers;
    uint32_t    framebufferColorSampleCounts;
    uint32_t    framebufferDepthSampleCounts;
    uint32_t    framebufferStencilSampleCounts;
    uint32_t    framebufferNoAttachmentsSampleCounts;
    uint32_t              maxColorAttachments;
    uint32_t    sampledImageColorSampleCounts;
    uint32_t    sampledImageIntegerSampleCounts;
    uint32_t    sampledImageDepthSampleCounts;
    uint32_t    sampledImageStencilSampleCounts;
    uint32_t    storageImageSampleCounts;
    uint32_t              maxSampleMaskWords;
    uint32_t              timestampComputeAndGraphics;
    float                 timestampPeriod;
    uint32_t              maxClipDistances;
    uint32_t              maxCullDistances;
    uint32_t              maxCombinedClipAndCullDistances;
    uint32_t              discreteQueuePriorities;
    float                 pointSizeRange[2];
    float                 lineWidthRange[2];
    float                 pointSizeGranularity;
    float                 lineWidthGranularity;
    uint32_t              strictLines;
    uint32_t              standardSampleLocations;
    VkDeviceSize          optimalBufferCopyOffsetAlignment;
    VkDeviceSize          optimalBufferCopyRowPitchAlignment;
    VkDeviceSize          nonCoherentAtomSize;
};
struct VkPhysicalDeviceSparseProperties {
    uint32_t    residencyStandard2DBlockShape;
    uint32_t    residencyStandard2DMultisampleBlockShape;
    uint32_t    residencyStandard3DBlockShape;
    uint32_t    residencyAlignedMipSize;
    uint32_t    residencyNonResidentStrict;
};
struct VkPhysicalDeviceProperties {
    uint32_t                            apiVersion;
    uint32_t                            driverVersion;
    uint32_t                            vendorID;
    uint32_t                            deviceID;
    uint32_t                deviceType;
    char                                deviceName[256];
    uint8_t                             pipelineCacheUUID[16];
    VkPhysicalDeviceLimits              limits;
    VkPhysicalDeviceSparseProperties    sparseProperties;
};
struct VkPhysicalDeviceProperties2 {
    VkStructureType               sType;
    void*                         pNext;
    VkPhysicalDeviceProperties    properties;
};
typedef VkResult (*PFN_vkAllocateMemory)(VkDevice device, const VkMemoryAllocateInfo* pAllocateInfo, const void* pAllocator, VkDeviceMemory* pMemory);
typedef VkResult (*PFN_vkBindImageMemory)(VkDevice device, VkImage image, VkDeviceMemory memory, VkDeviceSize memoryOffset);
typedef VkResult (*PFN_vkCreateDevice)(VkPhysicalDevice physicalDevice, const VkDeviceCreateInfo* pCreateInfo, const void* pAllocator, VkDevice* pDevice);
typedef VkResult (*PFN_vkCreateImage)(VkDevice device, const VkImageCreateInfo* pCreateInfo, const void* pAllocator, VkImage* pImage);
typedef VkResult (*PFN_vkCreateInstance)(const VkInstanceCreateInfo* pCreateInfo, const void* pAllocator, VkInstance* pInstance);
typedef void (*PFN_vkDestroyImage)(VkDevice device, VkImage image, const void* pAllocator);
typedef VkResult (*PFN_vkEnumeratePhysicalDevices)(VkInstance instance, uint32_t* pPhysicalDeviceCount, VkPhysicalDevice* pPhysicalDevices);
typedef void (*PFN_vkFreeMemory)(VkDevice device, VkDeviceMemory memory, const void* pAllocator);
typedef PFN_vkVoidFunction (*PFN_vkGetDeviceProcAddr)(VkDevice device, const char* pName);
typedef void (*PFN_vkGetImageMemoryRequirements2)(VkDevice device, const VkImageMemoryRequirementsInfo2* pInfo, VkMemoryRequirements2* pMemoryRequirements);
typedef PFN_vkVoidFunction (*PFN_vkGetInstanceProcAddr)(VkInstance instance, const char* pName);
typedef VkResult (*PFN_vkGetMemoryFdKHR)(VkDevice device, const VkMemoryGetFdInfoKHR* pGetFdInfo, int* pFd);
typedef void (*PFN_vkGetPhysicalDeviceMemoryProperties)(VkPhysicalDevice physicalDevice, VkPhysicalDeviceMemoryProperties* pMemoryProperties);
typedef void (*PFN_vkGetPhysicalDeviceProperties2)(VkPhysicalDevice physicalDevice, VkPhysicalDeviceProperties2* pProperties);
#endif
