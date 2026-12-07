import XCTest
@testable import DebuggerCore

final class DebuggerCoreTests: XCTestCase {
    func testAddressParsingAndFormatting() {
        let addr = Address(hexString: "0xffff800000102400")
        XCTAssertNotNil(addr)
        XCTAssertEqual(addr?.rawValue, 0xffff800000102400)
        XCTAssertEqual(addr?.formattedHex(width: 16), "0xffff800000102400")
        XCTAssertEqual(Address(0x10).formattedHex(width: 8), "0x00000010")
        XCTAssertNil(Address(hexString: "not_hex"))
    }

    func testRegisterDiffAndFlagDecoding() {
        let prev = [
            RegisterValue(number: 0, name: "x0", rawHex: "0x1", group: .general),
            RegisterValue(number: 1, name: "x1", rawHex: "0x2", group: .general)
        ]
        let curr = [
            RegisterValue(number: 0, name: "x0", rawHex: "0x1", group: .general),
            RegisterValue(number: 1, name: "x1", rawHex: "0x9", group: .general)
        ]
        XCTAssertEqual(DiffEngine.changedRegisters(previous: prev, current: curr), ["x1"])

        let flags = RegisterClassifier.decodeFlags(value: 0x0000_0000_6000_03c5, architecture: .aarch64)
        XCTAssertEqual(flags.first(where: { $0.name == "Z" })?.isSet, true)
        XCTAssertEqual(flags.first(where: { $0.name == "C" })?.isSet, true)
        XCTAssertEqual(flags.first(where: { $0.name == "N" })?.isSet, false)
        XCTAssertEqual(RegisterClassifier.decodeAArch64ExceptionLevel(cpsr: 0x6000_03c5), "EL1h")
    }

    func testBranchAnalyzerJumpArrowsAndEvaluation() {
        let items: [DisassemblyItem] = [
            DisassemblyItem(instruction: DisassemblyInstruction(address: Address(0x1000), opcodes: "", fullText: "cmp x3, x2")),
            DisassemblyItem(instruction: DisassemblyInstruction(address: Address(0x1004), opcodes: "", fullText: "b.lo 0x1000 <loop>")),
            DisassemblyItem(instruction: DisassemblyInstruction(address: Address(0x1008), opcodes: "", fullText: "ret"))
        ]
        // C=0 means unsigned lower (b.lo is TAKEN)
        let regs = [RegisterValue(number: 33, name: "cpsr", rawHex: "0x800003c5", group: .flags)]
        let arrows = BranchAnalyzer.analyze(items: items, architecture: .aarch64, activePC: Address(0x1004), registers: regs)
        XCTAssertEqual(arrows.count, 1)
        XCTAssertEqual(arrows[0].sourceRow, 1)
        XCTAssertEqual(arrows[0].targetRow, 0)
        XCTAssertTrue(arrows[0].isBackward)
        XCTAssertEqual(arrows[0].evaluation, .taken)
    }

    func testBranchAnalyzerIncludesCallArrows() {
        let items: [DisassemblyItem] = [
            DisassemblyItem(instruction: DisassemblyInstruction(address: Address(0x2000), opcodes: "", fullText: "bl 0x2008 <helper>")),
            DisassemblyItem(instruction: DisassemblyInstruction(address: Address(0x2004), opcodes: "", fullText: "bl 0x100003f50 ; symbol stub for: printf")),
            DisassemblyItem(instruction: DisassemblyInstruction(address: Address(0x2008), opcodes: "", fullText: "ret"))
        ]
        let arrows = BranchAnalyzer.analyze(items: items, architecture: .aarch64, activePC: nil, registers: [])
        XCTAssertEqual(arrows.count, 2)
        let local = arrows.first { $0.sourceAddress == Address(0x2000) }
        XCTAssertEqual(local?.kind, .call)
        XCTAssertEqual(local?.targetRow, 2)
        let external = arrows.first { $0.sourceAddress == Address(0x2004) }
        XCTAssertEqual(external?.kind, .call)
        XCTAssertNil(external?.targetRow)
        XCTAssertEqual(external?.targetAddress, Address(0x100003f50))
    }

