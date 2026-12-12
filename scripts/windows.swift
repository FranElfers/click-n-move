// Lists on-screen normal windows front to back, to pick coordinates for simulate.sh.
import CoreGraphics
import Foundation

let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
for info in list where info[kCGWindowLayer as String] as? Int == 0 {
    guard let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
          let bounds = CGRect(dictionaryRepresentation: boundsInfo)
    else { continue }
    let owner = info[kCGWindowOwnerName as String] as? String ?? "?"
    let id = info[kCGWindowNumber as String] as? Int ?? 0
    print("\(owner)\tid=\(id)\tx=\(Int(bounds.minX)) y=\(Int(bounds.minY)) w=\(Int(bounds.width)) h=\(Int(bounds.height))")
}
