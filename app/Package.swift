// swift-tools-version:5.9
import PackageDescription

// 로직은 테스트할 수 있게 PMHCore에 두고, PMHApp은 화면만 맡는다. pmh-check·pmh-run은 개발용 명령줄 도구다.
let package = Package(
    name: "PytestMenuHelper",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "PMHCore"),
        .executableTarget(name: "PMHApp", dependencies: ["PMHCore"]),
        .executableTarget(name: "pmh-check", dependencies: ["PMHCore"]),
        .executableTarget(name: "pmh-run", dependencies: ["PMHCore"]),
        .testTarget(name: "PMHCoreTests", dependencies: ["PMHCore"]),
    ]
)
