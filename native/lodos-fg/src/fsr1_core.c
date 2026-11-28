// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#include "fsr1_core.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
#define A_CPU 1
#include "../third_party/amd-fsr1/ffx_a.h"
#include "../third_party/amd-fsr1/ffx_fsr1.h"
static VkResult module(LodosFsr1 *c, const uint32_t *p, size_t n,
                       VkShaderModule *out) {
  VkShaderModuleCreateInfo ci = {
      .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
      .codeSize = n,
      .pCode = p};
  return c->vk.CreateShaderModule(c->device, &ci, NULL, out);
}
static VkResult pipeline(LodosFsr1 *c, const uint32_t *p, size_t n,
                         VkPipeline *out) {
  VkShaderModule m;
  VkResult r = module(c, p, n, &m);
  if (r)
    return r;
  VkComputePipelineCreateInfo ci = {
      .sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO,
      .stage = {.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
                .stage = VK_SHADER_STAGE_COMPUTE_BIT,
                .module = m,
                .pName = "main"},
      .layout = c->pipeline_layout};
  r = c->vk.CreateComputePipelines(c->device, VK_NULL_HANDLE, 1, &ci, NULL,
                                   out);
  c->vk.DestroyShaderModule(c->device, m, NULL);
  return r;
}
VkResult lodos_fsr1_create(LodosFsr1 *c, VkDevice d, const LodosFsr1Vk *v,
                           const uint32_t *e, size_t en, const uint32_t *rspv,
                           size_t rn) {
  memset(c, 0, sizeof(*c));
  c->device = d;
  c->vk = *v;
  VkDescriptorSetLayoutBinding b[2] = {
      {.binding = 0,
       .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
       .descriptorCount = 1,
       .stageFlags = VK_SHADER_STAGE_COMPUTE_BIT},
      {.binding = 1,
       .descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_IMAGE,
       .descriptorCount = 1,
       .stageFlags = VK_SHADER_STAGE_COMPUTE_BIT}};
  VkDescriptorSetLayoutCreateInfo si = {
      .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
      .bindingCount = 2,
      .pBindings = b};
  VkResult x = v->CreateDescriptorSetLayout(d, &si, NULL, &c->set_layout);
  if (x)
    return x;
  VkPushConstantRange pc = {.stageFlags = VK_SHADER_STAGE_COMPUTE_BIT,
                            .size = 64};
  VkPipelineLayoutCreateInfo pi = {
      .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
      .setLayoutCount = 1,
      .pSetLayouts = &c->set_layout,
      .pushConstantRangeCount = 1,
      .pPushConstantRanges = &pc};
  if ((x = v->CreatePipelineLayout(d, &pi, NULL, &c->pipeline_layout)))
    goto fail;
  VkDescriptorPoolSize ps[2] = {{VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 2},
                                {VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, 2}};
  VkDescriptorPoolCreateInfo dpi = {
      .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
      .maxSets = 2,
      .poolSizeCount = 2,
      .pPoolSizes = ps};
  if ((x = v->CreateDescriptorPool(d, &dpi, NULL, &c->pool)))
    goto fail;
  VkDescriptorSetLayout ls[2] = {c->set_layout, c->set_layout};
  VkDescriptorSet sets[2];
  VkDescriptorSetAllocateInfo ai = {
      .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
      .descriptorPool = c->pool,
      .descriptorSetCount = 2,
      .pSetLayouts = ls};
  if ((x = v->AllocateDescriptorSets(d, &ai, sets)))
    goto fail;
  c->easu_set = sets[0];
  c->rcas_set = sets[1];
  VkSamplerCreateInfo sm = {
      .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
      .magFilter = VK_FILTER_LINEAR,
      .minFilter = VK_FILTER_LINEAR,
      .mipmapMode = VK_SAMPLER_MIPMAP_MODE_NEAREST,
      .addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
      .addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
      .addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
      .maxLod = 0};
  if ((x = v->CreateSampler(d, &sm, NULL, &c->sampler)))
    goto fail;
  if ((x = pipeline(c, e, en, &c->easu)) ||
      (x = pipeline(c, rspv, rn, &c->rcas)))
    goto fail;
  return VK_SUCCESS;
fail:
  lodos_fsr1_destroy(c);
  return x;
}
void lodos_fsr1_destroy(LodosFsr1 *c) {
  if (!c || !c->device)
    return;
  LodosFsr1Vk *v = &c->vk;
  VkDevice d = c->device;
  if (c->easu)
    v->DestroyPipeline(d, c->easu, NULL);
  if (c->rcas)
    v->DestroyPipeline(d, c->rcas, NULL);
  if (c->sampler)
    v->DestroySampler(d, c->sampler, NULL);
  if (c->pool)
    v->DestroyDescriptorPool(d, c->pool, NULL);
  if (c->pipeline_layout)
    v->DestroyPipelineLayout(d, c->pipeline_layout, NULL);
  if (c->set_layout)
    v->DestroyDescriptorSetLayout(d, c->set_layout, NULL);
  memset(c, 0, sizeof(*c));
}
VkResult lodos_fsr1_record(LodosFsr1 *c, VkCommandBuffer cmd, VkImageView src,
                           VkImageView mid, VkImageView dst, uint32_t sw,
                           uint32_t sh, uint32_t ow, uint32_t oh, float sharp) {
  if (!ow || !oh || !sw || !sh || ow > sw * 4 || oh > sh * 4)
    return VK_ERROR_INITIALIZATION_FAILED;
  LodosFsr1Vk *v = &c->vk;
  VkDescriptorImageInfo a = {c->sampler, src, VK_IMAGE_LAYOUT_GENERAL},
                        b = {VK_NULL_HANDLE, mid, VK_IMAGE_LAYOUT_GENERAL},
                        d = {c->sampler, mid, VK_IMAGE_LAYOUT_GENERAL},
                        e = {VK_NULL_HANDLE, dst, VK_IMAGE_LAYOUT_GENERAL};
  VkWriteDescriptorSet w[4] = {
      {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
       .dstSet = c->easu_set,
       .dstBinding = 0,
       .descriptorCount = 1,
       .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
       .pImageInfo = &a},
      {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
       .dstSet = c->easu_set,
       .dstBinding = 1,
       .descriptorCount = 1,
       .descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_IMAGE,
       .pImageInfo = &b},
      {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
       .dstSet = c->rcas_set,
       .dstBinding = 0,
       .descriptorCount = 1,
       .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
       .pImageInfo = &d},
      {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
       .dstSet = c->rcas_set,
       .dstBinding = 1,
       .descriptorCount = 1,
       .descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_IMAGE,
       .pImageInfo = &e}};
  v->UpdateDescriptorSets(c->device, 4, w, 0, NULL);
  uint32_t con[16] = {0};
  FsrEasuCon(con, con + 4, con + 8, con + 12, (float)sw, (float)sh, (float)sw,
             (float)sh, (float)ow, (float)oh);
  v->CmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, c->easu);
  v->CmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_COMPUTE,
                           c->pipeline_layout, 0, 1, &c->easu_set, 0, NULL);
  v->CmdPushConstants(cmd, c->pipeline_layout, VK_SHADER_STAGE_COMPUTE_BIT, 0,
                      64, con);
  v->CmdDispatch(cmd, (ow + 7) / 8, (oh + 7) / 8, 1);
  VkMemoryBarrier mb = {.sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER,
                        .srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT,
                        .dstAccessMask = VK_ACCESS_SHADER_READ_BIT};
  v->CmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                        VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 1, &mb, 0,
                        NULL, 0, NULL);
  uint32_t rc[4];
  FsrRcasCon(rc, sharp);
  v->CmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, c->rcas);
  v->CmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_COMPUTE,
                           c->pipeline_layout, 0, 1, &c->rcas_set, 0, NULL);
  v->CmdPushConstants(cmd, c->pipeline_layout, VK_SHADER_STAGE_COMPUTE_BIT, 0,
                      16, rc);
  v->CmdDispatch(cmd, (ow + 7) / 8, (oh + 7) / 8, 1);
  return VK_SUCCESS;
}
