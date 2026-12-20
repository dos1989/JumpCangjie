import Cocoa
import InputMethodKit
import os.log

private let jcLog = OSLog(subsystem: "com.doswong.inputmethod.JumpCangjie", category: "input")

/// Jump倉頡 input controller.
/// Accepts Latin Cangjie codes; marked/composition text shows Chinese candidates.
/// Defensive multi-API path for AppKit + Electron/Chromium clients (e.g. Cursor).
/// Candidate UI uses system IMKCandidates (vertical scrolling panel).
/// Display strings prefix 1–9 so the panel always shows selection numbers;
/// commit paths strip that prefix and insert Chinese only.
@objc(JumpCangjieInputController)
class JumpCangjieInputController: IMKInputController {
	private var buffer: String = ""
	/// Current Chinese candidate strings for the composition buffer.
	private var candidateList: [String] = []
	/// Index highlighted in IMKCandidates (Space / Return commit this).
	private var highlightedIndex: Int = 0
	private var candidatePanel: IMKCandidates?
	/// Last known client identity for logs (bundleId / class).
	private var lastClientDesc: String = "?"
	/// Some Electron clients reject marked text; we still keep buffer and commit via insertText.
	private var markedTextAccepted: Bool = true
	/// Guard against Chromium delivering the same key via both `handle` and `inputText`.
	private var lastHandledKeyCode: UInt16 = .max
	private var lastHandledAt: TimeInterval = 0

	/// US ANSI keyCode → lowercase letter (independent of modifiers / Jump quirks).
	private static let keyCodeToLetter: [UInt16: Character] = [
		0: "a", 11: "b", 8: "c", 2: "d", 14: "e", 3: "f", 5: "g", 4: "h",
		34: "i", 38: "j", 40: "k", 37: "l", 46: "m", 45: "n", 31: "o", 35: "p",
		12: "q", 15: "r", 1: "s", 17: "t", 32: "u", 9: "v", 13: "w", 7: "x",
		16: "y", 6: "z",
	]

	/// Default IMK selection keys: virtual key codes for digits 1–9 (US layout).
	private static let selectionKeyCodes: [NSNumber] = [
		18, 19, 20, 21, 23, 22, 26, 28, 25,
	].map { NSNumber(value: $0) }

	/// Electron / some Chromium embeds want both location & length = NSNotFound.
	private static let notFoundRange = NSRange(location: NSNotFound, length: NSNotFound)

	override init!(server: IMKServer!, delegate: Any!, client inputClient: Any!) {
		super.init(server: server, delegate: delegate, client: inputClient)
		if let panel = IMKCandidates(server: server, panelType: kIMKSingleColumnScrollingCandidatePanel) {
			panel.setSelectionKeys(Self.selectionKeyCodes)
			// Controller first: letters / Space keep working while panel is visible;
			// we forward arrows to the panel when needed.
			panel.setAttributes([
				(IMKCandidatesOpacityAttributeName as String): NSNumber(value: Float(1.0)),
				(IMKCandidatesSendServerKeyEventFirst as String): NSNumber(value: true),
			])
			candidatePanel = panel
			Self.fileLog("InputController created panel=kIMKSingleColumnScrollingCandidatePanel")
		} else {
			Self.fileLog("InputController created — IMKCandidates init failed")
		}
		os_log("[JumpCangjie] InputController created", log: jcLog, type: .info)
	}

	// MARK: - Server lifecycle

	override func activateServer(_ sender: Any!) {
		super.activateServer(sender)
		let client = resolveClient(sender)
		lastClientDesc = describeClient(client, sender: sender)
		markedTextAccepted = true
		Self.fileLog("activateServer client=\(lastClientDesc)")
		os_log("[JumpCangjie] activateServer %{public}@", log: jcLog, type: .info, lastClientDesc)
	}

	override func deactivateServer(_ sender: Any!) {
		Self.fileLog("deactivateServer client=\(describeClient(resolveClient(sender), sender: sender))")
		clearComposition(client: resolveClient(sender))
		super.deactivateServer(sender)
	}

