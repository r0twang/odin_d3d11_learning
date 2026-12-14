package main

import "core:image"
import png "core:image/png"
import "core:math/linalg"
import "core:slice"
import "core:time"
import "vendor:directx/dxgi"
import "vendor:directx/d3d11"
import "vendor:directx/d3d_compiler"
import "core:fmt"
import win "core:sys/windows"

WINDOW_NAME :: "04. Using a Constant Buffer"


did_resize: bool

Input :: struct {
	up, down, left, right: bool,
	cam_up, cam_down, cam_left, cam_right: bool,
	zoom_in, zoom_out: bool,
}

Camera :: struct {
	position:    [2]f32, // Camera center in world units
	view_height: f32,    // How many world units fit vertically on screen
}

// Builds an orthographic projection matrix for Direct3D 11.
// Maps x in [left, right] -> [-1, 1], y in [bottom, top] -> [-1, 1], z in [near, far] -> [0, 1].
make_ortho_projection :: proc(left, right, bottom, top, near, far: f32) -> (m: linalg.Matrix4f32) {
	m[0, 0] = 2.0 / (right - left)
	m[1, 1] = 2.0 / (top - bottom)
	m[2, 2] = 1.0 / (far - near)
	m[0, 3] = -(right + left) / (right - left)
	m[1, 3] = -(top + bottom) / (top - bottom)
	m[2, 3] = -near / (far - near)
	m[3, 3] = 1.0
	return
}

input: Input

wnd_proc :: proc "stdcall" (hWnd: win.HWND, uMsg: win.UINT, wParam: win.WPARAM, lParam: win.LPARAM) -> (result: win.LRESULT) {
        result = 0

        switch uMsg {
        case win.WM_KEYDOWN, win.WM_SYSKEYDOWN:
        	switch wParam {
        	case win.VK_ESCAPE: win.DestroyWindow(hWnd)
        	case win.VK_W:      input.up = true
        	case win.VK_S:      input.down = true
        	case win.VK_A:      input.left = true
        	case win.VK_D:      input.right = true
        	case win.VK_UP:     input.cam_up = true
        	case win.VK_DOWN:   input.cam_down = true
        	case win.VK_LEFT:   input.cam_left = true
        	case win.VK_RIGHT:  input.cam_right = true
        	case win.VK_Q:      input.zoom_out = true
        	case win.VK_E:      input.zoom_in = true
        	}

        case win.WM_KEYUP, win.WM_SYSKEYUP:
        	switch wParam {
        	case win.VK_W:      input.up = false
        	case win.VK_S:      input.down = false
        	case win.VK_A:      input.left = false
        	case win.VK_D:      input.right = false
        	case win.VK_UP:     input.cam_up = false
        	case win.VK_DOWN:   input.cam_down = false
        	case win.VK_LEFT:   input.cam_left = false
        	case win.VK_RIGHT:  input.cam_right = false
        	case win.VK_Q:      input.zoom_out = false
        	case win.VK_E:      input.zoom_in = false
        	}

        case win.WM_KILLFOCUS:
        	input = {}

        case win.WM_DESTROY:
                win.PostQuitMessage(0)

        case win.WM_SIZE:
        	if wParam != win.SIZE_MINIMIZED {
        		did_resize = true
        	}

        case:
                result = win.DefWindowProcW(hWnd, uMsg, wParam, lParam)
        }

        return
}

