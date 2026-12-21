import CoreDevice
public extension HIDServiceID {
    static var mainKeyboard: Self { fatalError() }
    static var touchscreenGesture: Self { fatalError() }
    static func touchscreen(displayID: UInt32) -> Self { fatalError() }
}

public extension HIDServiceDescriptor {
    static func mainKeyboard() -> HIDServiceDescriptor { fatalError() }
    mutating func setSoftwareKeyboard(_ software: Bool) -> Bool { fatalError() }
    var isBackBoardHardwareKeyboard: Bool { fatalError() }
    var isBackBoardSoftwareKeyboard: Bool { fatalError() }
}
public extension HIDServiceID {
    static func keyboard(identifier: UInt64) -> HIDServiceID { fatalError() }
    var isKeyboard: Bool { fatalError() }
}
