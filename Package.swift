// swift-tools-version: 6.2
import PackageDescription

// 与 AppKit 打交道的模块默认运行在主线程
let mainActorByDefault: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "RemoteTyper",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "RemoteTyper", targets: ["RemoteTyper"])
    ],
    targets: [
        // 纯逻辑：键位、编码、发送计划、输入法图标比对，不依赖 AppKit
        .target(name: "RemoteTyperCore"),
        // 主程序（纯 AppKit）：界面、按键合成、截图识别、权限引导
        .executableTarget(
            name: "RemoteTyper",
            dependencies: ["RemoteTyperCore"],
            swiftSettings: mainActorByDefault
        ),
        .testTarget(name: "RemoteTyperCoreTests", dependencies: ["RemoteTyperCore"]),
    ]
)
