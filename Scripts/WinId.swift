import CoreGraphics
import Foundation

// Prints the on-screen window IDs of the given process, largest first.
// Usage: winid <pid>

let args = CommandLine.arguments
guard args.count >= 2, let pid = Int32(args[1]) else {
    FileHandle.standardError.write("usage: winid <pid>\n".data(using: .utf8)!)
    exit(1)
}

let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
    exit(1)
}

struct Win { let id: Int; let w: Int; let h: Int; let name: String }
var wins: [Win] = []
for w in info {
    guard let owner = w[kCGWindowOwnerPID as String] as? Int32, owner == pid,
          let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
          let num = w[kCGWindowNumber as String] as? Int,
          let bounds = w[kCGWindowBounds as String] as? [String: Any],
          let width = bounds["Width"] as? Double,
          let height = bounds["Height"] as? Double else { continue }
    let name = (w[kCGWindowName as String] as? String) ?? ""
    wins.append(Win(id: num, w: Int(width), h: Int(height), name: name))
}

for win in wins.sorted(by: { $0.w * $0.h > $1.w * $1.h }) {
    print("\(win.id) \(win.w)x\(win.h) \"\(win.name)\"")
}
