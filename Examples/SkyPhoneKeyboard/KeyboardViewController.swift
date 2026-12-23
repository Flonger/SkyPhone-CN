// SkyPhone CN • Offline, read-only keyboard extension.
import UIKit

@MainActor
final class KeyboardViewController: UIInputViewController {
    private let bridge = KeyboardBridge()
    private var input = KeyboardInputGate()
    private var poller: Task<Void, Never>?
    private var undoTask: Task<Void, Never>?
    private var visible = false
    private var document: UUID?
    private var observedText = false
    private var inserted: KeyboardPurpose?
    private var field: KeyboardInputGate.Field = .denied
    private var offersCancel = false
    private var needsManualReview = false

    private let codeLabel = UILabel()
    private let statusLabel = UILabel()
    private let hintLabel = UILabel()
    private let fillKey = UIButton(type: .system)
    private let deleteKey = UIButton(type: .system)
    private let commaKey = UIButton(type: .system)
    private let periodKey = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        buildKeyboard()
        NotificationCenter.default.addObserver(self, selector: #selector(deactivated(_:)),
            name: UIScene.willDeactivateNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visible = true
        reset()
        poller?.cancel()
        poll()
        poller = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                guard let self, self.visible, !Task.isCancelled else { return }
                self.poll()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        stopPolling()
        super.viewWillDisappear(animated)
    }

    @objc private func deactivated(_ notification: Notification) {
        guard let scene = notification.object as? UIScene,
              scene === viewIfLoaded?.window?.windowScene else { return }
        reset()
    }

    private func observe(_ change: KeyboardInputGate.Change) {
        guard input.preparing else { return }
        guard onScreen else { reset(); return }
        let proxy = textDocumentProxy
        input.changed(change, document: proxy.documentIdentifier, field: classify(proxy))
        if !input.preparing { show("已停止操作", "请核对输入框。") }
    }

    override func textWillChange(_ textInput: (any UITextInput)?) {
        observe(.textWill)
        super.textWillChange(textInput)
    }

    override func selectionWillChange(_ textInput: (any UITextInput)?) {
        observe(.selectionWill)
        super.selectionWillChange(textInput)
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        observe(.selectionDid)
        super.selectionDidChange(textInput)
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        observe(.textDid)
        super.textDidChange(textInput)
        guard onScreen, let document else { return }
        let proxy = textDocumentProxy
        // Invalidate a pending tap immediately, even for edits completed
        // between two reads of the shared file.
        if document != proxy.documentIdentifier || field != classify(proxy) {
            reset()
        } else if field != .denied && proxy.hasText {
            observedText = true
            if !input.preparing { fillKey.isEnabled = false }
        } else if observedText {
            reset()
        }
    }

    private func stopPolling() {
        visible = false
        poller?.cancel()
        poller = nil
        reset()
    }

    private func reset() {
        undoTask?.cancel()
        undoTask = nil
        document = nil
        field = .denied
        observedText = false
        inserted = nil
        needsManualReview = false
        input.reset()
        deleteKey.isEnabled = false
        commaKey.isEnabled = false
        periodKey.isEnabled = false
        show("正在准备", "请点选要回复的聊天输入框。")
    }

    private var onScreen: Bool {
        guard visible, let view = viewIfLoaded, let window = view.window,
              !window.isHidden, !view.isHidden, view.alpha > 0, !view.bounds.isEmpty else { return false }
        if let scene = window.windowScene, scene.activationState != .foregroundActive { return false }
        return true
    }

    // Secure and specialized fields are excluded before consulting the draft.
    private func classify(_ proxy: any UITextDocumentProxy) -> KeyboardInputGate.Field {
        guard proxy.isSecureTextEntry != true else { return .denied }
        let purpose: UITextContentType? = proxy.textContentType ?? nil
        if let purpose, !purpose.rawValue.isEmpty { return .denied }
        switch (proxy.keyboardType ?? .default, proxy.returnKeyType ?? .default) {
        case (.default, .default): return .plain
        case (.default, .send): return .send
        case (.default, .search), (.webSearch, .search), (.webSearch, .default): return .search
        default: return .denied
        }
    }

