// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#define ICD_UNIT_TEST 1
#include "../icd/icd.c"

#include <inttypes.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define THREADS 4
#define ITERS 1000

static void *exercise_registry(void *arg) {
    uintptr_t tid = (uintptr_t)arg;
    for (uint32_t i = 0; i < ITERS; i++) {
        uint32_t n = (uint32_t)((i + tid) % 8) + 1;
        VkDescriptorUpdateTemplateEntry entries[8] = { 0 };
        for (uint32_t j = 0; j < n; j++) {
            entries[j].dstBinding = j;
            entries[j].descriptorCount = 1;
            entries[j].descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER;
        }
        VkDescriptorUpdateTemplateCreateInfo info = {
            .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_UPDATE_TEMPLATE_CREATE_INFO,
            .templateType = VK_DESCRIPTOR_UPDATE_TEMPLATE_TYPE_DESCRIPTOR_SET,
            .descriptorUpdateEntryCount = n,
            .pDescriptorUpdateEntries = entries,
        };
        VkDescriptorUpdateTemplate handle = VK_NULL_HANDLE;
        if (icd_vkCreateDescriptorUpdateTemplate(VK_NULL_HANDLE, &info, NULL, &handle) != VK_SUCCESS)
            return (void *)1;

        icd_desc_template *found = icd_find_desc_template(handle);
        if (!found || found->handle != (uint64_t)handle || found->entry_count != n)
            return (void *)1;
        if (icd_find_desc_template(VK_NULL_HANDLE) != NULL ||
            icd_find_desc_template((VkDescriptorUpdateTemplate)UINT64_C(0xfedcba9876543210)) != NULL)
            return (void *)1;

        icd_vkDestroyDescriptorUpdateTemplate(VK_NULL_HANDLE, handle, NULL);
        if (icd_find_desc_template(handle) != NULL) return (void *)1;
    }
    return NULL;
}

int main(void) {
    pthread_t threads[THREADS];
    for (uintptr_t i = 0; i < THREADS; i++)
        if (pthread_create(&threads[i], NULL, exercise_registry, (void *)i) != 0) return 1;
    for (uint32_t i = 0; i < THREADS; i++) {
        void *result = NULL;
        if (pthread_join(threads[i], &result) != 0 || result != NULL) return 1;
    }

    icd_desc_template one_entry = { .entry_count = 1 };
    icd_apply_desc_template(VK_NULL_HANDLE, VK_NULL_HANDLE, NULL, VK_NULL_HANDLE,
                            VK_NULL_HANDLE, 0, NULL);
    icd_apply_desc_template(VK_NULL_HANDLE, VK_NULL_HANDLE, &one_entry, VK_NULL_HANDLE,
                            VK_NULL_HANDLE, 0, NULL);

    pthread_mutex_lock(&g_mu);
    int empty = g_desc_templates == NULL;
    pthread_mutex_unlock(&g_mu);
    if (!empty) return 1;

    /* Regression: the zink image/sampler template entry must survive the
     * ICD registry and retain its image-info layout for expansion. */
    VkDescriptorUpdateTemplateEntry image_entry = {
        .dstBinding = 3, .dstArrayElement = 0, .descriptorCount = 1,
        .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
        .offset = 0, .stride = sizeof(VkDescriptorImageInfo),
    };
    VkDescriptorUpdateTemplateCreateInfo image_info = {
        .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_UPDATE_TEMPLATE_CREATE_INFO,
        .templateType = VK_DESCRIPTOR_UPDATE_TEMPLATE_TYPE_DESCRIPTOR_SET,
        .descriptorUpdateEntryCount = 1,
        .pDescriptorUpdateEntries = &image_entry,
    };
    VkDescriptorUpdateTemplate image_handle = VK_NULL_HANDLE;
    if (icd_vkCreateDescriptorUpdateTemplate(VK_NULL_HANDLE, &image_info, NULL,
                                             &image_handle) != VK_SUCCESS) return 1;
    icd_desc_template *image_t = icd_find_desc_template(image_handle);
    if (!image_t || image_t->entry_count != 1 ||
        image_t->entries[0].descriptorType != VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER ||
        image_t->entries[0].stride != sizeof(VkDescriptorImageInfo)) return 1;

    /* T150 regression: vkUpdateDescriptorSetWithTemplate is (device, set, template, pData).
     * The ICD once took (template, set) and looked the set handle up as a template. Drive the
     * spec order and require the trace to report a registry hit for the template handle. */
    setenv("VKB_ICD_TRACE", "1", 1);
    char cap_path[] = "/tmp/lodos-desc-template-cap.XXXXXX";
    int cap_fd = mkstemp(cap_path);
    if (cap_fd < 0) return 1;
    fflush(stderr);
    int saved_err = dup(STDERR_FILENO);
    dup2(cap_fd, STDERR_FILENO);
    /* pData NULL: apply_desc_template returns before icd_conn_locked (no vkbc link in this unit test) */
    icd_vkUpdateDescriptorSetWithTemplate(VK_NULL_HANDLE, (VkDescriptorSet)(uintptr_t)0x2a,
                                          image_handle, NULL);
    fflush(stderr);
    dup2(saved_err, STDERR_FILENO);
    close(saved_err);
    char want[128];
    snprintf(want, sizeof want, "find_template handle=%llu hit", (unsigned long long)(uintptr_t)image_handle);
    lseek(cap_fd, 0, SEEK_SET);
    char cap[4096] = {0};
    ssize_t got = read(cap_fd, cap, sizeof cap - 1);
    close(cap_fd);
    unlink(cap_path);
    if (got < 0 || !strstr(cap, want) || !strstr(cap, "set=42")) {
        fprintf(stderr, "update-with-template order regression: trace was:\n%s\n", cap);
        return 1;
    }
    icd_vkDestroyDescriptorUpdateTemplate(VK_NULL_HANDLE, image_handle, NULL);

    printf("desc_template ok threads=%d iters=%d\n", THREADS, ITERS);
    return 0;
}
