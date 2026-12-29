import AppKit
import ApplicationServices
import Foundation
import Darwin

typealias JSON = [String: Any]
enum Issue: Error { case missing, login, noQuota, offline, permission, openApp, openUsage }
struct Reading {
    var weekly: Double?
    var reset: Date?
    var short: Double?
    var shortReset: Date?
    var plan = ""
    var date = Date()

    var automaticDual: Bool {
        let tokens = plan.lowercased().split { !$0.isLetter && !$0.isNumber }
        if tokens.contains("plus") { return true }
        if tokens.contains("pro") || tokens.contains("prolite") { return false }
        return short != nil
    }
}

func codexReading(_ result: JSON) throws -> Reading {
    let byID = result["rateLimitsByLimitId"] as? JSON
    let fallback = result["rateLimits"] as? JSON
    let limits = byID?["codex"] as? JSON ?? fallback
    let plan = [limits?["planType"], fallback?["planType"], result["planType"]]
        .compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
    var reading = Reading(weekly: nil, reset: nil, plan: plan)
    for slot in ["primary", "secondary"] {
        guard let data = limits?[slot] as? JSON, let minutes = data["windowDurationMins"] as? Int,
              let used = data["usedPercent"] as? NSNumber, CFGetTypeID(used) != CFBooleanGetTypeID(),
              used.doubleValue.isFinite else { continue }
        let timestamp = (data["resetsAt"] as? NSNumber)?.doubleValue ?? 0
        let reset = timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : nil
        let remaining = max(0, min(100, 100 - used.doubleValue))
        if minutes == 10080 && reading.weekly == nil { reading.weekly = remaining; reading.reset = reset }
        if minutes == 300 && reading.short == nil { reading.short = remaining; reading.shortReset = reset }
    }
    guard reading.weekly != nil || reading.short != nil else { throw Issue.noQuota }
    return reading
}

func codexBinary() -> URL? {
    if CommandLine.arguments.contains("--client-check") { return URL(fileURLWithPath:"dist/fixture/codex") }
    let user = FileManager.default.homeDirectoryForCurrentUser.path
    var candidates = ["/Applications/Codex.app", user + "/Applications/Codex.app",
                      "/Applications/ChatGPT.app", user + "/Applications/ChatGPT.app"]
        .map { $0 + "/Contents/Resources/codex" }
    candidates += ["/opt/homebrew/bin/codex", "/usr/local/bin/codex", user + "/.local/bin/codex",
                   user + "/.npm-global/bin/codex", user + "/.volta/bin/codex"]
    if let path = ProcessInfo.processInfo.environment["PATH"] {
        candidates += path.split(separator: ":").filter { $0.first == "/" }.map { String($0) + "/codex" }
    }
    return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }).map { URL(fileURLWithPath: $0) }
}

// The app server speaks newline-delimited JSON. Read only the reply matching our request.
final class CodexClient {
    private var authStamp: Date?
    private var task: Process?
    private var input = Pipe(), output = Pipe()
    private var buffer = Data()
    func close() {
        if let p = task {
            try? input.fileHandleForWriting.close()
            if p.isRunning { p.terminate() }
        }
        task = nil
        buffer.removeAll()
    }
    deinit { close() }

    private func send(_ request: JSON) throws {
        var data = try JSONSerialization.data(withJSONObject: request)
        data.append(10)
        try input.fileHandleForWriting.write(contentsOf: data)
    }

