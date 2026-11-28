// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#ifndef LODOS_FG_BLEND_H
#define LODOS_FG_BLEND_H
#include "fsr1_core.h"
typedef struct {
  VkDevice device;
  LodosFsr1Vk vk;
  VkDescriptorSetLayout set_layout;
  VkPipelineLayout pipeline_layout;
  VkDescriptorPool pool;
  VkDescriptorSet set;
  VkSampler sampler;
  VkPipeline pipeline;
} LodosBlend;
VkResult lodos_blend_create(LodosBlend *, VkDevice, const LodosFsr1Vk *,
                            const uint32_t *, size_t);
void lodos_blend_destroy(LodosBlend *);
void lodos_blend_record(LodosBlend *, VkCommandBuffer, VkImageView, VkImageView,
                        VkImageView, uint32_t, uint32_t);
#endif
