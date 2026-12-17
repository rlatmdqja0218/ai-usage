// 사용량 — 메뉴 막대 항목과 메뉴 안 카드
//
// 모양: 아래가 열린 원(5시간 남은 양) + 틈의 점 4개(주간 남은 양, 점 하나 25%)
// · 메뉴 막대에는 링만. 숫자·초기화 시각은 누르면 열리는 메뉴의 카드에서
// · 카드: 서비스마다 세로 한 칸 (링 → 큰 숫자 → 한 줄 설명), 메뉴 색(밝음·어두움)을 따름
// · 상태 메시지는 아이콘 + 글자, 항목 바로 옆에 조용히. 경고창은 띄우지 않음
// · 칸은 보기 전용: 눌러도 웹으로 이동하지 않음
import AppKit
import ServiceManagement

// MARK: - 크기

let F: CGFloat = 8            // 위쪽 모서리가 화면 끝으로 퍼지는 곡선
let EXP_W: CGFloat = 340
let ROW_H: CGFloat = 56
let M: CGFloat = 14           // 표준 여백
let R_COMPACT: CGFloat = 10
let R_EXP: CGFloat = 24
var BAR_H: CGFloat = 30
let PAD: CGFloat = 12         // 접힌 막대 양옆 여백
let GAP: CGFloat = 22         // 접힌 막대 항목 사이
// 접힌 노치 몸통 폭: 화면 위 베젤의 검은 띠와 맞춤 (메뉴에서 4pt씩 조절)
var bodyW: CGFloat { 200 + CGFloat(defaults.integer(forKey: "bodyAdjust")) }

let USAGE_URL = ["claude": "https://claude.ai/settings/usage", "codex": "https://chatgpt.com/codex/settings/usage"]

// MARK: - 글자 (macOS 기본 스타일: Body 13, Headline 13 Bold, Subheadline 11, Title 2 17, Caption 1 10)

func font(_ s: CGFloat, _ w: NSFont.Weight) -> NSFont { NSFont.monospacedDigitSystemFont(ofSize: s, weight: w) }
// 큰 숫자(5시간 남은 %)만 SF Pro Rounded. 되돌리려면 ROUNDED_NUM = false
let ROUNDED_NUM = true
func numFont(_ s: CGFloat, _ w: NSFont.Weight) -> NSFont {
    let f = font(s, w)
    guard ROUNDED_NUM, let d = f.fontDescriptor.withDesign(.rounded) else { return f }
    return NSFont(descriptor: d, size: s) ?? f
}
let fBody = font(13, .semibold), fBodyHot = numFont(13, .heavy)
let fHead = font(13, .bold), fSub = font(11, .regular)
let fTitle2 = font(17, .regular), fTitle2Hot = font(17, .bold)
let fCap = font(10, .regular)

// MARK: - 색

struct Pal { let label, secondary, track, fill, press, separator: CGColor }
func palette(_ v: NSView) -> Pal {
    var p = Pal(label: .white, secondary: .white, track: .white, fill: .white, press: .white, separator: .white)
    v.effectiveAppearance.performAsCurrentDrawingAppearance {
        p = Pal(label: NSColor.labelColor.cgColor, secondary: NSColor.secondaryLabelColor.cgColor,
                track: NSColor.quaternaryLabelColor.cgColor,
                fill: NSColor.quaternaryLabelColor.cgColor,          // 가리킬 때
                press: NSColor.tertiaryLabelColor.cgColor,           // 누를 때
                separator: NSColor.separatorColor.cgColor)
    }
    return p
}

// MARK: - 그리기 도우미

var drawAlpha: CGFloat = 1
func text(_ s: String, _ f: NSFont, _ c: NSColor, _ x: CGFloat, _ y: CGFloat, maxW: CGFloat = 1000, alpha: CGFloat = 1) {
    guard alpha > 0.01 else { return }
    let col = alpha < 1 ? c.withAlphaComponent(c.alphaComponent * alpha) : c
    NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: col])
        .draw(with: NSRect(x: x, y: y, width: maxW, height: ceil(f.ascender - f.descender + f.leading) + 2),
              options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
}
func width(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }
func topFor(_ f: NSFont, centerAt cy: CGFloat) -> CGFloat { cy - (f.ascender - f.capHeight / 2) }
func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
extension CGFloat { var clamped: CGFloat { Swift.max(0, Swift.min(1, self)) } }

func symbol(_ name: String, _ pt: CGFloat, _ color: NSColor, in rc: CGRect, alpha: CGFloat = 1, rotate: CGFloat = 0, ctx: CGContext? = nil) {
    guard alpha > 0.01, let im = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pt, weight: .regular)
            .applying(.init(paletteColors: [color.withAlphaComponent(color.alphaComponent * alpha)]))) else { return }
    let r = CGRect(x: rc.midX - im.size.width / 2, y: rc.midY - im.size.height / 2, width: im.size.width, height: im.size.height)
    if rotate != 0, let ctx {
        ctx.saveGState()
        ctx.translateBy(x: rc.midX, y: rc.midY); ctx.rotate(by: rotate); ctx.translateBy(x: -rc.midX, y: -rc.midY)
        im.draw(in: r)
        ctx.restoreGState()
    } else { im.draw(in: r) }
}

func pct(_ w: Win) -> String { "\(Int(disp(w.used).rounded()))%" }
/// 숫자 전환에 쓰는 표시 문자열: "codex.0" = 5시간, "codex.1" = 주간
func valueStrings(_ id: String) -> [String: String] {
    guard let u = DATA[id], u.ok else { return [:] }
    var r: [String: String] = [:]
    if let a = u.wins.first { r[id + ".0"] = pct(a) }
    if let w = weekly(u) { r[id + ".1"] = pct(w) }
    return r
}
func isLow(_ w: Win) -> Bool { w.used >= 90 }

// 숫자가 바뀌면 이전 값은 위로 사라지고 새 값이 아래에서 올라옴 (HIG: 숫자 내용 전환)
var trans: [String: (old: String, start: CFTimeInterval)] = [:]
let TRANS_DUR = 0.35

/// 아래가 열린 원 하나 (아이폰 상태 막대처럼): 호 = 5시간, 열린 틈의 점 4개 = 주간(점 하나 25%).
/// 호와 점은 왼쪽에서 오른쪽으로 참. 값이 하나뿐이면 점은 그리지 않음.
let GAP_HALF: CGFloat = .pi * 50 / 180

