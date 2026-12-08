// Small macOS GUI driver. All capture and input are restricted to the launched PID.
import AppKit
import ScreenCaptureKit
import Vision

struct Failure: LocalizedError {
    var errorDescription: String?; init(_ s: String) { errorDescription = s }
}
@main struct Driver {
    @MainActor static func main() async throws {
        let a = Array(CommandLine.arguments.dropFirst())
        if a[0] == "launch" {
            let cfg = NSWorkspace.OpenConfiguration(); cfg.createsNewApplicationInstance = true
            cfg.arguments = Array(a.dropFirst(3)); cfg.addsToRecentItems = false
            let app = try await NSWorkspace.shared.open([URL(fileURLWithPath:a[2])], withApplicationAt:URL(fileURLWithPath:a[1]), configuration:cfg)
            print(app.processIdentifier); return
        }
        let pid = Int32(a[1])!, app = NSRunningApplication(processIdentifier: pid)!
        if a[0] == "quit" { app.terminate(); return }
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else { throw Failure("Allow Accessibility and Screen Recording for the terminal") }
        if a[0] == "size" {
            let ax = AXUIElementCreateApplication(pid); var value: CFTypeRef?
            AXUIElementCopyAttributeValue(ax,kAXWindowsAttribute as CFString,&value)
            guard let win = (value as? [AXUIElement])?.first else {throw Failure("No window")}
            var size = CGSize(width:850,height:690)
            AXUIElementSetAttributeValue(win,kAXSizeAttribute as CFString,AXValueCreate(.cgSize,&size)!)
            return
        }
        func guardInput(_ point: CGPoint? = nil) throws {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw Failure("Fixture lost focus") }
            if let point {
                let wins = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],0) as! [[String:Any]]
                let hit = wins.first { w in guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation:b) else {return false}; return r.contains(point) }
                guard hit?[kCGWindowOwnerPID as String] as? Int32 == pid else {throw Failure("Fixture obscured by \(hit?[kCGWindowOwnerName as String] ?? "unknown")")}
            }
        }
        if a[0] == "key" || a[0] == "text" {
            try guardInput()
            let isText = a[0] == "text", key: CGKeyCode = isText ? 0 : UInt16(a[2])!
            for down in [true,false] {
                let e = CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:down)!
                if isText { let text = Array(a[2].utf16); e.keyboardSetUnicodeString(stringLength:text.count,unicodeString:text) }
                else if a.count > 3 { e.flags = [.maskCommand,.maskShift] }
                e.post(tap:.cghidEventTap)
            }; return
        }
        if a[0] == "scroll" {
            let e = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:Int32(a[4])!,wheel2:0,wheel3:0)!
            e.location = CGPoint(x:Double(a[2])!,y:Double(a[3])!); try guardInput(e.location); e.post(tap:.cghidEventTap); return
        }
        if a[0] == "click" {
            let p = CGPoint(x:Double(a[2])!,y:Double(a[3])!)
            try guardInput(p)
            for i in 1...Int(a[4])! { for type in [CGEventType.leftMouseDown,.leftMouseUp] {
                let e = CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:p,mouseButton:.left)!
                e.setIntegerValueField(.mouseEventClickState,value:Int64(i)); e.post(tap:.cghidEventTap); usleep(30000)
            }}; return
        }
        let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        let windows = content.windows.filter { $0.owningApplication?.processID == pid && $0.frame.width > 5 && $0.frame.height > 5 }
        guard let main = windows.first(where: { $0.title?.contains("Signal atlas") == true }),
              let display = content.displays.first(where: { $0.frame.contains(main.frame) }) else { throw Failure("Keep the entire fixture window on one display") }
        let rect = main.frame; let filter = SCContentFilter(display:display,including:windows)
        let cfg = SCStreamConfiguration(); cfg.sourceRect = rect.offsetBy(dx:-display.frame.minX,dy:-display.frame.minY)
        let scale = CGFloat(filter.pointPixelScale); cfg.width = Int(rect.width*scale); cfg.height = Int(rect.height*scale)
        cfg.showsCursor = false; cfg.captureResolution = .best
        let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:cfg)
        if a[0] == "shot" {try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:a[2])); return}
        let req = VNRecognizeTextRequest(); req.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage:image).perform([req]); var rows = [[String:Any]]()
        for obs in req.results ?? [] { guard let line = obs.topCandidates(1).first else {continue}
            for word in line.string.split(separator:" ") { let range = word.startIndex..<word.endIndex
                guard let b = try line.boundingBox(for:range)?.boundingBox else {continue}
                rows.append(["text":String(word),"x":rect.minX+b.midX*rect.width,"y":rect.maxY-b.midY*rect.height])
            }
        }; print(String(decoding:try JSONSerialization.data(withJSONObject:rows),as:UTF8.self))
    }
}
