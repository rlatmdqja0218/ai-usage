// Win32 연결부: 표준 라이브러리 syscall만 씀 (외부 라이브러리 없음)
package main

import (
	"syscall"
	"unsafe"
)

var (
	user32   = syscall.NewLazyDLL("user32.dll")
	gdi32    = syscall.NewLazyDLL("gdi32.dll")
	shell32  = syscall.NewLazyDLL("shell32.dll")
	kernel32 = syscall.NewLazyDLL("kernel32.dll")
	advapi32 = syscall.NewLazyDLL("advapi32.dll")
	dwmapi   = syscall.NewLazyDLL("dwmapi.dll")
	shcore   = syscall.NewLazyDLL("shcore.dll")

	pRegisterClassExW              = user32.NewProc("RegisterClassExW")
	pCreateWindowExW               = user32.NewProc("CreateWindowExW")
	pDefWindowProcW                = user32.NewProc("DefWindowProcW")
	pGetMessageW                   = user32.NewProc("GetMessageW")
	pTranslateMessage              = user32.NewProc("TranslateMessage")
	pDispatchMessageW              = user32.NewProc("DispatchMessageW")
	pPostMessageW                  = user32.NewProc("PostMessageW")
	pPostQuitMessage               = user32.NewProc("PostQuitMessage")
	pRegisterWindowMessageW        = user32.NewProc("RegisterWindowMessageW")
	pSetTimer                      = user32.NewProc("SetTimer")
	pKillTimer                     = user32.NewProc("KillTimer")
	pCreateIconIndirect            = user32.NewProc("CreateIconIndirect")
	pDestroyIcon                   = user32.NewProc("DestroyIcon")
	pGetSystemMetrics              = user32.NewProc("GetSystemMetrics")
	pSetProcessDpiAwarenessContext = user32.NewProc("SetProcessDpiAwarenessContext")
	pGetDpiForSystem               = user32.NewProc("GetDpiForSystem")
	pGetSystemMetricsForDpi        = user32.NewProc("GetSystemMetricsForDpi")
	pCreatePopupMenu               = user32.NewProc("CreatePopupMenu")
	pAppendMenuW                   = user32.NewProc("AppendMenuW")
	pTrackPopupMenuEx              = user32.NewProc("TrackPopupMenuEx")
	pDestroyMenu                   = user32.NewProc("DestroyMenu")
	pSetForegroundWindow           = user32.NewProc("SetForegroundWindow")
	pSetWindowPos                  = user32.NewProc("SetWindowPos")
	pShowWindow                    = user32.NewProc("ShowWindow")
	pIsWindowVisible               = user32.NewProc("IsWindowVisible")
	pInvalidateRect                = user32.NewProc("InvalidateRect")
	pBeginPaint                    = user32.NewProc("BeginPaint")
	pEndPaint                      = user32.NewProc("EndPaint")
	pGetCursorPos                  = user32.NewProc("GetCursorPos")
	pMonitorFromPoint              = user32.NewProc("MonitorFromPoint")
	pGetMonitorInfoW               = user32.NewProc("GetMonitorInfoW")
	pDrawTextW                     = user32.NewProc("DrawTextW")
	pSystemParametersInfoW         = user32.NewProc("SystemParametersInfoW")
	pLoadCursorW                   = user32.NewProc("LoadCursorW")
	pMessageBoxW                   = user32.NewProc("MessageBoxW")

	pCreateDIBSection   = gdi32.NewProc("CreateDIBSection")
	pCreateBitmap       = gdi32.NewProc("CreateBitmap")
	pCreateCompatibleDC = gdi32.NewProc("CreateCompatibleDC")
	pDeleteDC           = gdi32.NewProc("DeleteDC")
	pDeleteObject       = gdi32.NewProc("DeleteObject")
	pSelectObject       = gdi32.NewProc("SelectObject")
	pBitBlt             = gdi32.NewProc("BitBlt")
	pSetBkMode          = gdi32.NewProc("SetBkMode")
	pSetTextColor       = gdi32.NewProc("SetTextColor")
	pCreateFontW        = gdi32.NewProc("CreateFontW")
	pGetTextExtentPoint = gdi32.NewProc("GetTextExtentPoint32W")
	pGdiFlush           = gdi32.NewProc("GdiFlush")
	pShellNotifyIconW   = shell32.NewProc("Shell_NotifyIconW")
	pGetModuleHandleW   = kernel32.NewProc("GetModuleHandleW")
	pCreateMutexW       = kernel32.NewProc("CreateMutexW")
	pGetCurrentProcess  = kernel32.NewProc("GetCurrentProcess")
	pSetWorkingSetSize  = kernel32.NewProc("SetProcessWorkingSetSize")
	pRegCreateKeyExW    = advapi32.NewProc("RegCreateKeyExW")
	pRegSetValueExW     = advapi32.NewProc("RegSetValueExW")
	pRegQueryValueExW   = advapi32.NewProc("RegQueryValueExW")
	pRegDeleteValueW    = advapi32.NewProc("RegDeleteValueW")
	pRegCloseKey        = advapi32.NewProc("RegCloseKey")
	pRegEnumKeyExW      = advapi32.NewProc("RegEnumKeyExW")
	pDwmSetWindowAttrib = dwmapi.NewProc("DwmSetWindowAttribute")
	pGetDpiForMonitor   = shcore.NewProc("GetDpiForMonitor")
)