/// 시동 모션 (자동차 계기판이 시동 걸릴 때처럼). el = 시작부터 지난 초
/// 1) 위의 호가 0%에서 지금 값까지 '지이잉' 차오름: 천천히 출발해 가속하고, 끝에서 아주 부드럽게 멈춤
/// 2) 이어서 아래 점이 하나씩 '띡 띡 띡 띡' 켜짐: 점 하나가 짧게(0.15초) 밝아지며 켜짐
/// 서비스마다 조금씩 늦게 출발. 반환: (호 비율 0~1, 점 단계 0~4: 2.5 = 둘은 켜졌고 셋째가 반쯤 밝아지는 중)
let ARC_DUR = 1.5, DOT_GAP = 0.2, DOT_FADE = 0.15, SWEEP_STAGGER = 0.2
func sweepTotal(_ n: Int) -> Double { ARC_DUR + 3 * DOT_GAP + DOT_FADE + SWEEP_STAGGER * Double(max(0, n - 1)) }
func sweep(_ el: Double, _ i: Int) -> (arc: Double, dots: Double) {
    let e = el - SWEEP_STAGGER * Double(i)
    if e <= 0 { return (0, 0) }
    if e >= ARC_DUR + 3 * DOT_GAP + DOT_FADE { return (1, 4) }
    // 부드러운 출발·도착: smoothstep과 감속형을 섞어 출발은 살짝 부드럽게, 끝은 길게 감속
    let k = min(1, e / ARC_DUR)
    let smooth = k * k * (3 - 2 * k)                    // smoothstep: 양 끝이 부드러움
    let out = 1 - pow(1 - k, 3)                          // 감속형
    let a = smooth * 0.4 + out * 0.6                     // 출발은 살짝 부드럽게, 끝은 길게 감속
    var dots = 0.0
    if e > ARC_DUR {
        for d in 0..<4 { dots += min(1, max(0, (e - ARC_DUR - Double(d) * DOT_GAP) / DOT_FADE)) }
    }
    return (a, dots)
}
var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
func ring(_ ctx: CGContext, _ pal: Pal, cx: CGFloat, cy: CGFloat, size: CGFloat, main: Double?, dots: Double?, logo: CGImage?, dim: Bool, tint: Bool = true, dotLevel: Double = 4) {
    let lw = max(2, size * 0.1), r = size / 2 - lw / 2, c = CGPoint(x: cx, y: cy)
    let a0 = CGFloat.pi / 2 + GAP_HALF, span = 2 * CGFloat.pi - 2 * GAP_HALF
    ctx.setLineWidth(lw); ctx.setLineCap(.round)
    ctx.setStrokeColor(pal.track); ctx.addArc(center: c, radius: r, startAngle: a0, endAngle: a0 + span, clockwise: false); ctx.strokePath()
    if let m = main, m > 0.3 {
        ctx.setStrokeColor(pal.label)
        ctx.addArc(center: c, radius: r, startAngle: a0, endAngle: a0 + span * CGFloat(min(m, 100) / 100), clockwise: false); ctx.strokePath()
    }
    if let d = dots {
        let n = d <= 0.3 ? 0 : min(4, Int((d / 25).rounded(.up)))
        let dr = lw * 0.55
        for i in 0..<4 {
            let ang = CGFloat.pi / 2 + GAP_HALF * (0.6 - 0.4 * CGFloat(i))
            let p = CGPoint(x: cx + cos(ang) * r, y: cy + sin(ang) * r)
            let rc = CGRect(x: p.x - dr, y: p.y - dr, width: dr * 2, height: dr * 2)
            ctx.setFillColor(pal.track); ctx.fillEllipse(in: rc)
            let on = i < n ? min(1, max(0, dotLevel - Double(i))) : 0   // 켜지는 중인 점은 잠깐 밝아지며 켜짐
            if on > 0 {
                ctx.saveGState(); ctx.setAlpha(CGFloat(on))
                ctx.setFillColor(pal.label); ctx.fillEllipse(in: rc)
                ctx.restoreGState()
            }
        }
    }
    if let logo {
        let s = (size * 0.44).rounded()
        ctx.saveGState()
        ctx.translateBy(x: cx - s / 2, y: cy - size * 0.03 + s / 2); ctx.scaleBy(x: 1, y: -1)
        ctx.setAlpha(dim ? 0.4 : 1)
        let rc = CGRect(x: 0, y: 0, width: s, height: s)
        if !tint { ctx.draw(logo, in: rc); ctx.restoreGState(); return }   // 템플릿 그림: 모양(알파)만 쓰므로 칠할 필요 없음
        ctx.beginTransparencyLayer(in: rc, auxiliaryInfo: nil)   // 로고 모양에 라벨 색을 입힘 (밝은 메뉴에서도 보이게)
        ctx.draw(logo, in: rc)
        ctx.setBlendMode(.sourceIn); ctx.setFillColor(pal.label); ctx.fill(rc)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}
/// 짧은 초기화 시각: 오늘이면 "오후 4:52", 아니면 "12/24(목)"
let shortDay: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "ko_KR"); f.dateFormat = "M/d(E)"; return f }()
let shortTime: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "ko_KR"); f.dateFormat = "a h:mm"; return f }()
func shortReset(_ d: Date?) -> String {
    guard let d else { return "" }
    return Calendar.current.isDateInToday(d) ? shortTime.string(from: d) : shortDay.string(from: d)
}
/// 5시간 창: 날짜 대신 초기화되는 시각. 오늘이면 "오후 4:52", 내일이면 "내일 오전 1:30"
func resetClock(_ d: Date?) -> String {
    guard let d else { return "" }
    let c = Calendar.current
    if c.isDateInToday(d) { return shortTime.string(from: d) }
    if c.isDateInTomorrow(d) { return "내일 " + shortTime.string(from: d) }
    return shortReset(d)
}

// MARK: - 위젯

enum Hit: Equatable { case none, refresh, gear, row(Int), header }

final class Widget: NSView {
    var t: CGFloat = 0            // 0 = 접힘, 1 = 펼침
    var gauge: Double = .infinity // 시동 모션이 시작된 뒤 지난 초 (무한 = 끝)
    // 값이 바뀔 때(남은↔사용한, 새 값) 링과 숫자가 이전 값에서 새 값으로 0.25초 동안 옮겨 감
    var morphFrom: [String: Double] = [:], morphK: Double = 1
    var lastShown: [String: Double] = [:], lastIDs: [String] = []
    func morphed(_ key: String, _ to: Double) -> Double {
        guard morphK < 1, let from = morphFrom[key] else { lastShown[key] = to; return to }
        let v = from + (to - from) * morphK
        lastShown[key] = v; return v
    }
    var inMenu = false            // 메뉴 막대형: 메뉴 안 카드로 그림 (검은 바탕·버튼 없음, 메뉴 색을 따름)
    var hover = Hit.none, pressed = Hit.none
    var spin: CGFloat = 0
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // 접힌 크기
    var compactW: CGFloat { F * 2 + max(compactInner + PAD * 2, bodyW) }
    var compactInner: CGFloat {
        let items = visible()
        return items.reduce(0) { $0 + 30 + width(pctText($1), fBodyHot) } + CGFloat(max(0, items.count - 1)) * GAP
    }
    func pctText(_ p: Prov) -> String {
        guard let u = DATA[p.id], u.ok, let w = u.wins.first else { return "–" }
        return pct(w)
    }
    // 펼친 크기와 자리: 서비스마다 세로 한 칸. 링 → 큰 숫자 → 한 줄 설명
    let RING_E: CGFloat = 52
    var expW: CGFloat { max(EXP_W, compactW) }
    var expH: CGFloat { BAR_H + 136 }
    var ox: CGFloat { (bounds.width - expW) / 2 }
    var pad: CGFloat { inMenu ? MenuRow.LEFT : F + M }   // 메뉴 안: 제어 센터 모듈처럼 13pt
    var L: CGFloat { ox + pad }
    var R: CGFloat { ox + expW - pad }
    var colW: CGFloat { (R - L) / CGFloat(max(1, visible().count)) }
    func colCX(_ i: Int) -> CGFloat { L + colW * (CGFloat(i) + 0.5) }
    var ringCY: CGFloat { BAR_H + 6 + RING_E / 2 }
    func rowRect(_ i: Int) -> CGRect { CGRect(x: L + colW * CGFloat(i) + 3, y: BAR_H, width: colW - 6, height: expH - BAR_H - 8) }
    var gearRect: CGRect { CGRect(x: R - 26, y: (BAR_H - 26) / 2, width: 26, height: 26) }
    var refreshRect: CGRect { CGRect(x: R - 26 - 8 - 26, y: (BAR_H - 26) / 2, width: 26, height: 26) }

