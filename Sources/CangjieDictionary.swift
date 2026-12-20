import Foundation

/// OpenVanilla + Rime-style Cangjie code → Traditional Chinese candidates.
/// Supports exact match first, then progressive **prefix** candidates (system-Cangjie-like).
final class CangjieDictionary {
	static let shared = CangjieDictionary()

	/// Max candidates returned for UI (exact mappings stay fully stored in `table`).
	static let displayLimit = 50

	private let table: [String: [String]]
	/// Codes sorted by (length, lexicographic) for progressive prefix expansion.
	private let codesByLength: [String]
	let codeCount: Int
	let charCount: Int

	/// Legacy alias used by older logs / callers.
	var entryCount: Int? { codeCount }

	private init() {
		if let loaded = Self.loadBundledTable() {
			table = loaded
			codeCount = loaded.count
			charCount = loaded.values.reduce(0) { $0 + $1.count }
			codesByLength = loaded.keys.sorted { lhs, rhs in
				if lhs.count != rhs.count { return lhs.count < rhs.count }
				return lhs < rhs
			}
			Self.fileLog("dict codes=\(codeCount) chars=\(charCount) source=cj.json")
			NSLog("[JumpCangjie] dict codes=%d chars=%d", codeCount, charCount)
		} else if let fromCin = Self.loadBundledCin() {
			table = fromCin
			codeCount = fromCin.count
			charCount = fromCin.values.reduce(0) { $0 + $1.count }
			codesByLength = fromCin.keys.sorted { lhs, rhs in
				if lhs.count != rhs.count { return lhs.count < rhs.count }
				return lhs < rhs
			}
			Self.fileLog("dict codes=\(codeCount) chars=\(charCount) source=cj.cin")
			NSLog("[JumpCangjie] dict codes=%d chars=%d (cin)", codeCount, charCount)
		} else {
			table = Self.fallbackTable
			codeCount = table.count
			charCount = table.values.reduce(0) { $0 + $1.count }
			codesByLength = table.keys.sorted()
			Self.fileLog("dict codes=\(codeCount) chars=\(charCount) source=fallback")
			NSLog("[JumpCangjie] Using hard-coded fallback dictionary")
		}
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

	/// Candidates for a composing code: **exact first**, then unique chars whose code
	/// starts with the buffer (shorter codes first). Capped at `displayLimit`.
	func candidates(for code: String) -> [String] {
		let key = code.lowercased()
		guard !key.isEmpty else { return [] }

		var result: [String] = []
		var seen = Set<String>()

		if let exact = table[key] {
			for ch in exact where seen.insert(ch).inserted {
				result.append(ch)
			}
		}

		if result.count >= Self.displayLimit {
			return Array(result.prefix(Self.displayLimit))
		}

		for other in codesByLength where other.hasPrefix(key) && other != key {
			guard let chars = table[other] else { continue }
			for ch in chars where seen.insert(ch).inserted {
				result.append(ch)
				if result.count >= Self.displayLimit {
					return result
				}
			}
		}
		return result
	}

	/// Best preview character while composing: first candidate (exact or prefix).
	func preview(for code: String) -> String? {
		candidates(for: code).first
	}

	private static let fallbackTable: [String: [String]] = [
		"a": ["日"],
		"b": ["月"],
	]

	private static func loadBundledTable() -> [String: [String]]? {
		let urls: [URL?] = [
			Bundle.main.url(forResource: "cj", withExtension: "json"),
			Bundle.main.resourceURL?.appendingPathComponent("cj.json"),
		]
		for case let url? in urls {
			if let data = try? Data(contentsOf: url),
			   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: [String]],
			   !obj.isEmpty {
				return obj
			}
		}

		// Dev / smoke: Resources next to Sources when running unpackaged.
		let dev = URL(fileURLWithPath: #filePath)
			.deletingLastPathComponent()
			.deletingLastPathComponent()
			.appendingPathComponent("Resources/cj.json")
		if let data = try? Data(contentsOf: dev),
		   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: [String]],
		   !obj.isEmpty {
			return obj
		}
		return nil
	}

	/// Runtime parse of OpenVanilla-style `cj.cin` if JSON is missing.
	private static func loadBundledCin() -> [String: [String]]? {
		let urls: [URL?] = [
			Bundle.main.url(forResource: "cj", withExtension: "cin"),
			Bundle.main.resourceURL?.appendingPathComponent("cj.cin"),
		]
		var path: URL?
		for case let url? in urls where FileManager.default.fileExists(atPath: url.path) {
			path = url
			break
		}
		if path == nil {
			let dev = URL(fileURLWithPath: #filePath)
				.deletingLastPathComponent()
				.deletingLastPathComponent()
				.appendingPathComponent("Resources/cj.cin")
			if FileManager.default.fileExists(atPath: dev.path) {
				path = dev
			}
		}
		guard let cinURL = path,
		      let text = try? String(contentsOf: cinURL, encoding: .utf8) else {
			return nil
		}
		return parseCin(text)
	}

	private static func parseCin(_ text: String) -> [String: [String]]? {
		var table: [String: [String]] = [:]
		var inChardef = false
		for raw in text.split(whereSeparator: \.isNewline) {
			let line = raw.trimmingCharacters(in: .whitespaces)
			if line.hasPrefix("%chardef"), line.contains("begin") {
				inChardef = true
				continue
			}
			if line.hasPrefix("%chardef"), line.contains("end") {
				inChardef = false
				continue
			}
			guard inChardef, !line.isEmpty, !line.hasPrefix("#") else { continue }
			let parts = line.split { $0.isWhitespace }
			guard parts.count >= 2 else { continue }
			let code = String(parts[0]).lowercased()
			let char = String(parts[1])
			guard code.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) }) else { continue }
			var list = table[code] ?? []
			if !list.contains(char) {
				list.append(char)
				table[code] = list
			}
		}
		return table.isEmpty ? nil : table
	}
}
