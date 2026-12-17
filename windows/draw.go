// 링 그리기: 맥판 ring()과 같은 모양을 직접 픽셀로 그림 (GDI+ 없이, 메모리 적게)
// 아래가 열린 원 하나: 호 = 5시간, 열린 틈의 점 4개 = 주간(점 하나 25%). 좌표는 y가 아래로 커짐.
package main

import (
	_ "embed"
	"math"
)

//go:embed logos/codex.a
var logoCodex []byte

//go:embed logos/claude.a
var logoClaude []byte

const logoPx = 96

func logoOf(id string) []byte {
	switch id {
	case "codex":
		return logoCodex
	case "claude":
		return logoClaude
	}
	return nil
}

// BGRA, 미리 곱한 알파 (윈도우 아이콘·DIB가 그대로 받는 형식)
type Canvas struct {
	W, H int
	Pix  []byte
}

func NewCanvas(w, h int) *Canvas { return &Canvas{w, h, make([]byte, w*h*4)} }

type RGB struct{ R, G, B uint8 }

// 한 점에 색을 덮어 칠함 (a = 덮는 정도 0~1)
func (c *Canvas) blend(x, y int, col RGB, a float64) {
	if a <= 0 || x < 0 || y < 0 || x >= c.W || y >= c.H {
		return
	}
	if a > 1 {
		a = 1
	}
	i := (y*c.W + x) * 4
	p := c.Pix[i : i+4 : i+4]
	k := 1 - a
	p[0] = uint8(float64(col.B)*a + float64(p[0])*k + 0.5)
	p[1] = uint8(float64(col.G)*a + float64(p[1])*k + 0.5)
	p[2] = uint8(float64(col.R)*a + float64(p[2])*k + 0.5)
	p[3] = uint8(255*a + float64(p[3])*k + 0.5)
}

func (c *Canvas) Fill(col RGB) {
	for i := 0; i < len(c.Pix); i += 4 {
		c.Pix[i], c.Pix[i+1], c.Pix[i+2], c.Pix[i+3] = col.B, col.G, col.R, 255
	}
}

// 모양 하나를 4×4 표본으로 매끄럽게 칠함. inside(x, y)는 그 점이 모양 안인지.
func (c *Canvas) shape(x0, y0, x1, y1 float64, col RGB, alpha float64, inside func(x, y float64) bool) {
	ix0, iy0 := int(math.Floor(x0)), int(math.Floor(y0))
	ix1, iy1 := int(math.Ceil(x1)), int(math.Ceil(y1))
	for y := iy0; y < iy1; y++ {
		for x := ix0; x < ix1; x++ {
			n := 0
			for sy := 0; sy < 4; sy++ {
				for sx := 0; sx < 4; sx++ {
					if inside(float64(x)+(float64(sx)+0.5)/4, float64(y)+(float64(sy)+0.5)/4) {
						n++
					}
				}
			}
			if n > 0 {
				c.blend(x, y, col, alpha*float64(n)/16)
			}
		}
	}
}

func (c *Canvas) Circle(cx, cy, r float64, col RGB, alpha float64) {
	c.shape(cx-r, cy-r, cx+r, cy+r, col, alpha, func(x, y float64) bool {
		return (x-cx)*(x-cx)+(y-cy)*(y-cy) <= r*r
	})
}

// 둥근 끝 호. a0에서 시계 방향으로 span만큼
func (c *Canvas) Arc(cx, cy, r, lw, a0, span float64, col RGB, alpha float64) {
	if span <= 0 {
		return
	}
	h := lw / 2
	ex0, ey0 := cx+math.Cos(a0)*r, cy+math.Sin(a0)*r
	ex1, ey1 := cx+math.Cos(a0+span)*r, cy+math.Sin(a0+span)*r
	c.shape(cx-r-h, cy-r-h, cx+r+h, cy+r+h, col, alpha, func(x, y float64) bool {
		dx, dy := x-cx, y-cy
		d := math.Hypot(dx, dy)
		if math.Abs(d-r) <= h {
			rel := math.Mod(math.Atan2(dy, dx)-a0, 2*math.Pi)
			if rel < 0 {
				rel += 2 * math.Pi
			}
			if rel <= span {
				return true
			}
		}
		return (x-ex0)*(x-ex0)+(y-ey0)*(y-ey0) <= h*h || (x-ex1)*(x-ex1)+(y-ey1)*(y-ey1) <= h*h
	})
}

