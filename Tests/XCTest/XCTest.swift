// Lightweight, dependency-free stand-in for Apple's XCTest.
//
// The Command Line Tools ship neither XCTest nor a runnable test harness, so `swift test`
// cannot run on machines without Xcode. This module provides the subset of the XCTest API
// used in this repo (XCTestCase, XCTAssert*, XCTUnwrap, XCTFail) plus a small runner,
// `XCTMain()`. Test targets are built as executables whose `main.swift` calls `XCTMain()`:
//
//     swift run DebuggerCoreTests            # run all tests in a target
//     swift run DebuggerCoreTests Foo        # only tests whose "Class.method" contains "Foo"
//     scripts/test.sh                        # run every test target
//
// Discovery: `XCTestCase` is `@objcMembers` (inherited by subclasses), so every
// `func testXxx()` / `func testXxx() throws` is visible to the Objective-C runtime.
// Each test method runs on a fresh instance, between `setUp()` and `tearDown()`.

// Like Apple's XCTest, re-export Foundation so test files get it from `import XCTest`.
@_exported import Foundation
import ObjectiveC

// MARK: - XCTestCase

@objcMembers
open class XCTestCase: NSObject {
    public required override init() {
        super.init()
    }

    /// Called before each test method.
    open func setUp() {}
    /// Called before `setUp()`; may throw to skip-and-fail the test.
    open func setUpWithError() throws {}
    /// Called after each test method.
    open func tearDown() {}
    /// Called after `tearDown()`.
    open func tearDownWithError() throws {}
}

/// Error thrown by `XCTUnwrap` and failing `throws` helpers.
public struct XCTestError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

// MARK: - Failure recording

private enum FailureLog {
    nonisolated(unsafe) static var current: [String] = []
    nonisolated(unsafe) static var currentTestName = "<no test>"

    static func record(_ reason: String, _ message: String, file: StaticString, line: UInt) {
        let suffix = message.isEmpty ? "" : " - \(message)"
        current.append("\(file):\(line): error: \(currentTestName) : \(reason)\(suffix)")
    }
}

private func describe<T>(_ value: T) -> String {
    String(describing: value)
}

/// Evaluates an assertion's expressions, turning a thrown error into a recorded failure.
private func evaluate<T>(
    _ name: String, _ message: () -> String, file: StaticString, line: UInt, _ body: () throws -> T
) -> T? {
    do {
        return try body()
    } catch {
        FailureLog.record("\(name) threw error \"\(error)\"", message(), file: file, line: line)
        return nil
    }
}

// MARK: - Assertions

public func XCTFail(_ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    FailureLog.record("failed", message, file: file, line: line)
}

public func XCTAssert(
    _ expression: @autoclosure () throws -> Bool,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let value = evaluate("XCTAssert", message, file: file, line: line, expression) else { return }
    if !value { FailureLog.record("XCTAssert failed", message(), file: file, line: line) }
}

public func XCTAssertTrue(
    _ expression: @autoclosure () throws -> Bool,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let value = evaluate("XCTAssertTrue", message, file: file, line: line, expression) else { return }
    if !value { FailureLog.record("XCTAssertTrue failed", message(), file: file, line: line) }
}

public func XCTAssertFalse(
    _ expression: @autoclosure () throws -> Bool,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let value = evaluate("XCTAssertFalse", message, file: file, line: line, expression) else { return }
    if value { FailureLog.record("XCTAssertFalse failed", message(), file: file, line: line) }
}

public func XCTAssertNil(
    _ expression: @autoclosure () throws -> Any?,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let value = evaluate("XCTAssertNil", message, file: file, line: line, expression) else { return }
    if let some = value {
        FailureLog.record("XCTAssertNil failed: \"\(describe(some))\"", message(), file: file, line: line)
    }
}

public func XCTAssertNotNil(
    _ expression: @autoclosure () throws -> Any?,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let value = evaluate("XCTAssertNotNil", message, file: file, line: line, expression) else { return }
    if value == nil { FailureLog.record("XCTAssertNotNil failed", message(), file: file, line: line) }
}

