// AI 한도 — 노치 위젯의 화면과 동작
//
// 모양: 아래가 열린 원(5시간) + 틈의 점 4개(주간), 펼치면 서비스마다 세로 한 칸
// 설계 기준 (Apple HIG, Live Activities·Dynamic Island 항목을 노치에 맞게 옮김)
// · 펼친 모습은 접힌 모습을 키운 것: 같은 링과 숫자가 새 자리로 움직이고, 새 정보만 나타남
// · 바깥 모서리와 안쪽 모양이 동심: 펼친 아래 모서리 24pt − 여백 14pt = 안쪽 강조 모양 10pt
// · 배경은 하드웨어처럼 검정 불투명, 글자와 게이지는 시스템 라벨 색 (다크·고대비 다크)
// · 움직임은 짧게(열기 0.30초, 닫기 0.20초), 언제든 되돌릴 수 있고, 동작 줄이기면 즉시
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
func ring(_ ctx: CGContext, _ pal: Pal, cx: CGFloat, cy: CGFloat, size: CGFloat, main: Double?, dots: Double?, logo: CGImage?, dim: Bool, tint: Bool = true) {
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
            ctx.setFillColor(i < n ? pal.label : pal.track)
            ctx.fillEllipse(in: CGRect(x: p.x - dr, y: p.y - dr, width: dr * 2, height: dr * 2))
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

// MARK: - 위젯

enum Hit: Equatable { case none, refresh, gear, row(Int), header }

final class Widget: NSView {
    var t: CGFloat = 0            // 0 = 접힘, 1 = 펼침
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
    var L: CGFloat { ox + F + M }
    var R: CGFloat { ox + expW - F - M }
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
        [NSAccessibilityCustomAction(name: "지금 새로고침") { refresh(); return true },
         NSAccessibilityCustomAction(name: "설정 메뉴 열기") { [weak self] in
             guard let self else { return false }
             controller?.popMenuAt(self, CGPoint(x: self.gearRect.midX, y: self.gearRect.maxY)); return true }]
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
            symbol(icon, 10, .secondaryLabelColor, in: CGRect(x: L, y: cy - 7 + dy, width: 14, height: 14), alpha: a)
            text(msg, fCap, .secondaryLabelColor, L + 18, topFor(fCap, centerAt: cy) + dy, maxW: refreshRect.minX - L - 26, alpha: a)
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
            let s = pctText(p)

            ring(ctx, pal, cx: lerp(cx + 12, ccx, t), cy: lerp(BAR_H / 2, ringCY, t), size: lerp(24, RING_E, t),
                 main: w5.map { disp($0.used) }, dots: wk.map { disp($0.used) }, logo: LOGOS[p.id], dim: !ok)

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
                    centered("\(caption(w5)) · \(shortReset(w5.reset))", fCap, .secondaryLabelColor, l1)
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

    // MARK: 마우스
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    func setHover(_ h: Hit) {
        guard h != hover else { return }
        hover = h
        switch h {
        case .refresh: toolTip = "지금 새로고침"
        case .gear: toolTip = "설정"
        case .row(let i): toolTip = "\(visible()[i].name) 사용량 페이지 열기"
        default: toolTip = nil
        }
        needsDisplay = true
    }
    override func mouseEntered(with e: NSEvent) { controller?.hover(true) }
    override func mouseExited(with e: NSEvent) { setHover(.none); controller?.hover(false) }
    override func mouseMoved(with e: NSEvent) { setHover(hit(convert(e.locationInWindow, from: nil))) }
    override func mouseDown(with e: NSEvent) {
        if t < 0.5 { controller?.pin(); return }           // 접힌 노치를 누르면 펼친 채로 고정
        pressed = hit(convert(e.locationInWindow, from: nil)); needsDisplay = true
    }
    override func mouseDragged(with e: NSEvent) { setHover(hit(convert(e.locationInWindow, from: nil))) }
    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil), h = hit(p), was = pressed
        pressed = .none; needsDisplay = true
        guard h == was else { return }                     // 누른 곳에서 뗐을 때만 실행
        switch h {
        case .refresh: refresh()
        case .gear: controller?.popMenuAt(self, CGPoint(x: gearRect.midX, y: gearRect.maxY + 4))
        case .row(let i): if let s = USAGE_URL[visible()[i].id], let u = URL(string: s) { NSWorkspace.shared.open(u) }
        case .header: controller?.unpin()
        case .none: break
        }
    }
    override func rightMouseDown(with e: NSEvent) { controller?.popMenu(e, self) }
}

