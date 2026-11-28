// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#define VK_NO_PROTOTYPES
#include "fg_blend.h"
#include "fg_flow.h"
#include "fsr1_core.h"
#include "pace.h"
#include "fsr1_spv.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vk_layer.h>
#include <vulkan/vulkan.h>

typedef struct InstanceDispatch {
  void *key;
  VkInstance instance;
  PFN_vkGetInstanceProcAddr gipa;
  PFN_vkGetDeviceProcAddr gdpa;
  PFN_vkDestroyInstance destroy_instance;
  PFN_vkEnumeratePhysicalDevices enumerate_physical_devices;
  PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR get_caps;
  PFN_vkGetPhysicalDeviceSurfaceCapabilities2KHR get_caps2;
  PFN_vkGetPhysicalDeviceQueueFamilyProperties get_queue_families;
  PFN_vkGetPhysicalDeviceProperties get_properties;
  struct InstanceDispatch *next;
} InstanceDispatch;
typedef struct PhysicalDispatch {
  void *key;
  InstanceDispatch *instance;
  struct PhysicalDispatch *next;
} PhysicalDispatch;
typedef struct DeviceDispatch {
  void *key;
  VkDevice device;
  PFN_vkGetDeviceProcAddr gdpa;
  PFN_vkDestroyDevice destroy_device;
  PFN_vkCreateSwapchainKHR create_swapchain;
  PFN_vkGetSwapchainImagesKHR get_images;
  PFN_vkAcquireNextImageKHR acquire;
  PFN_vkQueuePresentKHR present;
  PFN_vkDestroySwapchainKHR destroy_swapchain;
  PFN_vkGetDeviceQueue get_queue;
  PFN_vkCreateImage create_image;
  PFN_vkDestroyImage destroy_image;
  PFN_vkGetImageMemoryRequirements get_requirements;
  PFN_vkAllocateMemory allocate_memory;
  PFN_vkFreeMemory free_memory;
  PFN_vkBindImageMemory bind_image;
  PFN_vkCreateCommandPool create_pool;
  PFN_vkDestroyCommandPool destroy_pool;
  PFN_vkAllocateCommandBuffers allocate_cmd;
  PFN_vkFreeCommandBuffers free_cmd;
  PFN_vkBeginCommandBuffer begin_cmd;
  PFN_vkEndCommandBuffer end_cmd;
  PFN_vkCmdPipelineBarrier barrier;
  PFN_vkCmdBlitImage blit;
  PFN_vkQueueSubmit submit;
  PFN_vkQueueWaitIdle wait_idle;
  PFN_vkCreateSemaphore create_semaphore;
  PFN_vkDestroySemaphore destroy_semaphore;
  PFN_vkCreateBuffer create_buffer;
  PFN_vkDestroyBuffer destroy_buffer;
  PFN_vkGetBufferMemoryRequirements get_buffer_requirements;
  PFN_vkBindBufferMemory bind_buffer;
  PFN_vkMapMemory map_memory;
  PFN_vkUnmapMemory unmap_memory;
  PFN_vkCmdCopyImageToBuffer copy_image_to_buffer;
  PFN_vkCreateImageView create_view;
  PFN_vkDestroyImageView destroy_view;
  PFN_vkCmdCopyImage copy_image;
  PFN_vkCreateFence create_fence;
  PFN_vkWaitForFences wait_fences;
  PFN_vkDestroyFence destroy_fence;
  PFN_vkCreateQueryPool create_query_pool;
  PFN_vkDestroyQueryPool destroy_query_pool;
  PFN_vkCmdResetQueryPool reset_query_pool;
  PFN_vkCmdWriteTimestamp write_timestamp;
  PFN_vkGetQueryPoolResults get_query_results;
  LodosFsr1Vk fsr_vk;
  fg_flow_vk flow_vk;
  VkPhysicalDevice physical;
  VkQueue queue;
  uint32_t queue_family;
  uint64_t downstream_presents;
  float timestamp_period;
  uint32_t timestamp_valid_bits;
  struct ProxySwapchain *swaps;
  struct DeviceDispatch *next;
} DeviceDispatch;
typedef struct ProxySwapchain {
  VkSwapchainKHR real;
  VkDevice device;
  VkFormat format;
  VkExtent2D app_extent, real_extent;
  uint32_t count, queue_family;
  uint64_t present_count;
  VkImage *images;
  VkDeviceMemory *memory;
  VkImageLayout *layouts;
  VkSemaphore *done;
  VkCommandPool pool;
  struct ProxySwapchain *next;
  VkImage *mid, *dst;
  VkDeviceMemory *mid_mem, *dst_mem;
  VkImageView *src_view, *mid_view, *dst_view;
  VkImageView prev_view;
  VkImage flow_prev;
  VkDeviceMemory flow_prev_mem;
  VkImageView flow_prev_view;
  VkImageLayout flow_prev_layout;
  int flow_prev_valid;
  uint8_t *fsr_initialized;
  /* Last completed downstream frame, retained independently of swapchain
   * image ownership so it remains valid after that image is reacquired. */
  VkImage prev;
  VkDeviceMemory prev_mem;
  VkSemaphore acquire_sem;
  VkImageLayout prev_layout;
  LodosFsr1 fsr;
  LodosBlend blend;
  fg_flow *flow;
  int fsr_ready, use_fsr;
  int flow_recorded;
  VkQueryPool stats_queries;
  uint64_t stats_fsr_total, stats_insert_total;
  uint32_t stats_count;
} ProxySwapchain;
static int stats_enabled(void) {
  const char *v = getenv("LODOS_FG_STATS");
  return v && !strcmp(v, "1");
}
static InstanceDispatch *instances;
static DeviceDispatch *devices;
static PhysicalDispatch *physical_devices;
static int layer_debug(void) {
  const char *v = getenv("LODOS_FG_DEBUG");
  return v && !strcmp(v, "1");
}
static int layer_enabled(void) {
  const char *v = getenv("LODOS_FG");
  return v && (!strcmp(v, "1") || !strcmp(v, "true") || !strcmp(v, "yes"));
}
static float scale_factor(void) {
  const char *p = getenv("LODOS_FG_PRESET");
  if (p && !strcmp(p, "quality"))
    return 1.5f;
  if (p && !strcmp(p, "performance"))
    return 2.0f;
  return 1.7f;
}
/* Minimal PNG encoder: uncompressed DEFLATE blocks keep the layer independent
 * of libpng/zlib. Input rows are RGBA8. */
static uint32_t png_crc(const unsigned char *p, size_t n) {
  uint32_t c = ~0u;
  for (size_t i = 0; i < n; i++) {
    c ^= p[i];
    for (int b = 0; b < 8; b++)
      c = (c >> 1) ^ (0xedb88320u & -(c & 1));
  }
  return ~c;
}
static void put32(FILE *f, uint32_t v) {
  unsigned char b[4] = {(unsigned char)(v >> 24), (unsigned char)(v >> 16),
                        (unsigned char)(v >> 8), (unsigned char)v};
  fwrite(b, 1, 4, f);
}
static int png_chunk(FILE *f, const char type[4], const unsigned char *data,
                     uint32_t n) {
  put32(f, n);
  fwrite(type, 1, 4, f);
  if (n)
    fwrite(data, 1, n, f);
  unsigned char *tmp = malloc((size_t)n + 4);
  if (!tmp)
    return 0;
  memcpy(tmp, type, 4);
  if (n)
    memcpy(tmp + 4, data, n);
  put32(f, png_crc(tmp, (size_t)n + 4));
  free(tmp);
  return !ferror(f);
}
static int write_png(const char *path, const unsigned char *rgba, uint32_t w,
                     uint32_t h) {
  FILE *f = fopen(path, "wb");
  if (!f)
    return 0;
  const unsigned char sig[8] = {137, 80, 78, 71, 13, 10, 26, 10};
  fwrite(sig, 1, 8, f);
  unsigned char ihdr[13];
  ihdr[0] = w >> 24;
  ihdr[1] = w >> 16;
  ihdr[2] = w >> 8;
  ihdr[3] = w;
  ihdr[4] = h >> 24;
  ihdr[5] = h >> 16;
  ihdr[6] = h >> 8;
  ihdr[7] = h;
  ihdr[8] = 8;
  ihdr[9] = 6;
  memset(ihdr + 10, 0, 3);
  int ok = png_chunk(f, "IHDR", ihdr, 13);
  size_t raw_n = (size_t)h * ((size_t)w * 4 + 1),
         blocks = (raw_n + 65534) / 65535, z_n = 2 + raw_n + blocks * 5 + 4;
  unsigned char *z = malloc(z_n);
  if (!z)
    ok = 0;
  size_t at = 0;
  if (z) {
    z[at++] = 0x78;
    z[at++] = 0x01;
    uint32_t a = 1, b = 0;
    size_t pos = 0;
    while (pos < raw_n) {
      uint16_t len = (uint16_t)((raw_n - pos) > 65535 ? 65535 : (raw_n - pos));
      z[at++] = (pos + len == raw_n) ? 1 : 0;
      z[at++] = (unsigned char)len;
      z[at++] = (unsigned char)(len >> 8);
      uint16_t inv = (uint16_t)~len;
      z[at++] = (unsigned char)inv;
      z[at++] = (unsigned char)(inv >> 8);
      for (uint32_t k = 0; k < len; k++) {
        size_t rowbytes = (size_t)w * 4 + 1, ry = (pos + k) / rowbytes,
               rx = (pos + k) % rowbytes;
        unsigned char v = rx ? rgba[ry * (size_t)w * 4 + rx - 1] : 0;
        z[at++] = v;
        a = (a + v) % 65521;
        b = (b + a) % 65521;
      }
      pos += len;
    }
    uint32_t ad = (b << 16) | a;
    z[at++] = ad >> 24;
    z[at++] = ad >> 16;
    z[at++] = ad >> 8;
    z[at++] = ad;
    ok = ok && png_chunk(f, "IDAT", z, (uint32_t)at);
    free(z);
  }
  ok = ok && png_chunk(f, "IEND", NULL, 0);
  if (fclose(f))
    ok = 0;
  return ok;
}
static void *dispatch_key(const void *handle) {
  return handle ? *(void *const *)handle : NULL;
}
static InstanceDispatch *find_instance(const void *handle) {
  void *key = dispatch_key(handle);
  for (InstanceDispatch *d = instances; d; d = d->next)
    if (d->key == key)
      return d;
  for (PhysicalDispatch *p = physical_devices; p; p = p->next)
    if (p->key == key)
      return p->instance;
  return NULL;
}
static void remember_physical_devices(InstanceDispatch *d, uint32_t count,
                                      const VkPhysicalDevice *pds) {
  if (!pds)
    return;
  for (uint32_t i = 0; i < count; ++i) {
    void *key = dispatch_key(pds[i]);
    PhysicalDispatch *p;
    for (p = physical_devices; p && p->key != key; p = p->next) {
    }
    if (!p) {
      p = calloc(1, sizeof(*p));
      if (!p)
        continue;
      p->key = key;
      p->next = physical_devices;
      physical_devices = p;
    }
    p->instance = d;
  }
}
static VkResult VKAPI_CALL layer_enumerate_physical_devices(
    VkInstance instance, uint32_t *count, VkPhysicalDevice *pds) {
  InstanceDispatch *d = find_instance(instance);
  if (!d || !d->enumerate_physical_devices)
    return VK_ERROR_INITIALIZATION_FAILED;
  uint32_t capacity = count ? *count : 0;
  VkResult r = d->enumerate_physical_devices(instance, count, pds);
  if ((r == VK_SUCCESS || r == VK_INCOMPLETE) && pds && count)
    remember_physical_devices(d, *count < capacity ? *count : capacity, pds);
  return r;
}
static DeviceDispatch *find_device(const void *handle) {
  void *key = dispatch_key(handle);
  for (DeviceDispatch *d = devices; d; d = d->next)
    if (d->key == key)
      return d;
  return NULL;
}
static void scale_extent(VkExtent2D *e, VkExtent2D min) {
  float k = scale_factor();
  uint32_t w = (uint32_t)((float)e->width / k),
           h = (uint32_t)((float)e->height / k);
  e->width = w < min.width ? min.width : w;
  e->height = h < min.height ? min.height : h;
}
/* Undefined surface extents are supplied by the application.  The layer needs
 * the application's output size to advertise a useful scaled swapchain size. */
