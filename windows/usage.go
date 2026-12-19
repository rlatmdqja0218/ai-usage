// 사용량 (Windows) — 데이터: Claude Code·Codex CLI가 저장해 둔 로그인 정보로 사용량을 직접 물어봄.
// 맥판은 CodexBar를 거치지만 윈도우에는 CodexBar가 없어서, CodexBar가 쓰는 것과 같은 공식 주소를 씀.
// 토큰은 읽기만 하고 파일에 쓰지 않음. Claude 토큰이 만료되면 Claude Code CLI를 조용히 불러 새로 고치게 함.
package main

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

type Win struct {
	Label string
	Used  float64 // 사용한 % (0~100)
	Reset time.Time
}

type Usage struct {
	OK    bool
	Plan  string
	Wins  []Win
	Err   string
	Login bool // 카드의 이 줄을 누르면 로그인 창을 띄움
}

type Prov struct{ ID, Name string }

var PROVS = []Prov{{"codex", "ChatGPT"}, {"claude", "Claude"}}

var client = &http.Client{Timeout: 30 * time.Second}

func home() string {
	if h, err := os.UserHomeDir(); err == nil {
		return h
	}
	return "."
}

// 사람이 읽는 오류 (사용량 카드에 그대로 나옴)
type userErr string

func (e userErr) Error() string { return string(e) }

// 다시 로그인하면 풀리는 오류 (카드에서 눌러 로그인)
type loginErr string

func (e loginErr) Error() string { return string(e) }

func fetch(id string) Usage {
	var u Usage
	var err error
	switch id {
	case "claude":
		u, err = fetchClaude()
	case "codex":
		u, err = fetchCodex()
	}
	if err != nil {
		var le loginErr
		if errors.As(err, &le) {
			return Usage{Err: string(le), Login: true}
		}
		var ue userErr
		if errors.As(err, &ue) {
			return Usage{Err: string(ue)}
		}
		return Usage{Err: "연결하지 못했어요"}
	}
	if len(u.Wins) == 0 {
		return Usage{Err: "한도 정보가 아직 없어요"}
	}
	u.OK = true
	return u
}

func getJSON(url string, hdr map[string]string, out any) (int, error) {
	req, err := http.NewRequest("GET", url, nil)
	if err != nil {
		return 0, err
	}
	for k, v := range hdr {
		req.Header.Set(k, v)
	}
	res, err := client.Do(req)
	if err != nil {
		return 0, err
	}
	defer res.Body.Close()
	body, err := io.ReadAll(io.LimitReader(res.Body, 1<<20))
	if err != nil {
		return res.StatusCode, err
	}
	if res.StatusCode != 200 {
		return res.StatusCode, fmt.Errorf("http %d", res.StatusCode)
	}
	return 200, json.Unmarshal(body, out)
}

func title(s string) string {
	if s == "" {
		return ""
	}
	return strings.ToUpper(s[:1]) + s[1:]
}

// MARK: Claude — Claude Code 로그인 정보 (%USERPROFILE%\.claude\.credentials.json)

func claudeDir() string {
	if d := os.Getenv("CLAUDE_CONFIG_DIR"); d != "" {
		return d
	}
	return filepath.Join(home(), ".claude")
}

type claudeWin struct {
	Utilization *float64 `json:"utilization"`
	ResetsAt    string   `json:"resets_at"`
}

func parseClaude(b []byte) ([]Win, error) {
	var r struct {
		FiveHour   *claudeWin `json:"five_hour"`
		SevenDay   *claudeWin `json:"seven_day"`
		SevenDayOA *claudeWin `json:"seven_day_oauth_apps"`
	}
	if err := json.Unmarshal(b, &r); err != nil {
		return nil, err
	}
	var wins []Win
	add := func(label string, w *claudeWin) {
		if w == nil || w.Utilization == nil {
			return
		}
		t, _ := time.Parse(time.RFC3339Nano, w.ResetsAt)
		wins = append(wins, Win{label, *w.Utilization, t})
	}
	add("5시간", r.FiveHour)
	if r.SevenDay != nil && r.SevenDay.Utilization != nil {
		add("주간", r.SevenDay)
	} else {
		add("주간", r.SevenDayOA)
	}
	return wins, nil
}

// 만료된 토큰을 Claude Code CLI가 새로 고치게 함 (윈도우판에서 채움). 성공하면 true.
var renewClaude = func() bool { return false }

func fetchClaude() (Usage, error) {
	u, err := fetchClaudeOnce()
	var le loginErr
	if errors.As(err, &le) && string(le) == claudeExpired && renewClaude() {
		return fetchClaudeOnce()
	}
	return u, err
}

const claudeExpired = "만료됐어요 · 눌러서 다시 로그인"

func fetchClaudeOnce() (Usage, error) {
	b, err := os.ReadFile(filepath.Join(claudeDir(), ".credentials.json"))
	if err != nil {
		return Usage{}, loginErr("여기를 눌러 로그인하면 보여요")
	}
	var c struct {
		O *struct {
			Token   string `json:"accessToken"`
			Expires int64  `json:"expiresAt"`
			Sub     string `json:"subscriptionType"`
		} `json:"claudeAiOauth"`
	}
	if json.Unmarshal(b, &c) != nil || c.O == nil || c.O.Token == "" {
		return Usage{}, loginErr("여기를 눌러 로그인하면 보여요")
	}
	if c.O.Expires > 0 && time.UnixMilli(c.O.Expires).Before(time.Now()) {
		return Usage{}, loginErr(claudeExpired)
	}
	var raw json.RawMessage
	code, err := getJSON("https://api.anthropic.com/api/oauth/usage", map[string]string{
		"Authorization":  "Bearer " + c.O.Token,
		"Accept":         "application/json",
		"anthropic-beta": "oauth-2025-04-20",
		"User-Agent":     "claude-code/2.1.0",
	}, &raw)
	if code == 401 || code == 403 {
		return Usage{}, loginErr(claudeExpired)
	}
	if code == 429 {
		return Usage{}, userErr("잠시 뒤에 다시 확인할게요")
	}
	if err != nil {
		return Usage{}, err
	}
	wins, err := parseClaude(raw)
	if err != nil {
		return Usage{}, err
	}
	return Usage{Plan: title(c.O.Sub), Wins: wins}, nil
}