    private func poll(manual: Bool = false) {
        guard onScreen else {
            if document != nil { reset() }
            return
        }
        guard undoTask == nil else { return }
        let proxy = textDocumentProxy
        let id = proxy.documentIdentifier
        let kind = classify(proxy)
        let allowed = kind != .denied
        let hasText = allowed && proxy.hasText
        if document != id || field != kind || (observedText && !hasText) {
            // A new field, a changed field type or a cleared message starts a
            // fresh request. A tap on the previous field cannot carry over.
            reset()
            document = id
            field = kind
            if manual { return }
        }
        observedText = hasText
        deleteKey.isEnabled = hasText
        commaKey.isEnabled = allowed
        periodKey.isEnabled = allowed
        let available = bridge.available
        let packet = available ? bridge.read() : nil
        if input.preparing {
            let original = input.preparation
            let result = input.advance(packet, document:id, field:kind, hasText:hasText)
            switch result {
            case .draft, .waiting:
                guard let original, exactDraft(original.text, in:proxy) else {
                    needsManualReview = true
                    cancelPreparing()
                    return
                }
                if result == .draft {
                    show("我的草稿", "开启语音直发后，可说「发送这条」或「撤销」。", code:true, cancel:true)
                } else {
                    show(kind == .send ? "回车发送" : "等待发送",
                         "正在核对。修改文字或点“取消”可停止。", code:true, cancel:true)
                }
            case .commit, .undo:
                // The gate consumed the attempt before either operation.
                guard let original, let packet, let latest = bridge.read(),
                      latest == packet, latest.confirms(original, at:Date()) else {
                    show("已停止操作", "请核对输入框。")
                    return
                }
                let current = textDocumentProxy
                guard onScreen, document == id, current.documentIdentifier == id,
                      inserted == .prepare || inserted == .reply, classify(current) == kind,
                      current.hasText, exactDraft(original.text, in:current) else {
                    reset()
                    return
                }
                if result == .undo {
                    undo(latest, document:id, field:kind)
                    return
                }
                guard kind == .send, latest.purpose == .commit else { reset(); return }
                inserted = .commit
                current.insertText("\n")
                // Hosts choose what Return means. Do not claim delivery.
                show("请核对结果", "已按一次发送键，不会重试。")
            default:
                if input.preparing {
                    show("正在核对", "如需停止，请点“取消”。", code:true, cancel:true)
                } else {
                    show("已停止操作", "请核对输入框。")
                }
            }
            return
        }
        let result = input.poll(packet, eligible:available && allowed && !hasText && inserted == nil,
                                manual:manual, field:kind, document:id)
        if !allowed {
            show("此处不支持填入", "请在普通聊天或搜索输入框中使用。")
        } else if inserted == .search {
            show("已填入联系人", "请核对搜索结果。")
        } else if inserted == .commit {
            show("请核对结果", "已按一次发送键，不会重试。")
        } else if needsManualReview {
            show("请手动核对", "无法确认完整草稿，已停止发送和撤销。")
        } else if inserted != nil {
            show(hasText ? "已填入，请核对" : "请核对输入框", "发送由你确认。")
        } else if hasText {
            show("当前已有文字", "不会覆盖。清空后可以重新口述。")
        } else if !available {
            show("未连接 SkyPhone", "请到 SkyPhone 设置检查键盘，无需完全访问。")
        } else {
            switch result {
            case .idle, .draft, .waiting, .commit, .undo:
                if kind == .search {
                    show("搜索框为空", "可以填入联系人，不会按回车。", code:true)
                } else {
                    show("输入框为空", "说“帮我回复”即可填入草稿。", code:true)
                }
            case .pending:
                show("回复已备好", "轻点“填入”后核对，发送由你确认。", code: true, pending: true)
            case .insert(let text):
                // Read the current proxy again after the shared-file read.
                guard let packet, let latest = bridge.read(), latest == packet,
                      latest.text.utf8.elementsEqual(text.utf8) else { reset(); return }
                let current = textDocumentProxy
                guard onScreen, current.documentIdentifier == id, classify(current) == kind,
                      !current.hasText, inserted == nil, !text.isEmpty,
                      text.rangeOfCharacter(from: .newlines) == nil else {
                    reset()
                    return
                }
                inserted = packet.purpose
                current.insertText(text)
                if input.preparing {
                    show("正在核对", "如需停止，请点“取消”。", code:true, cancel:true)
                } else if packet.purpose == .search {
                    show("已填入联系人", "请核对搜索结果。")
                } else {
                    show("请核对输入框", "发送由你确认。")
                }
            }
        }
    }

