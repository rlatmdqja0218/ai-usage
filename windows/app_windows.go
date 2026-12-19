// 사용량 (Windows): 작업 표시줄 알림 영역에 서비스마다 링 아이콘 하나.
// 왼쪽 클릭 = 사용량 카드, 오른쪽 클릭 = 설정 메뉴. 쉬는 동안엔 새로고침 타이머 하나만 돎.
package main

import (
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"
)

const (
	msgTray  = WM_APP + 1 // 알림 영역 아이콘 이벤트
	msgData  = WM_APP + 2 // 새 사용량 도착
	msgLogin = WM_APP + 3 // 로그인 창이 닫힘

	timerRefresh = 1
	timerSweep   = 2
	timerPin     = 3

	cmdQuit    = 100
	cmdRefresh = 101
	cmdLogin   = 102
	cmdLeft    = 103
	cmdUsed    = 104
	cmdProv    = 200 // + 서비스 순서
	cmdEvery   = 300 // + 분
)

var (
	hInst, mainWnd, cardWnd uintptr
	msgTaskbarCreated       uint32
	icons                   = map[string]uintptr{}
	shown                   = map[string]bool{} // 알림 영역에 올라가 있는 서비스

	DATA       = map[string]Usage{}
	lastUpdate time.Time
	busy       bool
	staleFail  bool

	mu      sync.Mutex
	pending map[string]Usage

	introDone  bool
	sweepStart time.Time
	sweeping   bool
	cardHidAt  time.Time
)

// MARK: 설정 (HKCU\Software\ai-usage)

func showLeft() bool {
	v, ok := regGetDword(appKey, "showLeft")
	return !ok || v != 0
}
func everyMin() int {
	if v, ok := regGetDword(appKey, "every"); ok && v > 0 {
		return int(v)
	}
	return 5
}

// 처음 실행: 로그인 정보가 있는 서비스만 켬 (둘 다 없으면 둘 다 켜서 안내를 보여 줌)
func isOn(id string) bool {
	if v, ok := regGetDword(appKey, "off."+id); ok {
		return v == 0
	}
	has := func(id string) bool {
		p := filepath.Join(claudeDir(), ".credentials.json")
		if id == "codex" {
			p = filepath.Join(codexDir(), "auth.json")
		}
		_, err := os.Stat(p)
		return err == nil
	}
	return has(id) || (!has("codex") && !has("claude"))
}
func setOn(id string, on bool) {
	v := uint32(1)
	if on {
		v = 0
	}
	regSetDword(appKey, "off."+id, v)
}

func visible() []Prov {
	var out []Prov
	for _, p := range PROVS {
		if isOn(p.ID) {
			out = append(out, p)
		}
	}
	if len(out) == 0 {
		out = PROVS[:1]
	}
	return out
}

func disp(used float64) float64 {
	if showLeft() {
		return math.Max(0, 100-used)
	}
	return used
}
func pct(w *Win) string {
	if showLeft() {
		return fmt.Sprintf("%.0f%% 남음", disp(w.Used))
	}
	return fmt.Sprintf("%.0f%% 사용", w.Used)
}

const runName = "ai-usage"

func exePath() string { p, _ := os.Executable(); return p }
func loginOn() bool   { return regHas(runKey, runName) }
func setLogin(on bool) {
	if on {
		regSetString(runKey, runName, `"`+exePath()+`"`)
	} else {
		regDelete(runKey, runName)
	}
}

// MARK: 새로고침 (작업 스레드 → 메시지로 돌려받음)

func refresh() {
	if busy {
		return
	}
	busy = true
	redrawCard()
	ids := []string{}
	for _, p := range PROVS {
		if isOn(p.ID) {
			ids = append(ids, p.ID)
		}
	}
	go func() {
		res := map[string]Usage{}
		for _, id := range ids { // 한 번에 하나씩
			res[id] = fetch(id)
			logf("fetch %s ok=%v err=%q", id, res[id].OK, res[id].Err)
		}
		client.CloseIdleConnections()
		mu.Lock()
		pending = res
		mu.Unlock()
		pPostMessageW.Call(mainWnd, msgData, 0, 0)
	}()
}

