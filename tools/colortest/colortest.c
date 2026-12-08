// SPDX-License-Identifier: GPL-3.0-or-later
// Known-colour DX11 test: clears pure red in R8G8B8A8, then ResizeBuffers to B8G8R8A8 + new size, red again.
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <d3d11.h>
#include <dxgi.h>
#include <stdio.h>
#include <wchar.h>

typedef HRESULT (WINAPI *PFN_CDSC)(IDXGIAdapter *, D3D_DRIVER_TYPE, HMODULE, UINT, const D3D_FEATURE_LEVEL *, UINT, UINT, const DXGI_SWAP_CHAIN_DESC *, IDXGISwapChain **, ID3D11Device **, D3D_FEATURE_LEVEL *, ID3D11DeviceContext **);

// Phase markers are files in the cwd (guest stdout is not captured); phase1 also records the DXGI adapter name.
static void mark(const char *n) {
  FILE *f = fopen(n, "w"); if (f) fclose(f);
}

static const char *HLSL =
  "float4 vs(uint i:SV_VertexID):SV_Position{float2 p=float2((i<<1)&2,i&2);return float4(p*2-1,0,1);}\n"
  "float4 ps():SV_Target{return float4(1,0,0,1);}";
typedef HRESULT (WINAPI *PFN_COMPILE)(const void *, SIZE_T, const char *, const void *, void *, const char *, const char *, UINT, UINT, ID3DBlob **, ID3DBlob **);
static ID3D11VertexShader *g_vs; static ID3D11PixelShader *g_ps;

static void mkshaders(ID3D11Device *dev) {
  PFN_COMPILE comp = (PFN_COMPILE)GetProcAddress(LoadLibraryA("d3dcompiler_47.dll"), "D3DCompile");
  ID3DBlob *b;
  comp(HLSL, strlen(HLSL), 0, 0, 0, "vs", "vs_4_0", 0, 0, &b, 0);
  ID3D11Device_CreateVertexShader(dev, ID3D10Blob_GetBufferPointer(b), ID3D10Blob_GetBufferSize(b), 0, &g_vs);
  comp(HLSL, strlen(HLSL), 0, 0, 0, "ps", "ps_4_0", 0, 0, &b, 0);
  ID3D11Device_CreatePixelShader(dev, ID3D10Blob_GetBufferPointer(b), ID3D10Blob_GetBufferSize(b), 0, &g_ps);
}

// Left half: attachment clear to red. Right half: pixel-shader draw of red (games draw, not clear).
static void hold(IDXGISwapChain *sc, ID3D11DeviceContext *ctx, ID3D11RenderTargetView *rtv, int w, int h, int ms) {
  const float red[4] = {1, 0, 0, 1};
  D3D11_VIEWPORT vp = {(float)w / 2, 0, (float)w / 2, (float)h, 0, 1};
  for (DWORD t0 = GetTickCount(); GetTickCount() - t0 < (DWORD)ms;) {
    MSG m; while (PeekMessage(&m, 0, 0, 0, PM_REMOVE)) DispatchMessage(&m);
    ID3D11DeviceContext_OMSetRenderTargets(ctx, 1, &rtv, 0);
    ID3D11DeviceContext_ClearRenderTargetView(ctx, rtv, red);
    ID3D11DeviceContext_RSSetViewports(ctx, 1, &vp);
    ID3D11DeviceContext_IASetPrimitiveTopology(ctx, D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    ID3D11DeviceContext_VSSetShader(ctx, g_vs, 0, 0); ID3D11DeviceContext_PSSetShader(ctx, g_ps, 0, 0);
    ID3D11DeviceContext_Draw(ctx, 3, 0);
    IDXGISwapChain_Present(sc, 1, 0);
  }
}

int main(void) {
  // Ask Wine for the native (DXVK) d3d11/dxgi like games get from their prefix, then load d3d11 only now (not at link time).
  {
    HKEY k; if (!RegCreateKeyExA(HKEY_CURRENT_USER, "Software\\Wine\\DllOverrides", 0, 0, 0, KEY_SET_VALUE, 0, &k, 0)) {
      RegSetValueExA(k, "d3d11", 0, REG_SZ, (const BYTE *)"native", 7); RegSetValueExA(k, "dxgi", 0, REG_SZ, (const BYTE *)"native", 7); RegCloseKey(k); }
  }
  WNDCLASS wc = {0}; wc.lpfnWndProc = DefWindowProc; wc.lpszClassName = "ct"; wc.hInstance = GetModuleHandle(0);
  RegisterClass(&wc);
  HWND w = CreateWindow("ct", "colortest", WS_POPUP | WS_VISIBLE, 0, 0, 1280, 720, 0, 0, wc.hInstance, 0);
  DXGI_SWAP_CHAIN_DESC d = {0};
  d.BufferDesc.Width = 1280; d.BufferDesc.Height = 720; d.BufferDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
  d.SampleDesc.Count = 1; d.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT; d.BufferCount = 2;
  d.OutputWindow = w; d.Windowed = TRUE; d.SwapEffect = DXGI_SWAP_EFFECT_DISCARD;
  PFN_CDSC pCreate = (PFN_CDSC)GetProcAddress(LoadLibraryA("d3d11.dll"), "D3D11CreateDeviceAndSwapChain");
  IDXGISwapChain *sc; ID3D11Device *dev; ID3D11DeviceContext *ctx; ID3D11Texture2D *bb; ID3D11RenderTargetView *rtv;
  if (FAILED(pCreate(0, D3D_DRIVER_TYPE_HARDWARE, 0, 0, 0, 0, D3D11_SDK_VERSION, &d, &sc, &dev, 0, &ctx))) { return 1; }
  IDXGISwapChain_GetBuffer(sc, 0, &IID_ID3D11Texture2D, (void **)&bb);
  ID3D11Device_CreateRenderTargetView(dev, (ID3D11Resource *)bb, 0, &rtv);
  mkshaders(dev);
  {
    IDXGIDevice *dd; IDXGIAdapter *ad; DXGI_ADAPTER_DESC desc; char nm[160] = "";
    ID3D11Device_QueryInterface(dev, &IID_IDXGIDevice, (void **)&dd);
    IDXGIDevice_GetAdapter(dd, &ad); IDXGIAdapter_GetDesc(ad, &desc);
    wcstombs(nm, desc.Description, sizeof nm - 1);
    FILE *f = fopen("adapter", "w"); if (f) { fputs(nm, f); fclose(f); }
  }
  mark("phase1");
  hold(sc, ctx, rtv, 1280, 720, 9000);

  ID3D11DeviceContext_OMSetRenderTargets(ctx, 0, 0, 0);
  ID3D11RenderTargetView_Release(rtv); ID3D11Texture2D_Release(bb);
  SetWindowPos(w, 0, 128, 72, 1024, 576, SWP_NOZORDER);
  if (FAILED(IDXGISwapChain_ResizeBuffers(sc, 0, 1024, 576, DXGI_FORMAT_B8G8R8A8_UNORM, 0))) { mark("err_resize"); return 1; }
  IDXGISwapChain_GetBuffer(sc, 0, &IID_ID3D11Texture2D, (void **)&bb);
  ID3D11Device_CreateRenderTargetView(dev, (ID3D11Resource *)bb, 0, &rtv);
  mark("phase2");
  hold(sc, ctx, rtv, 1024, 576, 9000);
  mark("done");
  return 0;
}
