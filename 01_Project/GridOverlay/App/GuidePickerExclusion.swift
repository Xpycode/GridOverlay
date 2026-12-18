import CoreGraphics
import Foundation

/// The native screenshot picker checks this WindowServer property when choosing
/// a window. Screen-pixel capture still includes the panel's visible contents.
@MainActor
struct GuidePickerExclusion {
    typealias Setter = (CGWindowID, CFString, CFBoolean) -> Bool
    private var appliedWindowID: CGWindowID?

    @discardableResult
    mutating func apply(to windowNumber: Int, using setter: Setter? = Self.systemSetter) -> Bool {
        guard let id = CGWindowID(exactly: windowNumber), id != kCGNullWindowID else {
            appliedWindowID = nil
            return false
        }
        if id == appliedWindowID { return true }
        appliedWindowID = nil
        guard let setter else { return false }
        let accepted = setter(id, "IgnoreForScreencaptureWindowSelection" as CFString, kCFBooleanTrue)
        if accepted { appliedWindowID = id }
        return accepted
    }

    // Both symbols are private. Resolve them once, optionally, so older or
    // changed systems can continue picking through gaps between the guide strips.
    static let systemSetter: Setter? = {
        typealias MainConnection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, CGWindowID, CFString, CFTypeRef) -> Int32
        guard let bundle = CFBundleGetBundleWithIdentifier("com.apple.CoreGraphics" as CFString),
              let connectionSymbol = CFBundleGetFunctionPointerForName(bundle, "CGSMainConnectionID" as CFString),
              let propertySymbol = CFBundleGetFunctionPointerForName(bundle, "CGSSetWindowProperty" as CFString)
        else { return nil }
        let mainConnection = unsafeBitCast(connectionSymbol, to: MainConnection.self)
        let setProperty = unsafeBitCast(propertySymbol, to: SetProperty.self)
        return { id, key, value in
            let connection = mainConnection()
            return connection != 0 && setProperty(connection, id, key, value) == 0
        }
    }()
}
