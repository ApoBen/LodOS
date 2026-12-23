// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
// First DirectX 12 step: device, feature report, and a coloured triangle on a swapchain for a while.
// Writes dx12test.log next to the exe; the last line is RESULT=ok or RESULT=fail.
#include <windows.h>
#include <initguid.h>
#include <d3d12.h>
#include <d3dcompiler.h>
#include <dxgi1_4.h>
#include <math.h>
#include <stdio.h>

static FILE *out;
#define LOG(...) do { fprintf(out, __VA_ARGS__); fputc('\n', out); fflush(out); } while (0)
#define TRY(x) do { HRESULT hr_ = (x); if (FAILED(hr_)) { LOG("FAILED %s hr=0x%08lx", #x, (unsigned long)hr_); LOG("RESULT=fail"); return 1; } } while (0)

static const int W = 1280, H = 720, FRAMES = 3;
static const char *SHADER =
    "cbuffer C : register(b0) { float t; };\n"
    "struct V { float4 p : SV_Position; float3 c : COLOR; };\n"
    "V vs(uint i : SV_VertexID) { float a = t + i * 2.0943951; V o; o.p = float4(sin(a) * 0.45, cos(a) * 0.8, 0, 1);\n"
    "  o.c = float3(i == 0, i == 1, i == 2); return o; }\n"
    "float4 ps(V v) : SV_Target { return float4(v.c, 1); }\n";