public func XCTAssertEqual<T: Equatable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let (a, b) = evaluate("XCTAssertEqual", message, file: file, line: line, { (try expression1(), try expression2()) })
    else { return }
    if a != b {
        FailureLog.record("XCTAssertEqual failed: (\"\(describe(a))\") is not equal to (\"\(describe(b))\")",
                          message(), file: file, line: line)
    }
}

public func XCTAssertNotEqual<T: Equatable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let (a, b) = evaluate("XCTAssertNotEqual", message, file: file, line: line, { (try expression1(), try expression2()) })
    else { return }
    if a == b {
        FailureLog.record("XCTAssertNotEqual failed: (\"\(describe(a))\") is equal to (\"\(describe(b))\")",
                          message(), file: file, line: line)
    }
}

public func XCTAssertGreaterThan<T: Comparable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let (a, b) = evaluate("XCTAssertGreaterThan", message, file: file, line: line, { (try expression1(), try expression2()) })
    else { return }
    if !(a > b) {
        FailureLog.record("XCTAssertGreaterThan failed: (\"\(describe(a))\") is not greater than (\"\(describe(b))\")",
                          message(), file: file, line: line)
    }
}

public func XCTAssertLessThan<T: Comparable>(
    _ expression1: @autoclosure () throws -> T,
    _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let (a, b) = evaluate("XCTAssertLessThan", message, file: file, line: line, { (try expression1(), try expression2()) })
    else { return }
    if !(a < b) {
        FailureLog.record("XCTAssertLessThan failed: (\"\(describe(a))\") is not less than (\"\(describe(b))\")",
                          message(), file: file, line: line)
    }
}

public func XCTAssertThrowsError<T>(
    _ expression: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line,
    _ errorHandler: (_ error: Error) -> Void = { _ in }
) {
    do {
        _ = try expression()
        FailureLog.record("XCTAssertThrowsError failed: did not throw an error", message(), file: file, line: line)
    } catch {
        errorHandler(error)
    }
}

public func XCTAssertNoThrow<T>(
    _ expression: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    _ = evaluate("XCTAssertNoThrow", message, file: file, line: line, expression)
}

public func XCTUnwrap<T>(
    _ expression: @autoclosure () throws -> T?,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) throws -> T {
    if let value = try expression() { return value }
    FailureLog.record("XCTUnwrap failed: expected non-nil value of type \"\(T.self)\"", message(), file: file, line: line)
    throw XCTestError("XCTUnwrap failed")
}

// MARK: - Runner

private struct DiscoveredTest {
    let caseClass: XCTestCase.Type
    let className: String
    let methodName: String
    let selector: Selector
    let isThrowing: Bool

    var name: String { "\(className).\(methodName)" }
}

private typealias PlainTestIMP = @convention(c) (AnyObject, Selector) -> Void
private typealias ThrowingTestIMP = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool

private func isSubclassOfXCTestCase(_ cls: AnyClass) -> Bool {
    // Walk the superclass chain without messaging the class: some runtime classes
    // misbehave when sent messages before they are initialised.
    var current: AnyClass? = class_getSuperclass(cls)
    while let c = current {
        if c == XCTestCase.self { return true }
        current = class_getSuperclass(c)
    }
    return false
}