    func hit(_ p: CGPoint) -> Hit {
        guard t > 0.9 else { return .none }
        if refreshRect.insetBy(dx: -1, dy: -1).contains(p) { return .refresh }
        if gearRect.insetBy(dx: -1, dy: -1).contains(p) { return .gear }
        return p.y < BAR_H ? .header : .none
    }

    var word: String { showLeft ? "남음" : "사용" }
    func caption(_ w: Win) -> String { isLow(w) ? "\(w.label) 곧 소진" : "\(w.label) \(word)" }

    // MARK: 접근성 (HIG Gauges: 현재 값과 범위를 말로)
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        let body = visible().map { p -> String in
            guard let u = DATA[p.id], u.ok else { return "\(p.name), \(DATA[p.id]?.err ?? "불러오는 중")" }
            return ([p.name] + [u.wins.first, weekly(u)].compactMap { $0 }.map { "\($0.label) 100% 중 \(Int(disp($0.used).rounded()))% \(word)\(isLow($0) ? ", 거의 다 씀" : ""), \(resetText($0.reset))" }).joined(separator: ", ")
        }.joined(separator: ". ")
        return "AI 사용 한도. " + body
    }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        [NSAccessibilityCustomAction(name: "지금 새로고침") { refresh(); return true }]
    }

    // MARK: 그리기
    // 메모리: 창 전체를 매 프레임 다시 그리게 두면 macOS가 프레임마다 새 그래픽 버퍼를 만들어
    // 펼치는 순간 50MB까지 오름. 대신 비트맵 하나를 계속 재사용해 그 그림을 레이어에 넣음 (최고치 약 14MB).
    var bmp: CGContext?
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        guard let layer else { return }
        let sc = window?.backingScaleFactor ?? 2
        let w = Int((bounds.width * sc).rounded(.up)), h = Int((bounds.height * sc).rounded(.up))
        guard w > 0, h > 0 else { return }
        if bmp?.width != w || bmp?.height != h {   // 크기가 바뀔 때만 새로 만듦 (접힘·펼침 두 가지)
            bmp = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        }
        guard let c = bmp else { return }
        c.clear(CGRect(x: 0, y: 0, width: w, height: h))
        c.saveGState()
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: sc, y: -sc)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        effectiveAppearance.performAsCurrentDrawingAppearance { paint(c) }
        NSGraphicsContext.restoreGraphicsState()
        c.restoreGState()
        layer.contentsScale = sc
        layer.contentsGravity = .topLeft
        layer.contents = c.makeImage()
    }
    // 확인용 그림(스냅샷)은 일반 그리기 경로를 씀
    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        paint(ctx)
    }

    func paint(_ ctx: CGContext) {
        let pal = palette(self)
        let items = visible()
        lastIDs = items.map(\.id)
        let now = CACurrentMediaTime()
        let cw = compactW, ew = expW
        let w = lerp(cw, ew, t), h = lerp(BAR_H, expH, t)
        let x0 = (bounds.width - w) / 2, x1 = x0 + w
        let r = lerp(R_COMPACT, R_EXP, t)

        // 바탕: 위 양 끝은 화면 끝으로 퍼지고 아래는 둥근 노치
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x0, y: 0))
        ctx.addQuadCurve(to: CGPoint(x: x0 + F, y: F), control: CGPoint(x: x0 + F, y: 0))
        ctx.addLine(to: CGPoint(x: x0 + F, y: h - r))
        ctx.addQuadCurve(to: CGPoint(x: x0 + F + r, y: h), control: CGPoint(x: x0 + F, y: h))
        ctx.addLine(to: CGPoint(x: x1 - F - r, y: h))
        ctx.addQuadCurve(to: CGPoint(x: x1 - F, y: h - r), control: CGPoint(x: x1 - F, y: h))
        ctx.addLine(to: CGPoint(x: x1 - F, y: F))
        ctx.addQuadCurve(to: CGPoint(x: x1, y: 0), control: CGPoint(x: x1 - F, y: 0))
        ctx.closePath()
        if inMenu { ctx.beginPath() } else { ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath() }

        // 새로 나타나는 내용: 접힌 모습이 거의 다 커진 뒤에, 살짝 올라오며 나타남
        let a = ((t - 0.6) / 0.4).clamped
        let dy = (1 - a) * 6

        // 머리줄: 상태(아이콘 + 글자) · 새로고침 · 설정
        if a > 0.01 {
            var icon = "clock", msg = "불러오는 중이에요"
            if busy { icon = "arrow.triangle.2.circlepath"; msg = "새로 확인하는 중…" }
            else if staleFail, let d = lastUpdate { icon = "exclamationmark.triangle"; msg = "업데이트하지 못했어요 · \(ago(d)) 값" }
            else if let d = lastUpdate { msg = ago(d) == "방금" ? "방금 업데이트됨" : "\(ago(d)) 업데이트됨" }
            let cy = BAR_H / 2
            if inMenu {
                // 제어 센터 모듈 머리처럼: 왼쪽에 굵은 제목, 오른쪽에 상태(아이콘 + 글자)
                let tf = NSFont.systemFont(ofSize: 13, weight: .bold)
                text("사용량", tf, .labelColor, L, topFor(tf, centerAt: cy + 2), alpha: a)
                let sf = NSFont.systemFont(ofSize: 11)
                let mw = min(width(msg, sf), R - L - 90)
                text(msg, sf, .secondaryLabelColor, R - mw, topFor(sf, centerAt: cy + 2), maxW: mw + 1, alpha: a)
                symbol(icon, 10, .secondaryLabelColor, in: CGRect(x: R - mw - 17, y: cy + 2 - 7, width: 14, height: 14), alpha: a)
            } else {
            symbol(icon, 10, .secondaryLabelColor, in: CGRect(x: L, y: cy - 7 + dy, width: 14, height: 14), alpha: a)
            text(msg, fCap, .secondaryLabelColor, L + 18, topFor(fCap, centerAt: cy) + dy, maxW: refreshRect.minX - L - 26, alpha: a)
            }
            for (hit, rc, name) in (inMenu ? [] : [(Hit.refresh, refreshRect, "arrow.clockwise"), (.gear, gearRect, "gearshape")]) {
                let on = hover == hit, down = pressed == hit && on
                if on || down {
                    ctx.saveGState(); ctx.setAlpha(a)
                    ctx.setFillColor(down ? pal.press : pal.fill); ctx.fillEllipse(in: rc.offsetBy(dx: 0, dy: dy))
                    ctx.restoreGState()
                }
                let rot: CGFloat = (hit == .refresh && busy) ? spin : 0
                let scale: CGFloat = down ? 0.92 : 1
                let rr = rc.offsetBy(dx: 0, dy: dy).insetBy(dx: rc.width * (1 - scale) / 2, dy: rc.height * (1 - scale) / 2)
                symbol(name, 13, on ? .labelColor : .secondaryLabelColor, in: rr, alpha: a, rotate: rot, ctx: ctx)
            }
        }

        // 칸: 가리키면 동심 모양으로 은은하게, 누르면 한 단계 진하게. 칸 사이엔 짧은 세로 선
        for (i, _) in items.enumerated() {
            if a > 0.01, hover == .row(i) || pressed == .row(i) {
                ctx.saveGState(); ctx.setAlpha(a)
                ctx.setFillColor(pressed == .row(i) && hover == .row(i) ? pal.press : pal.fill)
                ctx.addPath(CGPath(roundedRect: rowRect(i), cornerWidth: R_EXP - M, cornerHeight: R_EXP - M, transform: nil)); ctx.fillPath()
                ctx.restoreGState()
            } else if a > 0.01, i > 0, hover != .row(i - 1) {
                ctx.saveGState(); ctx.setAlpha(a)
                let hp = 1 / max(1, window?.backingScaleFactor ?? 2)
                ctx.setFillColor(pal.separator); ctx.fill(CGRect(x: L + colW * CGFloat(i), y: BAR_H + 18, width: hp, height: expH - BAR_H - 44))
                ctx.restoreGState()
            }
        }

        // 각 서비스: 링과 5시간 숫자는 접힌 자리에서 펼친 자리로 '움직임'
        var cx = (bounds.midX - compactInner / 2).rounded()
        for (i, p) in items.enumerated() {
            let u = DATA[p.id], ok = u?.ok == true
            let w5 = ok ? u!.wins.first : nil, wk = ok ? weekly(u!) : nil
            let ccx = colCX(i)
            let f = sweep(gauge, i)
            let m5 = w5.map { morphed(p.id + ".5", disp($0.used)) }, mw = wk.map { morphed(p.id + ".w", disp($0.used)) }
            // 차오르거나 옮겨 가는 동안은 큰 숫자도 함께 움직임
            let moving = f.arc < 1 || (morphK < 1 && morphFrom[p.id + ".5"] != nil)
            let s = moving && m5 != nil ? "\(Int((m5! * f.arc).rounded()))%" : pctText(p)

            ring(ctx, pal, cx: lerp(cx + 12, ccx, t), cy: lerp(BAR_H / 2, ringCY, t), size: lerp(24, RING_E, t),
                 main: m5.map { $0 * f.arc }, dots: mw, logo: LOGOS[p.id], dim: !ok, dotLevel: f.dots)

            let low = w5.map(isLow) ?? false
            let fsz = lerp(13, 22, t).rounded()   // 정수 크기만: 움직이는 동안 글꼴이 수십 개 만들어져 메모리가 늘지 않게
            let fw: NSFont.Weight = low ? .heavy : .semibold
            let vf = numFont(fsz, fw)
            let expF = numFont(22, fw)
            // 숫자는 먼저 아래로 내려간 뒤 가운데로 모임: 움직이는 중에 링과 겹치지 않게
            let ty = 1 - pow(1 - t, 2), tx = t * t
            let vx = lerp(cx + 30, ccx - width(s, expF) / 2, tx)
            let numTop = ringCY + RING_E / 2 + 6
            let vtop = lerp(topFor(fBody, centerAt: BAR_H / 2), numTop, ty)
            let vAlpha: CGFloat = ok ? 1 : (1 - a)      // 오류면 펼칠 때 '–'는 사라지고 설명이 나타남
            drawValue(p.id + ".0", s, vf, ok ? .labelColor : .secondaryLabelColor, x: vx, top: vtop, alpha: vAlpha, now: now)

            if a > 0.01 {
                let l1 = numTop + 30, l2 = l1 + 16
                func centered(_ str: String, _ f: NSFont, _ c: NSColor, _ y: CGFloat) {
                    let w = min(width(str, f), colW - 12)
                    text(str, f, c, ccx - w / 2, y + dy, maxW: w + 1, alpha: a)
                }
                if ok, let w5 {
                    centered("\(caption(w5)) · \(resetClock(w5.reset))", fCap, .secondaryLabelColor, l1)
                }
                if ok, let wk {
                    // 주간: 값은 라벨 색, 초기화 날짜는 흐리게
                    let v = "주간 \(pct(wk))" + (isLow(wk) ? " 곧 소진" : ""), d = " · \(shortReset(wk.reset))"
                    let vf2 = isLow(wk) ? font(11, .bold) : font(11, .medium)
                    let tw = width(v, vf2) + width(d, fCap)
                    let x = ccx - tw / 2
                    drawValue(p.id + ".1", v, vf2, .labelColor, x: x, top: l2 + dy, alpha: a, now: now)
                    text(d, fCap, .secondaryLabelColor, x + width(v, vf2), l2 + 1 + dy, alpha: a)
                }
                if !ok { // 상태·오류: 아이콘 + 글자 (글자는 라벨 색, 아이콘만 흐리게)
                    // 아이콘은 위, 설명은 가운데 정렬로 두 줄까지 (잘리지 않게)
                    let msg = u == nil ? "불러오는 중이에요" : u!.err
                    symbol(u == nil ? "clock" : "exclamationmark.triangle", 13, .secondaryLabelColor,
                           in: CGRect(x: ccx - 8, y: numTop + 2 + dy, width: 16, height: 18), alpha: a)
                    let ps = NSMutableParagraphStyle(); ps.alignment = .center; ps.lineBreakMode = .byWordWrapping
                    NSAttributedString(string: msg, attributes: [.font: fSub, .foregroundColor: NSColor.labelColor.withAlphaComponent(a), .paragraphStyle: ps])
                        .draw(with: NSRect(x: ccx - colW / 2 + 10, y: numTop + 24 + dy, width: colW - 20, height: 30),
                              options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                }
            }
            cx += 30 + width(s, fBodyHot) + GAP
        }
    }

    func drawValue(_ key: String, _ s: String, _ f: NSFont, _ c: NSColor, x: CGFloat, top: CGFloat, alpha: CGFloat, now: CFTimeInterval) {
        if let tr = trans[key], tr.old != s {
            let k = CGFloat(min(1, (now - tr.start) / TRANS_DUR)), e = 1 - pow(1 - k, 3)
            text(tr.old, f, c, x, top - 6 * e, alpha: alpha * (1 - e))
            text(s, f, c, x, top + 6 * (1 - e), alpha: alpha * e)
        } else { text(s, f, c, x, top, alpha: alpha) }
    }

}