static LRESULT CALLBACK proc(HWND w, UINT m, WPARAM a, LPARAM b) {
    if (m == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcA(w, m, a, b);
}

int WINAPI WinMain(HINSTANCE inst, HINSTANCE, LPSTR, int) {
    char path[MAX_PATH]; GetModuleFileNameA(NULL, path, MAX_PATH - 8);
    char *dot = strrchr(path, '.'); strcpy(dot ? dot : path + strlen(path), ".log");
    out = fopen(path, "w"); if (!out) return 2;

    IDXGIFactory4 *factory; TRY(CreateDXGIFactory1(IID_IDXGIFactory4, (void **)&factory));
    IDXGIAdapter1 *adapter; TRY(factory->EnumAdapters1(0, &adapter));
    DXGI_ADAPTER_DESC1 ad; adapter->GetDesc1(&ad);
    LOG("adapter=%ls vendor=%04x device=%04x vram_mb=%u", ad.Description, ad.VendorId, ad.DeviceId, (unsigned)(ad.DedicatedVideoMemory >> 20));
    ID3D12Device *dev; TRY(D3D12CreateDevice(adapter, D3D_FEATURE_LEVEL_11_0, IID_ID3D12Device, (void **)&dev));

    D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_0, D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_12_0, D3D_FEATURE_LEVEL_12_1};
    D3D12_FEATURE_DATA_FEATURE_LEVELS fl = {4, levels, D3D_FEATURE_LEVEL_11_0};
    dev->CheckFeatureSupport(D3D12_FEATURE_FEATURE_LEVELS, &fl, sizeof fl);
    D3D12_FEATURE_DATA_D3D12_OPTIONS o = {}; dev->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS, &o, sizeof o);
    D3D12_FEATURE_DATA_SHADER_MODEL sm = {(D3D_SHADER_MODEL)0x66};
    while (FAILED(dev->CheckFeatureSupport(D3D12_FEATURE_SHADER_MODEL, &sm, sizeof sm)) && sm.HighestShaderModel > 0x51)
        sm.HighestShaderModel = (D3D_SHADER_MODEL)(sm.HighestShaderModel == 0x60 ? 0x51 : sm.HighestShaderModel - 1);
    LOG("feature_level=%x shader_model=%x binding_tier=%d tiled_tier=%d rov=%d conservative=%d", fl.MaxSupportedFeatureLevel,
        sm.HighestShaderModel, o.ResourceBindingTier, o.TiledResourcesTier, o.ROVsSupported, o.ConservativeRasterizationTier);
    D3D12_FEATURE_DATA_FORMAT_SUPPORT bc = {DXGI_FORMAT_BC7_UNORM}; dev->CheckFeatureSupport(D3D12_FEATURE_FORMAT_SUPPORT, &bc, sizeof bc);
    LOG("bc7_sample=%d", !!(bc.Support1 & D3D12_FORMAT_SUPPORT1_SHADER_SAMPLE));

    WNDCLASSA wc = {}; wc.lpfnWndProc = proc; wc.hInstance = inst; wc.lpszClassName = "dx12test"; RegisterClassA(&wc);
    HWND wnd = CreateWindowA("dx12test", "dx12test", WS_POPUP | WS_VISIBLE, 0, 0, W, H, NULL, NULL, inst, NULL);
    D3D12_COMMAND_QUEUE_DESC qd = {}; ID3D12CommandQueue *queue; TRY(dev->CreateCommandQueue(&qd, IID_ID3D12CommandQueue, (void **)&queue));
    DXGI_SWAP_CHAIN_DESC1 sd = {}; sd.Width = W; sd.Height = H; sd.Format = DXGI_FORMAT_R8G8B8A8_UNORM; sd.SampleDesc.Count = 1;
    sd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT; sd.BufferCount = FRAMES; sd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    IDXGISwapChain1 *sc1; TRY(factory->CreateSwapChainForHwnd(queue, wnd, &sd, NULL, NULL, &sc1));
    IDXGISwapChain3 *sc; TRY(sc1->QueryInterface(IID_IDXGISwapChain3, (void **)&sc));

    D3D12_DESCRIPTOR_HEAP_DESC hd = {D3D12_DESCRIPTOR_HEAP_TYPE_RTV, (UINT)FRAMES}; ID3D12DescriptorHeap *heap;
    TRY(dev->CreateDescriptorHeap(&hd, IID_ID3D12DescriptorHeap, (void **)&heap));
    D3D12_CPU_DESCRIPTOR_HANDLE base;
    base = heap->GetCPUDescriptorHandleForHeapStart();
    UINT step = dev->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);
    ID3D12Resource *rt[FRAMES]; ID3D12CommandAllocator *alloc[FRAMES];
    for (int i = 0; i < FRAMES; i++) {
        TRY(sc->GetBuffer(i, IID_ID3D12Resource, (void **)&rt[i]));
        D3D12_CPU_DESCRIPTOR_HANDLE h = {base.ptr + i * step}; dev->CreateRenderTargetView(rt[i], NULL, h);
        TRY(dev->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_ID3D12CommandAllocator, (void **)&alloc[i]));
    }

    ID3DBlob *vs, *ps, *rs, *err = NULL;
    TRY(D3DCompile(SHADER, strlen(SHADER), NULL, NULL, NULL, "vs", "vs_5_0", 0, 0, &vs, &err));
    TRY(D3DCompile(SHADER, strlen(SHADER), NULL, NULL, NULL, "ps", "ps_5_0", 0, 0, &ps, &err));
    D3D12_ROOT_PARAMETER rp = {}; rp.ParameterType = D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS; rp.Constants.Num32BitValues = 1;
    D3D12_ROOT_SIGNATURE_DESC rd = {}; rd.NumParameters = 1; rd.pParameters = &rp;
    TRY(D3D12SerializeRootSignature(&rd, D3D_ROOT_SIGNATURE_VERSION_1, &rs, &err));
    ID3D12RootSignature *root; TRY(dev->CreateRootSignature(0, rs->GetBufferPointer(), rs->GetBufferSize(), IID_ID3D12RootSignature, (void **)&root));
    D3D12_GRAPHICS_PIPELINE_STATE_DESC pd = {}; pd.pRootSignature = root;
    pd.VS.pShaderBytecode = vs->GetBufferPointer(); pd.VS.BytecodeLength = vs->GetBufferSize();
    pd.PS.pShaderBytecode = ps->GetBufferPointer(); pd.PS.BytecodeLength = ps->GetBufferSize();
    pd.BlendState.RenderTarget[0].RenderTargetWriteMask = 15; pd.SampleMask = ~0u; pd.RasterizerState.FillMode = D3D12_FILL_MODE_SOLID;
    pd.RasterizerState.CullMode = D3D12_CULL_MODE_NONE; pd.PrimitiveTopologyType = D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE;
    pd.NumRenderTargets = 1; pd.RTVFormats[0] = sd.Format; pd.SampleDesc.Count = 1;
    ID3D12PipelineState *pso; TRY(dev->CreateGraphicsPipelineState(&pd, IID_ID3D12PipelineState, (void **)&pso));
    ID3D12GraphicsCommandList *cl; TRY(dev->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc[0], pso, IID_ID3D12GraphicsCommandList, (void **)&cl));
    cl->Close();
    ID3D12Fence *fence; TRY(dev->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_ID3D12Fence, (void **)&fence));
    HANDLE ev = CreateEventA(NULL, FALSE, FALSE, NULL); UINT64 val = 0, done[FRAMES] = {};
    LOG("setup=ok");

    DWORD start = GetTickCount(), last = start; int n = 0, total = 0;
    while (GetTickCount() - start < 25000) {
        MSG m; while (PeekMessageA(&m, NULL, 0, 0, PM_REMOVE)) { TranslateMessage(&m); DispatchMessageA(&m); }
        UINT i = sc->GetCurrentBackBufferIndex();
        if (fence->GetCompletedValue() < done[i]) {
            fence->SetEventOnCompletion(done[i], ev);
            if (WaitForSingleObject(ev, 5000)) { LOG("GPU wait timed out at frame %d", total); LOG("RESULT=fail"); return 1; }
        }
        TRY(alloc[i]->Reset()); TRY(cl->Reset(alloc[i], pso));
        D3D12_RESOURCE_BARRIER b = {}; b.Transition.pResource = rt[i]; b.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
        b.Transition.StateBefore = D3D12_RESOURCE_STATE_PRESENT; b.Transition.StateAfter = D3D12_RESOURCE_STATE_RENDER_TARGET;
        cl->ResourceBarrier(1, &b);
        D3D12_CPU_DESCRIPTOR_HANDLE h = {base.ptr + i * step}; float bg[4] = {0.05f, 0.1f, 0.3f, 1}, t = (GetTickCount() - start) / 1000.0f;
        cl->OMSetRenderTargets(1, &h, FALSE, NULL); cl->ClearRenderTargetView(h, bg, 0, NULL);
        D3D12_VIEWPORT vp = {0, 0, (float)W, (float)H, 0, 1}; D3D12_RECT sr = {0, 0, W, H}; cl->RSSetViewports(1, &vp); cl->RSSetScissorRects(1, &sr);
        cl->SetGraphicsRootSignature(root); cl->SetGraphicsRoot32BitConstants(0, 1, &t, 0);
        cl->IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST); cl->DrawInstanced(3, 1, 0, 0);
        b.Transition.StateBefore = D3D12_RESOURCE_STATE_RENDER_TARGET; b.Transition.StateAfter = D3D12_RESOURCE_STATE_PRESENT; cl->ResourceBarrier(1, &b);
        TRY(cl->Close()); ID3D12CommandList *l = cl; queue->ExecuteCommandLists(1, &l);
        TRY(sc->Present(1, 0)); TRY(queue->Signal(fence, ++val)); done[i] = val; n++; total++;
        if (GetTickCount() - last >= 5000) { LOG("fps=%.1f", n * 1000.0 / (GetTickCount() - last)); last = GetTickCount(); n = 0; }
    }
    LOG("frames=%d device_removed=0x%08lx", total, (unsigned long)dev->GetDeviceRemovedReason()); LOG("RESULT=ok");
    return 0;
}