    // Examine only the focused draft during its receipt lifetime. Never log,
    // retain or send the host's context or selection to the containing app.
    private func exactDraft(_ expected: String, in proxy: any UITextDocumentProxy) -> Bool {
        KeyboardDraftCheck.exact(expected, before:proxy.documentContextBeforeInput,
                                 after:proxy.documentContextAfterInput, selection:proxy.selectedText)
    }

    private func undo(_ packet: KeyboardPacket, document id: UUID, field kind: KeyboardInputGate.Field) {
        guard packet.purpose == .undo, undoTask == nil else { return }
        show("正在撤销", "请保持输入框不变。", cancel:true)
        undoTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer {
                if !Task.isCancelled {
                    self.undoTask = nil
                    self.needsManualReview = true
                    self.show("请核对输入框", "撤销已停止。请核对剩余文字。")
                }
            }
            // No select-all, cursor moves, clipboard or blind deletion. Every
            // backspace requires the exact remaining original prefix. A slow
            // host may still report the preceding snapshot; wait, never repeat.
            var remaining = packet.text
            var previous: String?
            while !Task.isCancelled {
                guard self.onScreen, self.document == id, self.bridge.read() == packet else { return }
                let current = self.textDocumentProxy
                guard current.documentIdentifier == id, self.classify(current) == kind,
                      packet.valid(at:Date()) else { return }
                if !current.hasText {
                    self.reset()
                    return
                }
                if let previous, self.exactDraft(previous, in:current) {
                    do { try await Task.sleep(for:.milliseconds(12)) } catch { return }
                    continue
                }
                guard !remaining.isEmpty, self.exactDraft(remaining, in:current) else { return }
                previous = remaining
                remaining.removeLast()
                current.deleteBackward()
                await Task.yield()
            }
        }
    }

    private func show(_ title: String, _ hint: String, code: Bool = false,
                      pending: Bool = false, cancel: Bool = false) {
        let label = code ? "SKY \(input.code)" : "SKY"
        if codeLabel.text != label { codeLabel.text = label }
        if statusLabel.text != title {
            statusLabel.font = code && cancel ? .systemFont(ofSize:22, weight:.bold)
                                                   : .systemFont(ofSize:15, weight:.semibold)
            statusLabel.text = title
        }
        if hintLabel.text != hint { hintLabel.text = hint }
        if offersCancel != cancel {
            offersCancel = cancel
            configure(fillKey, title:cancel ? "取消" : "填入",
                      label:cancel ? "停止草稿操作" : "填入待确认的回复")
        }
        fillKey.isEnabled = pending || cancel
    }

    @objc private func cancelPreparing() {
        guard input.preparing || undoTask != nil else { return }
        undoTask?.cancel()
        undoTask = nil
        input.reset()
        show("已停止操作", "请核对输入框。")
    }

    @objc private func fill() {
        guard fillKey.isEnabled else { return }
        if offersCancel { cancelPreparing(); return }
        poll(manual: true)
    }

    @objc private func edit(_ sender: UIButton) {
        let proxy = textDocumentProxy
        cancelPreparing()
        guard onScreen, document == proxy.documentIdentifier, field != .denied,
              field == classify(proxy) else { return }
        if sender === deleteKey {
            if proxy.hasText { proxy.deleteBackward() }
        } else if sender === commaKey || sender === periodKey {
            proxy.insertText(sender === commaKey ? "，" : "。")
        }
    }

    @objc private func closeKeyboard() {
        stopPolling()
        dismissKeyboard()
    }

    private func buildKeyboard() {
        codeLabel.font = .monospacedSystemFont(ofSize: 26, weight: .bold)
        codeLabel.adjustsFontSizeToFitWidth = true
        codeLabel.minimumScaleFactor = 0.58
        codeLabel.textAlignment = .center
        codeLabel.textColor = .label
        codeLabel.text = "SKY"
        codeLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.76
        statusLabel.textColor = .label
        hintLabel.font = .systemFont(ofSize: 13)
        hintLabel.textColor = .secondaryLabel
        hintLabel.numberOfLines = 2
        hintLabel.adjustsFontSizeToFitWidth = true
        hintLabel.minimumScaleFactor = 0.8
        let explanation = UIStackView(arrangedSubviews: [statusLabel, hintLabel])
        explanation.axis = .vertical
        explanation.spacing = 3
        let header = UIStackView(arrangedSubviews: [codeLabel, explanation])
        header.alignment = .center
        header.spacing = 12
        codeLabel.widthAnchor.constraint(equalTo: header.widthAnchor, multiplier: 0.39).isActive = true

        let globe = UIButton(type: .system)
        let close = UIButton(type: .system)
        configure(globe, symbol: "globe", label: "切换键盘")
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        configure(commaKey, title: "，", label: "逗号")
        configure(periodKey, title: "。", label: "句号")
        configure(deleteKey, symbol: "delete.left", label: "删除")
        for key in [commaKey, periodKey, deleteKey] {
            key.isEnabled = false
            key.addTarget(self, action: #selector(edit(_:)), for: .touchUpInside)
        }
        configure(fillKey, title: "填入", label: "填入待确认的回复")
        fillKey.isEnabled = false
        fillKey.addTarget(self, action: #selector(fill), for: .touchUpInside)
        configure(close, symbol: "keyboard.chevron.compact.down", label: "收起键盘")
        close.addTarget(self, action: #selector(closeKeyboard), for: .touchUpInside)
        for key in [globe, commaKey, periodKey, fillKey, deleteKey, close] {
            key.addTarget(self, action: #selector(cancelPreparing), for: .touchDown)
        }
        let keys = UIStackView(arrangedSubviews: [globe, commaKey, periodKey, fillKey, deleteKey, close])
        keys.spacing = 6
        for key in [globe, commaKey, periodKey, deleteKey, close] {
            let width = key.widthAnchor.constraint(equalToConstant: 44)
            width.priority = .defaultHigh
            width.isActive = true
            key.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let stack = UIStackView(arrangedSubviews: [header, keys])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        let height = view.heightAnchor.constraint(equalToConstant: 144)
        height.priority = UILayoutPriority(999)
        let rowHeight = keys.heightAnchor.constraint(equalToConstant: 44)
        rowHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            height, rowHeight,
            stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -10)
        ])
    }

    private func configure(_ key: UIButton, symbol: String? = nil, title: String? = nil, label: String) {
        var style = UIButton.Configuration.filled()
        style.cornerStyle = .medium
        style.baseBackgroundColor = key === fillKey ? .systemBlue : .secondarySystemGroupedBackground
        style.baseForegroundColor = key === fillKey ? .white : .label
        style.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 4, bottom: 5, trailing: 4)
        style.title = title
        if let symbol { style.image = UIImage(systemName: symbol) }
        key.configuration = style
        key.accessibilityLabel = label
    }
}
