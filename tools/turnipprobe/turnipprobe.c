#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#include <vulkan/vk_icd.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void *library;
static PFN_vk_icdGetInstanceProcAddr gipa;

#define LOAD(name) ((PFN_vk##name)gipa(instance, "vk" #name))
#define CHECK(step, expr) do { VkResult r_ = (expr); if (r_ != VK_SUCCESS) { \
    fprintf(stderr, "ERR %s %d\n", step, (int)r_); return 1; } } while (0)

int main(int argc, char **argv) {
    if (argc != 2) { fprintf(stderr, "ERR usage -1\n"); return 1; }
    library = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!library) { fprintf(stderr, "ERR dlopen -1 (%s)\n", dlerror()); return 1; }
    PFN_vk_icdNegotiateLoaderICDInterfaceVersion negotiate =
        (PFN_vk_icdNegotiateLoaderICDInterfaceVersion)dlsym(library, "vk_icdNegotiateLoaderICDInterfaceVersion");
    if (negotiate) {
        uint32_t version = 5;
        VkResult r = negotiate(&version);
        if (r != VK_SUCCESS) { fprintf(stderr, "ERR negotiate %d\n", (int)r); return 1; }
    }
    gipa = (PFN_vk_icdGetInstanceProcAddr)dlsym(library, "vk_icdGetInstanceProcAddr");
    if (!gipa) { fprintf(stderr, "ERR get_icd_gipa -1\n"); return 1; }
    PFN_vkCreateInstance createInstance = (PFN_vkCreateInstance)gipa(VK_NULL_HANDLE, "vkCreateInstance");
    if (!createInstance) { fprintf(stderr, "ERR get_vkCreateInstance -1\n"); return 1; }
    VkApplicationInfo app = { .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO,
        .pApplicationName = "turnipprobe", .apiVersion = VK_API_VERSION_1_1 };
    VkInstanceCreateInfo ici = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app };
    VkInstance instance = VK_NULL_HANDLE;
    CHECK("create_instance", createInstance(&ici, NULL, &instance));
    PFN_vkEnumeratePhysicalDevices enumerate = LOAD(EnumeratePhysicalDevices);
    PFN_vkGetPhysicalDeviceProperties getProps = LOAD(GetPhysicalDeviceProperties);
    PFN_vkGetPhysicalDeviceQueueFamilyProperties getQueues = LOAD(GetPhysicalDeviceQueueFamilyProperties);
    PFN_vkGetPhysicalDeviceMemoryProperties getMemory = LOAD(GetPhysicalDeviceMemoryProperties);
    PFN_vkCreateDevice createDevice = LOAD(CreateDevice);
    if (!enumerate || !getProps || !getQueues || !getMemory || !createDevice) {
        fprintf(stderr, "ERR get_instance_functions -1\n"); return 1;
    }
    uint32_t count = 0;
    CHECK("enumerate_count", enumerate(instance, &count, NULL));
    if (!count) { fprintf(stderr, "ERR no_physical_devices -1\n"); return 1; }
    VkPhysicalDevice *devices = calloc(count, sizeof(*devices));
    if (!devices) { fprintf(stderr, "ERR alloc_devices -1\n"); return 1; }
    CHECK("enumerate_devices", enumerate(instance, &count, devices));
    int device_ok = 0;
    for (uint32_t d = 0; d < count; ++d) {
        VkPhysicalDeviceProperties props;
        getProps(devices[d], &props);
        printf("DEVICE name=%s api=%u.%u.%u driverVersion=0x%x vendor=0x%x\n",
            props.deviceName, VK_VERSION_MAJOR(props.apiVersion), VK_VERSION_MINOR(props.apiVersion),
            VK_VERSION_PATCH(props.apiVersion), props.driverVersion, props.vendorID);
        uint32_t qcount = 0;
        getQueues(devices[d], &qcount, NULL);
        VkQueueFamilyProperties *queues = calloc(qcount, sizeof(*queues));
        if (!queues) continue;
        getQueues(devices[d], &qcount, queues);
        uint32_t qi;
        for (qi = 0; qi < qcount && !queues[qi].queueCount; ++qi) {}
        free(queues);
        if (qi == qcount) continue;
        float priority = 1.0f;
        VkDeviceQueueCreateInfo qci = { .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
            .queueFamilyIndex = qi, .queueCount = 1, .pQueuePriorities = &priority };
        VkDeviceCreateInfo dci = { .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
            .queueCreateInfoCount = 1, .pQueueCreateInfos = &qci };
        VkDevice device = VK_NULL_HANDLE;
        CHECK("create_device", createDevice(devices[d], &dci, NULL, &device));
        PFN_vkAllocateMemory allocateMemory = (PFN_vkAllocateMemory)gipa(instance, "vkAllocateMemory");
        PFN_vkMapMemory mapMemory = (PFN_vkMapMemory)gipa(instance, "vkMapMemory");
        PFN_vkUnmapMemory unmapMemory = (PFN_vkUnmapMemory)gipa(instance, "vkUnmapMemory");
        PFN_vkFreeMemory freeMemory = (PFN_vkFreeMemory)gipa(instance, "vkFreeMemory");
        PFN_vkDestroyDevice destroyDevice = (PFN_vkDestroyDevice)gipa(instance, "vkDestroyDevice");
        VkPhysicalDeviceMemoryProperties mp;
        getMemory(devices[d], &mp);
        uint32_t mt;
        for (mt = 0; mt < mp.memoryTypeCount; ++mt)
            if (mp.memoryTypes[mt].propertyFlags & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) break;
        if (mt == mp.memoryTypeCount || !allocateMemory || !mapMemory || !unmapMemory || !freeMemory || !destroyDevice) {
            fprintf(stderr, "ERR host_memory_type -1\n"); return 1;
        }
        VkMemoryAllocateInfo mai = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
            .allocationSize = 1024 * 1024, .memoryTypeIndex = mt };
        VkDeviceMemory memory = VK_NULL_HANDLE;
        CHECK("allocate_memory", allocateMemory(device, &mai, NULL, &memory));
        void *mapped = NULL;
        CHECK("map_memory", mapMemory(device, memory, 0, mai.allocationSize, 0, &mapped));
        memset(mapped, 0x5a, (size_t)mai.allocationSize);
        unmapMemory(device, memory);
        freeMemory(device, memory, NULL);
        destroyDevice(device, NULL);
        puts("DEVICE_OK");
        device_ok = 1;
    }
    free(devices);
    return device_ok ? 0 : 1;
}