private func discoverTests() -> [DiscoveredTest] {
    var count: UInt32 = 0
    guard let classList = objc_copyClassList(&count) else { return [] }
    defer { free(UnsafeMutableRawPointer(classList)) }
    // Read entries as raw pointers: subscripting the AutoreleasingUnsafeMutablePointer
    // would retain each class object, which aborts on some private runtime classes.
    let rawClasses = UnsafeRawPointer(classList).assumingMemoryBound(to: UnsafeRawPointer.self)

    var tests: [DiscoveredTest] = []
    for i in 0..<Int(count) {
        let cls: AnyClass = unsafeBitCast(rawClasses[i], to: AnyClass.self)
        guard isSubclassOfXCTestCase(cls), let caseClass = cls as? XCTestCase.Type else { continue }
        let className = String(cString: class_getName(cls)).split(separator: ".").last.map(String.init) ?? ""

        var methodCount: UInt32 = 0
        guard let methods = class_copyMethodList(cls, &methodCount) else { continue }
        defer { free(methods) }

        for m in 0..<Int(methodCount) {
            let selector = method_getName(methods[m])
            let selName = NSStringFromSelector(selector)
            guard selName.hasPrefix("test") else { continue }
            if !selName.contains(":") {
                tests.append(DiscoveredTest(caseClass: caseClass, className: className,
                                            methodName: selName, selector: selector, isThrowing: false))
            } else if selName.hasSuffix("AndReturnError:"), selName.filter({ $0 == ":" }).count == 1 {
                // `func testFoo() throws` is exported to ObjC as `testFooAndReturnError:`.
                let name = String(selName.dropLast("AndReturnError:".count))
                tests.append(DiscoveredTest(caseClass: caseClass, className: className,
                                            methodName: name, selector: selector, isThrowing: true))
            }
        }
    }
    return tests.sorted { $0.name < $1.name }
}

private func run(_ test: DiscoveredTest) -> [String] {
    FailureLog.current = []
    FailureLog.currentTestName = "-[\(test.className) \(test.methodName)]"

    let instance = test.caseClass.init()
    do {
        try instance.setUpWithError()
        instance.setUp()

        let imp = instance.method(for: test.selector)
        if test.isThrowing {
            var error: NSError?
            let ok = unsafeBitCast(imp, to: ThrowingTestIMP.self)(instance, test.selector, &error)
            // XCTUnwrap records its own failure before throwing; record anything else thrown.
            if !ok, let error, error.domain != String(reflecting: XCTestError.self) {
                FailureLog.current.append("error: \(FailureLog.currentTestName) : threw error \"\(error)\"")
            }
        } else {
            unsafeBitCast(imp, to: PlainTestIMP.self)(instance, test.selector)
        }

        instance.tearDown()
        try instance.tearDownWithError()
    } catch {
        FailureLog.current.append("error: \(FailureLog.currentTestName) : setUp/tearDown threw error \"\(error)\"")
    }
    return FailureLog.current
}

/// Discovers and runs every `XCTestCase` test method in the process, prints an
/// XCTest-style report, and exits with status 1 if any test failed.
///
/// Command-line arguments are treated as filters: a test runs if its
/// "Class.method" name contains any of them.
public func XCTMain(arguments: [String] = Array(CommandLine.arguments.dropFirst())) -> Never {
    let filters = arguments.filter { !$0.hasPrefix("-") }
    let tests = discoverTests().filter { test in
        filters.isEmpty || filters.contains { test.name.contains($0) }
    }

    let suiteName = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "Tests"
    let suiteStart = Date()
    print("Test Suite '\(suiteName)' started at \(suiteStart)")

    var failedTests: [String] = []
    var failureCount = 0
    for test in tests {
        let start = Date()
        print("Test Case '-[\(test.className) \(test.methodName)]' started.")
        let failures = run(test)
        let elapsed = String(format: "%.3f", Date().timeIntervalSince(start))
        failures.forEach { print($0) }
        let status = failures.isEmpty ? "passed" : "failed"
        print("Test Case '-[\(test.className) \(test.methodName)]' \(status) (\(elapsed) seconds).")
        if !failures.isEmpty {
            failedTests.append(test.name)
            failureCount += failures.count
        }
    }

    let total = String(format: "%.3f", Date().timeIntervalSince(suiteStart))
    let status = failedTests.isEmpty ? "passed" : "failed"
    print("Test Suite '\(suiteName)' \(status) at \(Date()).")
    print("\t Executed \(tests.count) test\(tests.count == 1 ? "" : "s"), with \(failureCount) failure\(failureCount == 1 ? "" : "s") in \(total) seconds")
    if !failedTests.isEmpty {
        print("\nFailing tests:")
        failedTests.forEach { print("\t\($0)") }
    }
    if tests.isEmpty {
        print("warning: no tests found\(filters.isEmpty ? "" : " matching \(filters)")")
    }
    exit(failedTests.isEmpty ? 0 : 1)
}
