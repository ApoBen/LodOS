// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
// Writes every key and every character the window gets to <exe>.log. Build: x86_64-w64-mingw32-gcc -O2 -Wall -mwindows
#include <windows.h>
#include <stdio.h>
static char path[MAX_PATH];
static WCHAR text[256];
static void put(const char *kind, unsigned v) {
    FILE *f = fopen(path, "a");
    if (f) { fprintf(f, "%lu %s %04x\n", (unsigned long)GetTickCount(), kind, v); fclose(f); }
}
static LRESULT CALLBACK proc(HWND w, UINT m, WPARAM a, LPARAM b) {
    switch (m) {
    case WM_KEYDOWN: put("key", (unsigned)a); break;
    case WM_SYSKEYDOWN: put("syskey", (unsigned)a); break;
    case WM_CHAR: {
        put("char", (unsigned)a);
        size_t n = lstrlenW(text);
        if (a >= 32 && n < 200) { text[n] = (WCHAR)a; text[n + 1] = 0; InvalidateRect(w, NULL, TRUE); }
        return 0;
    }
    case WM_LBUTTONDOWN: SetFocus(w); put("click", 0); return 0;
    case WM_SETFOCUS: put("focus", 1); return 0;
    case WM_KILLFOCUS: put("focus", 0); return 0;
    case WM_PAINT: {
        PAINTSTRUCT p; HDC d = BeginPaint(w, &p); RECT r; GetClientRect(w, &r);
        SetTextColor(d, RGB(0, 0, 0));
        HFONT f = CreateFontW(48, 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, 0, 0, L"Tahoma");
        HGDIOBJ o = SelectObject(d, f);
        DrawTextW(d, text[0] ? text : L"LodOS keys", -1, &r, DT_WORDBREAK | DT_LEFT);
        SelectObject(d, o); DeleteObject(f); EndPaint(w, &p); return 0;
    }
    case WM_DESTROY: PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(w, m, a, b);
}
int WINAPI WinMain(HINSTANCE h, HINSTANCE p, LPSTR c, int s) {
    (void)p; (void)c;
    GetModuleFileNameA(NULL, path, MAX_PATH - 5); lstrcatA(path, ".log");
    WNDCLASSW k = {0}; k.lpfnWndProc = proc; k.hInstance = h; k.lpszClassName = L"keys";
    k.hCursor = LoadCursor(NULL, IDC_ARROW); k.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    RegisterClassW(&k);
    HWND w = CreateWindowW(L"keys", L"LodOS keys", WS_OVERLAPPEDWINDOW, 0, 0, 900, 500, NULL, NULL, h, NULL);
    ShowWindow(w, s); SetFocus(w); put("start", 0);
    MSG m; while (GetMessageW(&m, NULL, 0, 0) > 0) { TranslateMessage(&m); DispatchMessageW(&m); }
    return 0;
}