func ago(_ d: Date) -> String {
    let s = Date().timeIntervalSince(d)
    return s < 60 ? "방금" : s < 3600 ? "\(Int(s / 60))분 전" : "\(Int(s / 3600))시간 전"
}

// MARK: - 창과 동작

/// 짧은 전환 도우미 (메뉴가 열려 있는 동안에도 돌도록 .common 모드). step(0→1, 양 끝이 부드러운 값)
final class Tween {
    private var timer: Timer?
    func run(_ dur: Double, _ step: @escaping (Double) -> Void) {
        timer?.invalidate()
        if reduceMotion { step(1); return }
        let t0 = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            let k = min(1, (CACurrentMediaTime() - t0) / dur)
            step(k < 0.5 ? 4 * k * k * k : 1 - pow(-2 * k + 2, 3) / 2)   // ease-in-out
            if k >= 1 { self?.timer?.invalidate(); self?.timer = nil }
        }
        RunLoop.main.add(t, forMode: .common); timer = t
        step(0)
    }
}
/// 레이어 내용을 짧게 겹쳐 바꿈 (끊기지 않게). 자주 누르는 것이라 움직임 없이 흐림만, 0.15초
func crossfade(_ v: NSView?, _ dur: Double = 0.15) {
    guard let l = v?.layer, !reduceMotion else { return }
    let t = CATransition(); t.type = .fade; t.duration = dur
    t.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    l.add(t, forKey: "fade")
}