    private func reply(_ id: Int) throws -> JSON {
        while true {
            if let newline = buffer.firstIndex(of: 10) {
                let line = buffer.prefix(upTo: newline)
                buffer.removeSubrange(...newline)
                guard let obj = try? JSONSerialization.jsonObject(with: line) as? JSON,
                      obj["id"] as? Int == id, obj["method"] == nil else { continue }
                if let result = obj["result"] as? JSON { return result }
                let error = (obj["error"] as? JSON)?["message"] as? String ?? ""
                if ["login", "log in", "sign in", "authenticat", "401", "signed in", "logged in"].contains(where: error.lowercased().contains) { throw Issue.login }
                throw Issue.offline
            }
            // Read just the available bytes. A persistent server does not close stdout after a reply.
            guard buffer.count < 4_194_304 else { throw Issue.offline }
            var chunk = [UInt8](repeating: 0, count: 16384)
            let count = chunk.withUnsafeMutableBytes { bytes in
                Darwin.read(output.fileHandleForReading.fileDescriptor, bytes.baseAddress!, bytes.count)
            }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw Issue.offline }
            buffer.append(contentsOf: chunk.prefix(count))
        }
    }

    func read(reconnect: Bool) throws -> Reading {
        do {
            let home = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? (FileManager.default.homeDirectoryForCurrentUser.path + "/.codex")
            let stamp = (try? FileManager.default.attributesOfItem(atPath: home + "/auth.json"))?[.modificationDate] as? Date
            if reconnect || task?.isRunning != true || authStamp != stamp { close() }
            authStamp = stamp
            let starting = task == nil
            if starting {
                guard let path = codexBinary() else { throw Issue.missing }
                let p = Process()
                p.executableURL = path
                p.arguments = ["app-server"]
                p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
                var env = ProcessInfo.processInfo.environment
                env["PATH"] = path.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
                p.environment = env
                input = Pipe(); output = Pipe()
                p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
                try p.run()
                task = p
            }
            guard let p = task else { throw Issue.offline }
            let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: timeout)
            defer { timeout.cancel() }
            if starting {
                try send(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "codex_usage_widget", "title": "Codex Usage Widget", "version": "1.9.0"]]])
                _ = try reply(1)
                try send(["method": "initialized"])
            }
            try send(["id": 2, "method": "account/rateLimits/read"])
            return try codexReading(reply(2))
        } catch {
            close()
            throw error
        }
    }
}

func parseUsage(_ labels: [String]) -> [String: Reading] {
    var group = "", period = "", values = [String: [String: Double]]()
    let percent = try! NSRegularExpression(pattern: #"^(?:剩余\s*)?([0-9]{1,3}(?:\.[0-9]+)?)\s*%(?:\s*(?:left|remaining|剩余))?$"#)
    let parts = labels.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
    for (i, item) in parts.enumerated() {
        let key = item.filter { !$0.isWhitespace }
        if ["geminimodels","gemini模型","gemini"].contains(key) { group = "Gemini"; period = ""; continue }
        if ["claudeandgptmodels","claude与gpt模型","claude和gpt模型","claude/gpt","claude&gptmodels"].contains(key) {
            group = "Claude / GPT"; period = ""; continue
        }
        if group.isEmpty { continue }
        if ["weeklylimit","weeklylimitremaining","周限额","每周限额","每周限额剩余","每周剩余额度","剩余周限额","周限额剩余"].contains(key) {
            period = "week"; continue
        }
        if ["5hlimit","5hourlimit","fivehourlimitremaining","5hourlimitremaining","5小时限额","5小时限额剩余","5小时剩余额度","剩余5小时限额"].contains(key) {
            period = "short"; continue
        }
        if period.isEmpty { continue }
        for n in 1...min(3, parts.count - i) {
            let s = parts[i..<(i+n)].joined(separator: " ")
            if let match = percent.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
               let range = Range(match.range(at: 1), in: s), let v = Double(s[range]), v <= 100 {
                values[group, default: [:]][period] = v
                period = ""; break
            }
        }
    }
    return values.compactMapValues { v in
        guard let weekly = v["week"], let short = v["short"] else { return nil }
        return Reading(weekly: weekly, reset: nil, short: short)
    }
}

func readAntigravity(pid: pid_t) throws -> [String: Reading] {
    guard pid > 0 else { throw Issue.openApp }
    guard AXIsProcessTrusted() else { throw Issue.permission }
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(root, 0.25)
    func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
    let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
    let end = Date().addingTimeInterval(2.2)
    var remaining = 2600
    // Visit the newest branches first (popover content), then restore document order.
    for window in windows {
        var stack = [window], labels = [String]()
        while let element = stack.popLast(), remaining > 0, Date() < end {
            remaining -= 1
            let role = attribute(element, kAXRoleAttribute) as? String ?? ""
            if role == "AXStaticText" || role == "AXHeading" {
                if let text = (attribute(element, kAXValueAttribute) as? String) ?? (attribute(element, kAXTitleAttribute) as? String),
                   text.count <= 180 {
                    labels.append(text)
                    if text.lowercased().hasPrefix("gemini") {
                        let result = parseUsage(Array(labels.reversed()))
                        if result.count == 2 { return result }
                    }
                }
            } else if !["AXTextArea", "AXTextField", "AXSecureTextField"].contains(role),
                      let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] {
                stack.append(contentsOf: children)
            }
        }
        let result = parseUsage(Array(labels.reversed()))
        if !result.isEmpty { return result }
    }
    throw Issue.openUsage
}

