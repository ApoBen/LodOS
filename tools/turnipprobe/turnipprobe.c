// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#include <vulkan/vk_icd.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "fill_spv.h"

static void *library;
static PFN_vk_icdGetInstanceProcAddr gipa;

#define LOAD(name) ((PFN_vk##name)gipa(instance, "vk" #name))
#define CHECK(step, expr) do { VkResult r_ = (expr); if (r_ != VK_SUCCESS) { \
    fprintf(stderr, "ERR %s %d\n", step, (int)r_); return 1; } } while (0)

int main(int argc, char **argv) {
    int compute = argc == 3 && strcmp(argv[2], "--compute") == 0;
    if (argc != 2 && !compute) { fprintf(stderr, "ERR usage -1\n"); return 1; }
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
        if (compute) {
            PFN_vkGetDeviceProcAddr gdpa = (PFN_vkGetDeviceProcAddr)gipa(instance, "vkGetDeviceProcAddr");
            PFN_vkAllocateMemory allocateMemory = (PFN_vkAllocateMemory)gipa(instance, "vkAllocateMemory");
            VkPhysicalDeviceMemoryProperties mp;
            getMemory(devices[d], &mp);
            PFN_vkCreateBuffer cb = (PFN_vkCreateBuffer)gdpa(device, "vkCreateBuffer");
            PFN_vkGetBufferMemoryRequirements gbmr = (PFN_vkGetBufferMemoryRequirements)gdpa(device, "vkGetBufferMemoryRequirements");
            PFN_vkBindBufferMemory bbm = (PFN_vkBindBufferMemory)gdpa(device, "vkBindBufferMemory");
            PFN_vkCreateDescriptorSetLayout cds = (PFN_vkCreateDescriptorSetLayout)gdpa(device, "vkCreateDescriptorSetLayout");
            PFN_vkCreatePipelineLayout cpl = (PFN_vkCreatePipelineLayout)gdpa(device, "vkCreatePipelineLayout");
            PFN_vkCreateShaderModule csm = (PFN_vkCreateShaderModule)gdpa(device, "vkCreateShaderModule");
            PFN_vkCreateComputePipelines ccp = (PFN_vkCreateComputePipelines)gdpa(device, "vkCreateComputePipelines");
            PFN_vkCreateDescriptorPool cdp = (PFN_vkCreateDescriptorPool)gdpa(device, "vkCreateDescriptorPool");
            PFN_vkAllocateDescriptorSets ads = (PFN_vkAllocateDescriptorSets)gdpa(device, "vkAllocateDescriptorSets");
            PFN_vkUpdateDescriptorSets uds = (PFN_vkUpdateDescriptorSets)gdpa(device, "vkUpdateDescriptorSets");
            PFN_vkCreateCommandPool ccpool = (PFN_vkCreateCommandPool)gdpa(device, "vkCreateCommandPool");
            PFN_vkAllocateCommandBuffers acb = (PFN_vkAllocateCommandBuffers)gdpa(device, "vkAllocateCommandBuffers");
            PFN_vkBeginCommandBuffer bcb = (PFN_vkBeginCommandBuffer)gdpa(device, "vkBeginCommandBuffer");
            PFN_vkCmdBindPipeline bp = (PFN_vkCmdBindPipeline)gdpa(device, "vkCmdBindPipeline");
            PFN_vkCmdBindDescriptorSets bds = (PFN_vkCmdBindDescriptorSets)gdpa(device, "vkCmdBindDescriptorSets");
            PFN_vkCmdDispatch dispatch = (PFN_vkCmdDispatch)gdpa(device, "vkCmdDispatch");
            PFN_vkEndCommandBuffer ecb = (PFN_vkEndCommandBuffer)gdpa(device, "vkEndCommandBuffer");
            PFN_vkGetDeviceQueue gdq = (PFN_vkGetDeviceQueue)gdpa(device, "vkGetDeviceQueue");
            PFN_vkQueueSubmit qs = (PFN_vkQueueSubmit)gdpa(device, "vkQueueSubmit");
            PFN_vkCreateFence cf = (PFN_vkCreateFence)gdpa(device, "vkCreateFence");
            PFN_vkWaitForFences wf = (PFN_vkWaitForFences)gdpa(device, "vkWaitForFences");
            PFN_vkDestroyDevice dd = (PFN_vkDestroyDevice)gdpa(device, "vkDestroyDevice");
            PFN_vkDestroyBuffer db = (PFN_vkDestroyBuffer)gdpa(device, "vkDestroyBuffer");
            PFN_vkFreeMemory fm = (PFN_vkFreeMemory)gdpa(device, "vkFreeMemory");
            PFN_vkMapMemory mm = (PFN_vkMapMemory)gdpa(device, "vkMapMemory");
            PFN_vkUnmapMemory um = (PFN_vkUnmapMemory)gdpa(device, "vkUnmapMemory");
            if (!gdpa || !cb || !gbmr || !bbm || !cds || !cpl || !csm || !ccp || !cdp || !ads || !uds || !ccpool || !acb || !bcb || !bp || !bds || !dispatch || !ecb || !gdq || !qs || !cf || !wf || !dd || !db || !fm || !mm || !um) { fprintf(stderr, "ERR get_compute_functions -1\n"); return 1; }
            VkBufferCreateInfo bci = { .sType=VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size=4096, .usage=VK_BUFFER_USAGE_STORAGE_BUFFER_BIT, .sharingMode=VK_SHARING_MODE_EXCLUSIVE };
            VkBuffer buffer; CHECK("create_buffer", cb(device, &bci, NULL, &buffer));
            VkMemoryRequirements req; gbmr(device, buffer, &req);
            uint32_t memType; for (memType=0; memType<mp.memoryTypeCount; ++memType) if ((req.memoryTypeBits & (1u<<memType)) && (mp.memoryTypes[memType].propertyFlags & (VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)) == (VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)) break;
            if (memType==mp.memoryTypeCount) { fprintf(stderr,"ERR coherent_memory_type -1\n"); return 1; }
            VkMemoryAllocateInfo cai={.sType=VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,.allocationSize=req.size,.memoryTypeIndex=memType}; VkDeviceMemory cm; CHECK("allocate_compute_memory", allocateMemory(device,&cai,NULL,&cm)); CHECK("bind_buffer",bbm(device,buffer,cm,0));
            VkDescriptorSetLayoutBinding bind={.binding=0,.descriptorType=VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,.descriptorCount=1,.stageFlags=VK_SHADER_STAGE_COMPUTE_BIT}; VkDescriptorSetLayoutCreateInfo dsci={.sType=VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,.bindingCount=1,.pBindings=&bind}; VkDescriptorSetLayout dsl; CHECK("descriptor_layout",cds(device,&dsci,NULL,&dsl));
            VkPipelineLayoutCreateInfo plci={.sType=VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,.setLayoutCount=1,.pSetLayouts=&dsl}; VkPipelineLayout pl; CHECK("pipeline_layout",cpl(device,&plci,NULL,&pl));
            VkShaderModuleCreateInfo smci={.sType=VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,.codeSize=sizeof(fill_spv),.pCode=fill_spv}; VkShaderModule sm; CHECK("shader_module",csm(device,&smci,NULL,&sm));
            VkPipelineShaderStageCreateInfo stage={.sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,.stage=VK_SHADER_STAGE_COMPUTE_BIT,.module=sm,.pName="main"}; VkComputePipelineCreateInfo pci={.sType=VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO,.stage=stage,.layout=pl}; VkPipeline pipeline; CHECK("compute_pipeline",ccp(device,VK_NULL_HANDLE,1,&pci,NULL,&pipeline));
            VkDescriptorPoolSize ps={.type=VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,.descriptorCount=1}; VkDescriptorPoolCreateInfo dpci={.sType=VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,.maxSets=1,.poolSizeCount=1,.pPoolSizes=&ps}; VkDescriptorPool dp; CHECK("descriptor_pool",cdp(device,&dpci,NULL,&dp)); VkDescriptorSetAllocateInfo dsai={.sType=VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,.descriptorPool=dp,.descriptorSetCount=1,.pSetLayouts=&dsl}; VkDescriptorSet ds; CHECK("descriptor_set",ads(device,&dsai,&ds));
            VkDescriptorBufferInfo dbi={.buffer=buffer,.offset=0,.range=4096}; VkWriteDescriptorSet wr={.sType=VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,.dstSet=ds,.dstBinding=0,.descriptorCount=1,.descriptorType=VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,.pBufferInfo=&dbi}; uds(device,1,&wr,0,NULL);
            VkCommandPoolCreateInfo cpci={.sType=VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,.queueFamilyIndex=qi}; VkCommandPool cp; CHECK("command_pool",ccpool(device,&cpci,NULL,&cp)); VkCommandBufferAllocateInfo cbai={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,.commandPool=cp,.level=VK_COMMAND_BUFFER_LEVEL_PRIMARY,.commandBufferCount=1}; VkCommandBuffer cmd; CHECK("command_buffer",acb(device,&cbai,&cmd)); VkCommandBufferBeginInfo cbi={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO}; CHECK("begin_command",bcb(cmd,&cbi));
            struct timespec t0,t1; clock_gettime(CLOCK_MONOTONIC,&t0); bp(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,pipeline); bds(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,pl,0,1,&ds,0,NULL); dispatch(cmd,16,1,1); CHECK("end_command",ecb(cmd)); VkQueue queue; gdq(device,qi,0,&queue); VkFenceCreateInfo fci={.sType=VK_STRUCTURE_TYPE_FENCE_CREATE_INFO}; VkFence fence; CHECK("fence",cf(device,&fci,NULL,&fence)); VkSubmitInfo si={.sType=VK_STRUCTURE_TYPE_SUBMIT_INFO,.commandBufferCount=1,.pCommandBuffers=&cmd}; CHECK("queue_submit",qs(queue,1,&si,fence)); CHECK("fence_wait",wf(device,1,&fence,VK_TRUE,UINT64_MAX)); clock_gettime(CLOCK_MONOTONIC,&t1);
            uint32_t *vals=NULL; CHECK("map_compute_memory",mm(device,cm,0,4096,0,(void**)&vals)); uint64_t sum=0; for(int i=0;i<1024;i++) sum+=vals[i]; um(device,cm); printf("COMPUTE_OK sum=%llu ms=%.3f\n",(unsigned long long)sum,(t1.tv_sec-t0.tv_sec)*1000.0+(t1.tv_nsec-t0.tv_nsec)/1000000.0); dd(device,NULL); return sum==1048576 ? 0 : 1;
        }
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