// MARK: ChatGPT — Codex CLI 로그인 정보 (%USERPROFILE%\.codex\auth.json)

func codexDir() string {
	if d := os.Getenv("CODEX_HOME"); d != "" {
		return d
	}
	return filepath.Join(home(), ".codex")
}

type codexWin struct {
	Used    *float64 `json:"used_percent"`
	ResetAt int64    `json:"reset_at"`
	Secs    int64    `json:"limit_window_seconds"`
}

func winLabel(secs int64, def string) string {
	m := secs / 60
	switch {
	case m == 300:
		return "5시간"
	case m == 10080:
		return "주간"
	case m == 1440:
		return "일간"
	case m > 0 && m%1440 == 0:
		return fmt.Sprintf("%d일", m/1440)
	case m > 0 && m%60 == 0:
		return fmt.Sprintf("%d시간", m/60)
	case m > 0:
		return fmt.Sprintf("%d분", m)
	}
	return def
}

func parseCodex(b []byte) (string, []Win, error) {
	var r struct {
		Plan string `json:"plan_type"`
		RL   *struct {
			P *codexWin `json:"primary_window"`
			S *codexWin `json:"secondary_window"`
		} `json:"rate_limit"`
	}
	if err := json.Unmarshal(b, &r); err != nil {
		return "", nil, err
	}
	var wins []Win
	if r.RL != nil {
		for i, w := range []*codexWin{r.RL.P, r.RL.S} {
			if w == nil || w.Used == nil {
				continue
			}
			var t time.Time
			if w.ResetAt > 0 {
				t = time.Unix(w.ResetAt, 0)
			}
			wins = append(wins, Win{winLabel(w.Secs, []string{"세션", "주간"}[i]), *w.Used, t})
		}
	}
	return title(r.Plan), wins, nil
}

// JWT의 만료 시각 (서명은 확인하지 않음: 만료 여부 짐작에만 씀)
func jwtExp(tok string) time.Time {
	p := strings.Split(tok, ".")
	if len(p) < 2 {
		return time.Time{}
	}
	b, err := base64.RawURLEncoding.DecodeString(p[1])
	if err != nil {
		return time.Time{}
	}
	var c struct {
		Exp int64 `json:"exp"`
	}
	if json.Unmarshal(b, &c) != nil || c.Exp <= 0 {
		return time.Time{}
	}
	return time.Unix(c.Exp, 0)
}

func fetchCodex() (Usage, error) {
	b, err := os.ReadFile(filepath.Join(codexDir(), "auth.json"))
	if err != nil {
		return Usage{}, userErr("Codex에 ChatGPT로 로그인하면 보여요")
	}
	var a struct {
		T *struct {
			Access  string `json:"access_token"`
			Account string `json:"account_id"`
		} `json:"tokens"`
	}
	if json.Unmarshal(b, &a) != nil || a.T == nil || a.T.Access == "" {
		return Usage{}, userErr("Codex에 ChatGPT로 로그인하면 보여요")
	}
	if e := jwtExp(a.T.Access); !e.IsZero() && e.Before(time.Now()) {
		return Usage{}, userErr("Codex를 한 번 열면 다시 보여요")
	}
	h := map[string]string{
		"Authorization": "Bearer " + a.T.Access,
		"Accept":        "application/json",
		"User-Agent":    "codex-cli",
	}
	if a.T.Account != "" {
		h["ChatGPT-Account-Id"] = a.T.Account
	}
	var raw json.RawMessage
	code, err := getJSON("https://chatgpt.com/backend-api/wham/usage", h, &raw)
	if code == 401 || code == 403 {
		return Usage{}, userErr("Codex를 한 번 열면 다시 보여요")
	}
	if code == 429 {
		return Usage{}, userErr("잠시 뒤에 다시 확인할게요")
	}
	if err != nil {
		return Usage{}, err
	}
	plan, wins, err := parseCodex(raw)
	if err != nil {
		return Usage{}, err
	}
	return Usage{Plan: plan, Wins: wins}, nil
}

// MARK: 표시용

func weekly(u Usage) *Win {
	for i := 1; i < len(u.Wins); i++ {
		if u.Wins[i].Label == "주간" {
			return &u.Wins[i]
		}
	}
	if len(u.Wins) > 1 {
		return &u.Wins[1]
	}
	return nil
}

var koDays = []string{"일", "월", "화", "수", "목", "금", "토"}

func ampm(t time.Time) string {
	h := t.Hour()
	ap := "오전"
	if h >= 12 {
		ap = "오후"
	}
	h %= 12
	if h == 0 {
		h = 12
	}
	return fmt.Sprintf("%s %d:%02d", ap, h, t.Minute())
}

func resetText(t time.Time) string {
	if t.IsZero() {
		return ""
	}
	t = t.Local()
	n := time.Now()
	if t.YearDay() == n.YearDay() && t.Year() == n.Year() {
		return ampm(t) + " 초기화"
	}
	return fmt.Sprintf("%d/%d(%s) %s", int(t.Month()), t.Day(), koDays[t.Weekday()], ampm(t))
}
