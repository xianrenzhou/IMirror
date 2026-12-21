"""Read-only check of one paired wireless iPhone or iPad. No audio or HID writes."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import uuid


ROOT = Path(__file__).resolve().parents[1]

# Extend the compile-time interfaces only in an isolated probe build. The app
# need not link audio controls that are unavailable on the tested hardware.
AUDIO_INTERFACE = """
public protocol AudioOutputProtocol {
    func currentVolume() async throws(CoreDeviceError) -> Int
}
public struct AudioOutputCapability: DeviceCapability {
    public typealias ProtocolType = any AudioOutputProtocol
}
public extension CapabilityStaticMember where T: DeviceCapability {
    static var audioOutput: CapabilityStaticMember<AudioOutputCapability> { fatalError() }
}
"""

PROBE = """
import Foundation
@preconcurrency import CoreDevice

@main struct AudioCheck {
    @MainActor static func main() async {
        alarm(12)
        let manager = DeviceManager.shared
        await manager.waitForPostPluginLoadCheckIn()
        guard let line = readLine(), let id = UUID(uuidString: line),
              let device = manager.devices[id] else { print("设备不可用"); exit(2) }
        do {
            let _: any HIDButton = try await device.getImplementation(
                for: CapabilityStaticMember<HIDDeviceCapability>.button)
            print("HIDButton 可用，未发按键")
        } catch {
            print("HIDButton 查询失败", (error as NSError).code)
        }
        let output: any AudioOutputProtocol
        do {
            output = try await device.getImplementation(
                for: CapabilityStaticMember<AudioOutputCapability>.audioOutput)
        } catch {
            print("AudioOutput 获取失败", (error as NSError).domain, (error as NSError).code)
            return
        }
        do {
            _ = try await output.currentVolume()
            print("音量读取成功，写入未测试")
        } catch {
            print("AudioOutput 已获取，但读取失败", (error as NSError).code)
        }
    }
}
"""


def select(devices, family):
    matches = []
    for device in devices:
        c, h = device["connectionProperties"], device["hardwareProperties"]
        if (h.get("deviceType") in ("iPhone", "iPad")
                and family in (None, h["deviceType"])
                and c.get("transportType") == "localNetwork"
                and c.get("pairingState") == "paired"
                and c.get("tunnelState") == "connected"):
            matches.append(device)
    if len(matches) != 1:
        raise SystemExit("需要唯一一台已配对且无线连接中的目标设备。可指定 iPhone 或 iPad。")
    return matches[0]


def main():
    if sys.argv[1:] not in ([], ["iPhone"], ["iPad"]):
        raise SystemExit("用法 python3 Tools/WirelessAudioCheck.py [iPhone|iPad]")
    result = subprocess.check_output(
        ["xcrun", "devicectl", "list", "devices", "--quiet", "--timeout", "6", "-j", "-"],
        timeout=12)
    target = select(json.loads(result)["result"]["devices"], next(iter(sys.argv[1:]), None))
    features = {c.get("featureIdentifier") for c in target.get("capabilities", [])}
    for name in ("startaudiooutput", "audiooutput"):
        present = "com.apple.coredevice.feature." + name in features
        print(name, "已声明" if present else "未声明", flush=True)
    with tempfile.TemporaryDirectory(prefix="MirrorAudioCheck-") as folder:
        work = Path(folder)
        shutil.copytree(ROOT / "Interfaces", work / "Interfaces")
        with (work / "Interfaces/CoreDevice.swift").open("a") as declarations:
            declarations.write(AUDIO_INTERFACE)
        (work / "Probe.swift").write_text(PROBE)
        subprocess.run(["/bin/bash", "-ec", """
            source "$1"
            compileMirrorInterfaces .
            xcrun swiftc -swift-version 6 -parse-as-library -I . "${deviceFlags[@]}" Probe.swift -o check
        """, "audio-check", ROOT / "Tools/toolchain.sh"], cwd=work, check=True)
        subprocess.run([work / "check"], input=str(uuid.UUID(target["identifier"])) + "\n",
                       text=True, cwd=work, check=True, timeout=16)


if __name__ == "__main__":
    main()