func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}
func percent(_ v: Double) -> String {
    String(format: "%.2f", v).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression) + "%"
}

final class Capsule: NSView {
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    let defaults: UserDefaults
    var en: Bool { defaults.string(forKey:"language").map { $0 == "en" } ?? !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh") }
    var ag: Bool { defaults.bool(forKey:"antigravity") }
    var group: String { defaults.string(forKey:"group") ?? "Gemini" }
    var pinned: Bool { !defaults.bool(forKey:"unpinned") }
    var follow: Bool { defaults.bool(forKey:"follow") }
    var readings = [String: Reading]()
    var reading: Reading? { readings[ag ? group : "Codex"] }
    var layoutMode: String { defaults.string(forKey:"codexLayout") ?? "auto" }
    var dual: Bool {
        if ag { return true }
        if layoutMode == "dual" { return true }
        if layoutMode == "weekly" { return false }
        return reading?.automaticDual == true
    }
    var issue: Issue?
    var onRefresh: ((Bool) -> Void)?
    var onFollow: (() -> Void)?
    var onPosition: (() -> Void)?
    var onReset: (() -> Void)?
    init(_ defaults: UserDefaults) {
        self.defaults = defaults
        super.init(frame: NSRect(x: 0, y: 0, width: 130, height: 230))
    }
    required init?(coder: NSCoder) { fatalError() }
    func t(_ zh: String, _ english: String) -> String { en ? english : zh }
    var status: (String, String) {
        var result: (String,String)
        switch issue {
        case .missing: result = (t("未找到 Codex","No Codex"),t("请安装 Codex 或 Codex CLI。","Install Codex or the Codex CLI."))
        case .login: result = (t("请登录","Sign in"),t("请在 Codex 登录后刷新。","Sign in to Codex and refresh."))
        case .noQuota: result = (t("暂无周额度","No weekly data"),t("当前账户未返回周额度。","No weekly quota was returned."))
        case .offline: result = (t("同步失败","Retrying"),t("无法读取额度，将自动重试。","Could not read quota. Retrying automatically."))
        case .permission: result = (t("需授权","Allow access"),t("在系统设置的隐私与安全性 → 辅助功能中允许此小窗。","Allow the widget in System Settings → Privacy & Security → Accessibility."))
        case .openApp: result = (t("请开桌面版","Open app"),t("请打开 Antigravity 桌面版。","Open Antigravity Desktop."))
        case .openUsage: result = (t("请开额度页","Open usage"),t("请打开查看用量明细或额度设置页。","Open View Usage or Models & Usage in Antigravity Desktop."))
        case nil:
            if reading == nil { return (t("正在同步…","Syncing…"),"") }
            if !ag && reading?.weekly == nil && !dual {
                return (t("暂无周额度","No weekly data"), t("没有周额度。点击顶部切换布局。","No weekly data. Click the top label to change layout."))
            }
            result = (ag ? t("已读取","Updated") : t("已同步","Synced"),ag ? t("仅读取可见的用量页面。","Reads the visible usage view only.") : t("每 30 秒同步。","Checks every 30 seconds."))
        }
        if let r = reading {
            if issue != nil { result.0 = t("旧数据","Stale") }
            if !ag && dual {
                let fmt = DateFormatter()
                fmt.locale = Locale(identifier: en ? "en_US_POSIX" : "zh_CN")
                fmt.dateFormat = en ? "MMM d  HH:mm" : "M月d日 HH:mm"
                result.1 += "\n" + t("5 小时重置 ","5h reset ") + (r.shortReset.map { fmt.string(from: $0) } ?? "—")
                result.1 += "\n" + t("每周重置 ","Weekly reset ") + (r.reset.map { fmt.string(from: $0) } ?? "—")
            }
            result.1 += "\n" + t("上次读取 ","Last read ") + DateFormatter.localizedString(from: r.date, dateStyle: .none, timeStyle: .medium)
        }
        return result
    }
    func update() {
        toolTip = status.1
        needsDisplay = true
    }
    func label(_ s: String,_ y: CGFloat,_ size: CGFloat,_ rgb: Int = 0xeffff8,_ weight: NSFont.Weight = .regular,_ x: CGFloat = 65, max: CGFloat = 114) {
        var fontSize = size
        var attrs: [NSAttributedString.Key: Any] = [.foregroundColor:color(rgb)]
        repeat {
            attrs[.font] = NSFont.systemFont(ofSize: fontSize, weight: weight)
            fontSize -= 0.5
        } while (s as NSString).size(withAttributes: attrs).width > max && fontSize > 7
        let sz = (s as NSString).size(withAttributes: attrs)
        (s as NSString).draw(at:NSPoint(x:x - sz.width/2,y:y - sz.height/2),withAttributes:attrs)
    }
    func arc(_ remaining: Double, _ full: Bool) {
        let center = NSPoint(x:65,y:full ? 94 : 69)
        let start: CGFloat = full ? 135 : 183
        let sweep: CGFloat = full ? 270 : 174
        for track in [true,false] {
            if !track && remaining <= 0 { continue }
            let p = NSBezierPath()
            p.appendArc(withCenter:center,radius:49,startAngle:start,endAngle:start+sweep*(track ? 1 : remaining/100),clockwise:false)
            p.lineWidth = full ? 7 : 8
            p.lineCapStyle = .round
            let tint = remaining <= 10 ? 0xff9e9b : remaining <= 25 ? 0xf3bd72 : 0x39e69c
            color(track ? 0x2b4038 : tint).setStroke()
            p.stroke()
            if !track {
                let point = p.currentPoint
                color(0xeafff5).setFill()
                NSBezierPath(ovalIn:NSRect(x:point.x-2,y:point.y-2,width:4,height:4)).fill()
            }
        }
    }
    override func draw(_ dirtyRect:NSRect) {
        let outline = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:65,yRadius:65)
        outline.addClip()
        NSGradient(colors:[color(0x24342f),color(0x101b19),color(0x081211),color(0x06372b)])?.draw(in:bounds,angle:90)
        NSGradient(colors:[color(0x9fffe4),color(0x09be84),color(0x036744,0.52),color(0x036744,0)])?.draw(in:NSRect(x:-10,y:174,width:150,height:150),relativeCenterPosition:.zero)
        color(0x92e8c6,0.42).setStroke(); outline.stroke()
        let r = reading
        let white = issue == nil ? 0xf4fff8 : 0x9aafa6
        if dual {
            arc(r?.short ?? 0,false)
            label(ag ? "ANTIGRAVITY ▾" : "CODEX  ▾",47,ag ? 9.5 : 11,0xd4e6db,.semibold,65,max:75)
            label(t("5 小时剩余","5h left"),67,11,0xbacec4)
            label(r?.short.map(percent) ?? "—",94,38,white,.bold,65,max:100)
            if ag { label(group,122,10,0xa5d8c2,.medium) }
            else {
                color(0x405f4d).setFill()
                NSBezierPath(rect:NSRect(x:27,y:122,width:76,height:1)).fill()
            }
            label(t("7 天剩余","7d left"),143,11,0xbacec4)
            label(r?.weekly.map(percent) ?? "—",166,30,white,.bold,65,max:98)
            color(0x335347).setFill()
            NSBezierPath(roundedRect:NSRect(x:33,y:186,width:64,height:3),xRadius:1.5,yRadius:1.5).fill()
            if let v = r?.weekly, v > 0 {
                color(v <= 10 ? 0xff9e9b : v <= 25 ? 0xf3bd72 : 0x4decaf).setFill()
                NSBezierPath(roundedRect:NSRect(x:33,y:186,width:64*v/100,height:3),xRadius:1.5,yRadius:1.5).fill()
            }
        } else {
            label("CODEX  ▾",25,11,0xd4e6db,.semibold)
            arc(r?.weekly ?? 0,true)
            label(r?.weekly.map(percent) ?? "—",84,40,white,.bold,65,max:83)
            label(t("每周剩余","Weekly left"),113,11,0xbacec4)
            label(t("下次重置","Next reset"),151,10,0xaac3b9)
            let f = DateFormatter()
            f.locale = Locale(identifier:en ? "en_US_POSIX" : "zh_CN")
            f.dateFormat = en ? "MMM d  HH:mm" : "M月d日  HH:mm"
            label(r?.reset.map{ f.string(from:$0) } ?? "—",169,12,0xeffff7,.semibold)
        }
        let y: CGFloat = dual ? 204 : 198
        color(issue == nil ? 0x76dbb9 : 0xf3bd72).setFill()
        NSBezierPath(ovalIn:NSRect(x:22,y:y-2,width:4,height:4)).fill()
        label(status.0,y,9,0xf0fff5,.medium,54,max:53)
        color(0xd8f9e9,0.42).setStroke()
        NSBezierPath(ovalIn:NSRect(x:84,y:y-11,width:22,height:22)).stroke()
        label("↻",y,15,0xf0fff5,.medium,95)
    }
    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        if event.modifierFlags.contains(.control) || p.y < (dual ? 60 : 40) { showMenu(event) }
        else if p.x >= 79 && p.y >= 184 { onRefresh?(true) }
        else { window?.performDrag(with:event); onPosition?() }
    }
    override func rightMouseDown(with event:NSEvent) { showMenu(event) }
    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title:String,_ id:String,_ checked:Bool = false) {
            let item = NSMenuItem(title:title,action:#selector(action(_:)),keyEquivalent:"")
            item.target = self; item.representedObject = id
            item.state = checked ? .on : .off
            menu.addItem(item)
        }
        add("Codex","codex",!ag)
        add("Antigravity · Gemini","Gemini",ag && group == "Gemini")
        add("Antigravity · Claude / GPT","Claude / GPT",ag && group == "Claude / GPT")
        menu.addItem(.separator())
        if !ag {
            add(t("自动识别套餐","Auto by plan"),"auto",layoutMode == "auto")
            add(t("仅每周","Weekly only"),"weekly",layoutMode == "weekly")
            add(t("5 小时 + 每周","5h + weekly"),"dual",layoutMode == "dual")
            menu.addItem(.separator())
        }
        add("简体中文","zh",!en); add("English","en",en)
        menu.addItem(.separator())
        add(t("立即刷新","Refresh now"),"refresh")
        add(t("置顶显示","Always on top"),"pin",pinned)
        add(t("跟随应用显示","Follow app windows"),"follow",follow)
        add(t("移回右下角","Move to bottom right"),"reset")
        add(t("退出","Quit"),"quit")
        return menu
    }
    func showMenu(_ event:NSEvent) { NSMenu.popUpContextMenu(makeMenu(),with:event,for:self) }
    @objc func action(_ sender:NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        switch id {
        case "auto","weekly","dual": defaults.set(id,forKey:"codexLayout")
        case "zh","en": defaults.set(id,forKey:"language")
        case "pin": defaults.set(pinned,forKey:"unpinned"); window?.level = pinned ? .floating : .normal
        case "follow": defaults.set(!follow,forKey:"follow"); onFollow?()
        case "quit": NSApplication.shared.terminate(nil)
        case "reset": onReset?()
        case "refresh": onRefresh?(true)
        default:
            defaults.set(id != "codex",forKey:"antigravity")
            if ag {
                defaults.set(id,forKey:"group")
                if !AXIsProcessTrusted() {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
                    _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
                }
            }
            issue = reading == nil ? nil : .offline
            onRefresh?(true)
        }
        update()
    }
}