/// 눌러도 메뉴가 닫히지 않는 메뉴 한 줄. 모양은 macOS 제어 센터(사운드 등) 모듈을 따름:
/// · 왼쪽 여백 13pt, 13pt 글꼴. 가리키면 옅은 회색 둥근 바탕(파란 강조 없음), 글자색은 그대로
/// · 머리글: 13pt 굵게, 보조 색 · 서비스 줄: 32pt 높이, 26pt 둥근 아이콘(켜짐 = 채운 원), 오른쪽에 값
/// · 고르기 줄: 체크 칸 + 글자 · 켜고 끄기 줄: 오른쪽 스위치 · 하위 메뉴 줄: 오른쪽 꺾쇠
final class MenuRow: NSView {
    enum Kind { case action, header, option, service, toggle, submenu }
    // 상태가 바뀌면 0.15초 동안 겹쳐 바뀜 (체크가 '툭' 나타나지 않게)
    var title: String { didSet { if title != oldValue { changed() } } }
    var checked: Bool? { didSet { if checked != oldValue { changed() } } }   // 고르기 줄: 체크 / 서비스·스위치: 켜짐
    var enabled = true { didSet { if enabled != oldValue { changed() } } }
    var detail = "" { didSet { if detail != oldValue { changed() } } }      // 오른쪽 보조 글 (서비스 값)
    var key = ""                                            // 오른쪽에 보이는 단축키 (예: "⌘R")
    var logo: CGImage?                                      // 서비스 줄의 로고
    var closes = false                                      // 종료처럼 누르면 메뉴를 닫아야 하는 줄
    var onClick: ((MenuRow) -> Void)?
    let kind: Kind
    var knob: CGFloat = 0                                   // 스위치 손잡이 자리 (0 = 꺼짐, 1 = 켜짐), 0.15초 동안 미끄러짐
    let knobTween = Tween()
    static let LEFT: CGFloat = 13, TEXT_X: CGFloat = 32, CHECK_X: CGFloat = 14, RIGHT: CGFloat = 13, ICON: CGFloat = 26
    static func height(_ k: Kind) -> CGFloat { k == .service ? 32 : 24 }
    init(_ title: String, kind: Kind = .action, checked: Bool? = nil) {
        self.title = title; self.kind = kind; self.checked = checked
        super.init(frame: NSRect(x: 0, y: 0, width: EXP_W, height: MenuRow.height(kind)))
        knob = checked == true ? 1 : 0
        autoresizingMask = .width
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(kind == .header ? .staticText : kind == .option ? .radioButton : (kind == .service || kind == .toggle) ? .checkBox : .button)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    func changed() {
        if kind == .toggle {   // 스위치는 겹치기 대신 손잡이가 미끄러짐
            let to: CGFloat = checked == true ? 1 : 0, from = knob
            if window == nil { knob = to } else { knobTween.run(0.15) { [weak self] k in self?.knob = from + (to - from) * k; self?.needsDisplay = true } }
        } else if window != nil { crossfade(self) }
        needsDisplay = true
    }
    var lit: Bool { kind != .header && enabled && (enclosingMenuItem?.isHighlighted ?? false) }
    override func accessibilityLabel() -> String? { detail.isEmpty ? title : "\(title), \(detail)" }
    override func accessibilityValue() -> Any? { checked.map { $0 ? 1 : 0 } }
    override func accessibilityPerformPress() -> Bool { fire(); return true }

    var dark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let f = NSFont.menuFont(ofSize: 13), H = bounds.height
        if lit {   // 제어 센터처럼 옅은 회색 둥근 바탕
            NSColor.labelColor.withAlphaComponent(dark ? 0.1 : 0.07).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: kind == .service ? 1 : 0), xRadius: 7, yRadius: 7).fill()
        }
        func draw(_ str: String, _ font: NSFont, _ color: NSColor, x: CGFloat, right: Bool = false) -> CGFloat {
            let sz = (str as NSString).size(withAttributes: [.font: font])
            let px = right ? x - sz.width : x
            (str as NSString).draw(at: NSPoint(x: px, y: (H - sz.height) / 2), withAttributes: [.font: font, .foregroundColor: color])
            return sz.width
        }
        let fg: NSColor = !enabled ? .tertiaryLabelColor : .labelColor
        var right = bounds.width - MenuRow.RIGHT
        switch kind {
        case .header:
            _ = draw(title, NSFont.systemFont(ofSize: 13, weight: .semibold), .secondaryLabelColor, x: MenuRow.LEFT)
            return
        case .option:
            if checked == true { _ = draw("✓", f, fg, x: MenuRow.CHECK_X) }
            _ = draw(title, f, fg, x: MenuRow.TEXT_X)
        case .service:
            let on = checked == true, d = MenuRow.ICON
            let rc = CGRect(x: MenuRow.LEFT, y: (H - d) / 2, width: d, height: d)
            // 켜짐: 라벨 색으로 채운 원 + 반대색 로고 / 꺼짐: 옅은 원 + 라벨 색 로고 (색 없이 명암으로만)
            ctx.setFillColor((on ? NSColor.labelColor : NSColor.labelColor.withAlphaComponent(dark ? 0.14 : 0.1)).cgColor)
            ctx.fillEllipse(in: rc)
            if let logo {
                let ls: CGFloat = 14, lr = CGRect(x: rc.midX - ls / 2, y: rc.midY - ls / 2, width: ls, height: ls)
                ctx.saveGState()
                ctx.translateBy(x: 0, y: lr.midY * 2); ctx.scaleBy(x: 1, y: -1)   // 뒤집힌 좌표에서 그림이 거꾸로 서지 않게
                ctx.clip(to: lr, mask: logo)
                ctx.setFillColor(on ? (dark ? CGColor(gray: 0, alpha: 0.9) : CGColor(gray: 1, alpha: 1)) : NSColor.labelColor.withAlphaComponent(0.85).cgColor)
                ctx.fill(lr)
                ctx.restoreGState()
            }
            _ = draw(title, f, fg, x: MenuRow.LEFT + d + 8)
            if !detail.isEmpty { _ = draw(detail, f, .secondaryLabelColor, x: right, right: true) }
        case .toggle:
            _ = draw(title, f, fg, x: MenuRow.LEFT)
            // 스위치: 26×15, 켜짐 = 라벨 색 바탕, 손잡이는 흰색
            let sw = CGRect(x: right - 26, y: (H - 15) / 2, width: 26, height: 15)
            let on = NSColor.labelColor, off = NSColor.labelColor.withAlphaComponent(dark ? 0.2 : 0.12)
            ctx.setFillColor((knob > 0.5 ? on : off).cgColor)
            ctx.addPath(CGPath(roundedRect: sw, cornerWidth: 7.5, cornerHeight: 7.5, transform: nil)); ctx.fillPath()
            let kx = sw.minX + 1.5 + (sw.width - 15) * knob
            ctx.setShadow(offset: .zero, blur: 1.5, color: CGColor(gray: 0, alpha: 0.3))
            ctx.setFillColor(knob > 0.5 && !dark ? CGColor(gray: 1, alpha: 1) : (knob > 0.5 ? CGColor(gray: 0.12, alpha: 1) : CGColor(gray: 1, alpha: 1)))
            ctx.fillEllipse(in: CGRect(x: kx, y: sw.minY + 1.5, width: 12, height: 12))
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
        case .submenu:
            _ = draw(title, f, fg, x: MenuRow.LEFT)
            if !detail.isEmpty { right -= 16 }
            symbol("chevron.right", 11, .secondaryLabelColor, in: CGRect(x: bounds.width - MenuRow.RIGHT - 10, y: (H - 12) / 2, width: 10, height: 12))
            if !detail.isEmpty { _ = draw(detail, f, .secondaryLabelColor, x: right, right: true) }
        case .action:
            _ = draw(title, f, fg, x: MenuRow.LEFT)
            if !key.isEmpty { _ = draw(key, f, .tertiaryLabelColor, x: right, right: true) }
        }
    }
    override func mouseUp(with e: NSEvent) {
        if bounds.contains(convert(e.locationInWindow, from: nil)) { fire() }
    }
    func fire() {
        guard kind != .header, kind != .submenu, enabled else { return }
        if closes { enclosingMenuItem?.menu?.cancelTracking() }
        onClick?(self)
    }
}

