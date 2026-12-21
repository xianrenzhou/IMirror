import Foundation
import UniversalHID
public class DeviceManager {
    public static var shared: DeviceManager { fatalError() }
    public func waitForPostPluginLoadCheckIn() async {}
    public var devices: [UUID:RemoteDevice] { fatalError() }
}
public class RemoteDevice {
    public func createSocket(toServiceNamed name: String, completingOn queue: DispatchQueue?,
                             completion: @escaping (Result<FileHandle, Error>) -> Void) {}
    public func getImplementation<T: DeviceCapability>(for capability: CapabilityStaticMember<T>) async throws -> T.ProtocolType { fatalError() }
}
public protocol DeviceCapability { associatedtype ProtocolType }
public struct CapabilityStaticMember<T> {}
public struct HIDDeviceCapability: DeviceCapability { public typealias ProtocolType = Never }
public struct ButtonHIDCapability: DeviceCapability { public typealias ProtocolType = any HIDButton }
public struct UniversalHIDServiceCapability: DeviceCapability { public typealias ProtocolType = any UniversalHIDService }
public extension CapabilityStaticMember where T == HIDDeviceCapability {
    static var button: CapabilityStaticMember<ButtonHIDCapability> { fatalError() }
}
public extension CapabilityStaticMember where T: DeviceCapability {
    static var universalHidService: CapabilityStaticMember<UniversalHIDServiceCapability> { fatalError() }
}
public enum HIDButtonState { case down, up }
public protocol HIDButton {
    func sendCustomButton(usagePage:Int, usageCode:Int, state:HIDButtonState) throws
    func sendBarrier()
}
public struct HIDServiceID { public var id:UInt64 { fatalError() }; public init(id:UInt64) {} }
public struct CoreDeviceError: Error {}
public struct HIDServiceDescriptor {
    public var serviceID: HIDServiceID { get { fatalError() } set {} }
}
public protocol UniversalHIDService {
    func fetchConnectedServiceDescriptors() async throws -> [HIDServiceDescriptor]
    func createService(descriptor: HIDServiceDescriptor) async throws(CoreDeviceError) -> HIDServiceID
    func removeService(_ identifier: HIDServiceID) async throws
    func sendReport(_ report: HIDReport, to: HIDServiceID) throws
    func sendBarrier()
}
