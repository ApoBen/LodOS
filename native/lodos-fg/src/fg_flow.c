#include "fg_flow.h"
#include "luma_image_spv.h"
#include "pyramid_spv.h"
#include "flow_spv.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>

typedef struct { VkBuffer b; VkDeviceMemory m; VkDeviceSize size; } Buf;
struct fg_flow { fg_flow_vk v; VkDevice d; uint32_t w,h,qw,qh,cols,rows; VkSampler sampler; VkDescriptorSetLayout dsl, image_dsl; VkPipelineLayout pl,image_pl; VkPipeline luma,pyramid,flow; VkDescriptorPool pool; VkDescriptorSet ds,image_ds; Buf a,b,a2,b2,a4,b4,a8,b8,out; };
static int buffer_new(fg_flow*f,Buf*b,VkDeviceSize n){VkBufferCreateInfo ci={.sType=VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,.size=n,.usage=VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,.sharingMode=VK_SHARING_MODE_EXCLUSIVE};if(f->v.CreateBuffer(f->d,&ci,0,&b->b)!=VK_SUCCESS)return 0;VkMemoryRequirements mr;f->v.GetBufferMemoryRequirements(f->d,b->b,&mr);VkPhysicalDeviceMemoryProperties mp;f->v.GetPhysicalDeviceMemoryProperties((VkPhysicalDevice)0,&mp);return 0;}