const (
	WM_DESTROY         = 0x0002
	WM_ACTIVATE        = 0x0006
	WM_PAINT           = 0x000F
	WM_CLOSE           = 0x0010
	WM_QUERYENDSESSION = 0x0011
	WM_ENDSESSION      = 0x0016
	WM_ERASEBKGND      = 0x0014
	WM_SETTINGCHANGE   = 0x001A
	WM_CONTEXTMENU     = 0x007B
	WM_DISPLAYCHANGE   = 0x007E
	WM_KEYDOWN         = 0x0100
	WM_COMMAND         = 0x0111
	WM_TIMER           = 0x0113
	WM_LBUTTONUP       = 0x0202
	WM_POWERBROADCAST  = 0x0218
	WM_DPICHANGED      = 0x02E0
	WM_USER            = 0x0400
	WM_APP             = 0x8000
	WM_NULL            = 0x0000

	NIN_SELECT    = WM_USER + 0
	NIN_KEYSELECT = WM_USER + 1

	NIM_ADD        = 0
	NIM_MODIFY     = 1
	NIM_DELETE     = 2
	NIM_SETVERSION = 4
	NIF_MESSAGE    = 0x01
	NIF_ICON       = 0x02
	NIF_TIP        = 0x04
	NIF_SHOWTIP    = 0x80

	MF_STRING    = 0x0000
	MF_GRAYED    = 0x0001
	MF_CHECKED   = 0x0008
	MF_POPUP     = 0x0010
	MF_SEPARATOR = 0x0800

	TPM_RIGHTBUTTON = 0x0002
	TPM_RETURNCMD   = 0x0100
	TPM_BOTTOMALIGN = 0x0020

	WS_POPUP         = 0x80000000
	WS_EX_TOOLWINDOW = 0x00000080
	WS_EX_TOPMOST    = 0x00000008
	SWP_SHOWWINDOW   = 0x0040
	SWP_NOACTIVATE   = 0x0010
	SW_HIDE          = 0

	DT_LEFT         = 0x0000
	DT_RIGHT        = 0x0002
	DT_VCENTER      = 0x0004
	DT_SINGLELINE   = 0x0020
	DT_NOPREFIX     = 0x0800
	DT_END_ELLIPSIS = 0x8000

	HKEY_CURRENT_USER = 0x80000001
	KEY_READ          = 0x20019
	KEY_WRITE         = 0x20006
	REG_SZ            = 1
	REG_DWORD         = 4

	VK_ESCAPE = 0x1B
)

