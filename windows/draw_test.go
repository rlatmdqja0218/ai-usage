package main

import (
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"testing"
)

func TestParseClaude(t *testing.T) {
	w, err := parseClaude([]byte(`{"five_hour":{"utilization":36.0,"resets_at":"2026-12-17T15:00:00.123456+00:00"},"seven_day":{"utilization":20,"resets_at":"2026-12-20T00:00:00Z"},"seven_day_opus":null}`))
	if err != nil || len(w) != 2 || w[0].Used != 36 || w[1].Label != "주간" || w[0].Reset.IsZero() || w[1].Reset.IsZero() {
		t.Fatalf("claude: %v %+v", err, w)
	}
	w, _ = parseClaude([]byte(`{"five_hour":null,"seven_day":null}`))
	if len(w) != 0 {
		t.Fatal("free plan should have no windows")
	}
}

func TestParseCodex(t *testing.T) {
	plan, w, err := parseCodex([]byte(`{"plan_type":"plus","rate_limit":{"primary_window":{"used_percent":15,"reset_at":1735401600,"limit_window_seconds":18000},"secondary_window":{"used_percent":5,"reset_at":1735920000,"limit_window_seconds":604800}}}`))
	if err != nil || plan != "Plus" || len(w) != 2 || w[0].Label != "5시간" || w[1].Label != "주간" || w[1].Used != 5 {
		t.Fatalf("codex: %v %s %+v", err, plan, w)
	}
}

// 실제 Codex 로그인 정보가 있으면 진짜 주소로 한 번 확인 (토큰은 출력하지 않음)
func TestLiveCodex(t *testing.T) {
	if os.Getenv("LIVE") == "" {
		t.Skip()
	}
	u := fetch("codex")
	t.Logf("ok=%v plan=%q err=%q", u.OK, u.Plan, u.Err)
	for _, w := range u.Wins {
		t.Logf("  %s used=%.0f%% reset=%s", w.Label, w.Used, resetText(w.Reset))
	}
	c := fetch("claude")
	t.Logf("claude ok=%v err=%q", c.OK, c.Err)
}

func save(t *testing.T, c *Canvas, bg color.RGBA, name string, zoom int) {
	img := image.NewRGBA(image.Rect(0, 0, c.W*zoom, c.H*zoom))
	for y := 0; y < c.H*zoom; y++ {
		for x := 0; x < c.W*zoom; x++ {
			i := ((y/zoom)*c.W + x/zoom) * 4
			a := float64(c.Pix[i+3]) / 255
			// 미리 곱한 BGRA를 배경 위에 얹음
			img.Set(x, y, color.RGBA{uint8(float64(c.Pix[i+2]) + float64(bg.R)*(1-a)), uint8(float64(c.Pix[i+1]) + float64(bg.G)*(1-a)), uint8(float64(c.Pix[i]) + float64(bg.B)*(1-a)), 255})
		}
	}
	f, _ := os.Create(filepath.Join(os.Getenv("OUT"), name))
	png.Encode(f, img)
	f.Close()
}

func TestPreview(t *testing.T) {
	if os.Getenv("OUT") == "" {
		t.Skip()
	}
	// 알림 영역 아이콘: 배율 100/125/150/200% 크기, 어두운·밝은 작업 표시줄
	for _, sz := range []int{16, 20, 24, 32} {
		row := NewCanvas(sz*2+sz/2, sz)
		_ = row
		for k, th := range []struct {
			col RGB
			bg  color.RGBA
		}{{RGB{255, 255, 255}, color.RGBA{32, 32, 32, 255}}, {RGB{0, 0, 0}, color.RGBA{238, 238, 238, 255}}} {
			c := NewCanvas(sz*2+sz/2, sz)
			pal := Pal{th.col, 0.3}
			c.Ring(pal, float64(sz)/2, float64(sz)/2, float64(sz)-0.5, 64, 80, "codex", false, 4)
			c.Ring(pal, float64(sz)*2, float64(sz)/2, float64(sz)-0.5, 30, 45, "claude", false, 4)
			save(t, c, th.bg, []string{"tray-dark-", "tray-light-"}[k]+itoa(sz)+".png", 8)
		}
	}
	// 시동 모션 몇 장면
	for _, el := range []float64{0.3, 0.8, 1.5, 1.75, 2.0, 2.4} {
		c := NewCanvas(24, 24)
		a, d := sweep(el, 0)
		c.Ring(Pal{RGB{255, 255, 255}, 0.3}, 12, 12, 23.5, 64*a, 80, "codex", false, d)
		save(t, c, color.RGBA{32, 32, 32, 255}, "sweep-"+itoa(int(el*100))+".png", 6)
	}
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	s := ""
	for n > 0 {
		s = string(rune('0'+n%10)) + s
		n /= 10
	}
	return s
}