func dataArrived() {
	mu.Lock()
	res := pending
	pending = nil
	mu.Unlock()
	staleFail = false
	for id, n := range res {
		if !n.OK && DATA[id].OK { // 잠깐 실패하면 마지막 값 유지
			staleFail = true
			continue
		}
		DATA[id] = n
	}
	lastUpdate = time.Now()
	busy = false
	if !introDone && anyOK() {
		introDone = true
		if animationsOn() {
			sweepStart, sweeping = time.Now(), true
			pSetTimer.Call(mainWnd, timerSweep, 16, 0)
		}
	}
	updateIcons()
	redrawCard()
	debug.FreeOSMemory()
	trimMemory()
}

func anyOK() bool {
	for _, p := range visible() {
		if DATA[p.ID].OK {
			return true
		}
	}
	return false
}

func trimMemory() {
	h, _, _ := pGetCurrentProcess.Call()
	pSetWorkingSetSize.Call(h, ^uintptr(0), ^uintptr(0))
}

func animationsOn() bool {
	var on int32 = 1
	pSystemParametersInfoW.Call(0x1042 /* SPI_GETCLIENTAREAANIMATION */, 0, uintptr(unsafe.Pointer(&on)), 0)
	return on != 0
}

func schedule() {
	pKillTimer.Call(mainWnd, timerRefresh)
	pSetTimer.Call(mainWnd, timerRefresh, uintptr(everyMin()*60000), 0)
}

// MARK: 알림 영역 아이콘

func lightTheme(name string) bool {
	v, ok := regGetDword(`Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`, name)
	return ok && v != 0
}

func iconSize() int {
	dpi, _, _ := pGetDpiForSystem.Call()
	if dpi == 0 {
		dpi = 96
	}
	n, _, _ := pGetSystemMetricsForDpi.Call(49 /* SM_CXSMICON */, dpi)
	if n == 0 {
		n, _, _ = pGetSystemMetrics.Call(49)
	}
	return int(n)
}

func tipFor(p Prov) string {
	u := DATA[p.ID]
	if !u.OK {
		if u.Err != "" {
			return p.Name + " · " + u.Err
		}
		return p.Name + " · 확인 중"
	}
	parts := []string{p.Name}
	for i := range u.Wins {
		w := &u.Wins[i]
		if i == 0 || w == weekly(u) {
			parts = append(parts, w.Label+" "+pct(w))
		}
	}
	return strings.Join(parts, " · ")
}

func nid(id string) NOTIFYICONDATAW {
	var n NOTIFYICONDATAW
	n.Size = uint32(unsafe.Sizeof(n))
	n.Wnd = mainWnd
	for i, p := range PROVS {
		if p.ID == id {
			n.ID = uint32(i + 1)
		}
	}
	return n
}

func updateIcons() {
	sz := iconSize()
	col := RGB{255, 255, 255}
	if lightTheme("SystemUsesLightTheme") {
		col = RGB{0, 0, 0}
	}
	pal := Pal{Label: RGB{255, 255, 255}, Track: 0.3}
	if col.R == 0 {
		pal.Track = 0.25
	}
	el := math.Inf(1)
	if sweeping {
		el = time.Since(sweepStart).Seconds()
	}
	want := map[string]bool{}
	for i, p := range visible() {
		want[p.ID] = true
		u := DATA[p.ID]
		main, dots := -1.0, -1.0
		arc, lvl := 1.0, 4.0
		if !math.IsInf(el, 1) {
			arc, lvl = sweep(el, i)
		}
		if u.OK {
			main = disp(u.Wins[0].Used) * arc
			if w := weekly(u); w != nil {
				dots = disp(w.Used)
			}
		}
		c := NewCanvas(sz, sz)
		c.Ring(pal, float64(sz)/2, float64(sz)/2, float64(sz)-0.5, main, dots, p.ID, !u.OK, lvl)
		h := makeIcon(c, col)
		n := nid(p.ID)
		n.Flags = NIF_ICON | NIF_TIP | NIF_MESSAGE | NIF_SHOWTIP
		n.CallbackMessage = msgTray
		n.Icon = h
		if !sweeping { // 모션 중에는 그림만 바꿈
			copy(n.Tip[:127], syscall.StringToUTF16(tipFor(p)))
		} else {
			n.Flags &^= NIF_TIP
		}
		if shown[p.ID] {
			pShellNotifyIconW.Call(NIM_MODIFY, uintptr(unsafe.Pointer(&n)))
		} else {
			n.Flags |= NIF_TIP
			copy(n.Tip[:127], syscall.StringToUTF16(tipFor(p)))
			pShellNotifyIconW.Call(NIM_ADD, uintptr(unsafe.Pointer(&n)))
			n.Version = 4
			pShellNotifyIconW.Call(NIM_SETVERSION, uintptr(unsafe.Pointer(&n)))
			shown[p.ID] = true
			pSetTimer.Call(mainWnd, timerPin, 2000, 0)
		}
		if old := icons[p.ID]; old != 0 {
			pDestroyIcon.Call(old)
		}
		icons[p.ID] = h
	}
	for _, p := range PROVS {
		if shown[p.ID] && !want[p.ID] {
			n := nid(p.ID)
			pShellNotifyIconW.Call(NIM_DELETE, uintptr(unsafe.Pointer(&n)))
			shown[p.ID] = false
		}
	}
}