// 로고 모양(알파)을 s×s 크기로 줄여 칠함
func (c *Canvas) Logo(id string, x0, y0, s float64, col RGB, alpha float64) {
	m := logoOf(id)
	if m == nil || s <= 0 {
		return
	}
	k := logoPx / s
	for y := int(math.Floor(y0)); y < int(math.Ceil(y0+s)); y++ {
		for x := int(math.Floor(x0)); x < int(math.Ceil(x0+s)); x++ {
			// 이 점이 덮는 원본 영역의 평균 (4×4 표본)
			sum, n := 0.0, 0
			for sy := 0; sy < 4; sy++ {
				for sx := 0; sx < 4; sx++ {
					px := (float64(x) + (float64(sx)+0.5)/4 - x0) * k
					py := (float64(y) + (float64(sy)+0.5)/4 - y0) * k
					n++
					if px < 0 || py < 0 || px >= logoPx || py >= logoPx {
						continue
					}
					sum += float64(m[int(py)*logoPx+int(px)])
				}
			}
			c.blend(x, y, col, alpha*sum/float64(n)/255)
		}
	}
}

const gapHalf = math.Pi * 50 / 180

type Pal struct {
	Label RGB
	Track float64 // 바탕 길의 진하기
}

// 맥판 ring()과 같은 비율. main·dots = 보여 줄 % (없으면 음수), dotLevel = 켜진 점 단계(0~4, 시동 모션용)
func (c *Canvas) Ring(pal Pal, cx, cy, size, main, dots float64, logo string, dim bool, dotLevel float64) {
	lw := math.Max(1.5, size*0.1)
	r := size/2 - lw/2
	a0, span := math.Pi/2+gapHalf, 2*math.Pi-2*gapHalf
	c.Arc(cx, cy, r, lw, a0, span, pal.Label, pal.Track)
	if main > 0.3 {
		c.Arc(cx, cy, r, lw, a0, span*math.Min(main, 100)/100, pal.Label, 1)
	}
	if dots >= 0 {
		n := 0
		if dots > 0.3 {
			n = int(math.Min(4, math.Ceil(dots/25)))
		}
		dr := lw * 0.55
		for i := 0; i < 4; i++ {
			ang := math.Pi/2 + gapHalf*(0.6-0.4*float64(i))
			px, py := cx+math.Cos(ang)*r, cy+math.Sin(ang)*r
			c.Circle(px, py, dr, pal.Label, pal.Track)
			if i < n {
				if on := math.Max(0, math.Min(1, dotLevel-float64(i))); on > 0 {
					c.Circle(px, py, dr, pal.Label, on)
				}
			}
		}
	}
	if logo != "" {
		s := math.Round(size * 0.44)
		a := 1.0
		if dim {
			a = 0.4
		}
		c.Logo(logo, cx-s/2, cy-size*0.03-s/2, s, pal.Label, a)
	}
}

// 시동 모션 (맥판과 같은 값): 호가 0%에서 지금 값까지 차오르고, 이어서 점이 하나씩 켜짐
const arcDur, dotGap, dotFade, sweepStagger = 1.5, 0.2, 0.15, 0.2

func sweepTotal(n int) float64 {
	return arcDur + 3*dotGap + dotFade + sweepStagger*math.Max(0, float64(n-1))
}

func sweep(el float64, i int) (arc, dots float64) {
	e := el - sweepStagger*float64(i)
	if e <= 0 {
		return 0, 0
	}
	if e >= arcDur+3*dotGap+dotFade {
		return 1, 4
	}
	k := math.Min(1, e/arcDur)
	smooth := k * k * (3 - 2*k)
	out := 1 - math.Pow(1-k, 3)
	arc = smooth*0.4 + out*0.6
	if e > arcDur {
		for d := 0; d < 4; d++ {
			dots += math.Min(1, math.Max(0, (e-arcDur-float64(d)*dotGap)/dotFade))
		}
	}
	return
}