    func testNavigationHistoryBackAndForward() {
        var hist = NavigationHistory()
        hist.push(Address(0x1000))
        hist.push(Address(0x2000))
        hist.push(Address(0x3000))
        XCTAssertTrue(hist.canGoBack)
        XCTAssertFalse(hist.canGoForward)
        XCTAssertEqual(hist.goBack(), Address(0x2000))
        XCTAssertEqual(hist.goBack(), Address(0x1000))
        XCTAssertEqual(hist.goForward(), Address(0x2000))
    }

    func testNavigationHistoryRecordsWhereAJumpStarted() {
        var hist = NavigationHistory()
        hist.push(Address(0x1000))                               // stop
        hist.recordJump(from: Address(0x1010), to: Address(0x2000)) // selected 0x1010, followed a call
        hist.recordJump(from: Address(0x2000), to: Address(0x3000)) // origin already current
        XCTAssertEqual(hist.goBack(), Address(0x2000))
        XCTAssertEqual(hist.goBack(), Address(0x1010))
        XCTAssertEqual(hist.goBack(), Address(0x1000))
        XCTAssertFalse(hist.canGoBack)
    }

    func testNavigationHistoryLeavesStepsOut() {
        for reason in [StopReason.endSteppingRange, .functionFinished, .exited] {
            XCTAssertFalse(NavigationHistory.records(reason, followsStep: false), "\(reason)")
        }
        for reason in [StopReason.breakpointHit, .watchpointTrigger, .signalReceived] {
            XCTAssertTrue(NavigationHistory.records(reason, followsStep: true), "\(reason)")
        }
        // A step a backend reports without a stepping reason, versus an interrupt or a stop after continue.
        XCTAssertFalse(NavigationHistory.records(.paused, followsStep: true))
        XCTAssertTrue(NavigationHistory.records(.paused, followsStep: false))
        XCTAssertTrue(NavigationHistory.records(.unknown, followsStep: false))
    }

    func testAArch64InstructionDocumentationLookup() {
        let fixtureMnemonics = [
            "stp", "mov", "cmp", "b.hs", "add", "cbz", "orr",
            "str", "b.lo", "dsb", "tlbi", "isb", "ldp", "ret"
        ]
        for mn in fixtureMnemonics {
            let doc = InstructionDocumentationProvider.lookup(mnemonic: mn, architecture: .aarch64)
            XCTAssertNotNil(doc, "Expected documentation for AArch64 mnemonic '\(mn)'")
            XCTAssertFalse(doc?.syntax.isEmpty ?? true)
            XCTAssertFalse(doc?.summary.isEmpty ?? true)
        }

        let bhs = InstructionDocumentationProvider.lookup(mnemonic: "b.hs", architecture: .aarch64)
        XCTAssertEqual(bhs?.syntax, "b.hs <label>")
        XCTAssertTrue(bhs?.summary.localizedCaseInsensitiveContains("higher or same") ?? false)

        let adds = InstructionDocumentationProvider.lookup(mnemonic: "adds", architecture: .aarch64)
        XCTAssertNotNil(adds)
        XCTAssertTrue(adds?.summary.localizedCaseInsensitiveContains("flags") ?? false)
    }