var controller: Controller?

/// 메뉴 막대 항목: 와이파이·배터리 왼쪽에 링만(서비스마다 하나). 누르면 펼친 카드 + 설정이 담긴 메뉴.
final class Controller: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    let statusItem: NSStatusItem
    let card: Widget = { let w = Widget(); w.inMenu = true; w.t = 1; return w }()
    var refreshTimer: Timer?
    var barGauge: Double = .infinity, introDone = false, anim: Timer?, animStart: CFTimeInterval = 0, animBar = false
    let MB_POS = 290   // 처음 켤 때 자리: 오른쪽 끝에서 잰 거리 (와이파이 바로 왼쪽). 그 뒤엔 ⌘ 끌기로 옮긴 자리를 시스템이 기억

    override init() {
        let posKey = "NSStatusItem Preferred Position AILimit"
        if defaults.object(forKey: posKey) == nil { defaults.set(Double(MB_POS), forKey: posKey) }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        statusItem.autosaveName = "AILimit"
        statusItem.menu = menu
        menu.delegate = self
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        updateStatusItem()
        schedule()
        refresh()
        fixLoginItem()
    }

    /// 앱 이름(경로)이 바뀌어도 '로그인 시 자동 실행'이 이어지게: 사용자가 켜 둔 상태(loginWanted)를 기억해 두고,
    /// 켜 두었는데 시스템에 새 앱이 등록되어 있지 않으면 다시 등록
    func fixLoginItem() {
        guard defaults.bool(forKey: "loginWanted"), SMAppService.mainApp.status != .enabled else { return }
        try? SMAppService.mainApp.unregister()   // 예전 이름으로 남은 등록이 있으면 먼저 지움
        try? SMAppService.mainApp.register()   // 예전 등록이 시스템 설정에 남아 있으면 거절되고, 지운 뒤 다음 실행 때 다시 시도
    }

    func kick() { card.needsDisplay = true; syncRows() }
    func dataChanged(_ before: [String: String]) {
        // 처음 값이 들어오면 메뉴 막대 링에 시동 모션 (그 전엔 빈 링만 보임)
        if !introDone, visible().contains(where: { DATA[$0.id]?.ok == true }) { introDone = true; startSweep(bar: true) }
        smoothCard()
        if !animBar { crossfade(statusItem.button, 0.2) }   // 메뉴 막대 링도 겹쳐 바뀜
        updateStatusItem(); syncRows()
    }

    /// 메뉴가 열려 있을 때 카드가 '툭' 바뀌지 않게:
    /// 보이는 서비스가 같으면 링·숫자를 이전 값에서 새 값으로 옮기고, 서비스 칸이 바뀌면 카드 전체를 겹쳐 바꿈
    let cardTween = Tween()
    func smoothCard() {
        guard card.window != nil, !reduceMotion else { card.needsDisplay = true; return }
        if visible().map(\.id) != card.lastIDs {
            crossfade(card, 0.2); card.needsDisplay = true; return
        }
        card.morphFrom = card.lastShown
        cardTween.run(0.25) { [weak self] k in
            guard let c = self?.card else { return }
            c.morphK = k; c.needsDisplay = true
        }
    }

    /// 시동 모션 시작: 앱을 켜고 처음 값이 들어올 때 한 번만, 메뉴 막대 링에서. 메뉴 카드는 언제나 값이 다 찬 상태로 보임. 메뉴가 열려 있는 동안에도 돌도록 .common 모드에 붙임
    func startSweep(bar: Bool) {
        if reduceMotion { barGauge = .infinity; return }   // 동작 줄이기: 바로 최종 값
        animBar = bar
        if bar { barGauge = 0 }
        animStart = CACurrentMediaTime()
        anim?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        anim = t
    }
    func tick() {
        let el = CACurrentMediaTime() - animStart, done = el >= sweepTotal(visible().count)
        if animBar { barGauge = done ? .infinity : el; updateStatusItem() }
        if done {
            anim?.invalidate(); anim = nil; animBar = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
        }
    }

    /// 아이콘: 링만. 원 = 5시간 남은 양, 아래 점 4개 = 주간 남은 양.
    /// 값이 바뀔 때 한 번만 비트맵으로 그려 둠. 템플릿 그림이라 메뉴 막대 색(밝음·어두움)을 시스템이 맞춰 줌
    func updateStatusItem() {
        guard let b = statusItem.button else { return }
        let items = visible()
        let ring_: CGFloat = 18, between: CGFloat = 19.5   // 옆 아이콘들과 같은 크기(약 18pt)·간격(가장자리 사이 약 20pt, 실제 메뉴 막대에서 잰 값)
        let sc: CGFloat = 2, W = CGFloat(max(1, items.count)) * ring_ + CGFloat(max(0, items.count - 1)) * between, H: CGFloat = 22
        guard let ctx = CGContext(data: nil, width: Int(W * sc), height: Int(H * sc), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.translateBy(x: 0, y: H * sc); ctx.scaleBy(x: sc, y: -sc)
        let pal = Pal(label: CGColor(gray: 0, alpha: 1), secondary: CGColor(gray: 0, alpha: 0.6), track: CGColor(gray: 0, alpha: 0.25),
                      fill: .clear, press: .clear, separator: .clear)
        var x: CGFloat = 0
        for (i, p) in items.enumerated() {
            let u = DATA[p.id], ok = u?.ok == true
            let w5 = ok ? u!.wins.first : nil, wk = ok ? weekly(u!) : nil
            let f = sweep(barGauge, i)
            ring(ctx, pal, cx: x + ring_ / 2, cy: H / 2, size: ring_, main: w5.map { disp($0.used) * f.arc }, dots: wk.map { disp($0.used) },
                 logo: LOGOS[p.id], dim: !ok, tint: false, dotLevel: f.dots)
            x += ring_ + between
        }
        guard let cg = ctx.makeImage() else { return }
        let img = NSImage(cgImage: cg, size: NSSize(width: W, height: H))
        img.isTemplate = true
        b.image = img
        if barGauge.isFinite { return }   // 모션 중에는 그림만 바꿈 (말풍선·읽기 글은 끝난 뒤 한 번)
        let label = card.accessibilityLabel()
        b.setAccessibilityLabel(label)   // 숫자는 화면엔 없지만 VoiceOver는 읽어 줌
        b.toolTip = label
    }

    func schedule() {
        refreshTimer?.invalidate()
        let t = Timer(timeInterval: TimeInterval(everyMin * 60), repeats: true) { _ in refresh() }
        t.tolerance = 20
        RunLoop.main.add(t, forMode: .common)
        refreshTimer = t
    }
    @objc func wake() { schedule(); refresh() }
    @objc func sleep() { refreshTimer?.invalidate(); refreshTimer = nil }

    // 메뉴 줄들: 눌러도 메뉴가 닫히지 않고 그 자리에서 바뀜 (종료·CodexBar 설치만 닫힘)
    var refreshRow: MenuRow?, provRows: [(Int, MenuRow)] = [], leftRows: [MenuRow] = [], loginRow: MenuRow?

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ r: MenuRow, key: String = "", sel: Selector? = nil, to menu: NSMenu? = nil) {
            let i = NSMenuItem(title: r.title, action: sel, keyEquivalent: key); i.target = self; i.view = r
            if !key.isEmpty { r.key = "⌘" + key.uppercased() }   // 단축키는 메뉴가 열려 있을 때 ⌘R·⌘Q로도 동작
            (menu ?? m).addItem(i)
        }
        card.frame = NSRect(x: 0, y: 0, width: card.expW, height: card.expH - 8)
        card.needsDisplay = true
        let ci = NSMenuItem(); ci.view = card; m.addItem(ci)
        m.addItem(.separator())
        if noCLI {   // 값을 가져올 CodexBar가 없을 때: 설치 페이지로 바로 가는 항목을 맨 위에
            let r = MenuRow("CodexBar 설치하기…"); r.closes = true; r.onClick = { [weak self] _ in self?.installCodexBar() }; add(r)
            add(MenuRow("설치하고 이 메뉴를 다시 열면 바로 보여요", kind: .header))
            m.addItem(.separator())
        }
        // 표시할 서비스: 제어 센터의 '출력' 기기 줄처럼 둥근 아이콘 + 이름 + 오른쪽 값. 누르면 켜고 끔
        add(MenuRow("표시할 서비스", kind: .header))
        provRows = []
        for (i, p) in PROVS.enumerated() where available(p) {
            let r = MenuRow(p.name, kind: .service, checked: isOn(p.id)); r.logo = LOGOS[p.id]
            r.onClick = { [weak self] _ in self?.toggleProv(i) }
            provRows.append((i, r)); add(r)
        }
        m.addItem(.separator())
        add(MenuRow("숫자 표시", kind: .header))
        leftRows = [MenuRow("남은 %", kind: .option, checked: showLeft), MenuRow("사용한 %", kind: .option, checked: !showLeft)]
        for (k, r) in leftRows.enumerated() { r.onClick = { [weak self] _ in self?.setLeft(k == 0) }; add(r) }
        m.addItem(.separator())
        // 새로고침 간격: 옆으로 펼쳐지는 하위 메뉴. 골라도 메뉴는 닫히지 않고 체크만 옮겨 감
        let sub = NSMenu(), opts = [1, 2, 5, 10]
        var everyRows: [MenuRow] = []
        let ev = MenuRow("새로고침 간격", kind: .submenu); ev.detail = "\(everyMin)분"
        for n in opts {
            let r = MenuRow("\(n)분마다", kind: .option, checked: everyMin == n)
            r.frame.size.width = 130
            r.onClick = { [weak self] _ in
                everyMin = n; self?.schedule(); ev.detail = "\(n)분"
                for (k, o) in everyRows.enumerated() { o.checked = opts[k] == n }
            }
            everyRows.append(r); add(r, to: sub)
        }
        let si = NSMenuItem(title: ev.title, action: nil, keyEquivalent: ""); si.view = ev; si.submenu = sub; m.addItem(si)
        let lr = MenuRow("로그인 시 자동 실행", kind: .toggle, checked: SMAppService.mainApp.status == .enabled)
        lr.onClick = { [weak self] r in self?.toggleLogin(); r.checked = SMAppService.mainApp.status == .enabled }
        loginRow = lr; add(lr)
        m.addItem(.separator())
        let rr = MenuRow(busy ? "새로 확인하는 중…" : "지금 새로고침"); rr.enabled = !busy
        rr.onClick = { _ in refresh() }
        refreshRow = rr; add(rr, key: "r", sel: #selector(doRefresh))
        let q = MenuRow("사용량 종료"); q.closes = true; q.onClick = { _ in NSApp.terminate(nil) }
        add(q, key: "q", sel: #selector(quit))
        syncRows()
    }
    /// 메뉴가 열린 채로 값이 바뀌면 줄 모양만 다시 맞춤
    func syncRows() {
        refreshRow?.title = busy ? "새로 확인하는 중…" : "지금 새로고침"; refreshRow?.enabled = !busy
        let shown = visible().count
        for (i, r) in provRows {
            let p = PROVS[i], on = isOn(p.id)
            r.checked = on
            // 오른쪽 값: 제어 센터의 배터리 %처럼 5시간 값만 조용히
            if on, let u = DATA[p.id], u.ok, let w = u.wins.first { r.detail = pct(w) } else { r.detail = on ? "" : "꺼짐" }
            r.enabled = !(on && shown <= 1)   // 마지막 하나는 끌 수 없음
            r.toolTip = r.enabled ? nil : "하나는 켜 두어야 해요"
        }
        leftRows.first?.checked = showLeft; leftRows.last?.checked = !showLeft
    }
    // 메뉴를 닫으면 메뉴를 그리는 동안 잠깐 쓴 메모리를 시스템에 돌려줌
    func menuDidClose(_ m: NSMenu) {
        // 닫힌 메뉴의 줄·카드 그림을 버림 (다음에 열 때 menuNeedsUpdate가 다시 만듦)
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.menuOpen else { return }
            m.removeAllItems()
            self.refreshRow = nil; self.provRows = []; self.leftRows = []; self.loginRow = nil
            self.card.bmp = nil; self.card.layer?.contents = nil
        }
        menuOpen = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
    }
    // 메뉴를 열 때 CodexBar가 없던 상태면 다시 찾아봄 (설치 직후 바로 보이게)
    var menuOpen = false
    func menuWillOpen(_ m: NSMenu) {
        menuOpen = true
        if noCLI { refresh() }
    }
    @objc func installCodexBar() { NSWorkspace.shared.open(CODEXBAR_URL) }
    @objc func doRefresh() { refresh() }
    func setLeft(_ left: Bool) { showLeft = left; dataChanged([:]) }
    func toggleProv(_ i: Int) {
        let p = PROVS[i], on = !isOn(p.id)
        if !on && visible().count <= 1 { return }
        setOn(p.id, on)
        dataChanged([:])
        if on { refresh() }   // 다시 켜면 바로 새 값 확인
    }
    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister(); defaults.set(false, forKey: "loginWanted") }
            else { try SMAppService.mainApp.register(); defaults.set(true, forKey: "loginWanted") }
        }
        catch { let a = NSAlert(); a.messageText = "자동 실행을 바꾸지 못했어요"; a.informativeText = error.localizedDescription; a.runModal() }
    }
    @objc func quit() { NSApp.terminate(nil) }
}