type POINT struct{ X, Y int32 }
type RECT struct{ Left, Top, Right, Bottom int32 }

type WNDCLASSEXW struct {
	Size       uint32
	Style      uint32
	WndProc    uintptr
	ClsExtra   int32
	WndExtra   int32
	Instance   uintptr
	Icon       uintptr
	Cursor     uintptr
	Background uintptr
	MenuName   *uint16
	ClassName  *uint16
	IconSm     uintptr
}

type MSG struct {
	Hwnd    uintptr
	Message uint32
	WParam  uintptr
	LParam  uintptr
	Time    uint32
	Pt      POINT
	Private uint32
}

type GUID struct {
	D1 uint32
	D2 uint16
	D3 uint16
	D4 [8]byte
}

type NOTIFYICONDATAW struct {
	Size            uint32
	Wnd             uintptr
	ID              uint32
	Flags           uint32
	CallbackMessage uint32
	Icon            uintptr
	Tip             [128]uint16
	State           uint32
	StateMask       uint32
	Info            [256]uint16
	Version         uint32
	InfoTitle       [64]uint16
	InfoFlags       uint32
	GuidItem        GUID
	BalloonIcon     uintptr
}

type PAINTSTRUCT struct {
	Hdc         uintptr
	Erase       int32
	RcPaint     RECT
	Restore     int32
	IncUpdate   int32
	RgbReserved [32]byte
}

type BITMAPINFOHEADER struct {
	Size          uint32
	Width         int32
	Height        int32
	Planes        uint16
	BitCount      uint16
	Compression   uint32
	SizeImage     uint32
	XPelsPerMeter int32
	YPelsPerMeter int32
	ClrUsed       uint32
	ClrImportant  uint32
}

type ICONINFO struct {
	FIcon    int32
	XHotspot uint32
	YHotspot uint32
	HbmMask  uintptr
	HbmColor uintptr
}

type MONITORINFO struct {
	Size    uint32
	Monitor RECT
	Work    RECT
	Flags   uint32
}

type SIZE struct{ CX, CY int32 }

func u16(s string) *uint16 { p, _ := syscall.UTF16PtrFromString(s); return p }

// 32비트 DIB를 만들어 그 픽셀을 Canvas로 씀 (위에서 아래 순서)
func newDIB(w, h int) (bmp uintptr, cv *Canvas) {
	bi := BITMAPINFOHEADER{Size: 40, Width: int32(w), Height: -int32(h), Planes: 1, BitCount: 32}
	var bits unsafe.Pointer
	bmp, _, _ = pCreateDIBSection.Call(0, uintptr(unsafe.Pointer(&bi)), 0, uintptr(unsafe.Pointer(&bits)), 0, 0)
	if bmp == 0 || bits == nil {
		return 0, nil
	}
	return bmp, &Canvas{w, h, unsafe.Slice((*byte)(bits), w*h*4)}
}

// 그림을 알림 영역 아이콘으로 만듦 (한 가지 색 + 투명도)
func makeIcon(c *Canvas, col RGB) uintptr {
	bmp, dst := newDIB(c.W, c.H)
	if bmp == 0 {
		return 0
	}
	for i := 0; i < len(c.Pix); i += 4 {
		a := c.Pix[i+3]
		if a == 0 {
			dst.Pix[i], dst.Pix[i+1], dst.Pix[i+2], dst.Pix[i+3] = 0, 0, 0, 0
			continue
		}
		dst.Pix[i], dst.Pix[i+1], dst.Pix[i+2], dst.Pix[i+3] = col.B, col.G, col.R, a
	}
	mask, _, _ := pCreateBitmap.Call(uintptr(c.W), uintptr(c.H), 1, 1, 0)
	ii := ICONINFO{FIcon: 1, HbmMask: mask, HbmColor: bmp}
	h, _, _ := pCreateIconIndirect.Call(uintptr(unsafe.Pointer(&ii)))
	pDeleteObject.Call(bmp)
	pDeleteObject.Call(mask)
	return h
}