    func testX86InstructionDocumentationIntelATTAndPrefixes() {
        let fixtureMnemonics = [
            "push", "mov", "movabs", "cmp", "jb", "shr", "and",
            "test", "jne", "or", "xor", "pop", "ret"
        ]
        for mn in fixtureMnemonics {
            let doc = InstructionDocumentationProvider.lookup(mnemonic: mn, architecture: .x86_64, syntax: .intel)
            XCTAssertNotNil(doc, "Expected documentation for x86_64 mnemonic '\(mn)'")
        }

        // Intel vs AT&T operand ordering
        let intelMov = InstructionDocumentationProvider.lookup(mnemonic: "mov", architecture: .x86_64, syntax: .intel)
        let attMovq = InstructionDocumentationProvider.lookup(mnemonic: "movq", architecture: .x86_64, syntax: .att)
        XCTAssertEqual(intelMov?.syntax, "mov dst, src")
        XCTAssertEqual(attMovq?.syntax, "movq src, dst")

        // AT&T zero-extending move
        let movzbl = InstructionDocumentationProvider.lookup(mnemonic: "movzbl", architecture: .x86_64, syntax: .att)
        XCTAssertNotNil(movzbl)
        XCTAssertTrue(movzbl?.summary.localizedCaseInsensitiveContains("zero-extension") ?? false)

        // Prefixed instructions (lock / rep)
        let lockIns = DisassemblyInstruction(address: Address(0x1000), opcodes: "", fullText: "lock cmpxchg [rdi], rsi")
        let lockDoc = InstructionDocumentationProvider.lookup(instruction: lockIns, architecture: .x86_64, syntax: .intel)
        XCTAssertNotNil(lockDoc)
        XCTAssertEqual(lockDoc?.mnemonic, "LOCK CMPXCHG")
        XCTAssertTrue(lockDoc?.summary.localizedCaseInsensitiveContains("atomically") ?? false)

        let repIns = DisassemblyInstruction(address: Address(0x1008), opcodes: "", fullText: "rep movsb")
        let repDoc = InstructionDocumentationProvider.lookup(instruction: repIns, architecture: .x86_64, syntax: .intel)
        XCTAssertNotNil(repDoc)
        XCTAssertEqual(repDoc?.mnemonic, "REP MOVSB")
    }

    func testRISCVAndARM32InstructionDocumentationLookup() {
        let addi = InstructionDocumentationProvider.lookup(mnemonic: "c.addi", architecture: .riscv64)
        XCTAssertNotNil(addi)
        XCTAssertTrue(addi?.summary.localizedCaseInsensitiveContains("compressed") ?? false)

        let mv = InstructionDocumentationProvider.lookup(mnemonic: "mv", architecture: .riscv64)
        XCTAssertNotNil(mv)

        let addeq = InstructionDocumentationProvider.lookup(mnemonic: "addeq", architecture: .arm32)
        XCTAssertNotNil(addeq)
        XCTAssertTrue(addeq?.summary.localizedCaseInsensitiveContains("equal") ?? false)

        let ldrw = InstructionDocumentationProvider.lookup(mnemonic: "ldr.w", architecture: .arm32)
        XCTAssertNotNil(ldrw)
    }

    func testDisassemblyColumnOrderingAndPersistence() throws {
        // Canonical ordering regardless of Set order
        let subset: Set<DisassemblyColumn> = [.comments, .mnemonic, .documentation, .address]
        XCTAssertEqual(
            DisassemblyColumn.orderedVisible(from: subset),
            [.address, .mnemonic, .documentation, .comments]
        )

        // Empty set falls back safely to at least one column
        XCTAssertEqual(DisassemblyColumn.orderedVisible(from: []), [.mnemonic])

        // Codable round-trip
        let original = DisassemblyColumn.orderedVisible(from: [.flow, .address, .mnemonic, .operands, .documentation])
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode([DisassemblyColumn].self, from: encoded)
        XCTAssertEqual(decoded, original)
    }

