// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
// Vulkan layer: at most one viewport and scissor reach the driver. For GPUs with maxViewports = 1 (Arm Mali) under a
// wrapper that reports multiViewport all the same: Arm's driver writes past its stack when it gets two or more.
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <android/log.h>
#include <vulkan/vulkan.h>
#include <vulkan/vk_layer.h>
#define X __attribute__((visibility("default")))
#define N 16
typedef struct { void *key; PFN_vkGetInstanceProcAddr gipa; PFN_vkDestroyInstance destroy; } Inst;
typedef struct { void *key; PFN_vkGetDeviceProcAddr gdpa; PFN_vkDestroyDevice destroy; PFN_vkCreateGraphicsPipelines pipes;
  PFN_vkCmdSetViewport vp; PFN_vkCmdSetScissor sc; PFN_vkCmdSetViewportWithCount vpc; PFN_vkCmdSetScissorWithCount scc; } Dev;
static Inst insts[N]; static Dev devs[N]; static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
#define KEY(h) (*(void **)(h))
static Inst *inst(void *h) { for (int i = 0; i < N; i++) if (insts[i].key == KEY(h)) return &insts[i]; return 0; }
static Dev *dev(void *h) { for (int i = 0; i < N; i++) if (devs[i].key == KEY(h)) return &devs[i]; return 0; }
static uint32_t cut(uint32_t n) {
  static int told; if (n > 1 && !__atomic_exchange_n(&told, 1, __ATOMIC_RELAXED))
    __android_log_print(ANDROID_LOG_INFO, "LodosViewport", "the game asks for %u viewports, the GPU has one: only the first is used", n);
  return n > 1 ? 1 : n; }

static VKAPI_ATTR VkResult VKAPI_CALL CreateInstance(const VkInstanceCreateInfo *ci, const VkAllocationCallbacks *a, VkInstance *out) {
  VkLayerInstanceCreateInfo *l = (void *)ci->pNext;
  while (l && !(l->sType == VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO && l->function == VK_LAYER_LINK_INFO)) l = (void *)l->pNext;
  if (!l) return VK_ERROR_INITIALIZATION_FAILED;
  PFN_vkGetInstanceProcAddr g = l->u.pLayerInfo->pfnNextGetInstanceProcAddr; l->u.pLayerInfo = l->u.pLayerInfo->pNext;
  VkResult r = ((PFN_vkCreateInstance)g(0, "vkCreateInstance"))(ci, a, out); if (r) return r;
  pthread_mutex_lock(&mu); r = VK_ERROR_INITIALIZATION_FAILED;
  for (int i = 0; i < N; i++) if (!insts[i].key) { insts[i] = (Inst){KEY(*out), g, (void *)g(*out, "vkDestroyInstance")}; r = 0; break; }
  pthread_mutex_unlock(&mu); return r; }
static VKAPI_ATTR void VKAPI_CALL DestroyInstance(VkInstance i, const VkAllocationCallbacks *a) {
  if (!i) return; Inst *s = inst(i); if (!s) return; PFN_vkDestroyInstance f = s->destroy; s->key = 0; f(i, a); }
static VKAPI_ATTR VkResult VKAPI_CALL CreateDevice(VkPhysicalDevice p, const VkDeviceCreateInfo *ci, const VkAllocationCallbacks *a, VkDevice *out) {
  VkLayerDeviceCreateInfo *l = (void *)ci->pNext;
  while (l && !(l->sType == VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO && l->function == VK_LAYER_LINK_INFO)) l = (void *)l->pNext;
  if (!l) return VK_ERROR_INITIALIZATION_FAILED;
  PFN_vkGetInstanceProcAddr gi = l->u.pLayerInfo->pfnNextGetInstanceProcAddr; PFN_vkGetDeviceProcAddr g = l->u.pLayerInfo->pfnNextGetDeviceProcAddr;
  l->u.pLayerInfo = l->u.pLayerInfo->pNext; Inst *s = inst(p);
  PFN_vkCreateDevice f = (void *)gi(0, "vkCreateDevice"); (void)s; if (!f) return VK_ERROR_INITIALIZATION_FAILED;
  VkResult r = f(p, ci, a, out); if (r) return r; VkDevice d = *out;
  Dev n = {KEY(d), g, (void *)g(d, "vkDestroyDevice"), (void *)g(d, "vkCreateGraphicsPipelines"), (void *)g(d, "vkCmdSetViewport"), (void *)g(d, "vkCmdSetScissor"),
    (void *)g(d, "vkCmdSetViewportWithCount"), (void *)g(d, "vkCmdSetScissorWithCount")};
  if (!n.vpc) n.vpc = (void *)g(d, "vkCmdSetViewportWithCountEXT"); if (!n.scc) n.scc = (void *)g(d, "vkCmdSetScissorWithCountEXT");
  pthread_mutex_lock(&mu); int ok = 0; for (int i = 0; i < N && !ok; i++) if (!devs[i].key) { devs[i] = n; ok = 1; }
  pthread_mutex_unlock(&mu); return ok ? VK_SUCCESS : VK_ERROR_INITIALIZATION_FAILED; }
