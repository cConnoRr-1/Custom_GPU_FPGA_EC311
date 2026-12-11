#include "doomkeys.h"
#include "fpga_render.h"
#include <ctype.h>

#include "doomgeneric.h"

#include <stdio.h>

#include <windows.h>

static BITMAPINFO s_Bmi = { sizeof(BITMAPINFOHEADER), DOOMGENERIC_RESX, -DOOMGENERIC_RESY, 1, 32 };
static HWND s_Hwnd = 0;
static HDC s_Hdc = 0;
static char control_text[] = "Game output is on VGA. Keep this window focused.";


#define KEYQUEUE_SIZE 64

static unsigned short s_KeyQueue[KEYQUEUE_SIZE];
static unsigned int s_KeyQueueWriteIndex = 0;
static unsigned int s_KeyQueueReadIndex = 0;
static unsigned char held[256];

static unsigned char convertToDoomKey(unsigned char key)
{
	switch (key)
	{
	case VK_RETURN:
		key = KEY_ENTER;
		break;
	case VK_ESCAPE:
		key = KEY_ESCAPE;
		break;
	case 'A':
        key = ',';
        break;
    case 'D':
        key = '.';
        break;
    case 'W':
    case VK_UP:
        key = KEY_UPARROW;
        break;
    case 'S':
    case VK_DOWN:
        key = KEY_DOWNARROW;
        break;
    case VK_LEFT:
		key = KEY_LEFTARROW;
		break;
	case VK_RIGHT:
		key = KEY_RIGHTARROW;
		break;
	case VK_CONTROL:
		key = KEY_FIRE;
		break;
	case VK_SPACE:
		key = KEY_USE;
		break;
	case VK_SHIFT:
		key = KEY_RSHIFT;
		break;
    case VK_F2: key = KEY_F2; break;
    case VK_F3: key = KEY_F3; break;
    case VK_F4: key = KEY_F4; break;
    case VK_F5: key = KEY_F5; break;
    case VK_F6: key = KEY_F6; break;
    case VK_F7: key = KEY_F7; break;
    case VK_F8: key = KEY_F8; break;
    case VK_F9: key = KEY_F9; break;
    case VK_F10: key = KEY_F10; break;
    case VK_F11: key = KEY_F11; break;
    case VK_OEM_COMMA: key = ','; break;
    case VK_OEM_PERIOD: key = '.'; break;
    case VK_OEM_MINUS: key = KEY_MINUS; break;
    case VK_OEM_PLUS: key = KEY_EQUALS; break;
	default:
		key = tolower(key);
		break;
	}

	return key;
}

static void queueKey(int pressed, unsigned char key)
{

    unsigned int next = (s_KeyQueueWriteIndex + 1) % KEYQUEUE_SIZE;
    held[key] = pressed != 0;
    if (next == s_KeyQueueReadIndex)
        s_KeyQueueReadIndex = (s_KeyQueueReadIndex + 1) % KEYQUEUE_SIZE;
    s_KeyQueue[s_KeyQueueWriteIndex] = (pressed << 8) | key;
    s_KeyQueueWriteIndex = next;
}

static LRESULT CALLBACK wndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam)
{
	switch (msg)
	{
	case WM_CLOSE:
		DestroyWindow(hwnd);
		break;
	case WM_DESTROY:
		PostQuitMessage(0);
		ExitProcess(0);
		break;
    case WM_PAINT:
        if (FPGA_Active()) {
            PAINTSTRUCT paint;
            HDC dc = BeginPaint(hwnd, &paint);
            TextOutA(dc, 20, 20, control_text, (int)strlen(control_text));
            EndPaint(hwnd, &paint);
            return 0;
        }
        return DefWindowProcA(hwnd, msg, wParam, lParam);
	case WM_KILLFOCUS:
        for (unsigned int key = 0; key < sizeof(held); ++key)
            if (held[key]) queueKey(0, (unsigned char)key);
        break;
	case WM_KEYDOWN:
        if (lParam & (1L << 30)) break;
		queueKey(1, convertToDoomKey((unsigned char)wParam));
		break;
	case WM_KEYUP:
		queueKey(0, convertToDoomKey((unsigned char)wParam));
		break;
	default:
		return DefWindowProcA(hwnd, msg, wParam, lParam);
	}
	return 0;
}