    func testLogPrettyFormatterConsoleAndJSONAndANSI() {
        // Structured JSON console payload pretty-printing
        let jsonPayload = #"{"command":"disassemble","ok":true,"address":"0x100003f40"}"#
        let jsonSpans = LogPrettyFormatter.formatConsoleEntry(
            stream: .log,
            text: jsonPayload,
            timestamp: nil,
            prettyPrint: true
        )
        let jsonPlain = LogPrettyFormatter.renderPlain(jsonSpans)
        XCTAssertTrue(jsonPlain.contains("[LOG] "))
        XCTAssertTrue(jsonPlain.contains("\n  {\n"))
        XCTAssertTrue(jsonSpans.contains(where: { $0.kind == .badgeSystem }))
        XCTAssertTrue(jsonSpans.contains(where: { $0.kind == .address && $0.text == "\"0x100003f40\"" }))
        XCTAssertTrue(jsonSpans.contains(where: { $0.kind == .boolean && $0.text == "true" }))

        // Console entry inline prompts & hex addresses
        let promptSpans = LogPrettyFormatter.formatConsoleEntry(stream: .debugger, text: "(gdb) x/4gx 0xffff800000102400\n")
        XCTAssertTrue(promptSpans.contains(where: { $0.kind == .badgeDebugger }))
        XCTAssertTrue(promptSpans.contains(where: { $0.kind == .prompt && $0.text == "(gdb)" }))
        XCTAssertTrue(promptSpans.contains(where: { $0.kind == .address && $0.text == "0xffff800000102400" }))

        let monitorSpans = LogPrettyFormatter.formatConsoleEntry(stream: .monitor, text: "(qemu) info mem\n")
        XCTAssertTrue(monitorSpans.contains(where: { $0.kind == .badgeMonitor }))
        XCTAssertTrue(monitorSpans.contains(where: { $0.kind == .prompt && $0.text == "(qemu)" }))
    }

    func testConsoleEntryOffersLinesToWireFormattersFirst() {
        let wire: [any WireLogFormatter] = [TaggedFormatter(tag: "[A]"), TaggedFormatter(tag: "[B]")]
        let a = LogPrettyFormatter.formatConsoleEntry(stream: .log, text: "[A] hi\n", wireFormatters: wire)
        XCTAssertEqual(a, [StyledLogSpan("A:hi", kind: .command)])
        let b = LogPrettyFormatter.formatConsoleEntry(stream: .log, text: "[B] yo", wireFormatters: wire)
        XCTAssertEqual(b, [StyledLogSpan("B:yo", kind: .command)])

        // Untagged lines, and every line without formatters, fall back to generic highlighting.
        let plain = LogPrettyFormatter.formatConsoleEntry(stream: .log, text: "[C] hi", wireFormatters: wire)
        XCTAssertEqual(plain.first, StyledLogSpan("[LOG] ", kind: .badgeSystem))
        let unformatted = LogPrettyFormatter.formatConsoleEntry(stream: .log, text: "[A] hi")
        XCTAssertEqual(unformatted.first, StyledLogSpan("[LOG] ", kind: .badgeSystem))
        XCTAssertTrue(LogPrettyFormatter.formatConsoleEntry(stream: .log, text: "\n", wireFormatters: wire).isEmpty)
    }

    func testWireHeaderAndStderrHelpers() {
        XCTAssertEqual(LogPrettyFormatter.wireHeader(badge: "[X]", direction: "<<<", timestamp: nil), [
            StyledLogSpan("[X]", kind: .badgeDebugger), StyledLogSpan(" "),
            StyledLogSpan("<<<", kind: .directionIn), StyledLogSpan(" "),
        ])
        XCTAssertEqual(LogPrettyFormatter.wireHeader(badge: "[X]", direction: "!!!", timestamp: nil)[2].kind, .directionErr)
        XCTAssertEqual(LogPrettyFormatter.formatStderr(label: "[X stderr]", text: "bad\n", timestamp: nil), [
            StyledLogSpan("[X stderr]", kind: .directionErr), StyledLogSpan(" "), StyledLogSpan("bad", kind: .statusError),
        ])
    }