// 윈도우 11은 새 알림 아이콘을 ^ 안에 숨김. 맥 메뉴 막대처럼 늘 보이게 작업 표시줄로 꺼냄.
// 값이 이미 있으면(사용자가 숨기기로 고름) 건드리지 않음.
// shortcut: 문서화되지 않은 NotifyIconSettings\IsPromoted 키를 씀, 윈도우가 막으면 안내 문구로 바꿀 것.
func pinIcons() {
	const k = `Control Panel\NotifyIconSettings`
	me := exePath()
	for _, s := range regSubkeys(k) {
		p := k + `\` + s
		if strings.EqualFold(regGetString(p, "ExecutablePath"), me) && !regHas(p, "IsPromoted") {
			regSetDword(p, "IsPromoted", 1)
		}
	}
}

func removeIcons() {
	for _, p := range PROVS {
		if shown[p.ID] {
			n := nid(p.ID)
			pShellNotifyIconW.Call(NIM_DELETE, uintptr(unsafe.Pointer(&n)))
			shown[p.ID] = false
		}
	}
}

// MARK: 설정 메뉴 (오른쪽 클릭)

func showMenu(x, y int32) {
	hideCard()
	m, _, _ := pCreatePopupMenu.Call()
	add := func(menu uintptr, flags uint32, id int, text string) {
		pAppendMenuW.Call(menu, uintptr(flags), uintptr(id), uintptr(unsafe.Pointer(u16(text))))
	}
	vis := visible()
	for i, p := range PROVS {
		f := uint32(MF_STRING)
		label := p.Name
		if isOn(p.ID) {
			f |= MF_CHECKED
			if u := DATA[p.ID]; u.OK {
				label += "\t" + pct(&u.Wins[0])
			}
			if len(vis) == 1 {
				f |= MF_GRAYED // 하나는 켜 두어야 해요
			}
		} else {
			label += "\t꺼짐"
		}
		add(m, f, cmdProv+i, label)
	}
	add(m, MF_SEPARATOR, 0, "")
	l, u := uint32(MF_STRING), uint32(MF_STRING)
	if showLeft() {
		l |= MF_CHECKED
	} else {
		u |= MF_CHECKED
	}
	add(m, l, cmdLeft, "남은 % 보기")
	add(m, u, cmdUsed, "사용한 % 보기")
	add(m, MF_SEPARATOR, 0, "")
	sub, _, _ := pCreatePopupMenu.Call()
	for _, n := range []int{1, 2, 5, 10, 15} {
		f := uint32(MF_STRING)
		if everyMin() == n {
			f |= MF_CHECKED
		}
		add(sub, f, cmdEvery+n, fmt.Sprintf("%d분마다", n))
	}
	pAppendMenuW.Call(m, MF_POPUP, sub, uintptr(unsafe.Pointer(u16(fmt.Sprintf("새로고침 간격\t%d분", everyMin())))))
	lf := uint32(MF_STRING)
	if loginOn() {
		lf |= MF_CHECKED
	}
	add(m, lf, cmdLogin, "로그인 시 자동 실행")
	add(m, MF_SEPARATOR, 0, "")
	add(m, MF_STRING, cmdRefresh, "지금 새로고침")
	add(m, MF_STRING, cmdQuit, "사용량 종료")

	pSetForegroundWindow.Call(mainWnd)
	cmd, _, _ := pTrackPopupMenuEx.Call(m, TPM_RETURNCMD|TPM_RIGHTBUTTON|TPM_BOTTOMALIGN, uintptr(x), uintptr(y), mainWnd, 0)
	pPostMessageW.Call(mainWnd, WM_NULL, 0, 0)
	pDestroyMenu.Call(m) // 하위 메뉴도 함께 없어짐
	command(int(cmd))
}

func command(c int) {
	switch {
	case c == cmdQuit:
		logf("quit from menu")
		removeIcons()
		pPostQuitMessage.Call(0)
	case c == cmdRefresh:
		refresh()
	case c == cmdLogin:
		setLogin(!loginOn())
	case c == cmdLeft, c == cmdUsed:
		v := uint32(0)
		if c == cmdLeft {
			v = 1
		}
		regSetDword(appKey, "showLeft", v)
		updateIcons()
	case c >= cmdEvery && c < cmdEvery+100:
		regSetDword(appKey, "every", uint32(c-cmdEvery))
		schedule()
	case c >= cmdProv && c < cmdProv+len(PROVS):
		p := PROVS[c-cmdProv]
		on := !isOn(p.ID)
		if !on && len(visible()) == 1 {
			return
		}
		// 처음 정해진 기본값이 바뀌지 않도록 모든 서비스 상태를 저장
		for _, q := range PROVS {
			setOn(q.ID, isOn(q.ID))
		}
		setOn(p.ID, on)
		updateIcons()
		if on {
			refresh()
		}
	}
}

// Claude Code CLI의 로그인을 새 창에서 띄움 (브라우저에서 허용하면 끝). 창이 닫히면 바로 새로고침.
func claudeCLI() string {
	if p, err := exec.LookPath("claude"); err == nil {
		return p
	}
	p := filepath.Join(home(), ".local", "bin", "claude.exe") // 기본 설치 위치 (PATH가 안 잡힌 경우)
	if _, err := os.Stat(p); err != nil {
		return ""
	}
	return p
}

// "/usage"는 모델을 부르지 않는 로컬 명령이라 사용량을 쓰지 않음. CLI가 실행되며 만료된 토큰을 새로 고침.
func init() {
	renewClaude = func() bool {
		cli := claudeCLI()
		if cli == "" {
			return false
		}
		c := exec.Command(cli, "-p", "/usage")
		c.SysProcAttr = &syscall.SysProcAttr{CreationFlags: 0x08000000 /* CREATE_NO_WINDOW */}
		if c.Start() != nil {
			return false
		}
		done := make(chan error, 1)
		go func() { done <- c.Wait() }()
		select {
		case err := <-done:
			return err == nil
		case <-time.After(60 * time.Second):
			c.Process.Kill()
			return false
		}
	}
}

func login(id string) {
	if id != "claude" {
		return
	}
	cli := claudeCLI()
	if cli == "" {
		DATA[id] = Usage{Err: "Claude Code를 설치하면 보여요"}
		updateIcons()
		return
	}
	c := exec.Command(cli, "auth", "login", "--claudeai")
	c.SysProcAttr = &syscall.SysProcAttr{CreationFlags: 0x10 /* CREATE_NEW_CONSOLE */}
	if c.Start() != nil {
		return
	}
	go func() {
		c.Wait()
		pPostMessageW.Call(mainWnd, msgLogin, 0, 0)
	}()
}

// MARK: 사용량 카드 (왼쪽 클릭)

type theme struct {
	bg, label, sec, ter RGB
}

func cardTheme() theme {
	if lightTheme("AppsUseLightTheme") {
		return theme{RGB{249, 249, 249}, RGB{26, 26, 26}, RGB{92, 92, 92}, RGB{112, 112, 112}}
	}
	return theme{RGB{44, 44, 44}, RGB{255, 255, 255}, RGB{200, 200, 200}, RGB{160, 160, 160}}
}

func cref(c RGB) uintptr { return uintptr(c.R) | uintptr(c.G)<<8 | uintptr(c.B)<<16 }

const cardW, padX, headH, rowH, footH = 320, 16, 46, 68, 34

var cardScale = 1.0

func cardH(n int) int { return headH + n*rowH + footH }

func toggleCard(ax, ay int32) {
	if v, _, _ := pIsWindowVisible.Call(cardWnd); v != 0 {
		hideCard()
		return
	}
	if time.Since(cardHidAt) < 300*time.Millisecond { // 아이콘을 눌러 닫은 경우 다시 열지 않음
		return
	}
	pt := POINT{ax, ay}
	mon, _, _ := pMonitorFromPoint.Call(uintptr(*(*uint64)(unsafe.Pointer(&pt))), 2 /* NEAREST */)
	mi := MONITORINFO{Size: uint32(unsafe.Sizeof(MONITORINFO{}))}
	pGetMonitorInfoW.Call(mon, uintptr(unsafe.Pointer(&mi)))
	var dx, dy uint32 = 96, 96
	pGetDpiForMonitor.Call(mon, 0, uintptr(unsafe.Pointer(&dx)), uintptr(unsafe.Pointer(&dy)))
	cardScale = float64(dx) / 96
	s := cardScale
	w, h := int32(cardW*s), int32(float64(cardH(len(visible())))*s)
	m := int32(12 * s)
	wk := mi.Work
	clamp := func(v, lo, hi int32) int32 { return max(lo, min(v, hi)) }
	var x, y int32
	switch {
	case ay >= wk.Bottom: // 아래 작업 표시줄
		x, y = clamp(ax-w/2, wk.Left+m, wk.Right-w-m), wk.Bottom-h-m
	case ay < wk.Top: // 위
		x, y = clamp(ax-w/2, wk.Left+m, wk.Right-w-m), wk.Top+m
	case ax >= wk.Right: // 오른쪽
		x, y = wk.Right-w-m, clamp(ay-h/2, wk.Top+m, wk.Bottom-h-m)
	case ax < wk.Left: // 왼쪽
		x, y = wk.Left+m, clamp(ay-h/2, wk.Top+m, wk.Bottom-h-m)
	default: // 숨은 아이콘 창 안에서 누른 경우
		x, y = wk.Right-w-m, wk.Bottom-h-m
	}
	dark := uint32(1)
	if lightTheme("AppsUseLightTheme") {
		dark = 0
	}
	pDwmSetWindowAttrib.Call(cardWnd, 20 /* 어두운 테두리 */, uintptr(unsafe.Pointer(&dark)), 4)
	pSetWindowPos.Call(cardWnd, ^uintptr(0) /* HWND_TOPMOST */, uintptr(x), uintptr(y), uintptr(w), uintptr(h), SWP_SHOWWINDOW)
	pSetForegroundWindow.Call(cardWnd)
	pInvalidateRect.Call(cardWnd, 0, 0)
}

func hideCard() {
	if v, _, _ := pIsWindowVisible.Call(cardWnd); v != 0 {
		pShowWindow.Call(cardWnd, SW_HIDE)
		cardHidAt = time.Now()
		trimMemory()
	}
}

func redrawCard() {
	if v, _, _ := pIsWindowVisible.Call(cardWnd); v != 0 {
		// 서비스 수가 바뀌면 높이도 맞춤
		pInvalidateRect.Call(cardWnd, 0, 0)
	}
}

func font(px float64, weight int) uintptr {
	f, _, _ := pCreateFontW.Call(uintptr(uint32(int32(-math.Round(px*cardScale)))), 0, 0, 0, uintptr(weight), 0, 0, 0,
		1 /* DEFAULT_CHARSET */, 0, 0, 5 /* CLEARTYPE_QUALITY */, 0, uintptr(unsafe.Pointer(u16("Segoe UI"))))
	return f
}

func paintCard(hwnd uintptr) {
	var ps PAINTSTRUCT
	hdc, _, _ := pBeginPaint.Call(hwnd, uintptr(unsafe.Pointer(&ps)))
	defer pEndPaint.Call(hwnd, uintptr(unsafe.Pointer(&ps)))
	s := cardScale
	vis := visible()
	W, H := int(cardW*s), int(float64(cardH(len(vis)))*s)
	th := cardTheme()

	bmp, cv := newDIB(W, H)
	if bmp == 0 {
		return
	}
	defer pDeleteObject.Call(bmp)
	cv.Fill(th.bg)
	pal := Pal{Label: th.label, Track: 0.22}
	for i, p := range vis {
		u := DATA[p.ID]
		main, dots := -1.0, -1.0
		if u.OK {
			main = disp(u.Wins[0].Used)
			if w := weekly(u); w != nil {
				dots = disp(w.Used)
			}
		}
		top := float64(headH + i*rowH)
		cv.Ring(pal, (padX+20)*s, (top+rowH/2-2)*s, 40*s, main, dots, p.ID, !u.OK, 4)
	}

	mdc, _, _ := pCreateCompatibleDC.Call(hdc)
	defer pDeleteDC.Call(mdc)
	old, _, _ := pSelectObject.Call(mdc, bmp)
	defer pSelectObject.Call(mdc, old)
	pSetBkMode.Call(mdc, 1 /* TRANSPARENT */)

	fTitle, fName, fBody, fBold, fSmall := font(15, 600), font(14, 600), font(12.5, 400), font(12.5, 600), font(12, 400)
	defer func() {
		for _, f := range []uintptr{fTitle, fName, fBody, fBold, fSmall} {
			pDeleteObject.Call(f)
		}
	}()
	text := func(str string, f uintptr, col RGB, x, y, w, h float64, flags uint32) {
		pSelectObject.Call(mdc, f)
		pSetTextColor.Call(mdc, cref(col))
		r := RECT{int32(x * s), int32(y * s), int32((x + w) * s), int32((y + h) * s)}
		p := syscall.StringToUTF16(str)
		pDrawTextW.Call(mdc, uintptr(unsafe.Pointer(&p[0])), uintptr(len(p)-1), uintptr(unsafe.Pointer(&r)), uintptr(flags|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX))
	}
	width := func(str string, f uintptr) float64 {
		pSelectObject.Call(mdc, f)
		p := syscall.StringToUTF16(str)
		var sz SIZE
		pGetTextExtentPoint.Call(mdc, uintptr(unsafe.Pointer(&p[0])), uintptr(len(p)-1), uintptr(unsafe.Pointer(&sz)))
		return float64(sz.CX) / s
	}

	inner := float64(cardW - 2*padX)
	text("사용량", fTitle, th.label, padX, 14, 120, 22, DT_LEFT)
	status := ""
	switch {
	case busy:
		status = "확인 중…"
	case staleFail:
		status = "연결 안 됨 · " + ampm(lastUpdate)
	case !lastUpdate.IsZero():
		status = ampm(lastUpdate) + " 업데이트"
	}
	text(status, fSmall, th.sec, padX+120, 14, inner-120, 22, DT_RIGHT)

	tx := float64(padX + 40 + 14)
	tw := float64(cardW-padX) - tx
	for i, p := range vis {
		u := DATA[p.ID]
		top := float64(headH + i*rowH)
		text(p.Name, fName, th.label, tx, top+6, tw, 20, DT_LEFT)
		if u.Plan != "" {
			nw := width(p.Name, fName)
			text(u.Plan, fSmall, th.sec, tx+nw+6, top+6, tw-nw-6, 20, DT_LEFT)
		}
		if !u.OK {
			msg := u.Err
			if msg == "" {
				msg = "확인 중…"
			}
			text(msg, fBody, th.sec, tx, top+28, tw, 18, DT_LEFT|DT_END_ELLIPSIS)
			continue
		}
		lines := []*Win{&u.Wins[0]}
		if w := weekly(u); w != nil {
			lines = append(lines, w)
		}
		for j, w := range lines {
			y := top + 27 + float64(j)*18
			text(w.Label, fBody, th.sec, tx, y, 40, 18, DT_LEFT)
			text(pct(w), fBold, th.label, tx+40, y, 80, 18, DT_LEFT)
			text(resetText(w.Reset), fBody, th.sec, tx+120, y, tw-120, 18, DT_RIGHT|DT_END_ELLIPSIS)
		}
	}
	text("설정은 아이콘을 오른쪽 클릭", fSmall, th.ter, padX, float64(headH+len(vis)*rowH)+4, inner, 22, DT_LEFT)

	pBitBlt.Call(hdc, 0, 0, uintptr(W), uintptr(H), mdc, 0, 0, 0x00CC0020 /* SRCCOPY */)
}

// MARK: 창 메시지

func wndProc(hwnd uintptr, msg uint32, wp, lp uintptr) uintptr {
	switch {
	case hwnd == cardWnd:
		switch msg {
		case WM_PAINT:
			paintCard(hwnd)
			return 0
		case WM_ERASEBKGND:
			return 1
		case WM_ACTIVATE:
			if wp&0xFFFF == 0 { // 다른 곳을 누르면 닫힘
				hideCard()
			}
			return 0
		case WM_KEYDOWN:
			if wp == VK_ESCAPE {
				hideCard()
			}
			return 0
		case WM_CLOSE:
			hideCard()
			return 0
		case WM_LBUTTONUP:
			y := float64(int16((lp>>16)&0xFFFF)) / cardScale
			if i := int((y - headH) / rowH); y >= headH && i < len(visible()) {
				if p := visible()[i]; DATA[p.ID].Login {
					hideCard()
					login(p.ID)
				}
			}
			return 0
		}
	case msg == msgTray:
		ev := uint32(lp & 0xFFFF)
		x, y := int32(int16(wp&0xFFFF)), int32(int16((wp>>16)&0xFFFF))
		switch ev {
		case NIN_SELECT, NIN_KEYSELECT:
			toggleCard(x, y)
		case WM_CONTEXTMENU:
			showMenu(x, y)
		}
		return 0
	case msg == msgData:
		dataArrived()
		return 0
	case msg == msgLogin:
		refresh()
		return 0
	case msg == WM_TIMER:
		switch wp {
		case timerRefresh:
			refresh()
		case timerSweep:
			if time.Since(sweepStart).Seconds() >= sweepTotal(len(visible())) {
				sweeping = false
				pKillTimer.Call(mainWnd, timerSweep)
			}
			updateIcons()
		case timerPin: // 윈도우가 아이콘 항목을 만든 뒤에 꺼냄
			pKillTimer.Call(mainWnd, timerPin)
			pinIcons()
		}
		return 0
	case msg == WM_SETTINGCHANGE, msg == WM_DISPLAYCHANGE, msg == WM_DPICHANGED:
		updateIcons() // 밝기 테마·화면 배율이 바뀜
		redrawCard()
	case msg == WM_POWERBROADCAST:
		if wp == 0x12 /* PBT_APMRESUMEAUTOMATIC */ {
			schedule()
			refresh()
		}
		return 1
	case msg == msgTaskbarCreated && msgTaskbarCreated != 0: // 탐색기가 다시 켜짐
		for k := range shown {
			shown[k] = false
		}
		updateIcons()
		return 0
	case msg == WM_CLOSE: // 숨은 창이라 닫으라는 요청은 무시 (종료는 메뉴로만)
		logf("WM_CLOSE ignored")
		return 0
	case msg == WM_QUERYENDSESSION, msg == WM_ENDSESSION:
		logf("end session msg=%#x wp=%d lp=%#x", msg, wp, lp)
	case msg == WM_DESTROY:
		logf("WM_DESTROY")
		removeIcons()
		pPostQuitMessage.Call(0)
		return 0
	}
	r, _, _ := pDefWindowProcW.Call(hwnd, uintptr(msg), wp, lp)
	return r
}

// 창과 메시지 처리는 처음 스레드 하나에서만
func init() { runtime.LockOSThread() }

func main() {
	debug.SetGCPercent(30)

	// 하나만 실행
	if _, _, e := pCreateMutexW.Call(0, 0, uintptr(unsafe.Pointer(u16(`Local\ai-usage-tray`)))); e == syscall.ERROR_ALREADY_EXISTS {
		return
	}
	openLog()
	logf("start %s", exePath())
	pSetProcessDpiAwarenessContext.Call(^uintptr(3)) // PER_MONITOR_AWARE_V2 (-4)

	hInst, _, _ = pGetModuleHandleW.Call(0)
	cb := syscall.NewCallback(wndProc)
	cursor, _, _ := pLoadCursorW.Call(0, 32512 /* IDC_ARROW */)
	for _, name := range []string{"AiUsageMain", "AiUsageCard"} {
		wc := WNDCLASSEXW{WndProc: cb, Instance: hInst, Cursor: cursor, ClassName: u16(name)}
		wc.Size = uint32(unsafe.Sizeof(wc))
		pRegisterClassExW.Call(uintptr(unsafe.Pointer(&wc)))
	}
	// 알림을 받는 숨은 창 (작업 표시줄 다시 켜짐·테마 바뀜 같은 알림을 받으려고 보통 창으로 만듦)
	mainWnd, _, _ = pCreateWindowExW.Call(WS_EX_TOOLWINDOW, uintptr(unsafe.Pointer(u16("AiUsageMain"))), uintptr(unsafe.Pointer(u16("사용량"))),
		WS_POPUP, 0, 0, 0, 0, 0, 0, hInst, 0)
	cardWnd, _, _ = pCreateWindowExW.Call(WS_EX_TOOLWINDOW|WS_EX_TOPMOST, uintptr(unsafe.Pointer(u16("AiUsageCard"))), uintptr(unsafe.Pointer(u16("사용량"))),
		WS_POPUP, 0, 0, 0, 0, 0, 0, hInst, 0)
	round := uint32(2) // 윈도우 11: 둥근 모서리
	pDwmSetWindowAttrib.Call(cardWnd, 33, uintptr(unsafe.Pointer(&round)), 4)
	if mainWnd == 0 || cardWnd == 0 {
		pMessageBoxW.Call(0, uintptr(unsafe.Pointer(u16("창을 만들지 못했어요."))), uintptr(unsafe.Pointer(u16("사용량"))), 0x10)
		return
	}
	msgTaskbarCreated32, _, _ := pRegisterWindowMessageW.Call(uintptr(unsafe.Pointer(u16("TaskbarCreated"))))
	msgTaskbarCreated = uint32(msgTaskbarCreated32)

	// 처음 실행하면 로그인 시 자동 실행을 켬 (메뉴에서 끌 수 있음)
	if _, ok := regGetDword(appKey, "installed"); !ok {
		regSetDword(appKey, "installed", 1)
		setLogin(true)
	} else if loginOn() {
		setLogin(true) // 앱 위치가 바뀌었으면 경로를 새로 씀
	}

	updateIcons()
	schedule()
	refresh()

	var m MSG
	for {
		r, _, _ := pGetMessageW.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
		if int32(r) <= 0 {
			break
		}
		pTranslateMessage.Call(uintptr(unsafe.Pointer(&m)))
		pDispatchMessageW.Call(uintptr(unsafe.Pointer(&m)))
	}
	logf("message loop ended")
	removeIcons()
}

// 꺼진 이유를 남기는 기록: %LOCALAPPDATA%\ai-usage\ai-usage.log (패닉·런타임 오류도 여기로)
var logFile *os.File

func openLog() {
	d := filepath.Join(os.Getenv("LOCALAPPDATA"), "ai-usage")
	os.MkdirAll(d, 0o755)
	p := filepath.Join(d, "ai-usage.log")
	if st, err := os.Stat(p); err == nil && st.Size() > 1<<20 { // 1MB 넘으면 새로 시작
		os.Remove(p)
	}
	f, err := os.OpenFile(p, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o644)
	if err != nil {
		return
	}
	logFile = f
	debug.SetCrashOutput(f, debug.CrashOptions{})
}

func logf(format string, a ...any) {
	if logFile != nil {
		fmt.Fprintf(logFile, "%s "+format+"\n", append([]any{time.Now().Format("2006-01-02 15:04:05")}, a...)...)
	}
}
