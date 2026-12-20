import Cocoa
import InputMethodKit

let kConnectionName = "JumpCangjie_Connection"
let kBundleIdentifier = "com.doswong.inputmethod.JumpCangjie"

func main() -> Int32 {
	let app = NSApplication.shared
	app.setActivationPolicy(.accessory)

	guard let server = IMKServer(
		name: kConnectionName,
		bundleIdentifier: Bundle.main.bundleIdentifier ?? kBundleIdentifier
	) else {
		NSLog("[JumpCangjie] Failed to create IMKServer")
		return 1
	}
	_ = server

	func fileLog(_ message: String) {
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

	let dict = CangjieDictionary.shared
	fileLog("Dictionary loaded: codes=\(dict.codeCount) chars=\(dict.charCount)")
	NSLog("[JumpCangjie] Dictionary loaded: codes=%d chars=%d", dict.codeCount, dict.charCount)

	fileLog("IMKServer ready (\(kConnectionName))")
	NSLog("[JumpCangjie] IMKServer ready (%@)", kConnectionName)
	app.run()
	return 0
}

exit(main())