    func testRegistryCollectsBackendLogFormatters() {
        let registry = BackendRegistry()
        registry.register(BackendDescriptor(id: "plain", displayName: "", subtitle: "", capabilities: []) { fatalError() })
        registry.register(BackendDescriptor(id: "wire", displayName: "", subtitle: "", capabilities: [],
                                            logFormatter: TaggedFormatter(tag: "[W]")) { fatalError() })
        XCTAssertEqual(registry.wireLogFormatters().compactMap { ($0 as? TaggedFormatter)?.tag }, ["[W]"])
    }

    func testConnectionConfigSharedKeysAndTypedDefaults() {
        let port = ConnectionField(key: "port", label: "Port", kind: .number, defaultValue: .int(1234))
        var config = TargetConnectionConfig(settings: ["architecture": .string("ignored"), "port": .string("oops")])
        XCTAssertNil(config.settings["architecture"])            // shared keys never land in settings
        XCTAssertEqual(config.int(port), 1234)                    // wrong type falls back to the default
        config["port"] = .int(2331)
        XCTAssertEqual(config.int(port), 2331)

        config[TargetConnectionConfig.CommonKey.architecture] = .string(TargetArchitecture.x86_16.rawValue)
        config[TargetConnectionConfig.CommonKey.disassemblySyntax] = .string("att")
        config[TargetConnectionConfig.CommonKey.workingDirectory] = .string("/w")
        config[TargetConnectionConfig.CommonKey.architecture] = .string("not-an-arch")   // ignored
        XCTAssertEqual(config.architecture, .x86_16)
        XCTAssertEqual(config.disassemblySyntax, .att)
        XCTAssertEqual(config.workingDirectory, "/w")
        XCTAssertEqual(config[TargetConnectionConfig.CommonKey.architecture], .string("i8086"))
        XCTAssertNil(config["missing"])
    }