void DG_Init()
{
	// window creation
	const char windowClassName[] = "DoomWindowClass";
	const char windowTitle[] = "Doom";
	WNDCLASSEXA wc;
    HINSTANCE instance = GetModuleHandleA(NULL);

	wc.cbSize = sizeof(WNDCLASSEXA);
	wc.style = 0;
	wc.lpfnWndProc = wndProc;
	wc.cbClsExtra = 0;
	wc.cbWndExtra = 0;
	wc.hInstance = instance;
	wc.hIcon = 0;
	wc.hCursor = 0;
	wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
	wc.lpszMenuName = 0;
	wc.lpszClassName = windowClassName;
	wc.hIconSm = 0;

	if (!RegisterClassExA(&wc))
	{
		printf("Window Registration Failed!");

		exit(-1);
	}

	RECT rect;
	rect.left = rect.top = 0;
	rect.right = DOOMGENERIC_RESX;
	rect.bottom = FPGA_Active() ? 64 : DOOMGENERIC_RESY;
	AdjustWindowRect(&rect, WS_OVERLAPPEDWINDOW, FALSE);

	HWND hwnd = CreateWindowExA(0, windowClassName, windowTitle, WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, rect.right - rect.left, rect.bottom - rect.top, 0, 0, instance, NULL);
	if (hwnd)
	{
		s_Hwnd = hwnd;

		s_Hdc = GetDC(hwnd);
		ShowWindow(hwnd, SW_SHOW);
	}
	else
	{
		printf("Window Creation Failed!");

		exit(-1);
	}

	memset(s_KeyQueue, 0, KEYQUEUE_SIZE * sizeof(unsigned short));
}

void DG_DrawFrame()
{
	MSG msg;
	memset(&msg, 0, sizeof(msg));

	while (PeekMessageA(&msg, 0, 0, 0, PM_REMOVE) > 0)
	{
		TranslateMessage(&msg);
		DispatchMessageA(&msg);
	}

	if (FPGA_Active()) return;

	StretchDIBits(s_Hdc, 0, 0, DOOMGENERIC_RESX, DOOMGENERIC_RESY, 0, 0, DOOMGENERIC_RESX, DOOMGENERIC_RESY, DG_ScreenBuffer, &s_Bmi, 0, SRCCOPY);

	SwapBuffers(s_Hdc);
}

void DG_SleepMs(uint32_t ms)
{
	Sleep(ms);
}

uint32_t DG_GetTicksMs()
{
	return GetTickCount();
}

int DG_GetKey(int* pressed, unsigned char* doomKey)
{
	if (s_KeyQueueReadIndex == s_KeyQueueWriteIndex)
	{
		//key queue is empty

		return 0;
	}
	else
	{
		unsigned short keyData = s_KeyQueue[s_KeyQueueReadIndex];
		s_KeyQueueReadIndex++;
		s_KeyQueueReadIndex %= KEYQUEUE_SIZE;

		*pressed = keyData >> 8;
		*doomKey = keyData & 0xFF;

		return 1;
	}
}

void DG_SetWindowTitle(const char * title)
{
	if (s_Hwnd)
	{
		SetWindowTextA(s_Hwnd, FPGA_Active() ? "Nexys A7 - Doom controls" : title);
	}
}

int main(int argc, char **argv)
{
    FPGA_Init(argc, argv);
    doomgeneric_Create(argc, argv);

    for (int i = 0; ; i++)
    {
        doomgeneric_Tick();
    }
    

    return 0;
}