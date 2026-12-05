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
        .library(name: "BackendLLDB", targets: ["BackendLLDB"]),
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

        // Native macOS LLDB driver (via lldb-dap) for Mach-O arm64 & x86_64 executables
        .target(
            name: "BackendLLDB",
            dependencies: ["DebuggerCore"],
            path: "Sources/BackendLLDB"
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
                "BackendGDBMI3",
                "BackendLLDB"
            ],
            path: "Sources/GDBUIApp",
            resources: [
                .process("Resources")
            ]
        ),

        // Lightweight local stand-in for Apple's XCTest (the Command Line Tools ship no XCTest).
        // Provides XCTestCase, XCTAssert*, XCTUnwrap and the XCTMain() runner.
        .target(
            name: "XCTest",
            path: "Tests/XCTest"
        ),

        // Unit test suites: executables run with `swift run <Target>` or `scripts/test.sh`.
        .executableTarget(
            name: "DebuggerCoreTests",
            dependencies: ["DebuggerCore", "XCTest"],
            path: "Tests/DebuggerCoreTests"
        ),
        .executableTarget(
            name: "DebuggerUITests",
            dependencies: ["DebuggerUI", "DebuggerCore", "XCTest"],
            path: "Tests/DebuggerUITests"
        ),
        .executableTarget(
            name: "BackendGDBMI3Tests",
            dependencies: ["BackendGDBMI3", "DebuggerCore", "XCTest"],
            path: "Tests/BackendGDBMI3Tests"
        ),
        .executableTarget(
            name: "BackendMockTests",
            dependencies: ["BackendMock", "DebuggerCore", "XCTest"],
            path: "Tests/BackendMockTests"
        ),
        .executableTarget(
            name: "BackendLLDBTests",
            dependencies: ["BackendLLDB", "DebuggerCore", "XCTest"],
            path: "Tests/BackendLLDBTests"
        )
    ]
)