// MARK: - 시작

func start() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    for (id, path) in LOGO { LOGOS[id] = bakeLogo(path) }
    if let out = ProcessInfo.processInfo.environment["AILIMIT_SNAP"] { snapshot(out); exit(0) }
    controller = Controller()
    app.run()
}

// 확인용 그림: 접힘 · 움직이는 중간 · 펼침(행 가리킴) · 펼침(오류·새로고침 중)
func snapshot(_ out: String) {
    let now = Date()
    lastUpdate = now.addingTimeInterval(-180)
    let ok: [String: Usage] = [
        "codex": Usage(ok: true, plan: "Plus", wins: [Win(label: "5시간", used: 7, reset: now.addingTimeInterval(5000)), Win(label: "주간", used: 1, reset: now.addingTimeInterval(600000))]),
        "claude": Usage(ok: true, plan: "Pro", wins: [Win(label: "5시간", used: 92, reset: now.addingTimeInterval(9000)), Win(label: "주간", used: 21, reset: now.addingTimeInterval(300000))])]
    // 메뉴 줄 (밝은·어두운)
    for (n, ap) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
        let rows = [MenuRow("표시할 서비스", kind: .header), MenuRow("ChatGPT", kind: .service, checked: true), MenuRow("Claude", kind: .service, checked: false),
                    MenuRow("숫자 표시", kind: .header), MenuRow("남은 %", kind: .option, checked: true), MenuRow("사용한 %", kind: .option, checked: false),
                    MenuRow("새로고침 간격", kind: .submenu), MenuRow("로그인 시 자동 실행", kind: .toggle, checked: true), MenuRow("지금 새로고침"), MenuRow("사용량 종료")]
        rows[1].logo = LOGOS["codex"]; rows[2].logo = LOGOS["claude"]; rows[1].detail = "93%"; rows[2].detail = "꺼짐"
        rows[6].detail = "2분"; rows[8].key = "⌘R"; rows[9].key = "⌘Q"
        let rowsH = rows.reduce(0) { $0 + $1.frame.height }
        let box = NSView(frame: NSRect(x: 0, y: 0, width: EXP_W, height: rowsH))
        box.appearance = NSAppearance(named: ap); box.wantsLayer = true
        box.layer?.backgroundColor = (n == 0 ? NSColor(white: 0.93, alpha: 1) : NSColor(white: 0.17, alpha: 1)).cgColor
        var y = rowsH
        for r in rows { y -= r.frame.height; r.frame.origin.y = y; box.addSubview(r) }
        let rep = box.bitmapImageRepForCachingDisplay(in: box.bounds)!
        box.cacheDisplay(in: box.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "rows\(n).png"))
    }
    // 메뉴 안 카드 (밝은·어두운 메뉴) + 메뉴 막대 아이콘
    let cases: [[String: Usage]] = [ok, ["codex": Usage(ok: false, err: "CodexBar가 필요해요"), "claude": Usage(ok: false, err: "CodexBar가 필요해요")]]
    busy = false
    for (n, (ap, bg, d)) in [(NSAppearance.Name.aqua, CGColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1), 0), (.darkAqua, CGColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1), 0), (.darkAqua, CGColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1), 1)].enumerated() {
        DATA = cases[d]
        let v = Widget(); v.inMenu = true; v.t = 1; v.appearance = NSAppearance(named: ap)
        v.frame = NSRect(x: 0, y: 0, width: v.expW, height: v.expH - 8)
        let sc: CGFloat = 2, W = Int(v.bounds.width * sc), H = Int(v.bounds.height * sc)
        let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(bg); c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: W, height: H), cornerWidth: 24, cornerHeight: 24, transform: nil)); c.fillPath()
        c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: sc, y: -sc)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        v.effectiveAppearance.performAsCurrentDrawingAppearance { v.paint(c) }
        NSGraphicsContext.restoreGraphicsState()
        try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "card\(n).png"))
    }
}
