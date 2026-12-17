// AI 한도 — 메뉴 막대에 남은 사용 한도를 링으로 보여 주는 앱 (Dock 아이콘 없음)
// 순수 AppKit + CoreGraphics. 쉬는 동안 타이머·마우스 감시 없음.
import AppKit
import ServiceManagement

// MARK: - 데이터

struct Win { let label: String; let used: Double; let reset: Date? }
struct Usage { var ok: Bool; var plan = ""; var wins: [Win] = []; var err = "" }
struct Prov { let id: String; let name: String }
let PROVS = [Prov(id: "codex", name: "ChatGPT"), Prov(id: "claude", name: "Claude"), Prov(id: "gemini", name: "Gemini")]

let defaults = UserDefaults.standard
var showLeft: Bool { get { defaults.object(forKey: "showLeft") as? Bool ?? true } set { defaults.set(newValue, forKey: "showLeft") } }
var everyMin: Int { get { defaults.object(forKey: "every") as? Int ?? 2 } set { defaults.set(newValue, forKey: "every") } }

var DATA: [String: Usage] = [:]
var lastUpdate: Date?

func disp(_ used: Double) -> Double { showLeft ? max(0, 100 - used) : used }
func weekly(_ u: Usage) -> Win? { u.wins.dropFirst().first { $0.label == "주간" } ?? (u.wins.count > 1 ? u.wins[1] : nil) }
/// 서비스별 켜고 끄기 (한 서비스만 쓰는 사람을 위해). 기본은 모두 켬
func isOn(_ id: String) -> Bool { !defaults.bool(forKey: "off.\(id)") }
func setOn(_ id: String, _ on: Bool) { defaults.set(!on, forKey: "off.\(id)") }
/// Gemini는 로그인되어 있을 때만 고를 수 있음
func available(_ p: Prov) -> Bool { p.id != "gemini" || DATA["gemini"]?.ok == true }
func visible() -> [Prov] { PROVS.filter { available($0) && isOn($0.id) } }

let iso1: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
let iso2 = ISO8601DateFormatter()
let fToday: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "ko_KR"); f.dateFormat = "a h:mm"; return f }()
let fDay: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "ko_KR"); f.dateFormat = "M/d(E) a h:mm"; return f }()
func resetText(_ d: Date?) -> String {
    guard let d else { return "" }
    return Calendar.current.isDateInToday(d) ? fToday.string(from: d) + " 초기화" : fDay.string(from: d)
}

func label(_ m: Int?, _ k: String) -> String {
    switch m {
    case 300: return "5시간"
    case 10080: return "주간"
    case 1440: return "일간"
    case let .some(v) where v > 0: return v % 1440 == 0 ? "\(v / 1440)일" : v % 60 == 0 ? "\(v / 60)시간" : "\(v)분"
    default: return k == "primary" ? "세션" : k == "secondary" ? "주간" : "추가"
    }
}

func parse(_ data: Data, _ id: String) -> Usage {
    guard let any = try? JSONSerialization.jsonObject(with: data) else {
        let t = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return Usage(ok: false, err: t.isEmpty ? "응답이 없어요" : String(t.suffix(160)))
    }
    var o: [String: Any]?
    if let arr = any as? [[String: Any]] { o = arr.first { ($0["provider"] as? String) == id } ?? arr.first } else { o = any as? [String: Any] }
    guard let o else { return Usage(ok: false, err: "응답을 읽지 못했어요") }
    guard let u = o["usage"] as? [String: Any] else {
        let e = o["error"]
        let msg = (e as? [String: Any])?["message"] as? String ?? (e as? String) ?? "사용량을 가져오지 못했어요"
        return Usage(ok: false, err: String(msg.prefix(160)))
    }
    var wins: [Win] = []
    for k in ["primary", "secondary", "tertiary"] {
        guard let w = u[k] as? [String: Any], let p = (w["usedPercent"] as? NSNumber)?.doubleValue else { continue }
        let r = (w["resetsAt"] as? String).flatMap { iso1.date(from: $0) ?? iso2.date(from: $0) }
        wins.append(Win(label: label((w["windowMinutes"] as? NSNumber)?.intValue, k), used: p, reset: r))
    }
    if wins.isEmpty { return Usage(ok: false, err: "한도 정보가 아직 없어요") }
    let lm = (u["loginMethod"] as? String) ?? ((u["identity"] as? [String: Any])?["loginMethod"] as? String) ?? ""
    return Usage(ok: true, plan: lm.prefix(1).uppercased() + lm.dropFirst(), wins: wins)
}

var CLI: String?
/// CodexBar가 없으면 메뉴에 설치 안내를 띄움
var noCLI = false
let CODEXBAR_URL = URL(string: "https://github.com/steipete/CodexBar/releases/latest")!
func findCLI() -> String? {
    let fm = FileManager.default
    for p in ["/Applications/CodexBar.app/Contents/Helpers/CodexBarCLI", "/opt/homebrew/bin/codexbar", "/usr/local/bin/codexbar",
              NSHomeDirectory() + "/Applications/CodexBar.app/Contents/Helpers/CodexBarCLI"] where fm.isExecutableFile(atPath: p) { return p }
    return nil
}

func run(_ path: String, _ args: [String], timeout: Double = 60) -> Data? {
    let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
    let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
    let d = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit(); kill.cancel()
    return d
}

let work = DispatchQueue(label: "fetch", qos: .utility)
var busy = false
var staleFail = false
func refresh() {
    if busy { return }
    busy = true; controller?.kick()
    work.async {
        if CLI == nil { CLI = findCLI() }
        var res: [String: Usage] = [:]
        if let cli = CLI {
            // 한 번에 하나씩: 동시에 여러 프로세스를 띄우지 않아 순간 메모리를 낮게 유지
            for p in PROVS where isOn(p.id) {   // 꺼 둔 서비스는 확인하지 않음
                let d = run(cli, ["usage", "--provider", p.id, "--format", "json", "--json-only"]) ?? Data()
                res[p.id] = parse(d, p.id)
            }
        } else {
            for p in PROVS where isOn(p.id) { res[p.id] = Usage(ok: false, err: "CodexBar가 필요해요") }
        }
        let missing = CLI == nil
        DispatchQueue.main.async {
            noCLI = missing
            var before: [String: String] = [:]
            for p in PROVS { for (k, v) in valueStrings(p.id) { before[k] = v } }
            staleFail = false
            for (id, n) in res {
                if !n.ok, DATA[id]?.ok == true { staleFail = true; continue } // 일시적 실패면 마지막 값 유지
                DATA[id] = n
            }
            lastUpdate = Date(); busy = false
            controller?.dataChanged(before)
        }
    }
}

// MARK: - 로고: SVG를 한 번만 작은 비트맵으로 구워 두고 SVG는 버림

func bakeLogo(_ path: String, px: Int = 40) -> CGImage? {
    let svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' width='24' height='24'><path fill='#fff' d='\(path)'/></svg>"
    guard let img = NSImage(data: Data(svg.utf8)) else { return nil }
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()
}
var LOGOS: [String: CGImage] = [:]


start()
