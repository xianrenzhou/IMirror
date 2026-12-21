import Foundation
@frozen public struct ReportID { public var rawValue: UInt8; public init(rawValue: UInt8) { self.rawValue=rawValue } }
@frozen public struct HIDReport {
    public var data: Data
    public init(bitCount: Int, id: ReportID) { fatalError() }
    public subscript(_ index: Int) -> UInt { get { fatalError() } set {} }
}