final class Controller: NSObject, NSApplicationDelegate {
    let view = Capsule(.standard)
    let client = CodexClient()
    let queue = DispatchQueue(label:"usage.reader",qos:.utility)
    var window: NSPanel!
    var statusItem: NSStatusItem!
    var busy = false, pending = false
    var lastCheck = Date.distantPast
    var timer: Timer?
    func applicationDidFinishLaunching(_ note: Notification) {
        window = NSPanel(contentRect:view.bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        window.isOpaque = false; window.backgroundColor = .clear
        window.hasShadow = true; window.hidesOnDeactivate = false
        window.level = view.pinned ? .floating : .normal
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        window.contentView = view
        if !window.setFrameUsingName("UsagePosition") || !NSScreen.screens.contains(where: { $0.visibleFrame.contains(window.frame) }) { reset() }
        window.setFrameAutosaveName("UsagePosition")
        statusItem = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName:"gauge.medium",accessibilityDescription:"Codex Usage Widget")
        if statusItem.button?.image == nil { statusItem.button?.title = "◔" }
        statusItem.button?.target = self; statusItem.button?.action = #selector(openMenu)
        view.onRefresh = { [weak self] manual in self?.refresh(manual) }
        view.onReset = { [weak self] in self?.reset() }
        view.onPosition = { [weak self] in self?.window.saveFrame(usingName:"UsagePosition") }
        view.onFollow = { [weak self] in self?.tick() }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval:2,repeats:true) { [weak self] _ in self?.tick() }
    }
    @objc func openMenu() {
        statusItem.menu = view.makeMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }
    func reset() {
        guard let frame = NSScreen.main?.visibleFrame else { return }
        window.setFrameOrigin(NSPoint(x:frame.maxX-150,y:frame.minY+20))
        window.saveFrame(usingName:"UsagePosition")
    }
    func tick() {
        let running = NSWorkspace.shared.runningApplications
        let visible = !view.follow || running.contains { app in
            app.activationPolicy == .regular && ["Codex","ChatGPT","Antigravity"].contains(app.localizedName ?? "")
        }
        if !visible { if window.isVisible { window.orderOut(nil) }; return }
        if !window.isVisible { window.orderFrontRegardless(); lastCheck = .distantPast }
        if Date().timeIntervalSince(lastCheck) >= (view.ag ? 2 : 30) { refresh(false) }
    }
    func refresh(_ manual:Bool) {
        if busy { pending = pending || manual; return }
        busy = true; lastCheck = Date()
        let isAG = view.ag
        let pid = NSWorkspace.shared.runningApplications.first {
            $0.localizedName == "Antigravity" && $0.activationPolicy == .regular
        }?.processIdentifier ?? 0
        queue.async { [weak self] in
            guard let self = self else { return }
            let result = Result { () throws -> [String:Reading] in
                if isAG { self.client.close(); return try readAntigravity(pid:pid) }
                return ["Codex":try self.client.read(reconnect:manual)]
            }
            DispatchQueue.main.async {
                self.busy = false
                if isAG == self.view.ag {
                    switch result {
                    case .success(let values):
                        for (key, value) in values { self.view.readings[key] = value }
                        self.view.issue = isAG && values[self.view.group] == nil ? .openUsage : nil
                    case .failure(let error):
                        let reason = error as? Issue ?? .offline
                        if reason == .login || reason == .noQuota { self.view.readings["Codex"] = nil }
                        self.view.issue = reason
                    }
                    self.view.update()
                }
                if self.pending || self.view.ag != isAG {
                    self.pending = false; self.refresh(true)
                }
            }
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        window.saveFrame(usingName:"UsagePosition")
    }
}

