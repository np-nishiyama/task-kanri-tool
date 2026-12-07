// タスク帳 — 日付の列に1行ずつタスクを書く、Mac 用の小さなアプリ。
// 画面は同梱の index.html、データは ~/Library/Application Support/TaskBook/tasks.json に保存する。
import Cocoa
import WebKit

/// 長いタスクの別ウインドウが前にあるときも、本体への1回目のクリックをそのまま受け取る
final class BoardWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { NSApp.keyWindow is NSPanel }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate,
    WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {

    var window: NSWindow!
    var web: WKWebView!
    let fm = FileManager.default
    lazy var dataDir: URL = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("TaskBook", isDirectory: true)
    var dataURL: URL { dataDir.appendingPathComponent("tasks.json") }
    var backupDir: URL { dataDir.appendingPathComponent("backups", isDirectory: true) }

    // MARK: 起動
    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        try? fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
        backupToday()

        let content = WKUserContentController()
        content.add(self, name: "tb")
        content.addUserScript(WKUserScript(source: "window.__TB_DATA = \(loadJSON());",
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let cfg = WKWebViewConfiguration()
        cfg.userContentController = content

        web = BoardWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.setValue(false, forKey: "drawsBackground")

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "タスク帳"
        window.minSize = NSSize(width: 480, height: 400)
        window.backgroundColor = NSColor(name: nil) { ap in
            ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 0x14/255, green: 0x15/255, blue: 0x17/255, alpha: 1)
                : NSColor(srgbRed: 0xe9/255, green: 0xea/255, blue: 0xec/255, alpha: 1)
        }
        window.contentView = web
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("TaskBookMain")

        if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: データの読み込み
    /// 保存ファイル → 壊れていれば最新のバックアップ → 初回は同梱の seed.json。どれも無ければ空。
    func loadJSON() -> String {
        if let s = validJSON(at: dataURL) { return s }
        if fm.fileExists(atPath: dataURL.path) {
            // 壊れたファイルは消さずに退避する
            let broken = dataDir.appendingPathComponent("tasks.broken-\(stamp(withTime: true)).json")
            try? fm.moveItem(at: dataURL, to: broken)
            for b in backups().reversed() { if let s = validJSON(at: b) { return s } }
        }
        if let seed = Bundle.main.url(forResource: "seed", withExtension: "json"),
           let s = validJSON(at: seed) {
            write(s)
            return s
        }
        return "null"
    }

    func validJSON(at url: URL) -> String? {
        guard let d = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              obj["tasks"] is [Any],
              let s = String(data: d, encoding: .utf8) else { return nil }
        return s
    }

    // MARK: 保存とバックアップ
    func write(_ s: String) {
        do {
            try Data(s.utf8).write(to: dataURL, options: .atomic)
        } catch {
            let msg = jsString("保存に失敗しました: " + error.localizedDescription)
            web?.evaluateJavaScript("window.tbStatus && tbStatus(\(msg), true)")
        }
    }

    /// 1日1回、起動時に前回までのデータを backups/ に写す（30日分を残す）
    func backupToday() {
        guard fm.fileExists(atPath: dataURL.path) else { return }
        let dest = backupDir.appendingPathComponent("tasks-\(stamp(withTime: false)).json")
        if !fm.fileExists(atPath: dest.path) { try? fm.copyItem(at: dataURL, to: dest) }
        let all = backups()
        if all.count > 30 { for old in all.prefix(all.count - 30) { try? fm.removeItem(at: old) } }
    }

    func backups() -> [URL] {
        let list = (try? fm.contentsOfDirectory(at: backupDir, includingPropertiesForKeys: nil)) ?? []
        return list.filter { $0.lastPathComponent.hasPrefix("tasks-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func stamp(withTime: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = withTime ? "yyyy-MM-dd-HHmmss" : "yyyy-MM-dd"
        return f.string(from: Date())
    }

    func jsString(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        return String(String(data: d, encoding: .utf8)!.dropFirst().dropLast())
    }

    // MARK: 画面からの連絡（保存・コピー）
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let body = m.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "save":
            if let s = body["data"] as? String { write(s) }
        case "copy":
            if let t = body["text"] as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(t, forType: .string)
            }
        case "openEditor":
            if let id = body["id"] as? String, let t = body["text"] as? String {
                openEditor(id: id, text: t, title: body["title"] as? String ?? "タスク")
            }
        case "editorChange":
            if let id = body["id"] as? String, let t = body["text"] as? String { forwardText(id: id, text: t) }
        case "setEditor":   // 期限変更や「元に戻す」を、開いている別ウインドウにも反映
            if let id = body["id"] as? String, let t = body["text"] as? String, let e = editors[id] {
                e.web.evaluateJavaScript("document.getElementById('ta').value = \(jsString(t))")
            }
        case "closeEditor":
            if let id = body["id"] as? String { editors[id]?.panel.close() }
        default: break
        }
    }

    // MARK: 長いタスクを別ウインドウで書く
    var editors: [String: (panel: NSPanel, web: WKWebView)] = [:]

    func openEditor(id: String, text: String, title: String) {
        if let e = editors[id] { e.panel.makeKeyAndOrderFront(nil); return }
        let content = WKUserContentController()
        content.add(self, name: "tb")
        let payload = (try? JSONSerialization.data(withJSONObject: ["id": id, "text": text, "title": title]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "null"
        content.addUserScript(WKUserScript(source: "window.__ED = \(payload);",
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let cfg = WKWebViewConfiguration()
        cfg.userContentController = content
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.setValue(false, forKey: "drawsBackground")
        wv.navigationDelegate = self
        wv.uiDelegate = self

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 340),
                            styleMask: [.titled, .closable, .resizable, .miniaturizable],
                            backing: .buffered, defer: false)
        panel.title = title
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 320, height: 200)
        panel.backgroundColor = window.backgroundColor
        panel.contentView = wv
        panel.delegate = self
        // 開くたびに少しずらして重ねる
        let n = CGFloat(editors.count % 6)
        panel.setFrameTopLeftPoint(NSPoint(x: window.frame.midX - 240 + n * 26, y: window.frame.maxY - 110 - n * 26))
        if let url = Bundle.main.url(forResource: "editor", withExtension: "html") {
            wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        editors[id] = (panel, wv)
        panel.makeKeyAndOrderFront(nil)
    }

    func forwardText(id: String, text: String) {
        web?.evaluateJavaScript("window.tbSetText && tbSetText(\(jsString(id)), \(jsString(text)))")
    }

    func windowWillClose(_ note: Notification) {
        guard let w = note.object as? NSWindow else { return }
        if w === window {
            for e in editors.values { e.panel.close() }
            return
        }
        guard let pair = editors.first(where: { $0.value.panel === w }) else { return }
        let id = pair.key, ed = pair.value
        // 閉じる直前の文字も取りこぼさない
        ed.web.evaluateJavaScript("document.getElementById('ta').value") { [weak self] r, _ in
            if let s = r as? String { self?.forwardText(id: id, text: s) }
            ed.web.configuration.userContentController.removeScriptMessageHandler(forName: "tb")
            self?.editors[id] = nil
        }
    }

    // MARK: 終了前に書きかけを保存する
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let web else { return .terminateNow }
        var done = false
        let finish = { if !done { done = true; NSApp.reply(toApplicationShouldTerminate: true) } }
        web.evaluateJavaScript("window.flushNow ? flushNow(true) : null") { [weak self] result, _ in
            if let s = result as? String { self?.write(s) }
            finish()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { finish() }
        return .terminateLater
    }

    func applicationWillResignActive(_ note: Notification) {
        web?.evaluateJavaScript("window.flushNow && flushNow()")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: リンクは既定のブラウザで開く
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, url.scheme == "https" || url.scheme == "http",
           action.navigationType == .linkActivated || action.targetFrame == nil {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith cfg: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, url.scheme == "https" || url.scheme == "http" {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    // MARK: メニュー（⌘C・⌘V・⌘Z などを効かせるため）
    @objc func openDataFolder(_ sender: Any?) { NSWorkspace.shared.open(dataDir) }
    /// 本体では、タスクの操作ごと戻す（画面の中の履歴）。別ウインドウでは、ふつうの文字の取り消し
    @objc func undoTask(_ sender: Any?) { routeUndo(js: "tbUndo", native: "undo:") }
    @objc func redoTask(_ sender: Any?) { routeUndo(js: "tbRedo", native: "redo:") }
    func routeUndo(js: String, native: String) {
        if NSApp.keyWindow === window { web?.evaluateJavaScript("window.\(js) && \(js)()") }
        else { NSApp.sendAction(Selector((native)), to: nil, from: nil) }
    }
    @objc func reloadPage(_ sender: Any?) {
        web.evaluateJavaScript("window.flushNow ? flushNow(true) : null") { [weak self] r, _ in
            guard let self else { return }
            if let s = r as? String { self.write(s) }
            let content = self.web.configuration.userContentController
            content.removeAllUserScripts()
            content.addUserScript(WKUserScript(source: "window.__TB_DATA = \(self.loadJSON());",
                                               injectionTime: .atDocumentStart, forMainFrameOnly: true))
            self.web.reload()
        }
    }

    func buildMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "タスク帳について",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let open = appMenu.addItem(withTitle: "データのフォルダを開く",
                                   action: #selector(openDataFolder(_:)), keyEquivalent: "")
        open.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "タスク帳を隠す", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "タスク帳を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem(); appItem.submenu = appMenu; main.addItem(appItem)

        let edit = NSMenu(title: "編集")
        edit.addItem(withTitle: "取り消す", action: #selector(undoTask(_:)), keyEquivalent: "z").target = self
        let redo = edit.addItem(withTitle: "やり直す", action: #selector(redoTask(_:)), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        redo.target = self
        edit.addItem(.separator())
        edit.addItem(withTitle: "カット", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "コピー", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem(); editItem.submenu = edit; main.addItem(editItem)

        let view = NSMenu(title: "表示")
        let rl = view.addItem(withTitle: "読み込み直す", action: #selector(reloadPage(_:)), keyEquivalent: "r")
        rl.target = self
        view.addItem(withTitle: "フルスクリーンにする",
                     action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]
        let viewItem = NSMenuItem(); viewItem.submenu = view; main.addItem(viewItem)

        let win = NSMenu(title: "ウインドウ")
        win.addItem(withTitle: "しまう", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let winItem = NSMenuItem(); winItem.submenu = win; main.addItem(winItem)
        NSApp.windowsMenu = win

        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
