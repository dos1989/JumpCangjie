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

	let dict = CangjieDictionary.shared
	JumpCangjieDebug.fileLog("Dictionary loaded: codes=\(dict.codeCount) chars=\(dict.charCount)")
	if JumpCangjieDebug.isEnabled {
		NSLog("[JumpCangjie] Dictionary loaded: codes=%d chars=%d", dict.codeCount, dict.charCount)
	}

	JumpCangjieDebug.fileLog("IMKServer ready (\(kConnectionName))")
	if JumpCangjieDebug.isEnabled {
		NSLog("[JumpCangjie] IMKServer ready (%@)", kConnectionName)
	}
	app.run()
	return 0
}

exit(main())