main :: proc() {

	hinstance := win.HINSTANCE(win.GetModuleHandleW(nil))

	hWnd: win.HWND
	{
    		window_class := win.WNDCLASSEXW {
                        cbSize        = size_of(win.WNDCLASSEXW),
                        style         = win.CS_HREDRAW | win.CS_VREDRAW,
                        lpfnWndProc   = wnd_proc,
                        hInstance     = hinstance,
                        hIcon         = win.LoadIconW(nil, transmute(win.wstring)(win.IDI_APPLICATION)),
                        hCursor       = win.LoadCursorW(nil, transmute(win.wstring)(win.IDC_ARROW)),
                        lpszClassName = win.L(WINDOW_NAME),
                        hIconSm       = win.LoadIconW(nil, transmute(win.wstring)(win.IDI_APPLICATION)),
                }

                class_atom := win.RegisterClassExW(&window_class)
                assert_messagebox(class_atom != 0, "RegisterClassExW failed")

                hWnd = win.CreateWindowExW(
                        dwExStyle    = win.WS_EX_OVERLAPPEDWINDOW,
                        lpClassName  = window_class.lpszClassName,
                        lpWindowName = win.L(WINDOW_NAME),
                        dwStyle      = win.WS_OVERLAPPEDWINDOW | win.WS_VISIBLE,
                        X            = win.CW_USEDEFAULT, // i32 min value
                        Y            = win.CW_USEDEFAULT,
                        nWidth       = win.CW_USEDEFAULT,
                        nHeight      = win.CW_USEDEFAULT,
                        hWndParent   = nil,
                        hMenu        = nil,
                        hInstance    = hinstance,
                        lpParam      = nil
                )
                assert_messagebox(hWnd != nil, "CreateWindow failed")
    }

    // create d3d11 device and context
    device: 		^d3d11.IDevice
    device_context:	^d3d11.IDeviceContext
    {
    	feature_levels := []d3d11.FEATURE_LEVEL { d3d11.FEATURE_LEVEL._11_0 }
     	creation_flags 	:= d3d11.CREATE_DEVICE_FLAGS { .BGRA_SUPPORT }
      	when ODIN_DEBUG {
       		creation_flags += {.DEBUG}
       }

       res := d3d11.CreateDevice(
       		pAdapter           = nil,
            DriverType         = .HARDWARE,
            Software           = nil,
            Flags              = creation_flags,
            pFeatureLevels     = raw_data(feature_levels),
            FeatureLevels      = u32(len(feature_levels)),
            SDKVersion         = d3d11.SDK_VERSION,
            ppDevice           = &device,
            pFeatureLevel      = nil,
            ppImmediateContext = &device_context,
       )

       assert_messagebox(res, "CreateDevice failed")

    }
    defer device->Release()
    defer device_context->Release()

    // debug layer
    when ODIN_DEBUG {
        device_debug: ^d3d11.IDebug
        device->QueryInterface(d3d11.IDebug_UUID, (^rawptr)(&device_debug))
        if device_debug != nil {
            info_queue: ^d3d11.IInfoQueue
            res := device_debug->QueryInterface(d3d11.IInfoQueue_UUID, (^rawptr)(&info_queue))
            if win.SUCCEEDED(res) {
            	info_queue->SetBreakOnSeverity(.CORRUPTION, true)
            	info_queue->SetBreakOnSeverity(.ERROR, true)

            	allow_severities := []d3d11.MESSAGE_SEVERITY {.CORRUPTION, .ERROR, .INFO}

            	filter := d3d11.INFO_QUEUE_FILTER {
                    	AllowList = {
                            NumSeverities = u32(len(allow_severities)),
                            pSeverityList = raw_data(allow_severities),
                    	},
            	}
            	info_queue->AddStorageFilterEntries(&filter)
            	info_queue->Release()
            }
            device_debug->Release()
        }
    }

    // Create swapchain
    swapchain: ^dxgi.ISwapChain1
    {
    	factory: ^dxgi.IFactory2
     	{
      			dxgi_device: ^dxgi.IDevice1
                res := device->QueryInterface(dxgi.IDevice1_UUID, (^rawptr)(&dxgi_device))
                assert_messagebox(res, "DXGI device interface query failed")
                defer dxgi_device->Release()

                dxgi_adapter: ^dxgi.IAdapter
                res  = dxgi_device->GetAdapter(&dxgi_adapter)
                assert_messagebox(res, "DXGI adapter interface query failed")
                defer dxgi_adapter->Release()

                adapter_desc: dxgi.ADAPTER_DESC
                dxgi_adapter->GetDesc(&adapter_desc)
                gpu_name, _ := win.utf16_to_utf8(adapter_desc.Description[:], context.temp_allocator)
                fmt.printfln("Graphics device: %s", gpu_name)

                res = dxgi_adapter->GetParent(dxgi.IFactory2_UUID, (^rawptr)(&factory))
                assert_messagebox(res, "Get DXGI Factory failed")
      	}

       defer factory->Release()

       swapchain_desc := dxgi.SWAP_CHAIN_DESC1 {
       		Width = 0, // use window width/height
         	Height = 0,
          	Format = .B8G8R8A8_UNORM,
            SampleDesc = {
            	Count = 1,
             	Quality = 0,
            },
            BufferUsage = {.RENDER_TARGET_OUTPUT},
            BufferCount = 2,
            Scaling = .STRETCH,
            SwapEffect = .FLIP_DISCARD,
            AlphaMode = .UNSPECIFIED,
            Flags = {},
       }

       res := factory->CreateSwapChainForHwnd(
       		pDevice           = device,
            hWnd              = hWnd,
            pDesc             = &swapchain_desc,
            pFullscreenDesc   = nil,
            pRestrictToOutput = nil,
            ppSwapChain       = &swapchain
       )

       assert_messagebox(res, "CreateSwapchain failed")

    }
    defer swapchain->Release()

    // Create Framebuffer Render Target
    rtv_desc := d3d11.RENDER_TARGET_VIEW_DESC {
        Format        = .B8G8R8A8_UNORM_SRGB,
        ViewDimension = .TEXTURE2D,
    }
    framebuffer_view: ^d3d11.IRenderTargetView
    {
    	framebuffer: ^d3d11.ITexture2D
     	res := swapchain->GetBuffer(0, d3d11.ITexture2D_UUID, (^rawptr)(&framebuffer))
      	assert_messagebox(res, "Get Framebuffer failed")
       	defer framebuffer->Release()

        res = device->CreateRenderTargetView(framebuffer, &rtv_desc, &framebuffer_view)
        assert_messagebox(res, "CreateRenderTargetView failed")
    }
    defer framebuffer_view->Release()

    shader_src := #load("shaders.hlsl")

    // create vertex shader
    vertex_shader_blob: ^d3d11.IBlob // used for InputLayout creation
    vertex_shader: ^d3d11.IVertexShader
    {
    	// this step can be performed offline. Save the blob buffer to a file using GebufferPointer().
     	compile_errors: ^d3d11.IBlob

    	 res := d3d_compiler.Compile(
                             pSrcData    = raw_data(shader_src),
                             SrcDataSize = uint(len(shader_src)),
                             pSourceName = "shaders.hlsl", // Not required, used for debug messages
                             pDefines    = nil,
                             pInclude    = nil,
                             pEntrypoint = "vertex_main",
                             pTarget     = "vs_5_0",
                             Flags1      = 0,
                             Flags2      = 0,
                             ppCode      = &vertex_shader_blob,
                             ppErrorMsgs = &compile_errors,
                     )

        if compile_errors != nil {
            error_str := compile_errors->GetBufferPointer()
            fmt.eprintln(cstring(error_str))
            compile_errors->Release()
        }
        assert_messagebox(res, "Vertex shader compilation failed")

        res = device->CreateVertexShader(
        	vertex_shader_blob->GetBufferPointer(),
          	vertex_shader_blob->GetBufferSize(),
           	nil,
            &vertex_shader
        )
        assert_messagebox(res, "Vertex shader creation failed")
    }

    defer vertex_shader_blob->Release()
    defer vertex_shader->Release()


    // Create Pixel shader
    pixel_shader: ^d3d11.IPixelShader
    {
                    pixel_shader_blob: ^d3d11.IBlob
                    compile_errors: ^d3d11.IBlob

                    res := d3d_compiler.Compile(
                            pSrcData    = raw_data(shader_src),
                            SrcDataSize = uint(len(shader_src)),
                            pSourceName = "shaders.hlsl", // Not required, used for debug messages
                            pDefines    = nil,
                            pInclude    = nil,
                            pEntrypoint = "pixel_main",
                            pTarget     = "ps_5_0",
                            Flags1      = 0,
                            Flags2      = 0,
                            ppCode      = &pixel_shader_blob,
                            ppErrorMsgs = &compile_errors,
                    )
                    if compile_errors != nil {
                            error_str := compile_errors->GetBufferPointer()
                            fmt.eprintln(cstring(error_str))
                            compile_errors->Release()
                    }
                    assert_messagebox(res, "Pixel shader compilation failed")
                    defer pixel_shader_blob->Release()

       res = device->CreatePixelShader(
       	pixel_shader_blob->GetBufferPointer(),
         	pixel_shader_blob->GetBufferSize(),
          	nil,
           &pixel_shader
       )
       assert_messagebox(res, "Pixel shader creation failed")
    }
    defer pixel_shader->Release()

    input_layout: ^d3d11.IInputLayout
    {
    	input_element_descs := []d3d11.INPUT_ELEMENT_DESC {
     		{
       			SemanticName = "position",
          		SemanticIndex = 0,
            	Format = .R32G32_FLOAT,
             	InputSlot  = 0,
              	AlignedByteOffset = 0,
               	InputSlotClass = .VERTEX_DATA,
                InstanceDataStepRate = 0,
       		},
       		{
         			SemanticName = "tex_coord",
            		SemanticIndex = 0,
              		Format = .R32G32_FLOAT,
               		InputSlot  = 0,
                	AlignedByteOffset = 8,
                 	InputSlotClass = .VERTEX_DATA,
                  InstanceDataStepRate = 0,
         		},

     	}

      	res := device->CreateInputLayout(
       			raw_data(input_element_descs),
          		u32(len(input_element_descs)),
            	vertex_shader_blob->GetBufferPointer(),
             	vertex_shader_blob->GetBufferSize(),
              	&input_layout
       	)
        assert_messagebox(res, "Input layout creation failed")
    }
    defer input_layout->Release()

    // Create vertex Buffer
    vertex_buffer: ^d3d11.IBuffer
    vertex_count: u32
    vertex_stride: u32
    vertex_offset: u32
    {
    	vertex_data := []f32 { 		// clockwise winding
    //			 x,      y,     u, v,
         		-0.5,  0.5,     0, 0,   // top left
              	 0.5, -0.5,     1, 1,   // bottom right
                -0.5, -0.5,     0, 1,   // bottom left
                -0.5,  0.5,     0, 0,   // top left
              	 0.5,  0.5,     1, 0,   // top right
              	 0.5, -0.5,     1, 1,   // bottom right
     	}

      	vertex_stride = size_of(f32) * 4
       	vertex_count = u32(len(vertex_data) / 4)
        vertex_offset = 0

        vertex_buffer_desc := d3d11.BUFFER_DESC {
        	ByteWidth = u32(slice.size(vertex_data)),
         	Usage = .IMMUTABLE,
          	BindFlags = {.VERTEX_BUFFER},
        }

        vertex_subresource_data := d3d11.SUBRESOURCE_DATA {
        	pSysMem = raw_data(vertex_data)
        }

        res := device->CreateBuffer(
        	&vertex_buffer_desc,
         	&vertex_subresource_data,
          	&vertex_buffer
        )
        assert_messagebox(res, "Create VertexBuffer failed")
    }
    defer vertex_buffer->Release()

    sampler: ^d3d11.ISamplerState
    {
    	sampler_desc := d3d11.SAMPLER_DESC {
     			Filter = .MIN_MAG_MIP_POINT,
        		AddressU = .BORDER,
          		AddressV = .BORDER,
            	AddressW = .BORDER,
             	ComparisonFunc = .NEVER,
              	BorderColor = {1,1,1,0},
     	}

      res := device->CreateSamplerState(&sampler_desc, &sampler)
      assert_messagebox(res, "Create SamplerState failed")

    }
    defer sampler->Release()

    // Create Blend State for alpha transparency
    blend_state: ^d3d11.IBlendState
    {
        blend_desc := d3d11.BLEND_DESC {
            RenderTarget = {
                0 = {
                    BlendEnable           = true,
                    SrcBlend              = .SRC_ALPHA,
                    DestBlend             = .INV_SRC_ALPHA,
                    BlendOp               = .ADD,
                    SrcBlendAlpha         = .ONE,
                    DestBlendAlpha        = .INV_SRC_ALPHA,
                    BlendOpAlpha          = .ADD,
                    RenderTargetWriteMask = u8(transmute(u32)d3d11.COLOR_WRITE_ENABLE_ALL),
                },
            },
        }

        res := device->CreateBlendState(&blend_desc, &blend_state)
        assert_messagebox(res, "CreateBlendState failed")
    }
    defer blend_state->Release()

    // load texture
       texture: ^d3d11.ITexture2D
       texture_view: ^d3d11.IShaderResourceView
       {
       	img, err := png.load_from_bytes(#load("lime.png"))
        	assert_messagebox(err == nil, "failed to load image")
         	defer png.destroy(img)

           image.alpha_add_if_missing(img) // dx11 does not support 24 byte (rgb8) images
           assert_messagebox(img.depth == 8 && img.channels == 4, "Image is not rgba8")
           img_data := img.pixels[:]

           texture_desc := d3d11.TEXTURE2D_DESC {
           	Width = u32(img.width),
            	Height = u32(img.height),
             	MipLevels = 1,
              	ArraySize = 1,
               Format = .R8G8B8A8_UNORM_SRGB,
               Usage = .IMMUTABLE,
               BindFlags = {.SHADER_RESOURCE},
               SampleDesc = { Count = 1 },
           }

           img_bytes_per_row := u32(img.width) * 4

           subresource_data := d3d11.SUBRESOURCE_DATA {
           	pSysMem = raw_data(img_data),
            	SysMemPitch = img_bytes_per_row,
           }

           res := device->CreateTexture2D(&texture_desc, &subresource_data, &texture)
           assert_messagebox(res, "CreateTexture2D failed")

           res = device->CreateShaderResourceView(texture, nil, &texture_view)
           assert_messagebox(res, "Create texture view failed")
       }
       defer texture->Release()
       defer texture_view->Release()

    Constants :: struct #align(16) {
    	mvp: linalg.Matrix4f32, // 64 bytes (4x4 f32 matrix)
    }

    constant_buffer: ^d3d11.IBuffer
    {
    	#assert(size_of(Constants) % 16 == 0, "Constant buffer size must be a multiple of 16")

     	buffer_desc := d3d11.BUFFER_DESC {
      		ByteWidth = size_of(Constants),
        	Usage = .DYNAMIC,
         	BindFlags = {.CONSTANT_BUFFER},
          	CPUAccessFlags = {.WRITE},
      }

      	res := device->CreateBuffer(
       			&buffer_desc,
          		nil,
            	&constant_buffer
       )

       assert_messagebox(res, "Create Constant Buffer failed")
    }
    defer constant_buffer->Release()

    did_resize = false // ignore initial WM_SIZE fired during CreateWindowExW

    is_running := true
    quad_pos: [2]f32
    camera := Camera {
    	position    = {0, 0},
    	view_height = 4.0, // 4 world units visible from bottom to top of the window
    }
    last_frame_time := time.tick_now()
    fps_timer := time.tick_now()
    frame_count := 0
    for is_running {
    	now := time.tick_now()
    	dt := f32(time.duration_seconds(time.tick_diff(last_frame_time, now)))
    	last_frame_time = now

    	msg: win.MSG
     	for win.PeekMessageW(&msg, nil, 0, 0, win.PM_REMOVE) {
      		if msg.message == win.WM_QUIT {
        		is_running = false
        	}
        	win.TranslateMessage(&msg)
        	win.DispatchMessageW(&msg)
      	}

      	window_rect: win.RECT
      	win.GetClientRect(hWnd, &window_rect)
      	viewport_width := f32(window_rect.right - window_rect.left)
      	viewport_height := f32(window_rect.bottom - window_rect.top)
      	if viewport_width <= 0 || viewport_height <= 0 {
      		free_all(context.temp_allocator)
      		continue
      	}

       	if did_resize {
        	device_context->OMSetRenderTargets(0, nil, nil)
         	framebuffer_view->Release()

          	res := swapchain->ResizeBuffers(0, 0, 0, .UNKNOWN, {})
           	assert_messagebox(res, "Swapchain buffer resize failed")

            framebuffer: ^d3d11.ITexture2D
            res = swapchain->GetBuffer(0, d3d11.ITexture2D_UUID, (^rawptr)(&framebuffer))
            assert_messagebox(res, "Get framebuffer failed")
            defer framebuffer->Release()

            res = device->CreateRenderTargetView(framebuffer, &rtv_desc, &framebuffer_view)
            assert_messagebox(res, "Create RenderTargetView failed")

            did_resize = false
        }

        // Update quad position in world space (WASD)
        move_speed: f32 = 2.0 // world units per second
        move: [2]f32
        if input.up    do move.y += 1
        if input.down  do move.y -= 1
        if input.right do move.x += 1
        if input.left  do move.x -= 1
        if move != {} {
        	quad_pos += linalg.normalize(move) * move_speed * dt
        }

        // Update camera position (Arrow keys) and zoom (Q/E)
        cam_move: [2]f32
        if input.cam_up    do cam_move.y += 1
        if input.cam_down  do cam_move.y -= 1
        if input.cam_right do cam_move.x += 1
        if input.cam_left  do cam_move.x -= 1
        if cam_move != {} {
        	camera.position += linalg.normalize(cam_move) * move_speed * dt
        }
        if input.zoom_in  do camera.view_height = max(0.5, camera.view_height - 2.0 * dt)
        if input.zoom_out do camera.view_height = min(20.0, camera.view_height + 2.0 * dt)

        // Build Model, View, and Projection matrices
        aspect := viewport_width / viewport_height
        half_h := camera.view_height * 0.5
        half_w := half_h * aspect

        model := linalg.matrix4_translate_f32({quad_pos.x, quad_pos.y, 0})
        view := linalg.matrix4_translate_f32({-camera.position.x, -camera.position.y, 0})
        projection := make_ortho_projection(-half_w, half_w, -half_h, half_h, -1.0, 1.0)
        mvp := projection * view * model

        // upload constants
        mapped_constant_buffer: d3d11.MAPPED_SUBRESOURCE
        map_res := device_context->Map(constant_buffer, 0, .WRITE_DISCARD, {}, &mapped_constant_buffer)
        assert_messagebox(map_res, "Map constant buffer failed")

        constants := (^Constants)(mapped_constant_buffer.pData)
        constants^ = Constants {
        	mvp = mvp,
        }

        device_context->Unmap(constant_buffer, 0)

       	bg_color := [4]f32 {0.3, 0.4, 0.6, 1}
        device_context->ClearRenderTargetView(framebuffer_view, &bg_color)

        viewport := d3d11.VIEWPORT {
        	TopLeftX = 0,
         	TopLeftY = 0,
          	Width = viewport_width,
          	Height = viewport_height,
           	MinDepth = 0,
            MaxDepth = 1,
        }

        device_context->RSSetViewports(1, &viewport)
        device_context->OMSetRenderTargets(1, &framebuffer_view, nil)
        device_context->OMSetBlendState(blend_state, nil, 0xFFFFFFFF)

        device_context->IASetPrimitiveTopology(.TRIANGLELIST)
        device_context->IASetInputLayout(input_layout)

        device_context->VSSetShader(vertex_shader, nil, 0)
        device_context->PSSetShader(pixel_shader, nil, 0)

        device_context->PSSetShaderResources(0, 1, &texture_view)
        device_context->PSSetSamplers(0, 1, &sampler)

        device_context->VSSetConstantBuffers(0, 1, &constant_buffer)
        device_context->IASetVertexBuffers(0, 1, &vertex_buffer, &vertex_stride, &vertex_offset)

        device_context->Draw(vertex_count, 0)

        swapchain->Present(1, {}) // waits for vsync.

        frame_count += 1
        elapsed := time.duration_seconds(time.tick_since(fps_timer))
        if elapsed >= 0.5 {
            fps := f64(frame_count) / elapsed
            title := fmt.tprintf("%s - %.0f FPS (%.2f ms)", WINDOW_NAME, fps, 1000.0 / fps)
            win.SetWindowTextW(hWnd, win.utf8_to_wstring(title))
            frame_count = 0
            fps_timer = time.tick_now()
        }

        free_all(context.temp_allocator)
    }
}