// MARK: 레지스트리 (설정 저장, 로그인 시 실행)

const appKey = `Software\ai-usage`
const runKey = `Software\Microsoft\Windows\CurrentVersion\Run`

func regOpen(path string, access uint32) uintptr {
	var k uintptr
	r, _, _ := pRegCreateKeyExW.Call(HKEY_CURRENT_USER, uintptr(unsafe.Pointer(u16(path))), 0, 0, 0, uintptr(access), 0, uintptr(unsafe.Pointer(&k)), 0)
	if r != 0 {
		return 0
	}
	return k
}

func regGetDword(path, name string) (uint32, bool) {
	k := regOpen(path, KEY_READ)
	if k == 0 {
		return 0, false
	}
	defer pRegCloseKey.Call(k)
	var v, typ uint32
	n := uint32(4)
	r, _, _ := pRegQueryValueExW.Call(k, uintptr(unsafe.Pointer(u16(name))), 0, uintptr(unsafe.Pointer(&typ)), uintptr(unsafe.Pointer(&v)), uintptr(unsafe.Pointer(&n)))
	return v, r == 0 && typ == REG_DWORD
}

func regSetDword(path, name string, v uint32) {
	k := regOpen(path, KEY_WRITE)
	if k == 0 {
		return
	}
	defer pRegCloseKey.Call(k)
	pRegSetValueExW.Call(k, uintptr(unsafe.Pointer(u16(name))), 0, REG_DWORD, uintptr(unsafe.Pointer(&v)), 4)
}

func regHas(path, name string) bool {
	k := regOpen(path, KEY_READ)
	if k == 0 {
		return false
	}
	defer pRegCloseKey.Call(k)
	r, _, _ := pRegQueryValueExW.Call(k, uintptr(unsafe.Pointer(u16(name))), 0, 0, 0, 0)
	return r == 0
}

func regGetString(path, name string) string {
	k := regOpen(path, KEY_READ)
	if k == 0 {
		return ""
	}
	defer pRegCloseKey.Call(k)
	buf := make([]uint16, 1024)
	n := uint32(len(buf) * 2)
	if r, _, _ := pRegQueryValueExW.Call(k, uintptr(unsafe.Pointer(u16(name))), 0, 0, uintptr(unsafe.Pointer(&buf[0])), uintptr(unsafe.Pointer(&n))); r != 0 {
		return ""
	}
	return syscall.UTF16ToString(buf)
}

// 하위 키 이름들
func regSubkeys(path string) []string {
	k := regOpen(path, KEY_READ)
	if k == 0 {
		return nil
	}
	defer pRegCloseKey.Call(k)
	var out []string
	for i := uintptr(0); ; i++ {
		buf := make([]uint16, 256)
		n := uint32(len(buf))
		if r, _, _ := pRegEnumKeyExW.Call(k, i, uintptr(unsafe.Pointer(&buf[0])), uintptr(unsafe.Pointer(&n)), 0, 0, 0, 0); r != 0 {
			return out
		}
		out = append(out, syscall.UTF16ToString(buf[:n]))
	}
}

func regSetString(path, name, val string) {
	k := regOpen(path, KEY_WRITE)
	if k == 0 {
		return
	}
	defer pRegCloseKey.Call(k)
	s, _ := syscall.UTF16FromString(val)
	pRegSetValueExW.Call(k, uintptr(unsafe.Pointer(u16(name))), 0, REG_SZ, uintptr(unsafe.Pointer(&s[0])), uintptr(len(s)*2))
}

func regDelete(path, name string) {
	k := regOpen(path, KEY_WRITE)
	if k == 0 {
		return
	}
	defer pRegCloseKey.Call(k)
	pRegDeleteValueW.Call(k, uintptr(unsafe.Pointer(u16(name))))
}