static VKAPI_ATTR void VKAPI_CALL DestroyDevice(VkDevice d, const VkAllocationCallbacks *a) {
  if (!d) return; Dev *s = dev(d); if (!s) return; PFN_vkDestroyDevice f = s->destroy; s->key = 0; f(d, a); }

static VKAPI_ATTR void VKAPI_CALL SetViewport(VkCommandBuffer b, uint32_t first, uint32_t n, const VkViewport *v) { if (!first && n) dev(b)->vp(b, 0, cut(n), v); }
static VKAPI_ATTR void VKAPI_CALL SetScissor(VkCommandBuffer b, uint32_t first, uint32_t n, const VkRect2D *s) { if (!first && n) dev(b)->sc(b, 0, cut(n), s); }
static VKAPI_ATTR void VKAPI_CALL SetViewportWithCount(VkCommandBuffer b, uint32_t n, const VkViewport *v) { dev(b)->vpc(b, cut(n), v); }
static VKAPI_ATTR void VKAPI_CALL SetScissorWithCount(VkCommandBuffer b, uint32_t n, const VkRect2D *s) { dev(b)->scc(b, cut(n), s); }
static VKAPI_ATTR VkResult VKAPI_CALL CreateGraphicsPipelines(VkDevice d, VkPipelineCache c, uint32_t n, const VkGraphicsPipelineCreateInfo *ci, const VkAllocationCallbacks *a, VkPipeline *out) {
  int many = 0; for (uint32_t i = 0; i < n; i++) many |= ci[i].pViewportState && (ci[i].pViewportState->viewportCount > 1 || ci[i].pViewportState->scissorCount > 1);
  if (!many) return dev(d)->pipes(d, c, n, ci, a, out);
  VkGraphicsPipelineCreateInfo *p = malloc(n * sizeof *p); VkPipelineViewportStateCreateInfo *v = malloc(n * sizeof *v);
  if (!p || !v) { free(p); free(v); return VK_ERROR_OUT_OF_HOST_MEMORY; }
  memcpy(p, ci, n * sizeof *p);
  for (uint32_t i = 0; i < n; i++) if (ci[i].pViewportState) { v[i] = *ci[i].pViewportState; v[i].viewportCount = cut(v[i].viewportCount); v[i].scissorCount = cut(v[i].scissorCount); p[i].pViewportState = &v[i]; }
  VkResult r = dev(d)->pipes(d, c, n, p, a, out); free(p); free(v); return r; }

static const struct { const char *name; void *f; int device; } hooks[] = {
  {"vkCreateInstance", CreateInstance}, {"vkDestroyInstance", DestroyInstance}, {"vkCreateDevice", CreateDevice}, {"vkDestroyDevice", DestroyDevice, 1},
  {"vkCreateGraphicsPipelines", CreateGraphicsPipelines, 1}, {"vkCmdSetViewport", SetViewport, 1}, {"vkCmdSetScissor", SetScissor, 1},
  {"vkCmdSetViewportWithCount", SetViewportWithCount, 1}, {"vkCmdSetViewportWithCountEXT", SetViewportWithCount, 1},
  {"vkCmdSetScissorWithCount", SetScissorWithCount, 1}, {"vkCmdSetScissorWithCountEXT", SetScissorWithCount, 1}};
X VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL LodosViewport_GetDeviceProcAddr(VkDevice d, const char *name) {
  if (!strcmp(name, "vkGetDeviceProcAddr")) return (PFN_vkVoidFunction)LodosViewport_GetDeviceProcAddr;
  Dev *s = d ? dev(d) : 0; PFN_vkVoidFunction next = s ? s->gdpa(d, name) : 0;
  for (size_t i = 0; i < sizeof hooks / sizeof *hooks; i++) if (hooks[i].device && !strcmp(name, hooks[i].name)) return next || !s ? (PFN_vkVoidFunction)hooks[i].f : 0;
  return next; }
X VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL LodosViewport_GetInstanceProcAddr(VkInstance in, const char *name) {
  if (!strcmp(name, "vkGetInstanceProcAddr")) return (PFN_vkVoidFunction)LodosViewport_GetInstanceProcAddr;
  if (!strcmp(name, "vkGetDeviceProcAddr")) return (PFN_vkVoidFunction)LodosViewport_GetDeviceProcAddr;
  for (size_t i = 0; i < sizeof hooks / sizeof *hooks; i++) if (!strcmp(name, hooks[i].name)) return (PFN_vkVoidFunction)hooks[i].f;
  Inst *s = in ? inst(in) : 0; return s ? s->gipa(in, name) : 0; }