    func testConnectionConfigCodesFlat() throws {
        let config = TargetConnectionConfig(backendID: "gdb-mi3", workingDirectory: "/src", architecture: .x86_64,
                                            settings: ["host": .string("10.0.0.2"), "port": .int(2331), "useExtendedRemote": .bool(true)])
        let data = try JSONEncoder().encode(config)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["backendID", "workingDirectory", "architecture", "disassemblySyntax", "host", "port", "useExtendedRemote"])
        XCTAssertEqual(try JSONDecoder().decode(TargetConnectionConfig.self, from: data), config)
    }

    func testConnectionConfigDecodesConfigsSavedBeforeTheSplit() throws {
        // Saved while every backend's fields were properties of the config.
        let json = #"""
        {"backendID":"gdb-mi3","transport":"SSH Remote GDB","host":"vm","port":2331,"stopOnEntry":false,
         "workingDirectory":"/w","architecture":"i386:x86-64","disassemblySyntax":"att",
         "fixtureID":"x86_64-kernel-paging","symbolTextOffset":{"rawValue":32768}}
        """#
        let config = try JSONDecoder().decode(TargetConnectionConfig.self, from: Data(json.utf8))
        XCTAssertEqual(config.backendID, "gdb-mi3")
        XCTAssertEqual(config.architecture, .x86_64)
        XCTAssertEqual(config.disassemblySyntax, .att)
        XCTAssertEqual(config.workingDirectory, "/w")
        XCTAssertEqual(config.settings, [
            "transport": .string("SSH Remote GDB"), "host": .string("vm"), "port": .int(2331),
            "stopOnEntry": .bool(false), "fixtureID": .string("x86_64-kernel-paging"),
        ])

        let empty = try JSONDecoder().decode(TargetConnectionConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, TargetConnectionConfig())
    }

    func testSourceHoverExpressionExtraction() {
        // Simple identifier
        let line1 = "    uint64_t pte = phys_base + idx;"
        let physIdx = (line1 as NSString).range(of: "phys_base").location + 2
        let m1 = SourceHoverExpression.match(in: line1, atUTF16Offset: physIdx)
        XCTAssertEqual(m1?.expression, "phys_base")

        // Keyword / type skipped
        let kwIdx = (line1 as NSString).range(of: "uint64_t").location + 1
        XCTAssertNil(SourceHoverExpression.match(in: line1, atUTF16Offset: kwIdx))

        // Member access chains: hovering leaf resolves whole chain; hovering root resolves root
        let line2 = "    ctx->stats.count += arr[i].value;"
        let countIdx = (line2 as NSString).range(of: "count").location + 1
        XCTAssertEqual(SourceHoverExpression.match(in: line2, atUTF16Offset: countIdx)?.expression, "ctx->stats.count")
        let ctxIdx = (line2 as NSString).range(of: "ctx").location + 1
        XCTAssertEqual(SourceHoverExpression.match(in: line2, atUTF16Offset: ctxIdx)?.expression, "ctx")
        let valIdx = (line2 as NSString).range(of: "value").location + 2
        XCTAssertEqual(SourceHoverExpression.match(in: line2, atUTF16Offset: valIdx)?.expression, "arr[i].value")

        // Function calls, comments, strings, and preprocessor lines are skipped
        let line3 = #"    foo(bar); // bar inside comment"#
        let fooIdx = (line3 as NSString).range(of: "foo").location + 1
        XCTAssertNil(SourceHoverExpression.match(in: line3, atUTF16Offset: fooIdx))
        let barIdx = (line3 as NSString).range(of: "bar").location + 1
        XCTAssertEqual(SourceHoverExpression.match(in: line3, atUTF16Offset: barIdx)?.expression, "bar")
        let commentIdx = (line3 as NSString).range(of: "inside").location + 1
        XCTAssertNil(SourceHoverExpression.match(in: line3, atUTF16Offset: commentIdx))

        let line4 = #"    printf("hello %d", count);"#
        let strIdx = (line4 as NSString).range(of: "hello").location + 1
        XCTAssertNil(SourceHoverExpression.match(in: line4, atUTF16Offset: strIdx))

        XCTAssertNil(SourceHoverExpression.match(in: "#define FOO 1", atUTF16Offset: 9))
    }

    func testSourceLocationFileMatching() {
        // GDB typically reports relative `file` + absolute `fullname`
        let gdbLoc = SourceLocation(file: "kernel/arch/aarch64/mmu.c", fullPath: "/build/kernel/arch/aarch64/mmu.c", line: 14)
        XCTAssertTrue(gdbLoc.matches(filePath: "/Users/dev/os/kernel/arch/aarch64/mmu.c"))
        XCTAssertTrue(gdbLoc.matches(filePath: "/build/kernel/arch/aarch64/mmu.c"))
        XCTAssertFalse(gdbLoc.matches(filePath: "/Users/dev/os/kernel/arch/x86_64/mmu.c"))

        // Bare filename from GDB against resolved absolute local path
        let bareLoc = SourceLocation(file: "main.c", fullPath: "/workspace/main.c", line: 10)
        XCTAssertTrue(bareLoc.matches(filePath: "/Users/dev/app/main.c"))
        XCTAssertFalse(bareLoc.matches(filePath: "/Users/dev/app/other.c"))

        // Exact match with unnormalized `..` segments
        let dotLoc = SourceLocation(file: "/Users/dev/app/src/../main.c", line: 5)
        XCTAssertTrue(dotLoc.matches(filePath: "/Users/dev/app/main.c"))
    }

    func testMultiLanguageSyntaxAndHover() {
        // Language detection
        XCTAssertEqual(SourceLanguage.detect(fromPath: "/src/kernel.c"), .c)
        XCTAssertEqual(SourceLanguage.detect(fromPath: "/src/engine.cpp"), .cpp)
        XCTAssertEqual(SourceLanguage.detect(fromPath: "/src/main.rs"), .rust)
        XCTAssertEqual(SourceLanguage.detect(fromPath: "/src/server.go"), .go)
        XCTAssertEqual(SourceLanguage.detect(fromPath: "/src/App.java"), .java)
        XCTAssertEqual(SourceLanguage.detect(fromPath: "/src/script.py"), .python)
        XCTAssertEqual(SourceLanguage.detect(fromPath: "/src/boot.S"), .assembly)

        // Rust: attributes, lifetimes, keywords, and self.member hover
        let rustLine = #"#[inline] pub fn get<'a>(&'a self, i: usize) -> u64 { self.items[i].count }"#
        let rustTokens = SourceSyntaxHighlighter.tokenize(line: rustLine, language: .rust)
        XCTAssertTrue(rustTokens.contains(where: { $0.kind == .attribute }))
        XCTAssertTrue(rustTokens.contains(where: { $0.kind == .keyword }))
        XCTAssertTrue(rustTokens.contains(where: { $0.kind == .type }))
        let rustCountIdx = (rustLine as NSString).range(of: "count").location + 1
        XCTAssertEqual(SourceHoverExpression.match(in: rustLine, atUTF16Offset: rustCountIdx, language: .rust)?.expression, "self.items[i].count")
        let rustSelfIdx = (rustLine as NSString).range(of: "self.items").location + 1
        XCTAssertEqual(SourceHoverExpression.match(in: rustLine, atUTF16Offset: rustSelfIdx, language: .rust)?.expression, "self")
        let rustLifetimeIdx = (rustLine as NSString).range(of: "'a").location + 1
        XCTAssertNil(SourceHoverExpression.match(in: rustLine, atUTF16Offset: rustLifetimeIdx, language: .rust))

        // Go: backtick raw strings, keywords, and member hover
        let goLine = "func serve(srv *Server) { msg := `raw text`; port := srv.cfg.Port }"
        let goTokens = SourceSyntaxHighlighter.tokenize(line: goLine, language: .go)
        XCTAssertTrue(goTokens.contains(where: { $0.kind == .string }))
        XCTAssertTrue(goTokens.contains(where: { $0.kind == .keyword }))
        let goPortIdx = (goLine as NSString).range(of: "Port").location + 1
        XCTAssertEqual(SourceHoverExpression.match(in: goLine, atUTF16Offset: goPortIdx, language: .go)?.expression, "srv.cfg.Port")
        let goRawIdx = (goLine as NSString).range(of: "raw").location + 1
        XCTAssertNil(SourceHoverExpression.match(in: goLine, atUTF16Offset: goRawIdx, language: .go))

        // C++: scope operator `::` and `this->`
        let cppLine = "int v = this->state + ns::config.limit;"
        let cppStateIdx = (cppLine as NSString).range(of: "state").location + 1
        XCTAssertEqual(SourceHoverExpression.match(in: cppLine, atUTF16Offset: cppStateIdx, language: .cpp)?.expression, "this->state")
        let cppLimitIdx = (cppLine as NSString).range(of: "limit").location + 1
        XCTAssertEqual(SourceHoverExpression.match(in: cppLine, atUTF16Offset: cppLimitIdx, language: .cpp)?.expression, "ns::config.limit")

        // Python: `#` comments skipped, `self.data` hovered
        let pyLine = "val = self.data[k]  # comment var"
        let pyDataIdx = (pyLine as NSString).range(of: "data").location + 1
        XCTAssertEqual(SourceHoverExpression.match(in: pyLine, atUTF16Offset: pyDataIdx, language: .python)?.expression, "self.data")
        let pyCommentIdx = (pyLine as NSString).range(of: "comment").location + 1
        XCTAssertNil(SourceHoverExpression.match(in: pyLine, atUTF16Offset: pyCommentIdx, language: .python))
    }
}

/// Formats `<tag> body` as a single `TAG:body` command span.
private struct TaggedFormatter: WireLogFormatter {
    let tag: String
    func format(_ line: String, timestamp: Date?, prettyPrint: Bool) -> [StyledLogSpan]? {
        Self.body(of: line, tag: tag).map {
            [StyledLogSpan(tag.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) + ":" + $0, kind: .command)]
        }
    }
}