	override func recognizedEvents(_ sender: Any!) -> Int {
		// keyDown + flagsChanged: Chromium/Electron sometimes needs flagsChanged recognized
		// so modifier state stays in sync with handle/inputText paths.
		return Int(NSEvent.EventTypeMask.keyDown.rawValue | NSEvent.EventTypeMask.flagsChanged.rawValue)
	}

	// MARK: - Primary key path (AppKit / most native apps)

	override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
		guard let event = event else { return false }

		if event.type == .flagsChanged {
			return false
		}
		if event.type != .keyDown {
			return false
		}

		let client = resolveClient(sender)
		lastClientDesc = describeClient(client, sender: sender)

		let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
		let hasControl = modifiers.contains(.control)
		let hasCommand = modifiers.contains(.command)
		let hasOption = modifiers.contains(.option)

		// Real Ctrl shortcuts always pass through.
		if hasControl {
			return false
		}

		let keyCode = event.keyCode
		let chars = event.charactersIgnoringModifiers ?? ""
		let letter = Self.letter(from: event)

		Self.fileLog(
			"keyDown keyCode=\(keyCode) chars=\(chars) letter=\(letter.map(String.init) ?? "-") " +
				"cmd=\(hasCommand) opt=\(hasOption) buffer=\(buffer) client=\(lastClientDesc)"
		)

		// Arrow / page navigation while 選字窗 is visible → let IMKCandidates handle.
		if shouldForwardNavigationToPanel(keyCode: keyCode) {
			Self.fileLog("candidates navigate keyCode=\(keyCode)")
			candidatePanel?.interpretKeyEvents([event])
			return true
		}

