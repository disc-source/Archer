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
                "BackendMock"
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
        )
    ]
)
