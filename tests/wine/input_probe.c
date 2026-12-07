// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
// Minimal Win32 probe: reports XInput gamepad connection/button presses and X11 pointer/key events.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <xinput.h>
#include <stdio.h>
#include <stdarg.h>
#include <string.h>

typedef DWORD (WINAPI *PFN_XInputGetState)(DWORD, XINPUT_STATE *);

static int g_seen_gamepad = 0;
static int g_seen_click = 0;
static int g_seen_key = 0;
static char g_log_path[MAX_PATH];

static void log_line(const char *fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof(buf) - 1, fmt, ap);
    va_end(ap);
    if (n <= 0) return;
    buf[n] = '\0';
    fputs(buf, stderr);
    fflush(stderr);
    if (g_log_path[0]) {
        HANDLE h = CreateFileA(
            g_log_path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE,
            NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
        if (h != INVALID_HANDLE_VALUE) {
            DWORD written = 0;
            WriteFile(h, buf, (DWORD)strlen(buf), &written, NULL);
            FlushFileBuffers(h);
            CloseHandle(h);
        }
    }
}

static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
        case WM_LBUTTONDOWN:
            if (!g_seen_click) {
                g_seen_click = 1;
                log_line("PROBE_POINTER_CLICK=1 x=%d y=%d\n", (int)(short)LOWORD(lp), (int)(short)HIWORD(lp));
                InvalidateRect(hwnd, NULL, TRUE);
            }
            return 0;
        case WM_KEYDOWN:
            if (!g_seen_key) {
                g_seen_key = 1;
                log_line("PROBE_KEY_DOWN=1 vk=0x%lx\n", (unsigned long)wp);
                InvalidateRect(hwnd, NULL, TRUE);
            }
            return 0;
        case WM_PAINT: {
            PAINTSTRUCT ps;
            HDC hdc = BeginPaint(hwnd, &ps);
            char status[128];
            snprintf(status, sizeof(status), "LodOS Input Probe | gamepad=%d click=%d key=%d",
                     g_seen_gamepad, g_seen_click, g_seen_key);
            TextOutA(hdc, 40, 40, status, (int)strlen(status));
            EndPaint(hwnd, &ps);
            return 0;
        }
        case WM_DESTROY:
            PostQuitMessage(0);
            return 0;
    }
    return DefWindowProcA(hwnd, msg, wp, lp);
}

int WINAPI WinMain(HINSTANCE hInst, HINSTANCE hPrev, LPSTR lpCmd, int nShow) {
    (void)hPrev;
    (void)lpCmd;

    DWORD len = GetModuleFileNameA(NULL, g_log_path, MAX_PATH);
    if (len > 4 && len < MAX_PATH) {
        char *dot = strrchr(g_log_path, '.');
        if (dot) strcpy(dot, ".log");
        DeleteFileA(g_log_path);
    } else {
        g_log_path[0] = '\0';
    }

    HMODULE xinput = LoadLibraryA("xinput1_4.dll");
    if (!xinput) xinput = LoadLibraryA("xinput1_3.dll");
    PFN_XInputGetState pXInputGetState = xinput
        ? (PFN_XInputGetState)(void *)GetProcAddress(xinput, "XInputGetState")
        : NULL;

    WNDCLASSA wc = {0};
    wc.lpfnWndProc = WndProc;
    wc.hInstance = hInst;
    wc.hbrBackground = (HBRUSH)GetStockObject(DKGRAY_BRUSH);
    wc.lpszClassName = "LodOSInputProbe";
    RegisterClassA(&wc);

    HWND hwnd = CreateWindowExA(
        0, wc.lpszClassName, "LodOS Input Probe",
        WS_OVERLAPPEDWINDOW | WS_VISIBLE,
        0, 0, 1280, 720, NULL, NULL, hInst, NULL);
    ShowWindow(hwnd, nShow ? nShow : SW_SHOW);
    UpdateWindow(hwnd);
    log_line("PROBE_READY=1 xinput=%d\n", pXInputGetState ? 1 : 0);

    DWORD start = GetTickCount();
    MSG msg;
    while (GetTickCount() - start < 90000) {
        while (PeekMessageA(&msg, NULL, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT) return 0;
            TranslateMessage(&msg);
            DispatchMessageA(&msg);
        }
        if (pXInputGetState && !g_seen_gamepad) {
            for (DWORD i = 0; i < 4; i++) {
                XINPUT_STATE st;
                ZeroMemory(&st, sizeof(st));
                if (pXInputGetState(i, &st) == ERROR_SUCCESS && st.Gamepad.wButtons != 0) {
                    g_seen_gamepad = 1;
                    log_line("PROBE_GAMEPAD_SEEN=1 user=%lu buttons=0x%04x\n",
                             (unsigned long)i, (unsigned int)st.Gamepad.wButtons);
                    InvalidateRect(hwnd, NULL, TRUE);
                    break;
                }
            }
        }
        if (g_seen_gamepad && g_seen_click) {
            Sleep(500);
            break;
        }
        Sleep(20);
    }
    return 0;
}
