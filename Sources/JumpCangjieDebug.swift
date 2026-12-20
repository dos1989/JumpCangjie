import Foundation

/// Debug logging is off unless JUMPCANGJIE_DEBUG=1 or ~/.config/jumpcangjie/debug exists.
enum JumpCangjieDebug {
	static var isEnabled: Bool {
		if ProcessInfo.processInfo.environment["JUMPCANGJIE_DEBUG"] == "1" {
			return true
		}
		let marker = (NSString(string: "~/.config/jumpcangjie/debug").expandingTildeInPath) as String
		return FileManager.default.fileExists(atPath: marker)
	}

	/// Writes to ~/Library/Logs/JumpCangjie.log only when debug is enabled.
	/// When debug is off, returns immediately and does not create the log file.
	static func fileLog(_ message: String) {
		guard isEnabled else { return }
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
}
