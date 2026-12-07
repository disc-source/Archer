import Foundation
import DebuggerCore

/// The result of inspecting the draft's target file: the request it answers and what was read.
public struct TargetInspection: Equatable, Sendable {
    public let request: TargetInspectionRequest
    public let info: BinaryInfo?

    public init(request: TargetInspectionRequest, info: BinaryInfo?) {
        self.request = request
        self.info = info
    }
}

/// The perspectives a session can open in, and which ones "Auto" picks. Built by the app from
/// its perspective registry (ConnectionUI doesn't know the workspace).
public struct StartPerspectiveOptions: Equatable, Sendable {
    public struct Option: Identifiable, Hashable, Sendable {
        public let id: String
        public let title: String

        public init(id: String, title: String) {
            self.id = id
            self.title = title
        }
    }

    public let options: [Option]
    /// Auto's pick when the target has source-level debug info, or when that is unknown.
    public let withSourceID: String
    /// Auto's pick when it has none.
    public let withoutSourceID: String

    public init(options: [Option], withSourceID: String, withoutSourceID: String) {
        self.options = options
        self.withSourceID = withSourceID
        self.withoutSourceID = withoutSourceID
    }

    /// No choices: the form shows no perspective line.
    public static let none = StartPerspectiveOptions(options: [], withSourceID: "", withoutSourceID: "")

    /// The perspective to open: the one `setting` names, else Auto's pick for `hasSource`.
    public func resolve(setting: String?, hasSource: Bool?) -> String {
        if let setting, options.contains(where: { $0.id == setting }) { return setting }
        return hasSource == false ? withoutSourceID : withSourceID
    }

    func title(of id: String) -> String {
        options.first { $0.id == id }?.title ?? id
    }
}

/// The perspective line of the insight card: where the session will open, and the override menu.
public struct StartPerspectiveModel: Equatable, Sendable {
    /// Empty for Auto.
    public let selectedID: String
    public let resolvedTitle: String
    /// "no source info", "source available", or "chosen".
    public let reason: String
    public let options: [StartPerspectiveOptions.Option]
}

/// Everything the "What you'll get" card shows.
public struct TargetInsightModel: Equatable, Sendable {
    public let summary: String
    public let features: [TargetFeature]
    public let notes: [TargetNote]
    /// A backend to switch to, when the selected one can't debug the file.
    public let suggestion: BackendSuggestion?
    /// The slice picker of a universal binary; nil for a single-architecture file.
    public let slicePicker: SlicePicker?
    public let perspective: StartPerspectiveModel?
    /// The language read from the file's symbols, when it could be told.
    public let language: ProgramLanguage?
    /// Where the session first pauses, as a line of Markdown; nil when the backend doesn't say.
    public let firstStop: String?

    public struct BackendSuggestion: Equatable, Sendable {
        public let backendID: String
        public let displayName: String
    }

    public struct SlicePicker: Equatable, Sendable {
        /// The setting holding the choice.
        public let key: String
        public let slices: [TargetArchitecture]
        public let selected: TargetArchitecture
    }

    public init(summary: String, features: [TargetFeature], notes: [TargetNote], suggestion: BackendSuggestion?,
                slicePicker: SlicePicker?, perspective: StartPerspectiveModel?,
                language: ProgramLanguage? = nil, firstStop: String? = nil) {
        self.summary = summary
        self.features = features
        self.notes = notes
        self.suggestion = suggestion
        self.slicePicker = slicePicker
        self.perspective = perspective
        self.language = language
        self.firstStop = firstStop
    }

    /// The card for the draft `config`. `inspection` is used only when it answers the draft's
    /// current request; while a newer one is pending the card is hidden rather than stale.
    public static func make(
        descriptors: [BackendDescriptor],
        config: TargetConnectionConfig,
        inspection: TargetInspection?,
        perspectives: StartPerspectiveOptions
    ) -> TargetInsightModel? {
        guard let backend = descriptors.first(where: { $0.id == config.backendID }),
              let support = backend.targetFiles else { return nil }
        let request = support.request(for: config)
        if !request.path.isEmpty, inspection?.request != request { return nil }
        guard let assessment = TargetAssessment.make(info: request.path.isEmpty ? nil : inspection?.info,
                                                     request: request, backend: backend, all: descriptors) else { return nil }
        let language = request.path.isEmpty ? nil : inspection?.info?.language

        let suggestion = assessment.suggestedBackendID.flatMap { id in
            descriptors.first { $0.id == id }.map { BackendSuggestion(backendID: id, displayName: $0.displayName) }
        }
        let slicePicker: SlicePicker? = {
            guard let key = support.architectureSliceKey, let selected = assessment.selectedSlice,
                  assessment.slices.count > 1, suggestion == nil else { return nil }
            return SlicePicker(key: key, slices: assessment.slices, selected: selected)
        }()
        return TargetInsightModel(
            summary: assessment.summary,
            features: assessment.features,
            notes: assessment.notes,
            suggestion: suggestion,
            slicePicker: slicePicker,
            perspective: suggestion == nil ? perspectiveModel(perspectives, config: config, hasSource: assessment.hasSource) : nil,
            language: language,
            firstStop: suggestion == nil ? support.firstStop.map { firstStopLine($0(config, language), language: language) } : nil
        )
    }

