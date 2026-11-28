// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#include "fg_blend.h"
#include <string.h>

VkResult lodos_blend_create(LodosBlend *c, VkDevice d, const LodosFsr1Vk *v,
                            const uint32_t *spv, size_t size) {
  memset(c, 0, sizeof(*c));
  c->device = d;
  c->vk = *v;
  VkDescriptorSetLayoutBinding bindings[3] = {
      {.binding = 0,
       .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
       .descriptorCount = 1,
       .stageFlags = VK_SHADER_STAGE_COMPUTE_BIT},
      {.binding = 1,
       .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
       .descriptorCount = 1,
       .stageFlags = VK_SHADER_STAGE_COMPUTE_BIT},
      {.binding = 2,
       .descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_IMAGE,
       .descriptorCount = 1,
       .stageFlags = VK_SHADER_STAGE_COMPUTE_BIT}};
  VkDescriptorSetLayoutCreateInfo si = {
      .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
      .bindingCount = 3,
      .pBindings = bindings};
  VkResult r = v->CreateDescriptorSetLayout(d, &si, NULL, &c->set_layout);
  if (r != VK_SUCCESS)
    goto fail;
  VkPipelineLayoutCreateInfo pi = {
      .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
      .setLayoutCount = 1,
      .pSetLayouts = &c->set_layout};
  r = v->CreatePipelineLayout(d, &pi, NULL, &c->pipeline_layout);
  if (r != VK_SUCCESS)
    goto fail;
  VkDescriptorPoolSize ps[2] = {{VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 2},
                                {VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, 1}};
  VkDescriptorPoolCreateInfo dpi = {
      .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
      .maxSets = 1,
      .poolSizeCount = 2,
      .pPoolSizes = ps};
  r = v->CreateDescriptorPool(d, &dpi, NULL, &c->pool);
  if (r != VK_SUCCESS)
    goto fail;
  VkDescriptorSetAllocateInfo ai = {
      .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
      .descriptorPool = c->pool,
      .descriptorSetCount = 1,
      .pSetLayouts = &c->set_layout};
  r = v->AllocateDescriptorSets(d, &ai, &c->set);
  if (r != VK_SUCCESS)
    goto fail;
  VkSamplerCreateInfo sm = {
      .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
      .magFilter = VK_FILTER_NEAREST,
      .minFilter = VK_FILTER_NEAREST,
      .mipmapMode = VK_SAMPLER_MIPMAP_MODE_NEAREST,
      .addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
      .addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
      .addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
      .maxLod = 0};
  r = v->CreateSampler(d, &sm, NULL, &c->sampler);
  if (r != VK_SUCCESS)
    goto fail;
  VkShaderModuleCreateInfo mi = {
      .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
      .codeSize = size,
      .pCode = spv};
  VkShaderModule module = VK_NULL_HANDLE;
  r = v->CreateShaderModule(d, &mi, NULL, &module);
  if (r != VK_SUCCESS)
    goto fail;
  VkComputePipelineCreateInfo ci = {
      .sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO,
      .stage = {.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
                .stage = VK_SHADER_STAGE_COMPUTE_BIT,
                .module = module,
                .pName = "main"},
      .layout = c->pipeline_layout};
  r = v->CreateComputePipelines(d, VK_NULL_HANDLE, 1, &ci, NULL, &c->pipeline);
  v->DestroyShaderModule(d, module, NULL);
  if (r != VK_SUCCESS)
    goto fail;
  return VK_SUCCESS;
fail:
  lodos_blend_destroy(c);
  return r;
}

void lodos_blend_destroy(LodosBlend *c) {
  if (!c || !c->device)
    return;
  if (c->pipeline)
    c->vk.DestroyPipeline(c->device, c->pipeline, NULL);
  if (c->sampler)
    c->vk.DestroySampler(c->device, c->sampler, NULL);
  if (c->pool)
    c->vk.DestroyDescriptorPool(c->device, c->pool, NULL);
  if (c->pipeline_layout)
    c->vk.DestroyPipelineLayout(c->device, c->pipeline_layout, NULL);
  if (c->set_layout)
    c->vk.DestroyDescriptorSetLayout(c->device, c->set_layout, NULL);
  memset(c, 0, sizeof(*c));
}

void lodos_blend_record(LodosBlend *c, VkCommandBuffer cmd, VkImageView prev,
                        VkImageView cur, VkImageView out, uint32_t w,
                        uint32_t h) {
  VkDescriptorImageInfo images[3] = {
      {c->sampler, prev, VK_IMAGE_LAYOUT_GENERAL},
      {c->sampler, cur, VK_IMAGE_LAYOUT_GENERAL},
      {VK_NULL_HANDLE, out, VK_IMAGE_LAYOUT_GENERAL}};
  VkWriteDescriptorSet writes[3];
  memset(writes, 0, sizeof(writes));
  for (uint32_t i = 0; i < 3; ++i) {
    writes[i].sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
    writes[i].dstSet = c->set;
    writes[i].dstBinding = i;
    writes[i].descriptorCount = 1;
    writes[i].descriptorType = i == 2
                                   ? VK_DESCRIPTOR_TYPE_STORAGE_IMAGE
                                   : VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    writes[i].pImageInfo = &images[i];
  }
  c->vk.UpdateDescriptorSets(c->device, 3, writes, 0, NULL);
  c->vk.CmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, c->pipeline);
  c->vk.CmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_COMPUTE,
                              c->pipeline_layout, 0, 1, &c->set, 0, NULL);
  c->vk.CmdDispatch(cmd, (w + 7) / 8, (h + 7) / 8, 1);
}
