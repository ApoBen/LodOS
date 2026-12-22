/* SPDX-License-Identifier: GPL-3.0-or-later
 * Copyright (C) 2026 LodOS contributors
 * Purpose: panvk patch 0019 - the driver's fence thread must survive the loader closing the driver, a second device and
 * fork().  Each round exports a fence of running GPU work and destroys everything without waiting for the exported copy.
 * Usage (guest, on the phone): fence-watch-test [rounds=100]; prints FENCE_WATCH rounds=N ok */
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#include <dlfcn.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#define CHECK(x) do { VkResult r_ = (x); if (r_) { fprintf(stderr, "%s = %d\n", #x, r_); exit(2); } } while (0)
#define FN(n) PFN_##n n = (PFN_##n)gipa(inst, #n)
static void device(VkInstance inst, PFN_vkGetInstanceProcAddr gipa, int *fd_out)
{
   FN(vkEnumeratePhysicalDevices); FN(vkCreateDevice); FN(vkDestroyDevice); FN(vkGetDeviceQueue); FN(vkCreateBuffer);
   FN(vkDestroyBuffer); FN(vkGetBufferMemoryRequirements); FN(vkAllocateMemory); FN(vkFreeMemory); FN(vkBindBufferMemory);
   FN(vkCreateCommandPool); FN(vkDestroyCommandPool); FN(vkAllocateCommandBuffers); FN(vkBeginCommandBuffer);
   FN(vkCmdFillBuffer); FN(vkEndCommandBuffer); FN(vkQueueSubmit); FN(vkDeviceWaitIdle); FN(vkCreateSemaphore);
   FN(vkDestroySemaphore); FN(vkGetSemaphoreFdKHR);
   uint32_t n = 1; VkPhysicalDevice pd;
   VkResult r = vkEnumeratePhysicalDevices(inst, &n, &pd);
   if ((r && r != VK_INCOMPLETE) || !n) { fprintf(stderr, "no device\n"); exit(2); }
   float prio = 1; const char *ext[] = {"VK_KHR_external_semaphore_fd"};
   VkDeviceQueueCreateInfo qi = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueCount = 1, .pQueuePriorities = &prio};
   VkDeviceCreateInfo di = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .queueCreateInfoCount = 1, .pQueueCreateInfos = &qi,
                            .enabledExtensionCount = 1, .ppEnabledExtensionNames = ext};
   VkDevice d; CHECK(vkCreateDevice(pd, &di, NULL, &d));
   VkQueue q; vkGetDeviceQueue(d, 0, 0, &q);
   VkBufferCreateInfo bi = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = 32 << 20, .usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT};
   VkBuffer b; CHECK(vkCreateBuffer(d, &bi, NULL, &b));
   VkMemoryRequirements mr; vkGetBufferMemoryRequirements(d, b, &mr);
   VkMemoryAllocateInfo mi = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = mr.size, .memoryTypeIndex = __builtin_ctz(mr.memoryTypeBits)};
   VkDeviceMemory m; CHECK(vkAllocateMemory(d, &mi, NULL, &m)); CHECK(vkBindBufferMemory(d, b, m, 0));
   VkCommandPoolCreateInfo pi = {VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
   VkCommandPool p; CHECK(vkCreateCommandPool(d, &pi, NULL, &p));
   VkCommandBufferAllocateInfo ai = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = p, .commandBufferCount = 1};
   VkCommandBuffer c; CHECK(vkAllocateCommandBuffers(d, &ai, &c));
   VkCommandBufferBeginInfo be = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
   CHECK(vkBeginCommandBuffer(c, &be));
   for (int i = 0; i < 4; i++) vkCmdFillBuffer(c, b, 0, VK_WHOLE_SIZE, i);
   CHECK(vkEndCommandBuffer(c));
   VkExportSemaphoreCreateInfo ei = {VK_STRUCTURE_TYPE_EXPORT_SEMAPHORE_CREATE_INFO, .handleTypes = VK_EXTERNAL_SEMAPHORE_HANDLE_TYPE_SYNC_FD_BIT};
   VkSemaphoreCreateInfo si = {VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO, .pNext = &ei};
   VkSemaphore s; CHECK(vkCreateSemaphore(d, &si, NULL, &s));
   VkSubmitInfo su = {VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &c, .signalSemaphoreCount = 1, .pSignalSemaphores = &s};
   CHECK(vkQueueSubmit(q, 1, &su, 0));
   VkSemaphoreGetFdInfoKHR gi = {VK_STRUCTURE_TYPE_SEMAPHORE_GET_FD_INFO_KHR, .semaphore = s, .handleType = VK_EXTERNAL_SEMAPHORE_HANDLE_TYPE_SYNC_FD_BIT};
   CHECK(vkGetSemaphoreFdKHR(d, &gi, fd_out));
   vkDeviceWaitIdle(d);
   vkDestroySemaphore(d, s, NULL); vkDestroyCommandPool(d, p, NULL); vkDestroyBuffer(d, b, NULL); vkFreeMemory(d, m, NULL);
   vkDestroyDevice(d, NULL);
}
static int one_round(void)
{
   void *l = dlopen("libvulkan.so.1", RTLD_NOW | RTLD_LOCAL);
   if (!l) { fprintf(stderr, "%s\n", dlerror()); exit(2); }
   PFN_vkGetInstanceProcAddr gipa = (PFN_vkGetInstanceProcAddr)dlsym(l, "vkGetInstanceProcAddr");
   VkApplicationInfo a = {VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_1};
   VkInstanceCreateInfo ii = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &a};
   VkInstance inst = NULL; FN(vkCreateInstance); CHECK(vkCreateInstance(&ii, NULL, &inst));
   FN(vkDestroyInstance);
   int fd[2] = {-1, -1}, bad = 0, kernel = 0;
   for (int i = 0; i < 2; i++) device(inst, gipa, &fd[i]);
   vkDestroyInstance(inst, NULL);
   dlclose(l);
   for (int i = 0; i < 2; i++) if (fd[i] >= 0) {
      struct pollfd pf = {fd[i], POLLIN}; kernel++;
      if (poll(&pf, 1, 3000) != 1) bad++;
      close(fd[i]);
   }
   if (bad) fprintf(stderr, "fence not signalled\n");
   return bad ? -1 : kernel;
}
int main(int argc, char **argv)
{
   int n = argc > 1 ? atoi(argv[1]) : 100, fences = 0;
   for (int i = 0; i < n; i++) {
      int k = one_round(); if (k < 0) return 1; fences += k;
      if (i % 10 == 0) {   /* the child must be able to use the driver, too */
         pid_t c = fork(); if (!c) { alarm(20); _exit(one_round() < 0); }
         int st; waitpid(c, &st, 0); if (st) { printf("FENCE_WATCH round=%d child status=0x%x FAIL\n", i, st); return 1; }
      }
   }
   usleep(100000);
   printf("FENCE_WATCH rounds=%d kernel_fences=%d ok\n", n, fences);
   return 0;
}
