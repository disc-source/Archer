// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "gdb-ui",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "DebuggerCore", targets: ["DebuggerCore"]),
        .library(name: "BackendMock", targets: ["BackendMock"]),
        .library(name: "BackendGDBMI3", targets: ["BackendGDBMI3"]),
        .library(name: "DebuggerUI", targets: ["DebuggerUI"]),
        .executable(name: "GDBUIApp", targets: ["GDBUIApp"])
    ],
    targets: [
        // Pure Swift protocol, immutable models, diff engine, branch analyzer (no UI, no GDB specifics)
        .target(
            name: "DebuggerCore",
            path: "Sources/DebuggerCore"
        ),

        // Deterministic mock backend with AArch64 & x86_64 kernel fixtures for UI development
        .target(
            name: "BackendMock",
            dependencies: ["DebuggerCore"],
            path: "Sources/BackendMock"
        ),

        // GDB/MI3 driver for QEMU, OSDev, embedded, and remote/cross GDB targets
        .target(
            name: "BackendGDBMI3",
            dependencies: ["DebuggerCore"],
            path: "Sources/BackendGDBMI3"
        ),

        // Native macOS SwiftUI shell + AppKit (NSView/CoreText/CoreGraphics) high-density canvases
        .target(
            name: "DebuggerUI",
            dependencies: ["DebuggerCore"],
            path: "Sources/DebuggerUI"
        ),

        // Native macOS executable wiring DebuggerUI with pluggable backends
        .executableTarget(
            name: "GDBUIApp",
            dependencies: [
                "DebuggerCore",
                "DebuggerUI",
                "BackendMock",
                "BackendGDBMI3"
            ],
            path: "Sources/GDBUIApp"
        ),

        // Unit test suites
        .testTarget(
            name: "DebuggerCoreTests",
            dependencies: ["DebuggerCore"],
            path: "Tests/DebuggerCoreTests"
        ),
        .testTarget(
            name: "BackendGDBMI3Tests",
            dependencies: ["BackendGDBMI3", "DebuggerCore"],
            path: "Tests/BackendGDBMI3Tests"
        ),
        .testTarget(
            name: "BackendMockTests",
            dependencies: ["BackendMock", "DebuggerCore"],
            path: "Tests/BackendMockTests"
        )
    ]
)