static int output_extent(VkExtent2D *e) {
  const char *v = getenv("LODOS_FG_OUTPUT");
  unsigned w, h;
  char tail;
  if (!v || sscanf(v, "%ux%u%c", &w, &h, &tail) != 2 || !w || !h)
    return 0;
  e->width = w;
  e->height = h;
  return 1;
}
static void scale_caps(VkSurfaceCapabilitiesKHR *c) {
  VkExtent2D target = c->currentExtent;
  /* Headless surfaces, and several window systems, leave currentExtent
   * undefined.  The headless probe used by the layer's PC validation has a
   * 1280x720 target; use that conventional target if the application has
   * not supplied its actual output size explicitly. */
  if (target.width == UINT32_MAX && !output_extent(&target)) {
    target.width = 1280;
    target.height = 720;
  }
  scale_extent(&target, c->minImageExtent);
  c->currentExtent = target;
  c->minImageExtent = target;
  c->maxImageExtent = target;
}
static VkResult VKAPI_CALL layer_caps(VkPhysicalDevice p, VkSurfaceKHR s,
                                      VkSurfaceCapabilitiesKHR *c) {
  InstanceDispatch *d = find_instance(p);
  if (!d || !d->get_caps)
    return VK_ERROR_INITIALIZATION_FAILED;
  VkResult r = d->get_caps(p, s, c);
  if (layer_debug())
    fprintf(stderr,
            "LODOS_FG_DEBUG caps hit=%d result=%d before=%ux%u max=%ux%u\n",
            d != NULL, r, c->currentExtent.width, c->currentExtent.height,
            c->maxImageExtent.width, c->maxImageExtent.height);
  if (r == VK_SUCCESS && layer_enabled())
    scale_caps(c);
  if (layer_debug() && r == VK_SUCCESS)
    fprintf(stderr, "LODOS_FG_DEBUG caps after=%ux%u max=%ux%u enabled=%d\n",
            c->currentExtent.width, c->currentExtent.height,
            c->maxImageExtent.width, c->maxImageExtent.height, layer_enabled());
  return r;
}
static VkResult VKAPI_CALL
layer_caps2(VkPhysicalDevice p, const VkPhysicalDeviceSurfaceInfo2KHR *info,
            VkSurfaceCapabilities2KHR *c) {
  InstanceDispatch *d = find_instance(p);
  if (!d || !d->get_caps2)
    return VK_ERROR_INITIALIZATION_FAILED;
  VkResult r = d->get_caps2(p, info, c);
  if (r == VK_SUCCESS && layer_enabled())
    scale_caps(&c->surfaceCapabilities);
  return r;
}
static VkResult VKAPI_CALL layer_create_instance(const VkInstanceCreateInfo *ci,
                                                 const VkAllocationCallbacks *a,
                                                 VkInstance *out) {
  VkLayerInstanceCreateInfo *chain = (VkLayerInstanceCreateInfo *)ci->pNext;
  while (chain &&
         !(chain->sType == VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO &&
           chain->function == VK_LAYER_LINK_INFO))
    chain = (VkLayerInstanceCreateInfo *)chain->pNext;
  if (!chain || !chain->u.pLayerInfo)
    return VK_ERROR_INITIALIZATION_FAILED;
  VkLayerInstanceLink *link = chain->u.pLayerInfo;
  PFN_vkGetInstanceProcAddr gipa = link->pfnNextGetInstanceProcAddr;
  chain->u.pLayerInfo = link->pNext;
  PFN_vkCreateInstance create =
      (PFN_vkCreateInstance)gipa(VK_NULL_HANDLE, "vkCreateInstance");
  if (!create)
    return VK_ERROR_INITIALIZATION_FAILED;
  VkResult r = create(ci, a, out);
  if (r != VK_SUCCESS)
    return r;
  InstanceDispatch *d = calloc(1, sizeof(*d));
  if (!d)
    return VK_ERROR_OUT_OF_HOST_MEMORY;
  d->key = dispatch_key(*out);
  d->instance = *out;
  d->gipa = gipa;
  d->gdpa = (PFN_vkGetDeviceProcAddr)gipa(*out, "vkGetDeviceProcAddr");
  d->destroy_instance = (PFN_vkDestroyInstance)gipa(*out, "vkDestroyInstance");
  d->enumerate_physical_devices =
      (PFN_vkEnumeratePhysicalDevices)gipa(*out, "vkEnumeratePhysicalDevices");
  d->get_caps = (PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR)gipa(
      *out, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR");
  d->get_caps2 = (PFN_vkGetPhysicalDeviceSurfaceCapabilities2KHR)gipa(
      *out, "vkGetPhysicalDeviceSurfaceCapabilities2KHR");
  d->get_queue_families = (PFN_vkGetPhysicalDeviceQueueFamilyProperties)gipa(
      *out, "vkGetPhysicalDeviceQueueFamilyProperties");
  d->get_properties = (PFN_vkGetPhysicalDeviceProperties)gipa(
      *out, "vkGetPhysicalDeviceProperties");
  if (!d->gdpa || !d->destroy_instance || !d->enumerate_physical_devices) {
    PFN_vkDestroyInstance destroy =
        (PFN_vkDestroyInstance)gipa(*out, "vkDestroyInstance");
    if (destroy)
      destroy(*out, a);
    free(d);
    return VK_ERROR_INITIALIZATION_FAILED;
  }
  d->next = instances;
  instances = d;
  return r;
}
static void VKAPI_CALL layer_destroy_instance(VkInstance i,
                                              const VkAllocationCallbacks *a) {
  InstanceDispatch **it = &instances;
  while (*it && (*it)->key != dispatch_key(i))
    it = &(*it)->next;
  if (*it) {
    InstanceDispatch *d = *it;
    *it = d->next;
    PhysicalDispatch **pit = &physical_devices;
    while (*pit) {
      if ((*pit)->instance == d) {
        PhysicalDispatch *p = *pit;
        *pit = p->next;
        free(p);
      } else
        pit = &(*pit)->next;
    }
    PFN_vkDestroyInstance destroy = d->destroy_instance;
    free(d);
    if (destroy)
      destroy(i, a);
  }
}
static VkResult VKAPI_CALL layer_create_device(VkPhysicalDevice p,
                                               const VkDeviceCreateInfo *ci,
                                               const VkAllocationCallbacks *a,
                                               VkDevice *out) {
  InstanceDispatch *id = find_instance(p);
  if (!id)
    return VK_ERROR_INITIALIZATION_FAILED;
  VkLayerDeviceCreateInfo *chain = (VkLayerDeviceCreateInfo *)ci->pNext;
  while (chain &&
         !(chain->sType == VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO &&
           chain->function == VK_LAYER_LINK_INFO))
    chain = (VkLayerDeviceCreateInfo *)chain->pNext;
  if (!chain || !chain->u.pLayerInfo)
    return VK_ERROR_INITIALIZATION_FAILED;
  VkLayerDeviceLink *link = chain->u.pLayerInfo;
  PFN_vkGetInstanceProcAddr gipa = link->pfnNextGetInstanceProcAddr;
  PFN_vkGetDeviceProcAddr gdpa = link->pfnNextGetDeviceProcAddr;
  chain->u.pLayerInfo = link->pNext;
  PFN_vkCreateDevice create =
      (PFN_vkCreateDevice)gipa(id->instance, "vkCreateDevice");
  if (!create)
    return VK_ERROR_INITIALIZATION_FAILED;
  VkResult r = create(p, ci, a, out);
  if (r != VK_SUCCESS)
    return r;
  DeviceDispatch *d = calloc(1, sizeof(*d));
  if (!d)
    return VK_ERROR_OUT_OF_HOST_MEMORY;
  d->key = dispatch_key(*out);
  d->device = *out;
  d->gdpa = gdpa;
  d->queue_family =
      ci->queueCreateInfoCount ? ci->pQueueCreateInfos[0].queueFamilyIndex : 0;
  d->destroy_device = (PFN_vkDestroyDevice)gdpa(*out, "vkDestroyDevice");
  d->create_swapchain =
      (PFN_vkCreateSwapchainKHR)gdpa(*out, "vkCreateSwapchainKHR");
  d->get_images =
      (PFN_vkGetSwapchainImagesKHR)gdpa(*out, "vkGetSwapchainImagesKHR");
  d->acquire = (PFN_vkAcquireNextImageKHR)gdpa(*out, "vkAcquireNextImageKHR");
  d->present = (PFN_vkQueuePresentKHR)gdpa(*out, "vkQueuePresentKHR");
  d->destroy_swapchain =
      (PFN_vkDestroySwapchainKHR)gdpa(*out, "vkDestroySwapchainKHR");
  d->get_queue = (PFN_vkGetDeviceQueue)gdpa(*out, "vkGetDeviceQueue");
  d->create_image = (PFN_vkCreateImage)gdpa(*out, "vkCreateImage");
  d->destroy_image = (PFN_vkDestroyImage)gdpa(*out, "vkDestroyImage");
  d->get_requirements = (PFN_vkGetImageMemoryRequirements)gdpa(
      *out, "vkGetImageMemoryRequirements");
  d->allocate_memory = (PFN_vkAllocateMemory)gdpa(*out, "vkAllocateMemory");
  d->free_memory = (PFN_vkFreeMemory)gdpa(*out, "vkFreeMemory");
  d->bind_image = (PFN_vkBindImageMemory)gdpa(*out, "vkBindImageMemory");
  d->create_pool = (PFN_vkCreateCommandPool)gdpa(*out, "vkCreateCommandPool");
  d->destroy_pool =
      (PFN_vkDestroyCommandPool)gdpa(*out, "vkDestroyCommandPool");
  d->allocate_cmd =
      (PFN_vkAllocateCommandBuffers)gdpa(*out, "vkAllocateCommandBuffers");
  d->free_cmd = (PFN_vkFreeCommandBuffers)gdpa(*out, "vkFreeCommandBuffers");
  d->begin_cmd = (PFN_vkBeginCommandBuffer)gdpa(*out, "vkBeginCommandBuffer");
  d->end_cmd = (PFN_vkEndCommandBuffer)gdpa(*out, "vkEndCommandBuffer");
  d->barrier = (PFN_vkCmdPipelineBarrier)gdpa(*out, "vkCmdPipelineBarrier");
  d->blit = (PFN_vkCmdBlitImage)gdpa(*out, "vkCmdBlitImage");
  d->submit = (PFN_vkQueueSubmit)gdpa(*out, "vkQueueSubmit");
  d->wait_idle = (PFN_vkQueueWaitIdle)gdpa(*out, "vkQueueWaitIdle");
  d->create_semaphore = (PFN_vkCreateSemaphore)gdpa(*out, "vkCreateSemaphore");
  d->destroy_semaphore =
      (PFN_vkDestroySemaphore)gdpa(*out, "vkDestroySemaphore");
  d->create_buffer = (PFN_vkCreateBuffer)gdpa(*out, "vkCreateBuffer");
  d->destroy_buffer = (PFN_vkDestroyBuffer)gdpa(*out, "vkDestroyBuffer");
  d->get_buffer_requirements = (PFN_vkGetBufferMemoryRequirements)gdpa(
      *out, "vkGetBufferMemoryRequirements");
  d->bind_buffer = (PFN_vkBindBufferMemory)gdpa(*out, "vkBindBufferMemory");
  d->map_memory = (PFN_vkMapMemory)gdpa(*out, "vkMapMemory");
  d->unmap_memory = (PFN_vkUnmapMemory)gdpa(*out, "vkUnmapMemory");
  d->copy_image_to_buffer =
      (PFN_vkCmdCopyImageToBuffer)gdpa(*out, "vkCmdCopyImageToBuffer");
  d->create_view = (PFN_vkCreateImageView)gdpa(*out, "vkCreateImageView");
  d->destroy_view = (PFN_vkDestroyImageView)gdpa(*out, "vkDestroyImageView");
  d->copy_image = (PFN_vkCmdCopyImage)gdpa(*out, "vkCmdCopyImage");
  d->create_fence = (PFN_vkCreateFence)gdpa(*out, "vkCreateFence");
  d->wait_fences = (PFN_vkWaitForFences)gdpa(*out, "vkWaitForFences");
  d->destroy_fence = (PFN_vkDestroyFence)gdpa(*out, "vkDestroyFence");
  d->create_query_pool = (PFN_vkCreateQueryPool)gdpa(*out, "vkCreateQueryPool");
  d->destroy_query_pool = (PFN_vkDestroyQueryPool)gdpa(*out, "vkDestroyQueryPool");
  d->reset_query_pool = (PFN_vkCmdResetQueryPool)gdpa(*out, "vkCmdResetQueryPool");
  d->write_timestamp = (PFN_vkCmdWriteTimestamp)gdpa(*out, "vkCmdWriteTimestamp");
  d->get_query_results = (PFN_vkGetQueryPoolResults)gdpa(*out, "vkGetQueryPoolResults");
#define FSR_LOAD(field, type, name) d->fsr_vk.field = (type)gdpa(*out, name)
  FSR_LOAD(CreateShaderModule, PFN_vkCreateShaderModule,
           "vkCreateShaderModule");
  FSR_LOAD(DestroyShaderModule, PFN_vkDestroyShaderModule,
           "vkDestroyShaderModule");
  FSR_LOAD(CreateDescriptorSetLayout, PFN_vkCreateDescriptorSetLayout,
           "vkCreateDescriptorSetLayout");
  FSR_LOAD(DestroyDescriptorSetLayout, PFN_vkDestroyDescriptorSetLayout,
           "vkDestroyDescriptorSetLayout");
  FSR_LOAD(CreatePipelineLayout, PFN_vkCreatePipelineLayout,
           "vkCreatePipelineLayout");
  FSR_LOAD(DestroyPipelineLayout, PFN_vkDestroyPipelineLayout,
           "vkDestroyPipelineLayout");
  FSR_LOAD(CreateDescriptorPool, PFN_vkCreateDescriptorPool,
           "vkCreateDescriptorPool");
  FSR_LOAD(DestroyDescriptorPool, PFN_vkDestroyDescriptorPool,
           "vkDestroyDescriptorPool");
  FSR_LOAD(AllocateDescriptorSets, PFN_vkAllocateDescriptorSets,
           "vkAllocateDescriptorSets");
  FSR_LOAD(UpdateDescriptorSets, PFN_vkUpdateDescriptorSets,
           "vkUpdateDescriptorSets");
  FSR_LOAD(CreateSampler, PFN_vkCreateSampler, "vkCreateSampler");
  FSR_LOAD(DestroySampler, PFN_vkDestroySampler, "vkDestroySampler");
  FSR_LOAD(CreateComputePipelines, PFN_vkCreateComputePipelines,
           "vkCreateComputePipelines");
  FSR_LOAD(DestroyPipeline, PFN_vkDestroyPipeline, "vkDestroyPipeline");
  FSR_LOAD(CmdBindPipeline, PFN_vkCmdBindPipeline, "vkCmdBindPipeline");
  FSR_LOAD(CmdBindDescriptorSets, PFN_vkCmdBindDescriptorSets,
           "vkCmdBindDescriptorSets");
  FSR_LOAD(CmdPushConstants, PFN_vkCmdPushConstants, "vkCmdPushConstants");
  FSR_LOAD(CmdDispatch, PFN_vkCmdDispatch, "vkCmdDispatch");
  FSR_LOAD(CmdPipelineBarrier, PFN_vkCmdPipelineBarrier,
           "vkCmdPipelineBarrier");
  d->flow_vk.CreateBuffer = (PFN_vkCreateBuffer)gdpa(*out, "vkCreateBuffer");
  d->flow_vk.DestroyBuffer = (PFN_vkDestroyBuffer)gdpa(*out, "vkDestroyBuffer");
  d->flow_vk.GetBufferMemoryRequirements = (PFN_vkGetBufferMemoryRequirements)gdpa(*out, "vkGetBufferMemoryRequirements");
  d->flow_vk.AllocateMemory = (PFN_vkAllocateMemory)gdpa(*out, "vkAllocateMemory");
  d->flow_vk.FreeMemory = (PFN_vkFreeMemory)gdpa(*out, "vkFreeMemory");
  d->flow_vk.BindBufferMemory = (PFN_vkBindBufferMemory)gdpa(*out, "vkBindBufferMemory");
  d->flow_vk.MapMemory = (PFN_vkMapMemory)gdpa(*out, "vkMapMemory");
  d->flow_vk.UnmapMemory = (PFN_vkUnmapMemory)gdpa(*out, "vkUnmapMemory");
  d->flow_vk.GetPhysicalDeviceMemoryProperties =
      (PFN_vkGetPhysicalDeviceMemoryProperties)id->gipa(
          id->instance, "vkGetPhysicalDeviceMemoryProperties");
  d->flow_vk.CmdCopyImageToBuffer = (PFN_vkCmdCopyImageToBuffer)gdpa(*out, "vkCmdCopyImageToBuffer");
#undef FSR_LOAD
  d->physical = p;
  if (id->get_properties) {
    VkPhysicalDeviceProperties props;
    id->get_properties(p, &props);
    d->timestamp_period = props.limits.timestampPeriod;
  }
  if (id->get_queue_families) {
    uint32_t count = 0;
    id->get_queue_families(p, &count, NULL);
    VkQueueFamilyProperties *families = calloc(count, sizeof(*families));
    if (families) {
      id->get_queue_families(p, &count, families);
      if (d->queue_family < count)
        d->timestamp_valid_bits = families[d->queue_family].timestampValidBits;
      free(families);
    }
  }
  if (!d->destroy_device) {
    PFN_vkDestroyDevice destroy =
        (PFN_vkDestroyDevice)gdpa(*out, "vkDestroyDevice");
    if (destroy)
      destroy(*out, a);
    free(d);
    return VK_ERROR_INITIALIZATION_FAILED;
  }
  d->next = devices;
  devices = d;
  return r;
}
static ProxySwapchain *proxy_find(DeviceDispatch *d, VkSwapchainKHR h) {
  for (ProxySwapchain *s = d->swaps; s; s = s->next)
    if (s->real == h)
      return s;
  return NULL;
}
static uint32_t memory_type(DeviceDispatch *d, uint32_t bits) {
  PFN_vkGetPhysicalDeviceMemoryProperties f =
      (PFN_vkGetPhysicalDeviceMemoryProperties)find_instance(d->physical)
          ->gipa(find_instance(d->physical)->instance,
                 "vkGetPhysicalDeviceMemoryProperties");
  VkPhysicalDeviceMemoryProperties p;
  f(d->physical, &p);
  for (uint32_t i = 0; i < p.memoryTypeCount; i++)
    if ((bits & (1u << i)) &&
        (p.memoryTypes[i].propertyFlags & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT))
      return i;
  for (uint32_t i = 0; i < p.memoryTypeCount; i++)
    if (bits & (1u << i))
      return i;
  return UINT32_MAX;
}
static uint32_t host_memory_type(DeviceDispatch *d, uint32_t bits) {
  InstanceDispatch *id = find_instance(d->physical);
  PFN_vkGetPhysicalDeviceMemoryProperties f =
      (PFN_vkGetPhysicalDeviceMemoryProperties)id->gipa(
          id->instance, "vkGetPhysicalDeviceMemoryProperties");
  VkPhysicalDeviceMemoryProperties p;
  f(d->physical, &p);
  for (uint32_t i = 0; i < p.memoryTypeCount; i++)
    if ((bits & (1u << i)) &&
        (p.memoryTypes[i].propertyFlags &
         VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) &&
        (p.memoryTypes[i].propertyFlags & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT))
      return i;
  return UINT32_MAX;
}
static VkResult fsr_image(DeviceDispatch *d, VkFormat format, VkExtent2D extent,
                          VkImageUsageFlags usage, VkImage *image,
                          VkDeviceMemory *memory, VkImageView *view) {
  VkImageCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
                          .imageType = VK_IMAGE_TYPE_2D,
                          .format = format,
                          .extent = {extent.width, extent.height, 1},
                          .mipLevels = 1,
                          .arrayLayers = 1,
                          .samples = VK_SAMPLE_COUNT_1_BIT,
                          .tiling = VK_IMAGE_TILING_OPTIMAL,
                          .usage = usage,
                          .sharingMode = VK_SHARING_MODE_EXCLUSIVE,
                          .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED};
  VkResult r = d->create_image(d->device, &ci, NULL, image);
  if (r != VK_SUCCESS)
    return r;
  VkMemoryRequirements req;
  d->get_requirements(d->device, *image, &req);
  uint32_t mt = memory_type(d, req.memoryTypeBits);
  if (mt == UINT32_MAX)
    return VK_ERROR_OUT_OF_DEVICE_MEMORY;
  VkMemoryAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                             .allocationSize = req.size,
                             .memoryTypeIndex = mt};
  r = d->allocate_memory(d->device, &ai, NULL, memory);
  if (r != VK_SUCCESS)
    return r;
  r = d->bind_image(d->device, *image, *memory, 0);
  if (r != VK_SUCCESS)
    return r;
  VkImageViewCreateInfo vi = {
      .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
      .image = *image,
      .viewType = VK_IMAGE_VIEW_TYPE_2D,
      .format = format,
      .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
  return d->create_view(d->device, &vi, NULL, view);
}
static int fsr_format(VkFormat f) {
  return f == VK_FORMAT_R8G8B8A8_UNORM || f == VK_FORMAT_B8G8R8A8_UNORM ||
         f == VK_FORMAT_R8G8B8A8_SRGB || f == VK_FORMAT_B8G8R8A8_SRGB;
}
static VkResult VKAPI_CALL layer_get_images(VkDevice dev, VkSwapchainKHR h,
                                            uint32_t *n, VkImage *out) {
  DeviceDispatch *d = find_device(dev);
  ProxySwapchain *s = d ? proxy_find(d, h) : NULL;
  if (!s)
    return d->get_images(dev, h, n, out);
  if (!out) {
    *n = s->count;
    return VK_SUCCESS;
  }
  uint32_t c = *n < s->count ? *n : s->count;
  memcpy(out, s->images, c * sizeof(VkImage));
  *n = c;
  return c < s->count ? VK_INCOMPLETE : VK_SUCCESS;
}
static VkResult VKAPI_CALL layer_acquire(VkDevice dev, VkSwapchainKHR h,
                                         uint64_t t, VkSemaphore sem,
                                         VkFence fence, uint32_t *i) {
  DeviceDispatch *d = find_device(dev);
  return d && d->acquire ? d->acquire(dev, h, t, sem, fence, i)
                         : VK_ERROR_INITIALIZATION_FAILED;
}
static void VKAPI_CALL layer_get_queue(VkDevice dev, uint32_t family,
                                       uint32_t index, VkQueue *q) {
  DeviceDispatch *d = find_device(dev);
  if (!d || !d->get_queue)
    return;
  d->get_queue(dev, family, index, q);
  d->queue = *q;
  d->queue_family = family;
}
static VkResult fg_insert_dup(DeviceDispatch *d, VkQueue q, ProxySwapchain *s,
                              uint32_t appidx, uint64_t seq,
                              const char *dump_path, uint64_t dump_seq,
                              const char *kind, VkImage source) {
  if (!d->create_fence || !d->wait_fences || !d->destroy_fence)
    return VK_SUCCESS;
  d->wait_idle(q);
  VkFenceCreateInfo fi = {.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
  VkFence fence = VK_NULL_HANDLE;
  if (d->create_fence(d->device, &fi, NULL, &fence) != VK_SUCCESS)
    return VK_SUCCESS;
  uint32_t ni = 0;
  VkResult r =
      d->acquire(d->device, s->real, 100000000ull, VK_NULL_HANDLE, fence, &ni);
  if (r != VK_SUCCESS && r != VK_SUBOPTIMAL_KHR) {
    fprintf(stderr, "LODOS_FG skip seq=%llu r=%d\n", (unsigned long long)seq,
            r);
    d->destroy_fence(d->device, fence, NULL);
    return VK_SUCCESS;
  }
  r = d->wait_fences(d->device, 1, &fence, VK_TRUE, 1000000000ull);
  d->destroy_fence(d->device, fence, NULL);
  if (r != VK_SUCCESS)
    return VK_SUCCESS;
  uint32_t count = 0;
  d->get_images(d->device, s->real, &count, NULL);
  VkImage *real = calloc(count, sizeof(*real));
  if (!real)
    return VK_ERROR_OUT_OF_HOST_MEMORY;
  d->get_images(d->device, s->real, &count, real);
  VkCommandBufferAllocateInfo ca = {
      .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
      .commandPool = s->pool,
      .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY,
      .commandBufferCount = 1};
  VkCommandBuffer cmd = VK_NULL_HANDLE;
  r = d->allocate_cmd(d->device, &ca, &cmd);
  if (r != VK_SUCCESS) {
    free(real);
    return r;
  }
  VkCommandBufferBeginInfo bi = {
      .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
      .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
  d->begin_cmd(cmd, &bi);
  if (s->stats_queries && d->write_timestamp)
    d->write_timestamp(cmd, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, s->stats_queries, 2);
  const char *fg_env = getenv("LODOS_FG_FRAMEGEN");
  int blend_frame = fg_env && (!strcmp(fg_env, "3") || !strcmp(fg_env, "5")) && s->blend.pipeline &&
                    s->prev_view && s->dst_view && s->mid_view;
  const int blend_cur_fsr = s->use_fsr && s->fsr_ready;
  static int blend_source_reported;
  if (blend_frame && !blend_source_reported) {
    fprintf(stderr, "LODOS_FG blend cur=%s fsr_ready=%d\n",
            blend_cur_fsr ? "dst" : "app", s->fsr_ready);
    blend_source_reported = 1;
  }
  VkImage src = blend_frame                    ? s->mid[appidx]
                : source                       ? source
                : (s->use_fsr && s->fsr_ready) ? s->dst[appidx]
                                               : s->images[appidx];
  VkImageLayout src_layout = blend_frame ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                             : source    ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                             : (s->use_fsr && s->fsr_ready)
                                 ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                                 : s->layouts[appidx];
  if (blend_frame) {
    VkImage cur_image = blend_cur_fsr ? s->dst[appidx] : s->images[appidx];
    VkImageLayout cur_layout = blend_cur_fsr
                                   ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                                   : s->layouts[appidx];
    if (fg_env && !strcmp(fg_env, "5") && s->flow_prev_valid &&
        s->flow_prev_view) {
      VkImageView cur_view = s->src_view[appidx];
      if (!cur_view && d->create_view) {
        VkImageViewCreateInfo vi = {
            .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
            .image = s->images[appidx], .viewType = VK_IMAGE_VIEW_TYPE_2D,
            .format = s->format,
            .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
        if (d->create_view(d->device, &vi, NULL, &cur_view) == VK_SUCCESS)
          s->src_view[appidx] = cur_view;
      }
      if (cur_view) {
        if (!s->flow) {
          fg_flow_vk fv = d->flow_vk;
          fv.CreateSampler=d->fsr_vk.CreateSampler;
          fv.DestroySampler=d->fsr_vk.DestroySampler;
          fv.CreateDescriptorSetLayout=d->fsr_vk.CreateDescriptorSetLayout;
          fv.DestroyDescriptorSetLayout=d->fsr_vk.DestroyDescriptorSetLayout;
          fv.CreatePipelineLayout=d->fsr_vk.CreatePipelineLayout;
          fv.DestroyPipelineLayout=d->fsr_vk.DestroyPipelineLayout;
          fv.CreateShaderModule=d->fsr_vk.CreateShaderModule;
          fv.DestroyShaderModule=d->fsr_vk.DestroyShaderModule;
          fv.CreateComputePipelines=d->fsr_vk.CreateComputePipelines;
          fv.DestroyPipeline=d->fsr_vk.DestroyPipeline;
          fv.CreateDescriptorPool=d->fsr_vk.CreateDescriptorPool;
          fv.DestroyDescriptorPool=d->fsr_vk.DestroyDescriptorPool;
          fv.AllocateDescriptorSets=d->fsr_vk.AllocateDescriptorSets;
          fv.UpdateDescriptorSets=d->fsr_vk.UpdateDescriptorSets;
          fv.CmdPipelineBarrier=d->fsr_vk.CmdPipelineBarrier;
          fv.CmdBindPipeline=d->fsr_vk.CmdBindPipeline;
          fv.CmdBindDescriptorSets=d->fsr_vk.CmdBindDescriptorSets;
          fv.CmdPushConstants=d->fsr_vk.CmdPushConstants;
          fv.CmdDispatch=d->fsr_vk.CmdDispatch;
          s->flow = fg_flow_create(&fv, d->device, d->physical,
                                   s->app_extent.width, s->app_extent.height);
        }
        if (s->flow) {
          VkImage flow_cur = s->images[appidx];
          VkImageLayout flow_cur_layout = s->layouts[appidx];
          VkImageMemoryBarrier fb[2] = {
              {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
               .srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
               .dstAccessMask = VK_ACCESS_SHADER_READ_BIT,
               .oldLayout = s->flow_prev_layout,
               .newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
               .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
               .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
               .image = s->flow_prev,
               .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}},
              {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
               .srcAccessMask = flow_cur_layout == VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                                    ? VK_ACCESS_TRANSFER_READ_BIT
                                    : VK_ACCESS_MEMORY_WRITE_BIT,
               .dstAccessMask = VK_ACCESS_SHADER_READ_BIT,
               .oldLayout = flow_cur_layout,
               .newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
               .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
               .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
               .image = flow_cur,
               .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}}};
          d->barrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
                     VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 0, NULL, 0,
                     NULL, 2, fb);
          fg_flow_record(s->flow, cmd, s->flow_prev_view, cur_view);
          fb[0].srcAccessMask = fb[1].srcAccessMask = VK_ACCESS_SHADER_READ_BIT;
          fb[0].dstAccessMask = fb[1].dstAccessMask = 0;
          fb[0].oldLayout = fb[1].oldLayout =
              VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
          fb[0].newLayout = s->flow_prev_layout;
          fb[1].newLayout = flow_cur_layout;
          d->barrier(cmd, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                     VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, NULL, 0,
                     NULL, 2, fb);
          s->flow_recorded = 1;
        }
      }
    }
    VkImageMemoryBarrier inputs[2] = {
        {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
         .srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
         .dstAccessMask = VK_ACCESS_SHADER_READ_BIT,
         .oldLayout = cur_layout,
         .newLayout = VK_IMAGE_LAYOUT_GENERAL,
         .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .image = s->prev,
         .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}},
        {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
         .srcAccessMask = cur_layout == VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                              ? VK_ACCESS_TRANSFER_READ_BIT
                              : VK_ACCESS_MEMORY_WRITE_BIT,
         .dstAccessMask = VK_ACCESS_SHADER_READ_BIT,
         .oldLayout = cur_layout,
         .newLayout = VK_IMAGE_LAYOUT_GENERAL,
         .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .image = cur_image,
         .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}}};
    VkImageMemoryBarrier output = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .srcAccessMask =
            s->fsr_initialized[appidx] ? VK_ACCESS_SHADER_WRITE_BIT : 0,
        .dstAccessMask = VK_ACCESS_SHADER_WRITE_BIT,
        .oldLayout = s->fsr_initialized[appidx] ? VK_IMAGE_LAYOUT_GENERAL
                                                : VK_IMAGE_LAYOUT_UNDEFINED,
        .newLayout = VK_IMAGE_LAYOUT_GENERAL,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = s->mid[appidx],
        .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
    d->barrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
               VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 0, NULL, 0, NULL, 2,
               inputs);
    d->barrier(cmd,
               s->fsr_initialized[appidx] ? VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT
                                          : VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
               VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 0, NULL, 0, NULL, 1,
               &output);
    lodos_blend_record(&s->blend, cmd, s->prev_view,
                       blend_cur_fsr ? s->dst_view[appidx]
                                     : s->src_view[appidx],
                       s->mid_view[appidx], s->real_extent.width,
                       s->real_extent.height);
    VkImageMemoryBarrier done[3] = {
        {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
         .srcAccessMask = VK_ACCESS_SHADER_READ_BIT,
         .oldLayout = VK_IMAGE_LAYOUT_GENERAL,
         .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
         .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .image = s->prev,
         .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}},
        {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
         .srcAccessMask = VK_ACCESS_SHADER_READ_BIT,
         .oldLayout = VK_IMAGE_LAYOUT_GENERAL,
         .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
         .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .image = cur_image,
         .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}},
        {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
         .srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT,
         .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
         .oldLayout = VK_IMAGE_LAYOUT_GENERAL,
         .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
         .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
         .image = s->mid[appidx],
         .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}}};
    d->barrier(cmd, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
               VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 3, done);
    if (!blend_cur_fsr) {
      VkImageMemoryBarrier restore_cur = {
          .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
          .srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
          .dstAccessMask = 0,
          .oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
          .newLayout = cur_layout,
          .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .image = cur_image,
          .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
      d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
                 VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 0, NULL, 0, NULL, 1,
                 &restore_cur);
    }
    s->fsr_initialized[appidx] = 1;
  }
  VkImageMemoryBarrier sb = {
      .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
      .srcAccessMask = src_layout == VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                           ? VK_ACCESS_TRANSFER_READ_BIT
                           : VK_ACCESS_MEMORY_WRITE_BIT,
      .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
      .oldLayout = src_layout,
      .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
      .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
      .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
      .image = src,
      .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
  if (!source && src_layout != VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL)
    d->barrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
               VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1, &sb);
  VkImageMemoryBarrier db = {
      .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
      .dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
      .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED,
      .newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
      .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
      .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
      .image = real[ni],
      .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
  d->barrier(cmd, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
             VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1, &db);
  VkExtent2D se =
      (source || (s->use_fsr && s->fsr_ready)) ? s->real_extent : s->app_extent;
  VkImageBlit bl = {
      .srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
      .srcOffsets = {{0, 0, 0}, {(int32_t)se.width, (int32_t)se.height, 1}},
      .dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
      .dstOffsets = {
          {0, 0, 0},
          {(int32_t)s->real_extent.width, (int32_t)s->real_extent.height, 1}}};
  d->blit(cmd, src, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, real[ni],
          VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &bl, VK_FILTER_LINEAR);
  if (blend_frame) {
    VkImageMemoryBarrier restore_mid = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
        .dstAccessMask = VK_ACCESS_SHADER_WRITE_BIT,
        .oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
        .newLayout = VK_IMAGE_LAYOUT_GENERAL,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = s->mid[appidx],
        .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
    d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
               VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 0, NULL, 0, NULL, 1,
               &restore_mid);
  }
  VkBuffer buf = VK_NULL_HANDLE;
  VkDeviceMemory mem = VK_NULL_HANDLE;
  VkDeviceSize sz =
      (VkDeviceSize)s->real_extent.width * s->real_extent.height * 4;
  int capture = dump_path && *dump_path && dump_seq == seq &&
                d->create_buffer && d->map_memory;
  if (capture) {
    VkBufferCreateInfo bc = {.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
                             .size = sz,
                             .usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                             .sharingMode = VK_SHARING_MODE_EXCLUSIVE};
    VkResult cr = d->create_buffer(d->device, &bc, NULL, &buf);
    if (cr == VK_SUCCESS) {
      VkMemoryRequirements req;
      d->get_buffer_requirements(d->device, buf, &req);
      uint32_t mt = host_memory_type(d, req.memoryTypeBits);
      if (mt != UINT32_MAX) {
        VkMemoryAllocateInfo ma = {.sType =
                                       VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                                   .allocationSize = req.size,
                                   .memoryTypeIndex = mt};
        cr = d->allocate_memory(d->device, &ma, NULL, &mem);
        if (cr == VK_SUCCESS)
          cr = d->bind_buffer(d->device, buf, mem, 0);
      } else
        cr = VK_ERROR_FEATURE_NOT_PRESENT;
    }
    if (cr == VK_SUCCESS) {
      VkImageMemoryBarrier rd = {
          .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
          .srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
          .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
          .oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
          .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
          .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .image = real[ni],
          .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
      d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
                 VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1, &rd);
      VkBufferImageCopy cp = {
          .imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
          .imageExtent = {s->real_extent.width, s->real_extent.height, 1}};
      d->copy_image_to_buffer(
          cmd, real[ni], VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, buf, 1, &cp);
      VkBufferMemoryBarrier hb = {
          .sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER,
          .srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
          .dstAccessMask = VK_ACCESS_HOST_READ_BIT,
          .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .buffer = buf,
          .offset = 0,
          .size = sz};
      d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
                 VK_PIPELINE_STAGE_HOST_BIT, 0, 0, NULL, 1, &hb, 0, NULL);
      db.srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
      db.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
    } else
      capture = 0;
  }
  db.srcAccessMask =
      capture ? VK_ACCESS_TRANSFER_READ_BIT : VK_ACCESS_TRANSFER_WRITE_BIT;
  db.oldLayout = capture ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                         : VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
  db.newLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
  db.dstAccessMask = 0;
  d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
             VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 0, NULL, 0, NULL, 1, &db);
  if (!source && src_layout != VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL) {
    sb.srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
    sb.dstAccessMask = 0;
    sb.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
    sb.newLayout = src_layout;
    d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
               VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 0, NULL, 0, NULL, 1,
               &sb);
  }
  if (s->stats_queries && d->write_timestamp)
    d->write_timestamp(cmd, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, s->stats_queries, 3);
  d->end_cmd(cmd);
  VkSubmitInfo sub = {.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO,
                      .commandBufferCount = 1,
                      .pCommandBuffers = &cmd,
                      .signalSemaphoreCount = 1,
                      .pSignalSemaphores = &s->done[ni]};
  r = d->submit(q, 1, &sub, VK_NULL_HANDLE);
  if (r == VK_SUCCESS) {
    VkPresentInfoKHR pi = {.sType = VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,
                           .waitSemaphoreCount = 1,
                           .pWaitSemaphores = &s->done[ni],
                           .swapchainCount = 1,
                           .pSwapchains = &s->real,
                           .pImageIndices = &ni};
    r = d->present(q, &pi);
    d->downstream_presents++;
    if (!strcmp(kind, "M"))
      fprintf(stderr, "LODOS_FG present seq=%llu kind=M src=%s\n",
              (unsigned long long)seq,
              blend_frame ? "blend"
              : source    ? "prev"
                          : "cur");
    else
      fprintf(stderr, "LODOS_FG present seq=%llu kind=D src=%llu\n",
              (unsigned long long)seq, (unsigned long long)s->present_count);
    d->wait_idle(q);
    if (s->flow_recorded && getenv("LODOS_FG_FLOW_LOG") &&
        !strcmp(getenv("LODOS_FG_FLOW_LOG"), "1")) {
      int blocks, moving, dx, dy;
      if (fg_flow_stats(s->flow, &blocks, &moving, &dx, &dy))
        fprintf(stderr, "LODOS_FG flow seq=%llu blocks=%d moving=%d mode_dx=%d mode_dy=%d\n",
                (unsigned long long)(s->present_count * 2 - 1), blocks,
                moving, dx, dy);
    }
    s->flow_recorded = 0;
    if (capture && buf && mem) {
      void *map = NULL;
      if (d->map_memory(d->device, mem, 0, sz, 0, &map) == VK_SUCCESS) {
        if (s->format == VK_FORMAT_B8G8R8A8_UNORM ||
            s->format == VK_FORMAT_B8G8R8A8_SRGB) {
          unsigned char *pixels = map;
          for (size_t k = 0; k < (size_t)sz; k += 4) {
            unsigned char t = pixels[k];
            pixels[k] = pixels[k + 2];
            pixels[k + 2] = t;
          }
        }
        write_png(dump_path, map, s->real_extent.width, s->real_extent.height);
        d->unmap_memory(d->device, mem);
      }
    }
  } else
    d->wait_idle(q);
  if (buf)
    d->destroy_buffer(d->device, buf, NULL);
  if (mem)
    d->free_memory(d->device, mem, NULL);
  d->free_cmd(d->device, s->pool, 1, &cmd);
  free(real);
  return r == VK_SUCCESS || r == VK_SUBOPTIMAL_KHR ? VK_SUCCESS : r;
}
static VkResult capture_prev(DeviceDispatch *d, VkQueue q, ProxySwapchain *s,
                             uint32_t appidx) {
  if (!s->prev)
    return VK_SUCCESS;
  const int capture_fsr = s->use_fsr && s->fsr_ready;
  VkImage capture_image = capture_fsr ? s->dst[appidx] : s->images[appidx];
  VkImageLayout capture_layout = capture_fsr
                                    ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                                    : VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
  VkExtent2D capture_extent = capture_fsr ? s->real_extent : s->app_extent;
  VkCommandBufferAllocateInfo ca = {
      .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
      .commandPool = s->pool,
      .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY,
      .commandBufferCount = 1};
  VkCommandBuffer cmd = VK_NULL_HANDLE;
  VkResult r = d->allocate_cmd(d->device, &ca, &cmd);
  if (r != VK_SUCCESS)
    return r;
  VkCommandBufferBeginInfo bi = {
      .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
      .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
  d->begin_cmd(cmd, &bi);
  VkImageMemoryBarrier src = {
      .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
      .srcAccessMask = capture_fsr ? VK_ACCESS_TRANSFER_READ_BIT
                                   : VK_ACCESS_MEMORY_WRITE_BIT,
      .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
      .oldLayout = capture_layout,
      .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
      .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
      .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
      .image = capture_image,
      .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
  VkImageMemoryBarrier dst = {
      .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
      .srcAccessMask = s->prev_layout == VK_IMAGE_LAYOUT_UNDEFINED
                           ? 0
                           : VK_ACCESS_TRANSFER_READ_BIT,
      .dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
      .oldLayout = s->prev_layout,
      .newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
      .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
      .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
      .image = s->prev,
      .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
  d->barrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
             VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1, &src);
  d->barrier(cmd,
             s->prev_layout == VK_IMAGE_LAYOUT_UNDEFINED
                 ? VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT
                 : VK_PIPELINE_STAGE_TRANSFER_BIT,
             VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1, &dst);
  VkImageBlit blit = {.srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
                      .srcOffsets = {{0, 0, 0},
                                     {(int32_t)capture_extent.width,
                                      (int32_t)capture_extent.height, 1}},
                      .dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
                      .dstOffsets = {{0, 0, 0},
                                     {(int32_t)s->real_extent.width,
                                      (int32_t)s->real_extent.height, 1}}};
  d->blit(cmd, capture_image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, s->prev,
          VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &blit, VK_FILTER_NEAREST);
  src.srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
  src.dstAccessMask = 0;
  src.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
  src.newLayout = capture_layout;
  d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
             VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 0, NULL, 0, NULL, 1,
             &src);
  dst.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
  dst.dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
  dst.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
  dst.newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
  d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
             VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1, &dst);
  if (s->flow_prev) {
    VkImage app_image = s->images[appidx];
    VkImageLayout app_layout = s->layouts[appidx];
    VkImageMemoryBarrier app_src = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .srcAccessMask = app_layout == VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                             ? VK_ACCESS_TRANSFER_READ_BIT
                             : VK_ACCESS_MEMORY_WRITE_BIT,
        .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
        .oldLayout = app_layout,
        .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = app_image,
        .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
    VkImageMemoryBarrier app_dst = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .srcAccessMask = s->flow_prev_layout == VK_IMAGE_LAYOUT_UNDEFINED
                             ? 0
                             : VK_ACCESS_TRANSFER_READ_BIT,
        .dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
        .oldLayout = s->flow_prev_layout,
        .newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = s->flow_prev,
        .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
    d->barrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
               VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1,
               &app_src);
    d->barrier(cmd, s->flow_prev_layout == VK_IMAGE_LAYOUT_UNDEFINED
                        ? VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT
                        : VK_PIPELINE_STAGE_TRANSFER_BIT,
               VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1,
               &app_dst);
    VkImageBlit app_blit = {
        .srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
        .srcOffsets = {{0, 0, 0}, {(int32_t)s->app_extent.width,
                                  (int32_t)s->app_extent.height, 1}},
        .dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
        .dstOffsets = {{0, 0, 0}, {(int32_t)s->app_extent.width,
                                  (int32_t)s->app_extent.height, 1}}};
    d->blit(cmd, app_image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
            s->flow_prev, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &app_blit,
            VK_FILTER_NEAREST);
    app_src.srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
    app_src.dstAccessMask = 0;
    app_src.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
    app_src.newLayout = app_layout;
    d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
               VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 0, NULL, 0, NULL, 1,
               &app_src);
    app_dst.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
    app_dst.dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
    app_dst.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
    app_dst.newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
    d->barrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT,
               VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1,
               &app_dst);
  }
  d->end_cmd(cmd);
  VkSubmitInfo sub = {.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO,
                      .commandBufferCount = 1,
                      .pCommandBuffers = &cmd};
  r = d->submit(q, 1, &sub, VK_NULL_HANDLE);
  if (r == VK_SUCCESS) {
    d->wait_idle(q);
    s->prev_layout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
    if (s->flow_prev) {
      s->flow_prev_layout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
      s->flow_prev_valid = 1;
    }
  }
  d->free_cmd(d->device, s->pool, 1, &cmd);
  return r;
}
static VkResult VKAPI_CALL layer_present(VkQueue q,
                                         const VkPresentInfoKHR *pi) {
  DeviceDispatch *d = NULL;
  for (DeviceDispatch *x = devices; x; x = x->next)
    if (x->queue == q) {
      d = x;
      break;
    }
  if (!d)
    return VK_ERROR_INITIALIZATION_FAILED;
  VkPresentInfoKHR p = *pi;
  uint32_t n = pi->swapchainCount;
  VkSwapchainKHR *sw = calloc(n, sizeof(*sw));
  uint32_t *ix = calloc(n, sizeof(*ix));
  VkSemaphore *waits = calloc(n, sizeof(*waits));
  VkCommandBuffer *cmd = calloc(n, sizeof(*cmd));
  VkBuffer *dumpbuf = calloc(n, sizeof(*dumpbuf));
  VkDeviceMemory *dumpmem = calloc(n, sizeof(*dumpmem));
  uint64_t *dumpsize = calloc(n, sizeof(*dumpsize));
  uint32_t *dumpidx = calloc(n, sizeof(*dumpidx));
  if (!sw || !ix || !waits || !cmd || !dumpbuf || !dumpmem || !dumpsize ||
      !dumpidx) {
    free(sw);
    free(ix);
    free(waits);
    free(cmd);
    free(dumpbuf);
    free(dumpmem);
    free(dumpsize);
    free(dumpidx);
    return VK_ERROR_OUT_OF_HOST_MEMORY;
  }
  VkPipelineStageFlags stage = VK_PIPELINE_STAGE_TRANSFER_BIT;
  VkResult result = VK_SUCCESS;
  uint32_t made = 0;
  const char *dump_path = getenv("LODOS_FG_DUMP");
  const char *frame_env = getenv("LODOS_FG_DUMP_FRAME");
  const char *seq_env = getenv("LODOS_FG_DUMP_SEQ");
  uint64_t dump_frame = 10, dump_seq = 0;
  if (frame_env && *frame_env) {
    char *end = NULL;
    unsigned long v = strtoul(frame_env, &end, 10);
    if (end && !*end)
      dump_frame = v;
  }
  if (seq_env && *seq_env) {
    char *end = NULL;
    unsigned long long v = strtoull(seq_env, &end, 10);
    if (end && !*end)
      dump_seq = v;
  }
  int format_ok = 0;
  for (uint32_t j = 0; j < n; j++)
    if (proxy_find(d, pi->pSwapchains[j])) {
      ProxySwapchain *s = proxy_find(d, pi->pSwapchains[j]);
      format_ok = s->format == VK_FORMAT_R8G8B8A8_UNORM ||
                  s->format == VK_FORMAT_B8G8R8A8_UNORM ||
                  s->format == VK_FORMAT_R8G8B8A8_SRGB ||
                  s->format == VK_FORMAT_B8G8R8A8_SRGB;
      break;
    }
  for (uint32_t j = 0; j < n; j++) {
    ProxySwapchain *s = proxy_find(d, pi->pSwapchains[j]);
    if (!s) {
      sw[made] = pi->pSwapchains[j];
      ix[made] = pi->pImageIndices[j];
      waits[made] = VK_NULL_HANDLE;
      made++;
      continue;
    }
    uint32_t appidx = pi->pImageIndices[j], realidx = appidx;
    VkCommandBufferAllocateInfo ca = {
        .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
        .commandPool = s->pool,
        .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY,
        .commandBufferCount = 1};
    if (d->allocate_cmd(d->device, &ca, &cmd[made]) != VK_SUCCESS) {
      result = VK_ERROR_OUT_OF_HOST_MEMORY;
      break;
    }
    VkCommandBufferBeginInfo bi = {
        .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
        .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    d->begin_cmd(cmd[made], &bi);
    if (s->stats_queries && d->reset_query_pool && d->write_timestamp)
      d->reset_query_pool(cmd[made], s->stats_queries, 0, 4);
    uint32_t cap = 0;
    d->get_images(d->device, s->real, &cap, NULL);
    VkImage *real = calloc(cap, sizeof(VkImage));
    if (!real) {
      result = VK_ERROR_OUT_OF_HOST_MEMORY;
      break;
    }
    d->get_images(d->device, s->real, &cap, real);
    VkImageMemoryBarrier real_barrier = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
        .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED,
        .newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = real[realidx],
        .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
    d->barrier(cmd[made], VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
               VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1,
               &real_barrier);
    VkImageBlit bl = {.srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
                      .srcOffsets = {{0, 0, 0},
                                     {(int32_t)s->app_extent.width,
                                      (int32_t)s->app_extent.height, 1}},
                      .dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
                      .dstOffsets = {{0, 0, 0},
                                     {(int32_t)s->real_extent.width,
                                      (int32_t)s->real_extent.height, 1}}};
    if (s->use_fsr && s->fsr_ready) {
      VkImageMemoryBarrier ib[3] = {
          {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
           .srcAccessMask = s->layouts[appidx] == VK_IMAGE_LAYOUT_UNDEFINED
                                ? 0
                                : VK_ACCESS_MEMORY_WRITE_BIT,
           .dstAccessMask = VK_ACCESS_SHADER_READ_BIT,
           .oldLayout = s->layouts[appidx],
           .newLayout = VK_IMAGE_LAYOUT_GENERAL,
           .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
           .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
           .image = s->images[appidx],
           .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}},
          {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
           .srcAccessMask =
               s->fsr_initialized[appidx] ? VK_ACCESS_SHADER_WRITE_BIT : 0,
           .dstAccessMask = VK_ACCESS_SHADER_WRITE_BIT,
           .oldLayout = s->fsr_initialized[appidx] ? VK_IMAGE_LAYOUT_GENERAL
                                                   : VK_IMAGE_LAYOUT_UNDEFINED,
           .newLayout = VK_IMAGE_LAYOUT_GENERAL,
           .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
           .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
           .image = s->mid[appidx],
           .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}},
          {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
           .srcAccessMask =
               s->fsr_initialized[appidx] ? VK_ACCESS_TRANSFER_READ_BIT : 0,
           .dstAccessMask = VK_ACCESS_SHADER_WRITE_BIT,
           .oldLayout = s->fsr_initialized[appidx]
                            ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                            : VK_IMAGE_LAYOUT_UNDEFINED,
           .newLayout = VK_IMAGE_LAYOUT_GENERAL,
           .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
           .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
           .image = s->dst[appidx],
           .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}}};
      d->barrier(cmd[made], VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
                 VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 0, NULL, 0, NULL, 3,
                 ib);
      float sharp = .2f;
      const char *sh = getenv("LODOS_FG_SHARPNESS");
      if (sh && *sh) {
        char *e = NULL;
        float v = strtof(sh, &e);
        if (e && !*e && v >= 0.f && v <= 1.f)
          sharp = v;
      }
      if (s->stats_queries && d->write_timestamp)
        d->write_timestamp(cmd[made], VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, s->stats_queries, 0);
      lodos_fsr1_record(&s->fsr, cmd[made], s->src_view[appidx],
                        s->mid_view[appidx], s->dst_view[appidx],
                        s->app_extent.width, s->app_extent.height,
                        s->real_extent.width, s->real_extent.height, sharp);
      if (s->stats_queries && d->write_timestamp)
        d->write_timestamp(cmd[made], VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, s->stats_queries, 1);
      VkImageMemoryBarrier db = {
          .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
          .srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT,
          .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
          .oldLayout = VK_IMAGE_LAYOUT_GENERAL,
          .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
          .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .image = s->dst[appidx],
          .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
      d->barrier(cmd[made], VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                 VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1, &db);
      VkImageBlit fsr_blit = bl;
      fsr_blit.srcOffsets[1].x = (int32_t)s->real_extent.width;
      fsr_blit.srcOffsets[1].y = (int32_t)s->real_extent.height;
      d->blit(cmd[made], s->dst[appidx], VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
              real[realidx], VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1,
              &fsr_blit, VK_FILTER_NEAREST);
      VkImageMemoryBarrier sb = {
          .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
          .srcAccessMask = VK_ACCESS_SHADER_READ_BIT,
          .oldLayout = VK_IMAGE_LAYOUT_GENERAL,
          .newLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
          .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .image = s->images[appidx],
          .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
      d->barrier(cmd[made], VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                 VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 0, NULL, 0, NULL, 1,
                 &sb);
      s->fsr_initialized[appidx] = 1;
    } else {
      VkImageMemoryBarrier srcb = {
          .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
          .srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT,
          .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
          .oldLayout = s->layouts[appidx],
          .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
          .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
          .image = s->images[appidx],
          .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
      d->barrier(cmd[made], VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
                 VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1, &srcb);
      d->blit(cmd[made], s->images[appidx],
              VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, real[realidx],
              VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &bl, VK_FILTER_LINEAR);
      VkImageMemoryBarrier sb = srcb;
      sb.srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
      sb.dstAccessMask = 0;
      sb.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
      sb.newLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
      d->barrier(cmd[made], VK_PIPELINE_STAGE_TRANSFER_BIT,
                 VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 0, NULL, 0, NULL, 1,
                 &sb);
    }
    uint64_t thisframe = ++s->present_count;
    const char *framegen_env = getenv("LODOS_FG_FRAMEGEN");
    int framegen = framegen_env ? atoi(framegen_env) : 0;
    if (framegen_env &&
        (!strcmp(framegen_env, "true") || !strcmp(framegen_env, "yes")))
      framegen = 1;
    uint64_t real_seq = framegen ? thisframe * 2 - 1 : thisframe;
    /* Modes 2/3 emit their real-frame record after the inserted frame,
     * so the sequence log follows the downstream present order. */
    if (framegen != 2 && framegen != 3 && framegen != 4 && framegen != 5)
      fprintf(stderr, "LODOS_FG present seq=%llu kind=R src=%llu\n",
              (unsigned long long)(framegen ? real_seq : thisframe),
              (unsigned long long)thisframe);
    int capture = dump_path && *dump_path && format_ok &&
                  ((dump_seq && dump_seq == real_seq) ||
                   (!dump_seq && thisframe == dump_frame)) &&
                  d->create_buffer && d->copy_image_to_buffer && d->map_memory;
    if (capture) {
      VkDeviceSize sz =
          (VkDeviceSize)s->real_extent.width * s->real_extent.height * 4;
      VkBufferCreateInfo bc = {.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
                               .size = sz,
                               .usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                               .sharingMode = VK_SHARING_MODE_EXCLUSIVE};
      VkResult cr = d->create_buffer(d->device, &bc, NULL, &dumpbuf[made]);
      if (cr == VK_SUCCESS) {
        VkMemoryRequirements req;
        d->get_buffer_requirements(d->device, dumpbuf[made], &req);
        uint32_t mt = host_memory_type(d, req.memoryTypeBits);
        if (mt != UINT32_MAX) {
          VkMemoryAllocateInfo ma = {.sType =
                                         VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                                     .allocationSize = req.size,
                                     .memoryTypeIndex = mt};
          cr = d->allocate_memory(d->device, &ma, NULL, &dumpmem[made]);
          if (cr == VK_SUCCESS)
            cr = d->bind_buffer(d->device, dumpbuf[made], dumpmem[made], 0);
        } else
          cr = VK_ERROR_FEATURE_NOT_PRESENT;
      }
      if (cr == VK_SUCCESS) {
        dumpidx[made] = j;
        dumpsize[made] = sz;
        VkImageMemoryBarrier toread = {
            .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
            .srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
            .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
            .oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
            .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
            .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
            .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
            .image = real[realidx],
            .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
        d->barrier(cmd[made], VK_PIPELINE_STAGE_TRANSFER_BIT,
                   VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL, 0, NULL, 1,
                   &toread);
        VkBufferImageCopy copy = {
            .bufferOffset = 0,
            .bufferRowLength = 0,
            .bufferImageHeight = 0,
            .imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
            .imageOffset = {0, 0, 0},
            .imageExtent = {s->real_extent.width, s->real_extent.height, 1}};
        d->copy_image_to_buffer(cmd[made], real[realidx],
                                VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                                dumpbuf[made], 1, &copy);
        VkBufferMemoryBarrier host = {
            .sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER,
            .srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
            .dstAccessMask = VK_ACCESS_HOST_READ_BIT,
            .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
            .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
            .buffer = dumpbuf[made],
            .offset = 0,
            .size = sz};
        d->barrier(cmd[made], VK_PIPELINE_STAGE_TRANSFER_BIT,
                   VK_PIPELINE_STAGE_HOST_BIT, 0, 0, NULL, 1, &host, 0, NULL);
      } else {
        capture = 0;
        if (dumpbuf[made])
          d->destroy_buffer(d->device, dumpbuf[made], NULL);
        if (dumpmem[made])
          d->free_memory(d->device, dumpmem[made], NULL);
        dumpbuf[made] = VK_NULL_HANDLE;
        dumpmem[made] = VK_NULL_HANDLE;
        fprintf(stderr, "LODOS_FG dump buffer allocation failed\n");
      }
    }
    VkImageMemoryBarrier endb = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .srcAccessMask = capture ? VK_ACCESS_TRANSFER_READ_BIT
                                 : VK_ACCESS_TRANSFER_WRITE_BIT,
        .oldLayout = capture ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
                             : VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
        .newLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = real[realidx],
        .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
    d->barrier(cmd[made], VK_PIPELINE_STAGE_TRANSFER_BIT,
               VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 0, NULL, 0, NULL, 1,
               &endb);
    free(real);
    d->end_cmd(cmd[made]);
    s->layouts[appidx] = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
    sw[made] = s->real;
    ix[made] = realidx;
    waits[made] = s->done[realidx];
    VkSubmitInfo sub = {
        .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO,
        .waitSemaphoreCount = made == 0 ? pi->waitSemaphoreCount : 0,
        .pWaitSemaphores = made == 0 ? pi->pWaitSemaphores : NULL,
        .pWaitDstStageMask = made == 0 ? &stage : NULL,
        .commandBufferCount = 1,
        .pCommandBuffers = &cmd[made],
        .signalSemaphoreCount = 1,
        .pSignalSemaphores = &waits[made]};
    if (d->submit(q, 1, &sub, VK_NULL_HANDLE) != VK_SUCCESS) {
      result = VK_ERROR_DEVICE_LOST;
      break;
    }
    made++;
  }
  if (result == VK_SUCCESS) {
    p.swapchainCount = made;
    p.pSwapchains = sw;
    p.pImageIndices = ix;
    p.waitSemaphoreCount = made;
    p.pWaitSemaphores = waits;
    const char *fg = getenv("LODOS_FG_FRAMEGEN");
    int framegen = fg ? atoi(fg) : 0;
    if (fg && (!strcmp(fg, "true") || !strcmp(fg, "yes")))
      framegen = 1;
    if ((result == VK_SUCCESS) &&
        (framegen == 2 || framegen == 3 || framegen == 4 || framegen == 5))
      for (uint32_t j = 0; j < n; j++) {
        ProxySwapchain *s = proxy_find(d, pi->pSwapchains[j]);
        if (s && s->present_count >= 2) {
          uint64_t seq = s->present_count * 2 - 2;
          /* Framegen modes 2/3 insert between real frames. Queue the
           * inserted image before presenting the current real image. */
          VkImage src = framegen == 4 ? s->prev : VK_NULL_HANDLE;
          VkResult mr = fg_insert_dup(d, q, s, pi->pImageIndices[j], seq,
                                      dump_path, dump_seq, "M", src);
          if (mr != VK_SUCCESS)
            fprintf(stderr, "LODOS_FG inserted frame failed r=%d\n", mr);
        }
      }
    if (framegen == 3 || framegen == 4 || framegen == 5)
      for (uint32_t j = 0; j < n; j++) {
        ProxySwapchain *s = proxy_find(d, pi->pSwapchains[j]);
        if (s) {
          VkResult cr = capture_prev(d, q, s, pi->pImageIndices[j]);
          if (cr != VK_SUCCESS)
            fprintf(stderr, "LODOS_FG prev capture failed r=%d\n", cr);
        }
      }
    if (framegen == 2 || framegen == 3 || framegen == 4 || framegen == 5)
      for (uint32_t j = 0; j < n; j++) {
        ProxySwapchain *s = proxy_find(d, pi->pSwapchains[j]);
        if (s)
          fprintf(stderr, "LODOS_FG present seq=%llu kind=R src=%llu\n",
                  (unsigned long long)(s->present_count * 2 - 1),
                  (unsigned long long)s->present_count);
      }
    lodos_fg_pace();
    result = d->present(q, &p);
    d->downstream_presents += made;
    if (result == VK_SUCCESS || result == VK_SUBOPTIMAL_KHR) {
      const char *fg = getenv("LODOS_FG_FRAMEGEN");
      int framegen = fg ? atoi(fg) : 0;
      if (fg && (!strcmp(fg, "true") || !strcmp(fg, "yes")))
        framegen = 1;
      if (framegen == 1)
        for (uint32_t j = 0; j < n; j++) {
          ProxySwapchain *s = proxy_find(d, pi->pSwapchains[j]);
          if (s) {
            VkResult dr = fg_insert_dup(d, q, s, pi->pImageIndices[j],
                                        s->present_count * 2, dump_path,
                                        dump_seq, "D", VK_NULL_HANDLE);
            if (dr != VK_SUCCESS)
              fprintf(stderr, "LODOS_FG duplicate failed r=%d\n", dr);
          }
        }
    }
  }
  d->wait_idle(q);
  if (stats_enabled() && d->get_query_results)
    for (uint32_t j = 0; j < n; j++) {
      ProxySwapchain *s = proxy_find(d, pi->pSwapchains[j]);
      if (!s || !s->stats_queries)
        continue;
      uint64_t values[8] = {0};
      VkResult qr = d->get_query_results(
          d->device, s->stats_queries, 0, 4, sizeof(values), values,
          sizeof(uint64_t) * 2,
          VK_QUERY_RESULT_64_BIT | VK_QUERY_RESULT_WITH_AVAILABILITY_BIT);
      if (qr != VK_SUCCESS && qr != VK_NOT_READY)
        continue;
      if (values[1] && values[3])
        s->stats_fsr_total += values[2] - values[0];
      if (values[5] && values[7])
        s->stats_insert_total += values[6] - values[4];
      s->stats_count++;
      if (s->stats_count == 10) {
        double fsr_ms = (double)s->stats_fsr_total * d->timestamp_period / 10000000.0;
        double insert_ms = (double)s->stats_insert_total * d->timestamp_period / 10000000.0;
        fprintf(stderr, "LODOS_FG stats fsr_ms=%.3f insert_ms=%.3f n=%d\n",
                fsr_ms, insert_ms, s->stats_count);
        s->stats_count = 0;
        s->stats_fsr_total = s->stats_insert_total = 0;
      }
    }
  if (dump_path && *dump_path)
    for (uint32_t j = 0; j < made; j++)
      if (dumpbuf[j] && dumpmem[j]) {
        void *map = NULL;
        if (d->map_memory(d->device, dumpmem[j], 0, dumpsize[j], 0, &map) ==
            VK_SUCCESS) {
          ProxySwapchain *s = proxy_find(d, pi->pSwapchains[dumpidx[j]]);
          if (s) {
            size_t bytes = (size_t)dumpsize[j];
            if (s->format == VK_FORMAT_B8G8R8A8_UNORM ||
                s->format == VK_FORMAT_B8G8R8A8_SRGB) {
              unsigned char *pixels = map;
              for (size_t k = 0; k < bytes; k += 4) {
                unsigned char t = pixels[k];
                pixels[k] = pixels[k + 2];
                pixels[k + 2] = t;
              }
            }
            if (write_png(dump_path, map, s->real_extent.width,
                          s->real_extent.height)) {
              static int reported_dump;
              if (!reported_dump) {
                fprintf(stderr, "LODOS_FG dump ok %s\n", dump_path);
                reported_dump = 1;
              }
            } else
              fprintf(stderr, "LODOS_FG dump write failed: %s\n", dump_path);
          }
          d->unmap_memory(d->device, dumpmem[j]);
        }
        d->destroy_buffer(d->device, dumpbuf[j], NULL);
        d->free_memory(d->device, dumpmem[j], NULL);
      }
  for (uint32_t j = 0; j < made; j++) {
    ProxySwapchain *s = proxy_find(d, pi->pSwapchains[j]);
    if (s && cmd[j])
      d->free_cmd(d->device, s->pool, 1, &cmd[j]);
  }
  free(sw);
  free(ix);
  free(waits);
  free(cmd);
  free(dumpbuf);
  free(dumpmem);
  free(dumpsize);
  free(dumpidx);
  return result;
}
static void VKAPI_CALL layer_destroy_device(VkDevice dev,
                                            const VkAllocationCallbacks *a) {
  DeviceDispatch **it = &devices;
  while (*it && (*it)->key != dispatch_key(dev))
    it = &(*it)->next;
  if (*it) {
    DeviceDispatch *d = *it;
    *it = d->next;
    fprintf(stderr, "LODOS_FG downstream_presents=%llu\n",
            (unsigned long long)d->downstream_presents);
    PFN_vkDestroyDevice destroy = d->destroy_device;
    free(d);
    if (destroy)
      destroy(dev, a);
  }
}
static VkResult VKAPI_CALL
layer_create_swapchain(VkDevice dev, const VkSwapchainCreateInfoKHR *ci,
                       const VkAllocationCallbacks *a, VkSwapchainKHR *out) {
  DeviceDispatch *d = find_device(dev);
  if (!d || !d->create_swapchain)
    return VK_ERROR_INITIALIZATION_FAILED;
  static int reported;
  if (layer_enabled() && !reported) {
    fprintf(stderr, "LODOS_FG layer ok\n");
    reported = 1;
  }
  if (!layer_enabled())
    return d->create_swapchain(dev, ci, a, out);
  VkSwapchainCreateInfoKHR real = *ci;
  InstanceDispatch *id = find_instance(d->physical);
  VkSurfaceCapabilitiesKHR caps = {0};
  if (!id || !id->get_caps ||
      id->get_caps(d->physical, ci->surface, &caps) != VK_SUCCESS)
    return VK_ERROR_INITIALIZATION_FAILED;
  VkImageUsageFlags needed =
      VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
  if ((caps.supportedUsageFlags & needed) != needed)
    return VK_ERROR_FORMAT_NOT_SUPPORTED;
  real.imageUsage |= needed;
  VkExtent2D output = ci->imageExtent;
  const char *env = getenv("LODOS_FG_OUTPUT");
  unsigned w, h;
  char tail;
  if (env && sscanf(env, "%ux%u%c", &w, &h, &tail) == 2) {
    output.width = w;
    output.height = h;
  } else {
    output.width = 1280;
    output.height = 720;
  }
  real.imageExtent = output;
  VkResult r = d->create_swapchain(dev, &real, a, out);
  if (r != VK_SUCCESS)
    return r;
  ProxySwapchain *s = calloc(1, sizeof(*s));
  if (!s) {
    d->destroy_swapchain(dev, *out, a);
    return VK_ERROR_OUT_OF_HOST_MEMORY;
  }
  s->real = *out;
  s->device = dev;
  s->format = ci->imageFormat;
  s->app_extent = ci->imageExtent;
  s->real_extent = output;
  s->queue_family = d->queue_family;
  if (stats_enabled() && d->timestamp_valid_bits && d->timestamp_period > 0 &&
      d->create_query_pool && d->destroy_query_pool && d->reset_query_pool &&
      d->write_timestamp && d->get_query_results) {
    VkQueryPoolCreateInfo qi = {.sType = VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO,
                                .queryType = VK_QUERY_TYPE_TIMESTAMP,
                                .queryCount = 4};
    if (d->create_query_pool(dev, &qi, a, &s->stats_queries) != VK_SUCCESS)
      s->stats_queries = VK_NULL_HANDLE;
  }
  r = d->get_images(dev, *out, &s->count, NULL);
  if (r != VK_SUCCESS || !s->count)
    goto fail;
  s->images = calloc(s->count, sizeof(VkImage));
  s->memory = calloc(s->count, sizeof(VkDeviceMemory));
  s->layouts = calloc(s->count, sizeof(VkImageLayout));
  s->done = calloc(s->count, sizeof(VkSemaphore));
  s->mid = calloc(s->count, sizeof(VkImage));
  s->dst = calloc(s->count, sizeof(VkImage));
  s->mid_mem = calloc(s->count, sizeof(VkDeviceMemory));
  s->dst_mem = calloc(s->count, sizeof(VkDeviceMemory));
  s->src_view = calloc(s->count, sizeof(VkImageView));
  s->mid_view = calloc(s->count, sizeof(VkImageView));
  s->dst_view = calloc(s->count, sizeof(VkImageView));
  s->fsr_initialized = calloc(s->count, 1);
  if (!s->images || !s->memory || !s->layouts || !s->done || !s->mid ||
      !s->dst || !s->mid_mem || !s->dst_mem || !s->src_view || !s->mid_view ||
      !s->dst_view || !s->fsr_initialized) {
    r = VK_ERROR_OUT_OF_HOST_MEMORY;
    goto fail;
  }
  VkCommandPoolCreateInfo cp = {
      .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
      .flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
      .queueFamilyIndex = s->queue_family};
  r = d->create_pool(dev, &cp, a, &s->pool);
  if (r != VK_SUCCESS)
    goto fail;
  const char *fg_mode_env = getenv("LODOS_FG_FRAMEGEN");
  int fg_mode = fg_mode_env ? atoi(fg_mode_env) : 0;
  if (fg_mode == 3 || fg_mode == 4 || fg_mode == 5) {
    /* Modes 3/4 retain the FSR output in prev. FSR images are UNORM even
     * when the downstream swapchain is SRGB, so keep the sampled format the
     * same to avoid applying an extra SRGB decode when blending mode 3. */
    VkFormat prev_format = fsr_format(ci->imageFormat)
                               ? VK_FORMAT_R8G8B8A8_UNORM
                               : ci->imageFormat;
    VkImageUsageFlags prev_usage =
        VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT |
        VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_STORAGE_BIT;
    r = fsr_image(d, prev_format, output, prev_usage, &s->prev,
                  &s->prev_mem, &s->prev_view);
    if (r != VK_SUCCESS) {
      prev_usage &= ~VK_IMAGE_USAGE_STORAGE_BIT;
      r = fsr_image(d, prev_format, output, prev_usage, &s->prev,
                    &s->prev_mem, &s->prev_view);
    }
    if (r != VK_SUCCESS)
      goto fail;
    s->prev_layout = VK_IMAGE_LAYOUT_UNDEFINED;
    if (fg_mode == 5) {
      VkExtent2D app = s->app_extent;
      r = fsr_image(d, s->format, app,
                    VK_IMAGE_USAGE_TRANSFER_SRC_BIT |
                        VK_IMAGE_USAGE_TRANSFER_DST_BIT |
                        VK_IMAGE_USAGE_SAMPLED_BIT,
                    &s->flow_prev, &s->flow_prev_mem, &s->flow_prev_view);
      if (r != VK_SUCCESS)
        goto fail;
      s->flow_prev_layout = VK_IMAGE_LAYOUT_UNDEFINED;
    }
  }
  for (uint32_t i = 0; i < s->count; i++) {
    VkImageCreateInfo im = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .imageType = VK_IMAGE_TYPE_2D,
        .format = ci->imageFormat,
        .extent = {ci->imageExtent.width, ci->imageExtent.height, 1},
        .mipLevels = 1,
        .arrayLayers = ci->imageArrayLayers,
        .samples = VK_SAMPLE_COUNT_1_BIT,
        .tiling = VK_IMAGE_TILING_OPTIMAL,
        .usage = ci->imageUsage | VK_IMAGE_USAGE_TRANSFER_SRC_BIT |
                 VK_IMAGE_USAGE_SAMPLED_BIT,
        .sharingMode = ci->imageSharingMode,
        .queueFamilyIndexCount = ci->queueFamilyIndexCount,
        .pQueueFamilyIndices = ci->pQueueFamilyIndices,
        .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED};
    r = d->create_image(dev, &im, a, &s->images[i]);
    if (r != VK_SUCCESS)
      goto fail;
    VkMemoryRequirements req;
    d->get_requirements(dev, s->images[i], &req);
    uint32_t mt = memory_type(d, req.memoryTypeBits);
    if (mt == UINT32_MAX) {
      r = VK_ERROR_OUT_OF_DEVICE_MEMORY;
      goto fail;
    }
    VkMemoryAllocateInfo ma = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                               .allocationSize = req.size,
                               .memoryTypeIndex = mt};
    r = d->allocate_memory(dev, &ma, a, &s->memory[i]);
    if (r != VK_SUCCESS)
      goto fail;
    r = d->bind_image(dev, s->images[i], s->memory[i], 0);
    if (r != VK_SUCCESS)
      goto fail;
    VkSemaphoreCreateInfo sem = {.sType =
                                     VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    r = d->create_semaphore(dev, &sem, a, &s->done[i]);
    if (r != VK_SUCCESS)
      goto fail;
    s->layouts[i] = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
  }
  const char *mode = getenv("LODOS_FG_MODE");
  s->use_fsr = (!mode || strcmp(mode, "blit")) && fsr_format(ci->imageFormat) &&
               d->create_view && d->destroy_view;
  if (s->use_fsr) {
    VkExtent2D app = {s->app_extent.width, s->app_extent.height},
               out = {s->real_extent.width, s->real_extent.height};
    for (uint32_t i = 0; i < s->count; i++) {
      VkImageViewCreateInfo vi = {
          .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
          .image = s->images[i],
          .viewType = VK_IMAGE_VIEW_TYPE_2D,
          .format = ci->imageFormat,
          .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
      r = d->create_view(dev, &vi, a, &s->src_view[i]);
      if (r != VK_SUCCESS)
        goto fail;
      r = fsr_image(d, VK_FORMAT_R8G8B8A8_UNORM, out,
                    VK_IMAGE_USAGE_STORAGE_BIT | VK_IMAGE_USAGE_SAMPLED_BIT |
                        VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
                    &s->mid[i], &s->mid_mem[i], &s->mid_view[i]);
      if (r != VK_SUCCESS)
        goto fail;
      r = fsr_image(d, VK_FORMAT_R8G8B8A8_UNORM, out,
                    VK_IMAGE_USAGE_STORAGE_BIT |
                        VK_IMAGE_USAGE_TRANSFER_SRC_BIT |
                        VK_IMAGE_USAGE_SAMPLED_BIT,
                    &s->dst[i], &s->dst_mem[i], &s->dst_view[i]);
      if (r != VK_SUCCESS)
        goto fail;
    }
    r = lodos_fsr1_create(&s->fsr, dev, &d->fsr_vk, lodos_easu_spv,
                          lodos_easu_spv_size, lodos_rcas_spv,
                          lodos_rcas_spv_size);
    if (r != VK_SUCCESS)
      goto fail;
    if (fg_mode == 3 || fg_mode == 5) {
      r = lodos_blend_create(&s->blend, dev, &d->fsr_vk, lodos_blend_spv,
                             lodos_blend_spv_size);
      if (r != VK_SUCCESS)
        goto fail;
    }
    s->fsr_ready = 1;
    (void)app;
  }
  s->next = d->swaps;
  d->swaps = s;
  if (s->use_fsr) {
    static int fsr_reported;
    if (!fsr_reported) {
      fprintf(stderr, "LODOS_FG fsr1 present ok\n");
      fsr_reported = 1;
    }
  }
  return VK_SUCCESS;
fail:
  if (s->stats_queries && d->destroy_query_pool)
    d->destroy_query_pool(dev, s->stats_queries, a);
  if (s->prev_view)
    d->destroy_view(dev, s->prev_view, a);
  if (s->flow_prev_view)
    d->destroy_view(dev, s->flow_prev_view, a);
  if (s->prev)
    d->destroy_image(dev, s->prev, a);
  if (s->flow_prev)
    d->destroy_image(dev, s->flow_prev, a);
  if (s->prev_mem)
    d->free_memory(dev, s->prev_mem, a);
  if (s->flow_prev_mem)
    d->free_memory(dev, s->flow_prev_mem, a);
  if (s->fsr_ready)
    lodos_fsr1_destroy(&s->fsr);
  lodos_blend_destroy(&s->blend);
  fg_flow_destroy(s->flow);
  if (s->src_view)
    for (uint32_t i = 0; i < s->count; i++) {
      if (s->src_view[i])
        d->destroy_view(dev, s->src_view[i], a);
      if (s->mid_view && s->mid_view[i])
        d->destroy_view(dev, s->mid_view[i], a);
      if (s->dst_view && s->dst_view[i])
        d->destroy_view(dev, s->dst_view[i], a);
      if (s->mid && s->mid[i])
        d->destroy_image(dev, s->mid[i], a);
      if (s->dst && s->dst[i])
        d->destroy_image(dev, s->dst[i], a);
      if (s->mid_mem && s->mid_mem[i])
        d->free_memory(dev, s->mid_mem[i], a);
      if (s->dst_mem && s->dst_mem[i])
        d->free_memory(dev, s->dst_mem[i], a);
    }
  if (s->done)
    for (uint32_t i = 0; i < s->count; i++)
      if (s->done[i])
        d->destroy_semaphore(dev, s->done[i], a);
  if (s->images)
    for (uint32_t i = 0; i < s->count; i++)
      if (s->images[i])
        d->destroy_image(dev, s->images[i], a);
  if (s->memory)
    for (uint32_t i = 0; i < s->count; i++)
      if (s->memory[i])
        d->free_memory(dev, s->memory[i], a);
  if (s->pool)
    d->destroy_pool(dev, s->pool, a);
  free(s->images);
  free(s->memory);
  free(s->layouts);
  free(s->done);
  free(s->mid);
  free(s->dst);
  free(s->mid_mem);
  free(s->dst_mem);
  free(s->src_view);
  free(s->mid_view);
  free(s->dst_view);
  free(s->fsr_initialized);
  free(s);
  d->destroy_swapchain(dev, *out, a);
  return r;
}
static void VKAPI_CALL layer_destroy_swapchain(VkDevice dev, VkSwapchainKHR h,
                                               const VkAllocationCallbacks *a) {
  DeviceDispatch *d = find_device(dev);
  if (!d)
    return;
  ProxySwapchain **it = &d->swaps;
  while (*it && (*it)->real != h)
    it = &(*it)->next;
  if (*it) {
    ProxySwapchain *s = *it;
    *it = s->next;
    if (d->wait_idle && d->queue)
      d->wait_idle(d->queue);
    if (s->fsr_ready)
      lodos_fsr1_destroy(&s->fsr);
    lodos_blend_destroy(&s->blend);
    fg_flow_destroy(s->flow);
    if (s->prev_view)
      d->destroy_view(dev, s->prev_view, a);
    if (s->flow_prev_view)
      d->destroy_view(dev, s->flow_prev_view, a);
    if (s->prev)
      d->destroy_image(dev, s->prev, a);
    if (s->flow_prev)
      d->destroy_image(dev, s->flow_prev, a);
    if (s->prev_mem)
      d->free_memory(dev, s->prev_mem, a);
    if (s->flow_prev_mem)
      d->free_memory(dev, s->flow_prev_mem, a);
    for (uint32_t i = 0; i < s->count; i++) {
      if (s->done[i])
        d->destroy_semaphore(dev, s->done[i], a);
      if (s->src_view[i])
        d->destroy_view(dev, s->src_view[i], a);
      if (s->mid_view[i])
        d->destroy_view(dev, s->mid_view[i], a);
      if (s->dst_view[i])
        d->destroy_view(dev, s->dst_view[i], a);
      if (s->images[i])
        d->destroy_image(dev, s->images[i], a);
      if (s->memory[i])
        d->free_memory(dev, s->memory[i], a);
      if (s->mid[i])
        d->destroy_image(dev, s->mid[i], a);
      if (s->dst[i])
        d->destroy_image(dev, s->dst[i], a);
      if (s->mid_mem[i])
        d->free_memory(dev, s->mid_mem[i], a);
      if (s->dst_mem[i])
        d->free_memory(dev, s->dst_mem[i], a);
    }
    if (s->pool)
      d->destroy_pool(dev, s->pool, a);
    if (s->stats_queries && d->destroy_query_pool)
      d->destroy_query_pool(dev, s->stats_queries, a);
    free(s->images);
    free(s->memory);
    free(s->layouts);
    free(s->done);
    free(s->mid);
    free(s->dst);
    free(s->mid_mem);
    free(s->dst_mem);
    free(s->src_view);
    free(s->mid_view);
    free(s->dst_view);
    free(s->fsr_initialized);
    free(s);
  }
  d->destroy_swapchain(dev, h, a);
}
VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL
vkGetInstanceProcAddr(VkInstance i, const char *name) {
  if (!name)
    return NULL;
  if (!strcmp(name, "vkGetInstanceProcAddr"))
    return (PFN_vkVoidFunction)vkGetInstanceProcAddr;
  if (!strcmp(name, "vkCreateInstance"))
    return (PFN_vkVoidFunction)layer_create_instance;
  InstanceDispatch *d = find_instance(i);
  if (!strcmp(name, "vkDestroyInstance"))
    return (PFN_vkVoidFunction)layer_destroy_instance;
  if (!strcmp(name, "vkCreateDevice"))
    return (PFN_vkVoidFunction)layer_create_device;
  if (!strcmp(name, "vkEnumeratePhysicalDevices"))
    return (PFN_vkVoidFunction)layer_enumerate_physical_devices;
  if (!strcmp(name, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR"))
    return (PFN_vkVoidFunction)layer_caps;
  if (!strcmp(name, "vkGetPhysicalDeviceSurfaceCapabilities2KHR"))
    return (PFN_vkVoidFunction)layer_caps2;
  return d ? d->gipa(i, name) : NULL;
}
VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetDeviceProcAddr(VkDevice dev,
                                                             const char *name) {
  if (!name)
    return NULL;
  if (!strcmp(name, "vkGetDeviceProcAddr"))
    return (PFN_vkVoidFunction)vkGetDeviceProcAddr;
  if (!strcmp(name, "vkDestroyDevice"))
    return (PFN_vkVoidFunction)layer_destroy_device;
  if (!strcmp(name, "vkCreateSwapchainKHR"))
    return (PFN_vkVoidFunction)layer_create_swapchain;
  if (!strcmp(name, "vkGetSwapchainImagesKHR"))
    return (PFN_vkVoidFunction)layer_get_images;
  if (!strcmp(name, "vkAcquireNextImageKHR"))
    return (PFN_vkVoidFunction)layer_acquire;
  if (!strcmp(name, "vkQueuePresentKHR"))
    return (PFN_vkVoidFunction)layer_present;
  if (!strcmp(name, "vkDestroySwapchainKHR"))
    return (PFN_vkVoidFunction)layer_destroy_swapchain;
  if (!strcmp(name, "vkGetDeviceQueue"))
    return (PFN_vkVoidFunction)layer_get_queue;
  DeviceDispatch *d = find_device(dev);
  return d ? d->gdpa(dev, name) : NULL;
}
VKAPI_ATTR VkResult VKAPI_CALL
vkNegotiateLoaderLayerInterfaceVersion(VkNegotiateLayerInterface *v) {
  if (!v)
    return VK_ERROR_INITIALIZATION_FAILED;
  if (v->loaderLayerInterfaceVersion > 2)
    v->loaderLayerInterfaceVersion = 2;
  v->pfnGetInstanceProcAddr = vkGetInstanceProcAddr;
  v->pfnGetDeviceProcAddr = vkGetDeviceProcAddr;
  v->pfnGetPhysicalDeviceProcAddr = NULL;
  return VK_SUCCESS;
}