		return handleKeyDown(
			keyCode: keyCode,
			chars: chars,
			letter: letter,
			hasCommand: hasCommand,
			hasOption: hasOption,
			client: client
		)
	}

	// MARK: - Text input path (Electron / Chromium often prefer this)

	/// Older / alternate IMK entry used by some clients when they don't deliver NSEvent to `handle`.
	/// Jump Desktop sometimes injects letters as text (not keycodes) — treat ASCII a–z as codes.
	override func inputText(_ string: String!, client sender: Any!) -> Bool {
		let client = resolveClient(sender)
		lastClientDesc = describeClient(client, sender: sender)
		let text = string ?? ""
		Self.fileLog("inputText string=\(text) buffer=\(buffer) client=\(lastClientDesc)")

		if text.isEmpty {
			Self.fileLog("PASS_THROUGH? inputText empty")
			return false
		}

		// Space while composing → commit highlighted / first
		if text == " ", !buffer.isEmpty {
			return commitCandidate(index: commitIndex(), client: client)
		}

		// Digits 1–9 → candidate select
		if text.count == 1, let ch = text.first, ch >= "1", ch <= "9", !buffer.isEmpty {
			let idx = Int(String(ch))! - 1
			if idx < candidateList.count {
				return commitCandidate(index: idx, client: client)
			}
			Self.fileLog("CONSUMED digit=\(ch) (no such candidate) buffer=\(buffer)")
			return true
		}

		// a–z (single) → Cangjie code — ALWAYS consume
		if text.count == 1, let ch = text.lowercased().first, ch >= "a", ch <= "z" {
			return appendLetter(ch, client: client)
		}

		// Multi-char ASCII letters (Jump unicode/text injection of codes)
		let lowered = text.lowercased()
		if !lowered.isEmpty, lowered.allSatisfy({ $0 >= "a" && $0 <= "z" }) {
			for ch in lowered {
				buffer.append(ch)
			}
			if buffer.count > 8 {
				buffer = String(buffer.suffix(8))
			}
			refreshComposition(client: client)
			Self.fileLog("CONSUMED inputText multi-letter code=\(buffer) marked=\(markedPreview()) candidates=\(candidateList.count)")
			return true
		}

		// Other text while composing: commit then let client handle
		if !buffer.isEmpty {
			_ = commitCandidate(index: commitIndex(), client: client, clearOnlyIfNoCandidate: true)
		}
		Self.fileLog("PASS_THROUGH? inputText other string=\(text)")
		return false
	}

	/// Full inputText with keyCode — Chromium/Electron common path.
	override func inputText(
		_ string: String!,
		key keyCode: Int,
		modifiers flags: Int,
		client sender: Any!
	) -> Bool {
		let client = resolveClient(sender)
		lastClientDesc = describeClient(client, sender: sender)

		let mods = NSEvent.ModifierFlags(rawValue: UInt(flags)).intersection(.deviceIndependentFlagsMask)
		let hasControl = mods.contains(.control)
		let hasCommand = mods.contains(.command)
		let hasOption = mods.contains(.option)

		if hasControl {
			return false
		}

		let text = string ?? ""
		let letter: Character? = {
			if let mapped = Self.keyCodeToLetter[UInt16(keyCode)] {
				return mapped
			}
			guard text.count == 1, let ch = text.lowercased().first, ch >= "a", ch <= "z" else {
				return nil
			}
			return ch
		}()

		Self.fileLog(
			"inputText:key keyCode=\(keyCode) string=\(text) letter=\(letter.map(String.init) ?? "-") " +
				"cmd=\(hasCommand) opt=\(hasOption) buffer=\(buffer) client=\(lastClientDesc)"
		)

		return handleKeyDown(
			keyCode: UInt16(keyCode),
			chars: text,
			letter: letter,
			hasCommand: hasCommand,
			hasOption: hasOption,
			client: client
		)
	}

	/// Chromium often routes Delete / Return / Escape through didCommand instead of keyDown.
	override func didCommand(by aSelector: Selector!, client sender: Any!) -> Bool {
		guard let aSelector else { return false }
		let client = resolveClient(sender)
		lastClientDesc = describeClient(client, sender: sender)
		let name = NSStringFromSelector(aSelector)
		Self.fileLog("didCommand sel=\(name) buffer=\(buffer) client=\(lastClientDesc)")

		switch name {
		case "deleteBackward:", "deleteBackwardByDecomposingPreviousCharacter:":
			if buffer.isEmpty {
				return false
			}
			buffer.removeLast()
			refreshComposition(client: client)
			return true

		case "deleteForward:":
			if buffer.isEmpty {
				return false
			}
			// Treat as clear-one while composing
			buffer.removeLast()
			refreshComposition(client: client)
			return true

		case "insertNewline:", "insertLineBreak:", "insertParagraphSeparator:":
			if buffer.isEmpty {
				return false
			}
			return commitCandidate(index: commitIndex(), client: client)

		case "insertTab:":
			if buffer.isEmpty {
				return false
			}
			return commitCandidate(index: commitIndex(), client: client)

		case "cancelOperation:", "complete:", "abort:":
			if buffer.isEmpty {
				return false
			}
			clearComposition(client: client)
			return true

		case "moveUp:", "moveDown:", "moveLeft:", "moveRight:",
		     "pageUp:", "pageDown:", "scrollPageUp:", "scrollPageDown:":
			if buffer.isEmpty || candidateList.isEmpty {
				return false
			}
			// DidCommand path has no NSEvent; nudge highlight locally.
			nudgeHighlight(forCommand: name)
			updateMarked(client: client)
			return true

		default:
			// Unknown command while composing: commit best match, then pass through
			if !buffer.isEmpty {
				_ = commitCandidate(index: commitIndex(), client: client, clearOnlyIfNoCandidate: true)
			}
			return false
		}
	}

	// MARK: - IMKCandidates data + callbacks

	override func candidates(_ sender: Any!) -> [Any]! {
		if !candidateList.isEmpty {
			return Self.numberedDisplayList(candidateList)
		}
		// Keep panel populated with code while composing with no dict hit yet.
		if !buffer.isEmpty {
			return Self.numberedDisplayList([buffer])
		}
		return []
	}

	override func candidateSelectionChanged(_ candidateString: NSAttributedString!) {
		guard let text = candidateString?.string, !text.isEmpty else { return }
		let raw = Self.unnumberedCandidate(text)
		if let idx = candidateList.firstIndex(of: raw) {
			highlightedIndex = idx
			Self.fileLog("candidates selectionChanged idx=\(idx) text=\(raw)")
			updateMarked(client: resolveClient(nil))
		}
	}

	override func candidateSelected(_ candidateString: NSAttributedString!) {
		guard let text = candidateString?.string, !text.isEmpty else { return }
		let raw = Self.unnumberedCandidate(text)
		let client = resolveClient(nil)
		Self.fileLog("candidates candidateSelected display=\(text) commit=\(raw)")
		insertCommitted(raw, client: client)
		clearBufferOnly()
		updateMarked(client: client)
		hideCandidatePanel(reason: "candidateSelected")
	}

	/// Chromium/Electron queries composition via these instead of only reading marked text.
	override func composedString(_ sender: Any!) -> Any! {
		if candidateList.indices.contains(highlightedIndex) {
			return candidateList[highlightedIndex] as NSString
		}
		if let first = candidateList.first {
			return first as NSString
		}
		return buffer as NSString
	}

	override func originalString(_ sender: Any!) -> NSAttributedString! {
		return NSAttributedString(string: buffer)
	}

	override func commitComposition(_ sender: Any!) {
		let client = resolveClient(sender)
		Self.fileLog("commitComposition buffer=\(buffer) client=\(describeClient(client, sender: sender))")
		if buffer.isEmpty {
			return
		}
		_ = commitCandidate(index: commitIndex(), client: client, clearOnlyIfNoCandidate: true)
	}

	override func cancelComposition() {
		Self.fileLog("cancelComposition buffer=\(buffer) client=\(lastClientDesc)")
		clearComposition(client: resolveClient(nil))
		super.cancelComposition()
	}

	// MARK: - Shared key logic

	@discardableResult
	private func handleKeyDown(
		keyCode: UInt16,
		chars: String,
		letter: Character?,
		hasCommand: Bool,
		hasOption: Bool,
		client: IMKTextInput?
	) -> Bool {
		// Dedupe dual delivery (handle + inputText) within ~25ms for same keyCode.
		let now = ProcessInfo.processInfo.systemUptime
		if keyCode == lastHandledKeyCode, now - lastHandledAt < 0.025 {
			Self.fileLog("dedupe skip keyCode=\(keyCode) client=\(lastClientDesc)")
			return true
		}
		lastHandledKeyCode = keyCode
		lastHandledAt = now

		// Escape — clear composition
		if keyCode == 53 {
			clearComposition(client: client)
			Self.fileLog("CONSUMED Escape clear")
			return true
		}

		// Backspace (accept even with phantom Cmd from Jump)
		if keyCode == 51 {
			if buffer.isEmpty {
				Self.fileLog("PASS_THROUGH? Backspace buffer empty")
				return false
			}
			buffer.removeLast()
			refreshComposition(client: client)
			Self.fileLog("CONSUMED Backspace code=\(buffer) marked=\(markedPreview()) candidates=\(candidateList.count)")
			return true
		}

		// Space — commit highlighted / first candidate
		if keyCode == 49 {
			if buffer.isEmpty {
				Self.fileLog("PASS_THROUGH? Space buffer empty")
				return false
			}
			return commitCandidate(index: commitIndex(), client: client)
		}

		// Return / Enter — commit highlighted / first candidate
		if keyCode == 36 || keyCode == 76 {
			if buffer.isEmpty {
				Self.fileLog("PASS_THROUGH? Return buffer empty")
				return false
			}
			return commitCandidate(index: commitIndex(), client: client)
		}

		// Number keys 1–9 — select candidate (ignore phantom Cmd)
		if let ch = chars.first, ch >= "1", ch <= "9", !buffer.isEmpty {
			let idx = Int(String(ch))! - 1
			if idx < candidateList.count {
				return commitCandidate(index: idx, client: client)
			}
			Self.fileLog("CONSUMED digit=\(ch) (no such candidate) buffer=\(buffer)")
			return true
		}

		// a–z → Cangjie code. ALWAYS consume while JumpCangjie is active.
		// Accept even if Jump left phantom Cmd set. Option+letter only passes
		// through when not composing (special chars); otherwise still consume.
		if let ch = letter {
			if hasOption, buffer.isEmpty {
				Self.fileLog("PASS_THROUGH? Option+\(ch) buffer empty")
				return false
			}
			return appendLetter(ch, client: client)
		}

		// Non-composition key with Command (e.g. Cmd+S): pass through.
		if hasCommand {
			if !buffer.isEmpty {
				_ = commitCandidate(index: commitIndex(), client: client, clearOnlyIfNoCandidate: true)
			}
			Self.fileLog("PASS_THROUGH? Cmd keyCode=\(keyCode)")
			return false
		}

		// Other keys while composing: commit best match then pass through
		if !buffer.isEmpty {
			_ = commitCandidate(index: commitIndex(), client: client, clearOnlyIfNoCandidate: true)
		}
		Self.fileLog("PASS_THROUGH? keyCode=\(keyCode) chars=\(chars)")
		return false
	}

	@discardableResult
	private func appendLetter(_ ch: Character, client: IMKTextInput?) -> Bool {
		buffer.append(ch)
		if buffer.count > 8 {
			buffer = String(buffer.suffix(8))
		}
		refreshComposition(client: client)
		let panelVisible = candidatePanel?.isVisible() ?? false
		Self.fileLog(
			"CONSUMED code=\(buffer) marked=\(markedPreview()) candidates=\(candidateList.count) shown=\(panelVisible ? "Y" : "N")"
		)
		return true
	}

	private func markedPreview() -> String {
		if candidateList.indices.contains(highlightedIndex) {
			return candidateList[highlightedIndex]
		}
		return candidateList.first ?? buffer
	}

	/// Display-only labels: `1 日`, `2 曰`, … First 9 numbered; later items stay bare.
	private static func numberedDisplayList(_ source: [String]) -> [String] {
		source.enumerated().map { idx, text in
			if idx < 9 {
				return "\(idx + 1) \(text)"
			}
			return text
		}
	}

	/// Strip a leading `1 `–`9 ` display prefix so commit inserts Chinese only.
	private static func unnumberedCandidate(_ display: String) -> String {
		guard display.count >= 3 else { return display }
		let chars = Array(display)
		if chars[0] >= "1", chars[0] <= "9", chars[1] == " " {
			return String(chars.dropFirst(2))
		}
		return display
	}

	private func commitIndex() -> Int {
		if candidateList.indices.contains(highlightedIndex) {
			return highlightedIndex
		}
		return 0
	}

	private func shouldForwardNavigationToPanel(keyCode: UInt16) -> Bool {
		guard let panel = candidatePanel, panel.isVisible(), !candidateList.isEmpty else {
			return false
		}
		// down / up / left / right / pageUp / pageDown
		return keyCode == 125 || keyCode == 126 || keyCode == 123 || keyCode == 124
			|| keyCode == 116 || keyCode == 121
	}

	private func nudgeHighlight(forCommand name: String) {
		guard !candidateList.isEmpty else { return }
		switch name {
		case "moveDown:", "moveRight:", "pageDown:", "scrollPageDown:":
			highlightedIndex = min(highlightedIndex + 1, candidateList.count - 1)
		case "moveUp:", "moveLeft:", "pageUp:", "scrollPageUp:":
			highlightedIndex = max(highlightedIndex - 1, 0)
		default:
			break
		}
		Self.fileLog("candidates nudge idx=\(highlightedIndex) via \(name)")
	}

	// MARK: - Client / letter helpers

	/// IMK sometimes hands a client that fails a direct Swift cast; fall back to `client()`.
	private func resolveClient(_ sender: Any?) -> IMKTextInput? {
		if let c = sender as? IMKTextInput {
			return c
		}
		if let c = self.client() {
			return c
		}
		return nil
	}

	private func describeClient(_ client: IMKTextInput?, sender: Any?) -> String {
		var bundleId = "?"
		var className = "?"

		let probe: AnyObject? = (client as AnyObject?) ?? (sender as AnyObject?)
		if let obj = probe {
			className = NSStringFromClass(type(of: obj))
			let sel = NSSelectorFromString("bundleIdentifier")
			if obj.responds(to: sel),
			   let bid = obj.perform(sel)?.takeUnretainedValue() as? String,
			   !bid.isEmpty {
				bundleId = bid
			}
		}

		// bundleIdentifier() is on IMKTextInput in many clients
		if bundleId == "?", let client {
			let obj = client as AnyObject
			let sel = NSSelectorFromString("bundleIdentifier")
			if obj.responds(to: sel),
			   let bid = obj.perform(sel)?.takeUnretainedValue() as? String,
			   !bid.isEmpty {
				bundleId = bid
			}
			if className == "?" {
				className = NSStringFromClass(type(of: obj))
			}
		}

		return "\(bundleId)/\(className)"
	}

	private static func letter(from event: NSEvent) -> Character? {
		if let mapped = keyCodeToLetter[event.keyCode] {
			return mapped
		}
		let chars = event.charactersIgnoringModifiers ?? ""
		guard chars.count == 1, let ch = chars.lowercased().first, ch >= "a", ch <= "z" else {
			return nil
		}
		return ch
	}

	private static func fileLog(_ message: String) {
		let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
		let path = (NSString(string: "~/Library/Logs/JumpCangjie.log").expandingTildeInPath) as String
		if !FileManager.default.fileExists(atPath: path) {
			FileManager.default.createFile(atPath: path, contents: nil)
		}
		guard let handle = FileHandle(forWritingAtPath: path) else { return }
		defer { try? handle.close() }
		handle.seekToEndOfFile()
		if let data = line.data(using: .utf8) {
			handle.write(data)
		}
	}

	// MARK: - Composition (Chinese preview)

	/// Marked text shows Chinese candidate(s), not raw Latin codes.
	private func refreshComposition(client: IMKTextInput?) {
		candidateList = CangjieDictionary.shared.candidates(for: buffer)
		highlightedIndex = 0
		let preview = candidateList.prefix(12).joined(separator: ",")
		let more = candidateList.count > 12 ? ",…" : ""
		Self.fileLog("lookup=\(buffer) results=\(candidateList.count) sample=\(preview)\(more)")
		os_log(
			"[JumpCangjie] lookup=%{public}@ results=%d",
			log: jcLog,
			type: .info,
			buffer,
			candidateList.count
		)
		updateMarked(client: client)
		updateCandidatePanel()
	}

	private func updateMarked(client: IMKTextInput?) {
		guard let client = client else {
			Self.fileLog("updateMarked skipped — nil client (buffer=\(buffer))")
			return
		}

		if buffer.isEmpty {
			setMarkedCompat("", selectionLength: 0, client: client)
			return
		}

		// Show Chinese preview when we have a match; otherwise show code with underline.
		let marked: String
		if candidateList.indices.contains(highlightedIndex) {
			marked = candidateList[highlightedIndex]
		} else if let first = candidateList.first {
			marked = first
		} else {
			marked = buffer
		}

		setMarkedCompat(marked, selectionLength: (marked as NSString).length, client: client)
	}

	/// Try attributed → plain NSString marked text; log if client may be ignoring it.
	private func setMarkedCompat(_ text: String, selectionLength: Int, client: IMKTextInput) {
		let sel = NSRange(location: 0, length: selectionLength)
		let replacement = Self.notFoundRange

		if text.isEmpty {
			// Clear: try NSString then empty attributed
			client.setMarkedText("" as NSString, selectionRange: sel, replacementRange: replacement)
			return
		}

		let attrs: [NSAttributedString.Key: Any] = [
			.underlineStyle: NSUnderlineStyle.single.rawValue,
		]
		let attr = NSAttributedString(string: text, attributes: attrs)

		// Prefer attributed (native AppKit); fall back to plain NSString for picky Chromium embeds.
		client.setMarkedText(attr, selectionRange: sel, replacementRange: replacement)

		// Second pass with plain NSString — some Electron clients only honor this form.
		// Harmless for AppKit (overwrite with same content).
		if !markedTextAccepted || lastClientDesc.lowercased().contains("cursor")
			|| lastClientDesc.lowercased().contains("electron")
			|| lastClientDesc.lowercased().contains("chrom") {
			client.setMarkedText(text as NSString, selectionRange: sel, replacementRange: replacement)
			Self.fileLog("setMarkedText plainNSString fallback text=\(text) client=\(lastClientDesc)")
		}
	}

	private func updateCandidatePanel() {
		guard let panel = candidatePanel else {
			Self.fileLog("candidates panel missing — cannot show")
			return
		}

		if buffer.isEmpty {
			hideCandidatePanel(reason: "empty-buffer")
			return
		}

		// Always show panel while composing. If no dictionary hits yet, show
		// the raw code so the user still sees a candidate window (not Latin insert).
		// Prefix 1–9 so numbers stay visible even if IMKCandidates omits selection keys.
		let sourceList: [String] = candidateList.isEmpty ? [buffer] : candidateList
		let displayList = Self.numberedDisplayList(sourceList)

		// Feed data both ways: direct array + controller callback via update().
		panel.setCandidateData(displayList)
		panel.update()
		// Positioned show — bare show() is showCandidates (no caret tracking).
		panel.show(kIMKLocateCandidatesBelowHint)

		let visible = panel.isVisible()
		Self.fileLog(
			"candidates show count=\(displayList.count) dict=\(candidateList.count) visible=\(visible) " +
				"shown=\(visible ? "Y" : "N") panel=kIMKSingleColumnScrollingCandidatePanel " +
				"hint=below client=\(lastClientDesc)"
		)
		os_log(
			"[JumpCangjie] candidates show count=%d visible=%d",
			log: jcLog,
			type: .info,
			displayList.count,
			visible ? 1 : 0
		)

		// Fallback if client caret rect failed (common in some Electron embeds):
		// place near mouse so the panel is still visible on screen.
		if !visible {
			let mouse = NSEvent.mouseLocation
			panel.setCandidateFrameTopLeft(NSPoint(x: mouse.x, y: mouse.y + 8))
			panel.show()
			Self.fileLog(
				"candidates show fallback mouse=(\(Int(mouse.x)),\(Int(mouse.y))) visible=\(panel.isVisible()) shown=\(panel.isVisible() ? "Y" : "N")"
			)
		}
	}

	private func hideCandidatePanel(reason: String) {
		guard let panel = candidatePanel else { return }
		if panel.isVisible() {
			panel.hide()
			Self.fileLog("candidates hide reason=\(reason)")
			os_log("[JumpCangjie] candidates hide reason=%{public}@", log: jcLog, type: .info, reason)
		} else {
			panel.hide()
		}
	}

	@discardableResult
	private func commitCandidate(index: Int, client: IMKTextInput?, clearOnlyIfNoCandidate: Bool = false) -> Bool {
		if index < candidateList.count {
			let text = candidateList[index]
			insertCommitted(text, client: client)
			clearBufferOnly()
			updateMarked(client: client)
			hideCandidatePanel(reason: "commit")
			Self.fileLog("committed \(text)")
			os_log("[JumpCangjie] committed %{public}@", log: jcLog, type: .info, text)
			return true
		}
		if clearOnlyIfNoCandidate {
			clearComposition(client: client)
			return false
		}
		// Space/Return with no match: clear buffer, consume key
		clearComposition(client: client)
		return true
	}

	private func insertCommitted(_ text: String, client: IMKTextInput?) {
		guard let client = client else {
			Self.fileLog("insertCommitted skipped — nil client (text=\(text))")
			return
		}
		// Prefer NSString — Electron/Chromium often ignore Swift String bridging here.
		let nsText = text as NSString
		client.insertText(nsText, replacementRange: Self.notFoundRange)
		Self.fileLog("insertText ok text=\(text) client=\(lastClientDesc)")
	}

	private func clearComposition(client: IMKTextInput?) {
		clearBufferOnly()
		updateMarked(client: client)
		hideCandidatePanel(reason: "clear")
	}

	private func clearBufferOnly() {
		buffer = ""
		candidateList = []
		highlightedIndex = 0
	}
}