    /// "Stops first at `sort::main`, else `main` (the defaults for Rust)".
    static func firstStopLine(_ stop: FirstStop, language: ProgramLanguage?) -> String {
        switch stop {
        case .none:
            return "Runs without stopping, until a breakpoint"
        case .entryPoint:
            return "Stops first at the entry point, in the loader"
        case .functions(let functions, let fromSetting):
            let list = functions.map { "`\($0)`" }.joined(separator: ", else ")
            let why = fromSetting ? "from Run to" : language.map { "the defaults for \($0.displayName)" } ?? "the defaults"
            return "Stops first at \(list) (\(why))"
        }
    }

    static func perspectiveModel(_ perspectives: StartPerspectiveOptions, config: TargetConnectionConfig,
                                 hasSource: Bool?) -> StartPerspectiveModel? {
        guard !perspectives.options.isEmpty else { return nil }
        let setting = config[TargetConnectionConfig.startPerspectiveKey]?.string ?? ""
        let chosen = perspectives.options.contains { $0.id == setting }
        let resolved = perspectives.resolve(setting: setting, hasSource: hasSource)
        let reason: String
        switch (chosen, hasSource) {
        case (true, _): reason = "chosen"
        case (false, false?): reason = "no source info"
        case (false, true?): reason = "source available"
        case (false, nil): reason = "default"
        }
        return StartPerspectiveModel(selectedID: chosen ? setting : "", resolvedTitle: perspectives.title(of: resolved),
                                     reason: reason, options: perspectives.options)
    }
}

// MARK: - Edits

public extension ConnectionConfigEditor {
    /// Switches to `target`, carrying the file of the current backend into the target's own
    /// file setting and filling what it derives (working directory, dSYM, architecture).
    static func switchingBackend(to target: BackendDescriptor, in config: TargetConnectionConfig,
                                 descriptors: [BackendDescriptor]) -> TargetConnectionConfig {
        let current = descriptors.first { $0.id == config.backendID }
        let path = current?.targetFiles.flatMap { config[$0.programFieldKey]?.string }?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var next = selectingBackend(target.id, in: config)
        guard !path.isEmpty else { return next }
        next = settingTarget(path, of: target, in: next)
        return next
    }

    /// Opens `path` as the target: keeps the selected backend when it debugs files of `format`,
    /// else switches to the first that does; then fills its file setting and what that derives.
    static func openingFile(_ path: String, format: BinaryFormat?, in config: TargetConnectionConfig,
                            descriptors: [BackendDescriptor]) -> TargetConnectionConfig {
        let current = descriptors.first { $0.id == config.backendID }
        let fits: (BackendDescriptor) -> Bool = { desc in
            guard let files = desc.targetFiles else { return false }
            guard let format, format != .unknown else { return true }
            return files.accepts(format)
        }
        guard let target = current.flatMap({ fits($0) ? $0 : nil }) ?? descriptors.first(where: fits) else { return config }
        return settingTarget(path, of: target, in: selectingBackend(target.id, in: config))
    }

    /// Puts `path` into `backend`'s file setting (clearing a slice chosen for another file)
    /// and refreshes what that setting derives.
    private static func settingTarget(_ path: String, of backend: BackendDescriptor,
                                      in config: TargetConnectionConfig) -> TargetConnectionConfig {
        guard let files = backend.targetFiles else { return config }
        var config = config
        config[files.programFieldKey] = .string(path)
        if let sliceKey = files.architectureSliceKey { config[sliceKey] = nil }
        guard let field = backend.connectionFields.first(where: { $0.key == files.programFieldKey }) else { return config }
        // A new file: its dSYM and folder replace the old file's; the debug-symbols field is
        // cleared first so a stale dSYM isn't kept when the new file has none beside it.
        if let dsymKey = files.debugSymbolsFieldKey { config[dsymKey] = .string("") }
        return applyingDerivations(of: field, in: config, overwrite: true)
    }
}

// MARK: - Backend card chips

enum CapabilityChips {
    /// Capabilities worth a chip, in display order; the ones every debugger has are left out.
    static let catalog: [(BackendCapabilities, String)] = [
        (.monitorCommands, "QEMU monitor"),
        (.physicalMemoryRead, "Physical memory"),
        (.dynamicArchSwitch, "Arch switch"),
        (.symbolRelocation, "Symbol relocation"),
        (.debugSymbolLoading, "dSYM loading"),
        (.reverseExecution, "Reverse execution"),
        (.wireTrafficLog, "Wire log"),
    ]

    /// The formats it debugs, then its notable capabilities.
    static func make(_ descriptor: BackendDescriptor) -> [String] {
        let formats = (descriptor.targetFiles?.formats ?? [])
            .filter { $0 != .machOUniversal }
            .map(\.displayName)
            .sorted()
        return formats + catalog.filter { descriptor.capabilities.contains($0.0) }.map(\.1)
    }
}
