// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#ifndef LODOS_FSR1_CORE_H
#define LODOS_FSR1_CORE_H
#include <vulkan/vulkan.h>
#include <stdint.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Scale is input pixels per output pixel: quality 1.5x, balanced 1.7x, performance 2x. */
typedef enum { LODOS_FSR1_QUALITY, LODOS_FSR1_BALANCED, LODOS_FSR1_PERFORMANCE } LodosFsr1Preset;
typedef struct {
 PFN_vkCreateShaderModule CreateShaderModule; PFN_vkDestroyShaderModule DestroyShaderModule;
 PFN_vkCreateDescriptorSetLayout CreateDescriptorSetLayout; PFN_vkDestroyDescriptorSetLayout DestroyDescriptorSetLayout;
 PFN_vkCreatePipelineLayout CreatePipelineLayout; PFN_vkDestroyPipelineLayout DestroyPipelineLayout;
 PFN_vkCreateDescriptorPool CreateDescriptorPool; PFN_vkDestroyDescriptorPool DestroyDescriptorPool;
 PFN_vkAllocateDescriptorSets AllocateDescriptorSets; PFN_vkUpdateDescriptorSets UpdateDescriptorSets;
 PFN_vkCreateSampler CreateSampler; PFN_vkDestroySampler DestroySampler;
 PFN_vkCreateComputePipelines CreateComputePipelines; PFN_vkDestroyPipeline DestroyPipeline;
 PFN_vkCmdBindPipeline CmdBindPipeline; PFN_vkCmdBindDescriptorSets CmdBindDescriptorSets;
 PFN_vkCmdPushConstants CmdPushConstants; PFN_vkCmdDispatch CmdDispatch; PFN_vkCmdPipelineBarrier CmdPipelineBarrier;
} LodosFsr1Vk;
static const float LODOS_FSR1_SCALE[] = {1.5f, 1.7f, 2.0f};
typedef struct {
 VkDevice device; VkDescriptorSetLayout set_layout; VkPipelineLayout pipeline_layout;
 VkPipeline easu, rcas; VkDescriptorPool pool; VkSampler sampler;
 VkDescriptorSet easu_set, rcas_set; uint32_t out_w,out_h;
 LodosFsr1Vk vk;
} LodosFsr1;
VkResult lodos_fsr1_create(LodosFsr1*, VkDevice, const LodosFsr1Vk*, const uint32_t *easu_spv, size_t easu_size, const uint32_t *rcas_spv, size_t rcas_size);
void lodos_fsr1_destroy(LodosFsr1*);
/* Images must be RGBA8 UNORM and in GENERAL layout; intermediate is output-sized. */
VkResult lodos_fsr1_record(LodosFsr1*, VkCommandBuffer, VkImageView src, VkImageView intermediate,
                           VkImageView dst, uint32_t src_w,uint32_t src_h,uint32_t out_w,uint32_t out_h,float sharpness_stops);
#ifdef __cplusplus
}
#endif
#endif
