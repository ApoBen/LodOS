// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#ifndef FG_FLOW_H
#define FG_FLOW_H
#include <vulkan/vulkan.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct fg_flow fg_flow;
typedef struct fg_flow_vk {
 PFN_vkCreateSampler CreateSampler; PFN_vkDestroySampler DestroySampler; PFN_vkCreateBuffer CreateBuffer; PFN_vkDestroyBuffer DestroyBuffer; PFN_vkGetBufferMemoryRequirements GetBufferMemoryRequirements; PFN_vkAllocateMemory AllocateMemory; PFN_vkFreeMemory FreeMemory; PFN_vkBindBufferMemory BindBufferMemory; PFN_vkMapMemory MapMemory; PFN_vkUnmapMemory UnmapMemory;
 PFN_vkCreateDescriptorSetLayout CreateDescriptorSetLayout; PFN_vkDestroyDescriptorSetLayout DestroyDescriptorSetLayout; PFN_vkCreatePipelineLayout CreatePipelineLayout; PFN_vkDestroyPipelineLayout DestroyPipelineLayout; PFN_vkCreateShaderModule CreateShaderModule; PFN_vkDestroyShaderModule DestroyShaderModule; PFN_vkCreateComputePipelines CreateComputePipelines; PFN_vkDestroyPipeline DestroyPipeline;
 PFN_vkCreateDescriptorPool CreateDescriptorPool; PFN_vkDestroyDescriptorPool DestroyDescriptorPool; PFN_vkAllocateDescriptorSets AllocateDescriptorSets; PFN_vkUpdateDescriptorSets UpdateDescriptorSets;
 PFN_vkCmdCopyImageToBuffer CmdCopyImageToBuffer; PFN_vkCmdPipelineBarrier CmdPipelineBarrier; PFN_vkCmdBindPipeline CmdBindPipeline; PFN_vkCmdBindDescriptorSets CmdBindDescriptorSets; PFN_vkCmdPushConstants CmdPushConstants; PFN_vkCmdDispatch CmdDispatch;
 PFN_vkGetPhysicalDeviceMemoryProperties GetPhysicalDeviceMemoryProperties;
} fg_flow_vk;
fg_flow *fg_flow_create(const fg_flow_vk *vk, VkDevice dev, VkPhysicalDevice pd, uint32_t w, uint32_t h);
void fg_flow_record(fg_flow *f, VkCommandBuffer cb, VkImageView prev, VkImageView cur);
int fg_flow_stats(fg_flow *f, int *blocks, int *moving, int *mode_dx, int *mode_dy);
void fg_flow_destroy(fg_flow *f);
#ifdef __cplusplus
}
#endif
#endif
