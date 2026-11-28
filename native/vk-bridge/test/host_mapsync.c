// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* T119: verify mapped shadow readback after every supported completion primitive. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vulkan.h>

#define CK(x) do { VkResult _r=(x); if (_r != VK_SUCCESS) { fprintf(stderr,"mapsync: %s -> %d\n",#x,(int)_r); return 2; } } while (0)
static uint32_t choose(const VkPhysicalDeviceMemoryProperties *p, uint32_t bits, VkMemoryPropertyFlags req, VkMemoryPropertyFlags prefer) {
    uint32_t fallback=UINT32_MAX;
    for (uint32_t i=0;i<p->memoryTypeCount;i++) if ((bits&(1u<<i)) && (p->memoryTypes[i].propertyFlags&req)==req) {
        if ((p->memoryTypes[i].propertyFlags&prefer)==prefer) return i;
        if (fallback==UINT32_MAX) fallback=i;
    }
    return fallback;
}
int main(void) {
    VkApplicationInfo ai={.sType=VK_STRUCTURE_TYPE_APPLICATION_INFO,.pApplicationName="host-mapsync",.apiVersion=VK_API_VERSION_1_2};
    VkInstanceCreateInfo ii={.sType=VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,.pApplicationInfo=&ai}; VkInstance in;
    CK(vkCreateInstance(&ii,NULL,&in)); uint32_t n=0; CK(vkEnumeratePhysicalDevices(in,&n,NULL)); if(!n){fprintf(stderr,"no physical devices\n");return 2;}
    VkPhysicalDevice pd; n=1; CK(vkEnumeratePhysicalDevices(in,&n,&pd)); VkPhysicalDeviceMemoryProperties mp; vkGetPhysicalDeviceMemoryProperties(pd,&mp);
    uint32_t qn=0; vkGetPhysicalDeviceQueueFamilyProperties(pd,&qn,NULL); VkQueueFamilyProperties *qf=calloc(qn,sizeof(*qf)); vkGetPhysicalDeviceQueueFamilyProperties(pd,&qn,qf); uint32_t qi=UINT32_MAX;
    for(uint32_t i=0;i<qn;i++) { if(qf[i].queueFlags&VK_QUEUE_COMPUTE_BIT){qi=i;break;} } free(qf); if(qi==UINT32_MAX)return 2;
    float pr=1; VkDeviceQueueCreateInfo qci={.sType=VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,.queueFamilyIndex=qi,.queueCount=1,.pQueuePriorities=&pr};
    VkPhysicalDeviceTimelineSemaphoreFeatures tf={.sType=VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TIMELINE_SEMAPHORE_FEATURES,.timelineSemaphore=VK_TRUE};
    VkDeviceCreateInfo di={.sType=VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,.pNext=&tf,.queueCreateInfoCount=1,.pQueueCreateInfos=&qci}; VkDevice d; CK(vkCreateDevice(pd,&di,NULL,&d)); VkQueue q; vkGetDeviceQueue(d,qi,0,&q);
    VkBufferCreateInfo bi={.sType=VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,.size=4096,.usage=VK_BUFFER_USAGE_TRANSFER_DST_BIT,.sharingMode=VK_SHARING_MODE_EXCLUSIVE}; VkBuffer probe; CK(vkCreateBuffer(d,&bi,NULL,&probe));
    VkMemoryRequirements mr; vkGetBufferMemoryRequirements(d,probe,&mr); vkDestroyBuffer(d,probe,NULL);
    uint32_t mt_coh=choose(&mp,mr.memoryTypeBits,VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,0);
    uint32_t mt_cached=choose(&mp,mr.memoryTypeBits,VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT,VK_MEMORY_PROPERTY_HOST_CACHED_BIT);
    if(mt_coh==UINT32_MAX){fprintf(stderr,"no HOST_VISIBLE|HOST_COHERENT memory\n");return 2;} if(mt_cached==UINT32_MAX)mt_cached=mt_coh;
    printf("mapsync memory coherent_type=%u flags=0x%x cached_type=%u flags=0x%x\n",mt_coh,mp.memoryTypes[mt_coh].propertyFlags,mt_cached,mp.memoryTypes[mt_cached].propertyFlags);
    VkCommandPoolCreateInfo pci={.sType=VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,.flags=VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,.queueFamilyIndex=qi}; VkCommandPool pool; CK(vkCreateCommandPool(d,&pci,NULL,&pool));
    VkCommandBufferAllocateInfo cai={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,.commandPool=pool,.level=VK_COMMAND_BUFFER_LEVEL_PRIMARY,.commandBufferCount=1}; VkCommandBuffer cb; CK(vkAllocateCommandBuffers(d,&cai,&cb));
    VkFenceCreateInfo fci={.sType=VK_STRUCTURE_TYPE_FENCE_CREATE_INFO}; VkFence fence; CK(vkCreateFence(d,&fci,NULL,&fence));
    VkSemaphoreTypeCreateInfo st={.sType=VK_STRUCTURE_TYPE_SEMAPHORE_TYPE_CREATE_INFO,.semaphoreType=VK_SEMAPHORE_TYPE_TIMELINE,.initialValue=0}; VkSemaphoreCreateInfo sci={.sType=VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO,.pNext=&st}; VkSemaphore sem; CK(vkCreateSemaphore(d,&sci,NULL,&sem));
    const char modes[]="abcde"; int total=0, bad=0;
    for(int inv=0;inv<=1;inv++) for(int m=0;m<5;m++) {
        uint32_t mt=inv?mt_cached:mt_coh; VkBuffer b; CK(vkCreateBuffer(d,&bi,NULL,&b)); VkMemoryAllocateInfo mai={.sType=VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,.allocationSize=mr.size,.memoryTypeIndex=mt}; VkDeviceMemory mem; CK(vkAllocateMemory(d,&mai,NULL,&mem)); CK(vkBindBufferMemory(d,b,mem,0));
        uint32_t *p=NULL; CK(vkMapMemory(d,mem,0,VK_WHOLE_SIZE,0,(void**)&p)); memset(p,0,(size_t)mr.size);
        uint32_t want=0xA5A50000u+(uint32_t)(inv*5+m+1); CK(vkResetCommandBuffer(cb,0)); VkCommandBufferBeginInfo cbi={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO}; CK(vkBeginCommandBuffer(cb,&cbi)); vkCmdFillBuffer(cb,b,0,4096,want); CK(vkEndCommandBuffer(cb));
        VkSubmitInfo si={.sType=VK_STRUCTURE_TYPE_SUBMIT_INFO,.commandBufferCount=1,.pCommandBuffers=&cb};
        if(m==0){CK(vkResetFences(d,1,&fence));CK(vkQueueSubmit(q,1,&si,fence));CK(vkWaitForFences(d,1,&fence,VK_TRUE,UINT64_MAX));}
        else if(m==1||m==2){uint64_t val=(uint64_t)(inv*5+m+1); VkTimelineSemaphoreSubmitInfo tsi={.sType=VK_STRUCTURE_TYPE_TIMELINE_SEMAPHORE_SUBMIT_INFO,.signalSemaphoreValueCount=1,.pSignalSemaphoreValues=&val}; VkSemaphore signal=sem; si.pNext=&tsi;si.signalSemaphoreCount=1;si.pSignalSemaphores=&signal;CK(vkQueueSubmit(q,1,&si,VK_NULL_HANDLE)); if(m==1){VkSemaphoreWaitInfo wi={.sType=VK_STRUCTURE_TYPE_SEMAPHORE_WAIT_INFO,.semaphoreCount=1,.pSemaphores=&sem,.pValues=&val};CK(vkWaitSemaphores(d,&wi,UINT64_MAX));}else{uint64_t got=0;do{CK(vkGetSemaphoreCounterValue(d,sem,&got));}while(got<val);}}
        else {CK(vkQueueSubmit(q,1,&si,VK_NULL_HANDLE)); if(m==3)CK(vkQueueWaitIdle(q));else CK(vkDeviceWaitIdle(d));}
        if(inv){VkMappedMemoryRange range={.sType=VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE,.memory=mem,.offset=0,.size=VK_WHOLE_SIZE};CK(vkInvalidateMappedMemoryRanges(d,1,&range));}
        int ok=1; for(unsigned i=0;i<1024;i++)if(p[i]!=want){ok=0;break;} printf("mapsync mode=%c inv=%d %s got=0x%08x\n",modes[m],inv,ok?"ok":"BAD",p[0]); if(!ok)bad++; total++;
        vkUnmapMemory(d,mem);vkFreeMemory(d,mem,NULL);vkDestroyBuffer(d,b,NULL);
    }
    if(!bad) printf("VKB mapsync ok modes=%d\n",total); else printf("VKB mapsync BAD modes=%d failures=%d\n",total,bad);
    vkDestroySemaphore(d,sem,NULL);vkDestroyFence(d,fence,NULL);vkDestroyCommandPool(d,pool,NULL);vkDestroyDevice(d,NULL);vkDestroyInstance(in,NULL);return bad?1:0;
}