func check() throws {
    let data: JSON = ["primary":["usedPercent":91,"windowDurationMins":300],
                      "secondary":["usedPercent":32,"windowDurationMins":10080,"resetsAt":1800000000]]
    var pro = data
    pro["planType"] = "pro"
    let sample = try codexReading(["rateLimitsByLimitId":["codex":pro]])
    precondition(!sample.automaticDual && sample.short == 9)
    let plus = try codexReading(["rateLimits":["planType":"plus"],"rateLimitsByLimitId":["codex":
        ["primary":data["secondary"]!, "secondary":data["primary"]!]]])
    precondition(plus.automaticDual && plus.short == 9 && plus.weekly == 68)
    let partial = try codexReading(["rateLimits":["planType":"plus","primary":data["secondary"]!]])
    precondition(partial.automaticDual && partial.short == nil && partial.weekly == 68)
    let exhausted = try codexReading(["rateLimits":["planType":"PLUS",
        "primary":["windowDurationMins":300,"usedPercent":100,"resetsAt":1800000001],
        "secondary":data["secondary"]!]])
    precondition(exhausted.automaticDual && exhausted.short == 0 && exhausted.weekly == 68)
    precondition(exhausted.shortReset?.timeIntervalSince1970 == 1800000001)
    let variant = try codexReading(["rateLimits":["planType":"pro_lite","primary":data["primary"]!,
                                                 "secondary":data["secondary"]!]])
    precondition(!variant.automaticDual && variant.short == 9)
    precondition(sample.weekly == 68 && sample.reset != nil)
    let only = try codexReading(["rateLimits":["primary":["usedPercent":0,"windowDurationMins":10080]]])
    precondition(only.weekly == 100)
    let shortOnly = try codexReading(["rateLimits":["primary":["usedPercent":22,"windowDurationMins":300]]])
    precondition(shortOnly.automaticDual && shortOnly.short == 78 && shortOnly.weekly == nil)
    do { _ = try codexReading(["rateLimits":["primary":["usedPercent":22,"windowDurationMins":60]]]); fatalError("Unknown window displayed") }
    catch Issue.noQuota {}
    let usage = parseUsage(["Gemini 模型","周限额","剩余 64%","5 小时限额","剩余","87","%","Claude and GPT models","Weekly limit","36% left","5h limit","72","% left"])
    precondition(usage["Gemini"]?.weekly == 64 && usage["Gemini"]?.short == 87)
    precondition(usage["Claude / GPT"]?.weekly == 36 && usage["Claude / GPT"]?.short == 72)
    precondition(percent(100) == "100%" && percent(0) == "0%" && percent(7.5) == "7.5%")
    let suite = "widget.test." + UUID().uuidString
    let defaults = UserDefaults(suiteName:suite)!
    defer { defaults.removePersistentDomain(forName:suite) }
    let v = Capsule(defaults)
    v.readings = usage; v.readings["Codex"] = sample
    for mode in ["dual","weekly","auto"] {
        v.action(v.makeMenu().items.first { ($0.representedObject as? String) == mode }!)
        precondition(v.dual == (mode == "dual") && Capsule(defaults).layoutMode == mode)
    }
    let panel = NSPanel(contentRect:v.bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    panel.contentView = v
    for language in ["zh","en"] {
        let menu = v.makeMenu()
        v.action(menu.items.first { ($0.representedObject as? String) == language }!)
        precondition(Capsule(defaults).en == (language == "en"))
        for group in ["Codex","Plus","Gemini","Claude / GPT"] {
            defaults.set(group != "Codex" && group != "Plus",forKey:"antigravity")
            v.readings["Codex"] = group == "Plus" ? plus : sample
            precondition(v.dual == (group != "Codex"))
            defaults.set(group,forKey:"group")
            v.update()
            precondition(v.reading != nil)
            let bmp = v.bitmapImageRepForCachingDisplay(in:v.bounds)!
            v.cacheDisplay(in:v.bounds,to:bmp)
            let png = bmp.representation(using:.png,properties:[:])!
            precondition(png.count > 1000)
            let name = language + "-" + group.components(separatedBy:" ")[0] + ".png"
            try png.write(to:URL(fileURLWithPath:"dist/"+name))
        }
    }
    print("Passed Pro/Plus, partial data, override persistence, Antigravity, language and eight AppKit renders.")
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if CommandLine.arguments.contains("--check") {
    try check()
} else if CommandLine.arguments.contains("--client-check") {
    let c = CodexClient()
    let first = try c.read(reconnect:false), second = try c.read(reconnect:false)
    precondition(first.weekly == 68 && !first.automaticDual && second.weekly == 68 && second.automaticDual && second.short == 83)
    c.close()
    print("Passed automatic Pro-to-Plus change through a local fixture app server.")
} else {
    let controller = Controller()
    app.delegate = controller
    withExtendedLifetime(controller) { app.run() }
}