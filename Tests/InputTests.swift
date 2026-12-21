import Foundation
import UniversalHID
import CoreDevice
import CoreDeviceUtilities

@main struct InputTests {
    static func main() {
        precondition(MemoryLayout<HIDReport>.size == 16)
        for (id,size) in [(9,58),(1,39),(7,21),(19,19)] {
            precondition(mirrorReportLength(UInt8(id))==size)
            var b=[UInt8](repeating:0,count:size)
            b[0]=UInt8(id)
            b[1]=0x83
            b[size-1]=0xe1
            let report=b.withUnsafeBufferPointer(DeviceInput.report)
            precondition(Array(report.data) == b)
        }
        precondition(HIDServiceID.mainKeyboard.id != HIDServiceID.touchscreen(displayID:1).id)
        let reserved=Set([HIDServiceID.mainKeyboard.id,HIDServiceID.keyboard(identifier:1).id])
        guard let keyboard=DeviceInput.keyboardDescriptor(excluding: reserved) else {fatalError("keyboard descriptor")}
        precondition(!reserved.contains(keyboard.serviceID.id) && keyboard.serviceID.isKeyboard)
        precondition(keyboard.isBackBoardHardwareKeyboard && !keyboard.isBackBoardSoftwareKeyboard)
        let full=Set((1...15).map { HIDServiceID.keyboard(identifier: UInt64($0)).id })
        precondition(DeviceInput.keyboardDescriptor(excluding: full)==nil)
        print("独立硬件键盘描述及占用检测通过")
        var steps = [Int]()
        let buttons = ButtonController(send: { page, code, down in
            precondition(page == 0xff01)
            steps.append(down ? code : -code)
        }, wait: {steps.append(Int($0))}, barrier: {steps.append(0)})
        precondition(buttons.tap(0x10, page: 0xff01) && steps == [16,80000,-16,120000,0])
        enum TestFailure: Error { case unknownState }
        // Model the user's device behavior: any volume action clears mute.
        for muted in [false,true] {
            let expected=muted ? [0xe9,0xea,0xe2] : [0xe9,0xea]
            for wasMuted in [false,true] {
                for initial in 0...16 {
                    var state=wasMuted, volume=initial, flushes=0
                    var events=[Int](), delays=[UInt32]()
                    let result=ButtonController(send: { page, code, down in
                        precondition(page==0x0c)
                        events.append(down ? code : -code)
                        guard down else { return }
                        if code==0xe2 { state.toggle() }
                        else {
                            state=false
                            volume=max(0,min(16,volume+(code==0xe9 ? 1 : -1)))
                        }
                    }, wait: {delays.append($0)}, barrier: {flushes+=1}).setMediaMute(muted, allowed: {true})
                    precondition(result==0 && events==expected.flatMap {[$0,-$0]})
                    precondition(delays==expected.flatMap {_ in [UInt32(80_000),120_000]})
                    precondition(flushes==expected.count && state==muted && volume==min(15,initial))
                }
            }
            for failureAt in 1...(expected.count*2) {
                var events=[Int](), flushes=0
                let result=ButtonController(send: { _, code, down in
                    events.append(down ? code : -code)
                    if events.count==failureAt { throw TestFailure.unknownState }
                },wait: {_ in},barrier: {flushes+=1}).setMediaMute(muted, allowed: {true})
                precondition(result == -Int32((failureAt+1)/2))
                precondition(flushes==(failureAt+1)/2 && events==expected.prefix(flushes).flatMap {[$0,-$0]})
            }
        }
        for allowedChecks in 0...1 {
            var checks=0, keys=[Int]()
            let result=ButtonController(send: {_,code,down in if down {keys.append(code)}}, wait: {_ in},barrier: {}).setMediaMute(true) { checks+=1; return checks<=allowedChecks }
            precondition(result<0 && keys==(allowedChecks==0 ? [] : [0xe9,0xea]))
        }
        print("已模拟音量边界、两种初始静音状态、按键顺序、取消、异常释放与不重试")
        print("已验证本机 UniversalHID 的四种报告，未发送到设备")
    }
}