func ago(_ d: Date) -> String {
    let s = Date().timeIntervalSince(d)
    return s < 60 ? "방금" : s < 3600 ? "\(Int(s / 60))분 전" : "\(Int(s / 3600))시간 전"
}

// MARK: - 창과 동작

var widget: Widget?
var controller: Controller?

final class Controller: NSObject, NSMenuDelegate {
    let panel: NSPanel
    let view = Widget()
    var expanded = false, pinned = false
    var from: CGFloat = 0, to: CGFloat = 0, animStart: CFTimeInterval = 0, animDur: CFTimeInterval = 0
    var animating = false
    var ticker: Timer?
    var lastTick: CFTimeInterval = 0
    var expandWork: DispatchWorkItem?, collapseWork: DispatchWorkItem?
    var outsideMonitor: Any?
    var refreshTimer: Timer?
    let menu = NSMenu()
    // 표시 방식: 노치형(기본) · 메뉴 막대형(다른 메뉴 막대 아이콘처럼 옆에 뜸, 누르면 카드가 담긴 메뉴)
    var menuBarMode: Bool { defaults.string(forKey: "displayMode") == "menubar" }
    var statusItem: NSStatusItem?
    let MB_POS = 290   // 오른쪽 끝에서 잰 자리: 와이파이 바로 왼쪽
    let card: Widget = { let w = Widget(); w.inMenu = true; w.t = 1; return w }()
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    override init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]   // 기본: 미션 컨트롤(F3)에서 시스템이 숨김
        panel.hidesOnDeactivate = false; panel.isMovable = false
        panel.contentView = view
        view.wantsLayer = true
        view.layerContentsRedrawPolicy = .onSetNeedsDisplay
        widget = view
        menu.delegate = self
        applyAppearance()
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(applyAppearance), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        ws.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(relayoutSel), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // 화면(스페이스)이나 앞쪽 앱이 바뀌면, 전체 화면 앱 위인지 다시 확인
        ws.addObserver(self, selector: #selector(checkFullScreen), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        ws.addObserver(self, selector: #selector(checkFullScreen), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        // 손쉬운 사용 권한이 바뀌거나 Dock이 다시 켜지면 미션 컨트롤 감지를 다시 연결
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(axChanged), name: NSNotification.Name("com.apple.accessibility.api"), object: nil)
        ws.addObserver(self, selector: #selector(appLaunched(_:)), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        relayout()
        checkFullScreen()
        setupMissionControl()
        applyMode()
        schedule()
        refresh()
    }

    var screen: NSScreen? { NSScreen.screens.first }

    // MARK: 표시 방식
    func applyMode() {
        if menuBarMode {
            if pinned { unpin() }
            expanded = false; animating = false; view.t = 0
            panel.orderOut(nil)
            if statusItem == nil {
                // 처음 켤 때만 와이파이·배터리 왼쪽에 자리 잡게 함 (그 뒤엔 ⌘ 끌기로 옮긴 자리를 시스템이 기억)
                let posKey = "NSStatusItem Preferred Position AILimit"
                if defaults.object(forKey: posKey) == nil { defaults.set(Double(MB_POS), forKey: posKey) }
                let si = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                si.autosaveName = "AILimit"
                si.menu = menu
                statusItem = si
            }
            updateStatusItem()
        } else {
            if let si = statusItem { NSStatusBar.system.removeStatusItem(si); statusItem = nil }
            relayout()
            if !hiddenForFullScreen && !hiddenForMC { panel.alphaValue = 1; panel.orderFrontRegardless() }
        }
    }
    @objc func setMode(_ s: NSMenuItem) {
        defaults.set(s.tag == 1 ? "menubar" : "notch", forKey: "displayMode")
        applyMode()
    }
    /// 메뉴 막대 아이콘: 링 + 남은 %를 서비스마다. 템플릿 그림이라 메뉴 막대 색(밝음·어두움)을 시스템이 맞춰 줌
    func updateStatusItem() {
        guard let b = statusItem?.button else { return }
        let items = visible()
        let ring_: CGFloat = 16, gap: CGFloat = 4, between: CGFloat = 10
        let f = numFont(13, .semibold)
        let texts = items.map { view.pctText($0) }
        let w = items.indices.reduce(0) { $0 + ring_ + gap + width(texts[$1], f) } + CGFloat(max(0, items.count - 1)) * between
        // 그림은 값이 바뀔 때 한 번만 비트맵으로 그려 둠 (메뉴 막대가 다시 그릴 때마다 새로 그리지 않게)
        let sc: CGFloat = 2, W = max(ring_, w).rounded(.up), H: CGFloat = 22
        guard let ctx = CGContext(data: nil, width: Int(W * sc), height: Int(H * sc), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.translateBy(x: 0, y: H * sc); ctx.scaleBy(x: sc, y: -sc)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        do {
            let pal = Pal(label: CGColor(gray: 0, alpha: 1), secondary: CGColor(gray: 0, alpha: 0.6), track: CGColor(gray: 0, alpha: 0.25),
                          fill: .clear, press: .clear, separator: .clear)
            var x: CGFloat = 0
            for (i, p) in items.enumerated() {
                let u = DATA[p.id], ok = u?.ok == true
                let w5 = ok ? u!.wins.first : nil, wk = ok ? weekly(u!) : nil
                ring(ctx, pal, cx: x + ring_ / 2, cy: 11, size: ring_, main: w5.map { disp($0.used) }, dots: wk.map { disp($0.used) }, logo: LOGOS[p.id], dim: !ok, tint: false)
                let low = w5.map(isLow) ?? false
                let tf = low ? numFont(13, .heavy) : f
                text(texts[i], tf, .black, x + ring_ + gap, topFor(tf, centerAt: 11), alpha: ok ? 1 : 0.5)
                x += ring_ + gap + width(texts[i], f) + between
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let cg = ctx.makeImage() else { return }
        let img = NSImage(cgImage: cg, size: NSSize(width: W, height: H))
        img.isTemplate = true
        b.image = img
        b.setAccessibilityLabel(view.accessibilityLabel())
        b.toolTip = "AI 사용 한도"
    }

    // MARK: 미션 컨트롤(F3)
    // 시스템에 맡기면 창이 가운데로 줄어들며 사라짐. 손쉬운 사용 권한이 있으면 Dock이 알려 주는
    // 미션 컨트롤 시작·끝 신호를 받아, 메뉴 막대 항목처럼 제자리에서 위로 살짝 밀리며 흐려지게 직접 처리.
    // 권한이 없으면 지금처럼 시스템 동작(줄어들며 사라짐)을 그대로 씀. 신호는 이벤트로만 받음(폴링 없음).
    var axObserver: AXObserver?
    var hiddenForMC = false
    var mcAvailable: Bool { axObserver != nil }
    @objc func axChanged() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.setupMissionControl() } }
    @objc func appLaunched(_ n: Notification) {
        if (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.apple.dock" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.setupMissionControl() }
        }
    }
    func setupMissionControl() {
        if let o = axObserver { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .defaultMode); axObserver = nil }
        var ok = false
        if AXIsProcessTrusted(), let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
            var obs: AXObserver?
            let cb: AXObserverCallback = { _, _, name, _ in
                let n = name as String
                DispatchQueue.main.async { controller?.missionControl(n != "AXExposeExit") }
            }
            if AXObserverCreate(dock.processIdentifier, cb, &obs) == .success, let obs {
                let el = AXUIElementCreateApplication(dock.processIdentifier)
                var added = 0
                for n in ["AXExposeShowAllWindows", "AXExposeShowFrontWindows", "AXExposeShowDesktop", "AXExposeExit"] {
                    if AXObserverAddNotification(obs, el, n as CFString, nil) == .success { added += 1 }
                }
                if added == 4 {
                    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
                    axObserver = obs; ok = true
                }
            }
        }
        // 직접 처리할 수 있으면 시스템이 줄이지 않게 고정, 아니면 시스템에 맡김
        panel.collectionBehavior = ok ? [.canJoinAllSpaces, .stationary, .ignoresCycle] : [.canJoinAllSpaces, .transient, .ignoresCycle]
        if !ok, hiddenForMC { missionControl(false) }
    }
    func missionControl(_ open: Bool) {
        guard open != hiddenForMC else { return }
        hiddenForMC = open
        if open { if pinned { unpin() } else { set(false) } }
        guard !hiddenForFullScreen, !menuBarMode, let s = screen else { return }
        let rest = panel.frame
        let lift: CGFloat = reduceMotion ? 0 : 10           // 동작 줄이기: 움직임 없이 흐려지기만
        var up = rest; up.origin.y = s.frame.maxY - rest.height + lift
        var home = rest; home.origin.y = s.frame.maxY - rest.height
        if open {
            NSAnimationContext.runAnimationGroup { c in       // 사라짐: 더 짧게, 점점 빨라지며
                c.duration = 0.18; c.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
                panel.animator().setFrame(up, display: false)
            }
        } else {
            panel.setFrame(up, display: false); panel.alphaValue = 0
            NSAnimationContext.runAnimationGroup { c in       // 나타남: 미션 컨트롤이 닫히는 동안 제자리로
                c.duration = 0.26; c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(home, display: false)
            }
        }
    }
    @objc func askMissionControl() {
        // 사람이 메뉴에서 고른 뒤에만 시스템 권한 창을 띄움
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    // 전체 화면 앱(메뉴 막대가 없는 화면)에서는 숨김: 탭·툴바를 가리지 않게.
    // 앞쪽 앱의 창 하나가 화면 전체와 크기가 같으면 전체 화면으로 봄. 창 이름은 읽지 않음(권한 불필요).
    var hiddenForFullScreen = false
    @objc func checkFullScreen() {
        // 전체 화면 전환 애니메이션이 끝난 뒤 판단
        // 화면 넘김 애니메이션 길이가 일정하지 않아 몇 번 나눠 확인 (가볍고, 바뀔 때만 동작)
        for d in [0.15, 0.5, 1.0, 2.0] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in self?.applyFullScreen() } }
    }
    func applyFullScreen() {
        guard let s = screen else { return }
        // 메뉴 막대 창(Window Server, 메인 메뉴 레벨)이 이 화면에 있으면 일반 화면, 없으면 전체 화면
        var menuBar = false
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
            for w in list where (w[kCGWindowOwnerName as String] as? String) == "Window Server"
                && (w[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.mainMenuWindow)) {
                if let b = w[kCGWindowBounds as String] as? [String: CGFloat], b["Y"] == 0, b["X"] == s.frame.minX,
                   (b["Width"] ?? 0) >= s.frame.width - 1 { menuBar = true; break }
            }
        }
        let full = !menuBar
        guard full != hiddenForFullScreen else { return }
        hiddenForFullScreen = full
        if full {
            if pinned { unpin() } else { set(false) }
            panel.orderOut(nil)
        } else {
            if !menuBarMode { relayout(); panel.orderFrontRegardless() }
        }
    }

    @objc func applyAppearance() {
        let hc = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        view.appearance = NSAppearance(named: hc ? .accessibilityHighContrastDarkAqua : .darkAqua)
        view.needsDisplay = true
    }

    @objc func relayoutSel() { relayout() }
    func relayout() {
        guard let s = screen else { return }
        let menuH = s.frame.maxY - s.visibleFrame.maxY
        BAR_H = max(24, min(38, s.safeAreaInsets.top > 0 ? s.safeAreaInsets.top : (menuH > 0 ? menuH : 30)))
        let big = expanded || animating
        let w = big ? view.expW : view.compactW
        let h = big ? view.expH : BAR_H
        panel.setFrame(NSRect(x: (s.frame.midX - w.rounded(.up) / 2).rounded(), y: s.frame.maxY - h, width: w.rounded(.up), height: h), display: false)
        view.needsDisplay = true
    }

    // 가리키기: 지나가다 스치는 것과 구분하려고 아주 짧게 기다렸다 펼침. 벗어나면 잠깐 여유를 두고 닫음
    func hover(_ inside: Bool) {
        if pinned || menuBarMode { return }
        if inside {
            collapseWork?.cancel()
            guard !expanded else { return }
            let w = DispatchWorkItem { [weak self] in self?.set(true) }
            expandWork = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
        } else {
            expandWork?.cancel()
            let w = DispatchWorkItem { [weak self] in
                guard let self, !self.pinned else { return }
                if self.panel.frame.contains(NSEvent.mouseLocation) { return }
                self.set(false)
            }
            collapseWork = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
        }
    }

    func pin() {
        expandWork?.cancel(); collapseWork?.cancel()
        pinned = true; set(true)
        if outsideMonitor == nil {   // 고정된 동안에만: 바깥을 누르면 닫힘
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.unpin() }
        }
    }
    func unpin() {
        pinned = false
        if let m = outsideMonitor { NSEvent.removeMonitor(m); outsideMonitor = nil }
        set(false)
    }

    func set(_ e: Bool) {
        guard e != expanded || animating else { return }
        expanded = e
        if !e { view.setHover(.none); view.pressed = .none }
        if reduceMotion { view.t = e ? 1 : 0; animating = false; relayout(); return }
        from = view.t; to = e ? 1 : 0
        animStart = CACurrentMediaTime()
        // 닫기가 열기보다 빠름. 중간에 방향이 바뀌면 지금 자리에서 그대로 이어감
        animDur = (e ? 0.30 : 0.20) * Double(abs(to - from))
        animating = true
        relayout()
        kick()
    }

    func dataChanged(_ before: [String: String]) {
        let now = CACurrentMediaTime()
        for p in PROVS { for (k, v) in valueStrings(p.id) { if let old = before[k], old != v, !reduceMotion { trans[k] = (old, now) } } }
        relayout(); kick()
        if menuBarMode { updateStatusItem(); card.needsDisplay = true }
    }

    // 움직일 것이 있을 때만 화면을 다시 그림. 가만히 있을 때는 아무 일도 하지 않음
    var needsTick: Bool { animating || !trans.isEmpty || (busy && view.t > 0.5 && !reduceMotion) }
    func kick() {
        view.needsDisplay = true
        guard ticker == nil, needsTick else { return }
        lastTick = CACurrentMediaTime()
        let tm = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(tm, forMode: .common); ticker = tm
    }
    func tick() {
        let now = CACurrentMediaTime(), dt = now - lastTick; lastTick = now
        if animating {
            let k = animDur <= 0 ? 1 : min(1, (now - animStart) / animDur)
            let e = to > from ? 1 - pow(1 - k, 4)                           // 열기: 빠르게 시작해 부드럽게 멈춤
                              : (k < 0.5 ? 4 * k * k * k : 1 - pow(-2 * k + 2, 3) / 2) // 닫기: 양끝을 부드럽게
            view.t = from + (to - from) * CGFloat(e)
            if k >= 1 { animating = false; relayout() }
        }
        if busy { view.spin += CGFloat(dt) * .pi * 2 } else { view.spin = 0 }
        trans = trans.filter { now - $0.value.start < TRANS_DUR }
        view.needsDisplay = true
        if !needsTick {
            ticker?.invalidate(); ticker = nil
            // 움직임이 끝나면 그리는 동안 잠깐 쓴 메모리를 시스템에 돌려줌
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                if self?.ticker == nil { malloc_zone_pressure_relief(nil, 0) }
            }
        }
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

    func popMenu(_ e: NSEvent, _ v: NSView) { menuNeedsUpdate(menu); NSMenu.popUpContextMenu(menu, with: e, for: v) }
    func popMenuAt(_ v: NSView, _ p: CGPoint) { menuNeedsUpdate(menu); menu.popUp(positioning: nil, at: p, in: v) }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func item(_ t: String, _ sel: Selector, _ on: Bool = false, tag: Int = 0, key: String = "") -> NSMenuItem {
            let i = NSMenuItem(title: t, action: sel, keyEquivalent: key); i.target = self; i.state = on ? .on : .off; i.tag = tag; return i
        }
        if menuBarMode && m === menu && statusItem != nil {
            card.frame = NSRect(x: 0, y: 0, width: card.expW, height: card.expH - 8)
            card.needsDisplay = true
            let ci = NSMenuItem(); ci.view = card; m.addItem(ci)
            m.addItem(.separator())
        }
        m.addItem(item(busy ? "새로 확인하는 중…" : "지금 새로고침", #selector(doRefresh), key: "r"))
        m.addItem(.separator())
        let show = NSMenuItem(title: "숫자 표시", action: nil, keyEquivalent: ""); show.isEnabled = false; m.addItem(show)
        m.addItem(item("남은 %", #selector(setLeft), showLeft, tag: 1))
        m.addItem(item("사용한 %", #selector(setLeft), !showLeft, tag: 0))
        m.addItem(.separator())
        let sub = NSMenu()
        for n in [1, 2, 5, 10] { sub.addItem(item("\(n)분마다", #selector(setEvery), everyMin == n, tag: n)) }
        let si = NSMenuItem(title: "새로고침 간격", action: nil, keyEquivalent: ""); si.submenu = sub; m.addItem(si)
        let wsub = NSMenu()
        wsub.addItem(item("넓게 (+4pt)", #selector(adjustW), tag: 4))
        wsub.addItem(item("좁게 (−4pt)", #selector(adjustW), tag: -4))
        wsub.addItem(item("기본값(200pt)으로", #selector(adjustW), defaults.integer(forKey: "bodyAdjust") == 0, tag: 0))
        let msub = NSMenu()
        msub.addItem(item("노치", #selector(setMode), !menuBarMode, tag: 0))
        msub.addItem(item("메뉴 막대", #selector(setMode), menuBarMode, tag: 1))
        let mi = NSMenuItem(title: "표시 방식", action: nil, keyEquivalent: ""); mi.submenu = msub; m.addItem(mi)
        let wi = NSMenuItem(title: "노치 너비", action: nil, keyEquivalent: ""); wi.submenu = wsub
        if !menuBarMode { m.addItem(wi) }
        m.addItem(item("로그인 시 자동 실행", #selector(toggleLogin), SMAppService.mainApp.status == .enabled))
        if menuBarMode {
        } else if mcAvailable {
            let i = NSMenuItem(title: "미션 컨트롤에서 위로 사라지기", action: nil, keyEquivalent: ""); i.state = .on; i.isEnabled = false; m.addItem(i)
        } else {
            m.addItem(item("미션 컨트롤에서 위로 사라지게 하기…", #selector(askMissionControl)))
        }
        m.addItem(.separator())
        m.addItem(item("AI 한도 종료", #selector(quit), key: "q"))
    }
    // 메뉴를 닫으면 메뉴를 그리는 동안 잠깐 쓴 메모리를 시스템에 돌려줌
    func menuDidClose(_ m: NSMenu) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
    }
    @objc func doRefresh() { refresh() }
    @objc func adjustW(_ s: NSMenuItem) { defaults.set(s.tag == 0 ? 0 : defaults.integer(forKey: "bodyAdjust") + s.tag, forKey: "bodyAdjust"); relayout() }
    @objc func setLeft(_ s: NSMenuItem) {
        let before = Dictionary(uniqueKeysWithValues: PROVS.flatMap { valueStrings($0.id).map { ($0.key, $0.value) } })
        showLeft = s.tag == 1
        dataChanged(before)
    }
    @objc func setEvery(_ s: NSMenuItem) { everyMin = s.tag; schedule() }
    @objc func toggleLogin() {
        do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } }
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
    let cases: [(CGFloat, Hit, [String: Usage], Bool)] = [
        (0, .none, ok, false), (0.5, .none, ok, false), (1, .row(1), ok, false),
        (1, .refresh, ["codex": ok["codex"]!, "claude": Usage(ok: false, err: "Claude에 로그인되어 있지 않아요")], true)]
    for (i, c) in cases.enumerated() {
        DATA = c.2; busy = c.3
        let v = Widget(); v.t = c.0; v.hover = c.1; v.appearance = NSAppearance(named: .darkAqua)
        v.frame = NSRect(x: 0, y: 0, width: v.expW + 40, height: v.expH + 20)
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        let img = NSImage(size: v.bounds.size); img.lockFocus()
        NSColor(red: 0.2, green: 0.13, blue: 0.25, alpha: 1).setFill(); v.bounds.fill()
        rep.draw(in: v.bounds); img.unlockFocus()
        let r2 = NSBitmapImageRep(data: img.tiffRepresentation!)!
        try! r2.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "\(i).png"))
    }
    // 메뉴 막대형: 메뉴 안 카드 (밝은·어두운 메뉴)
    DATA = ok; busy = false
    for (n, (ap, bg)) in [(NSAppearance.Name.aqua, NSColor(red: 0.93, green: 0.93, blue: 0.94, alpha: 1)), (.darkAqua, NSColor(red: 0.17, green: 0.17, blue: 0.18, alpha: 1))].enumerated() {
        let v = Widget(); v.inMenu = true; v.t = 1; v.appearance = NSAppearance(named: ap)
        v.frame = NSRect(x: 0, y: 0, width: v.expW, height: v.expH - 8)
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        let img = NSImage(size: v.bounds.size); img.lockFocus()
        bg.setFill(); v.bounds.fill(); rep.draw(in: v.bounds); img.unlockFocus()
        try! NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "card\(n).png"))
    }
}
