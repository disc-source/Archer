# New backend

A backend is a SwiftPM target that depends only on `DebuggerCore`. The app learns about it from its `BackendDescriptor`, so the UI needs no changes.

## Files (`Sources/BackendX/`)

| File | Contains |
|---|---|
| `XBackend.swift` | An `actor XBackend: DebuggerBackend` and `public static var descriptor: BackendDescriptor` |
| `XConnectionSettings.swift` | A `Field` enum of `ConnectionField`s, `static let fields` in form order, and `init(_ config: TargetConnectionConfig)` with typed values |
| `XLogFormatter.swift` | *(optional)* A `WireLogFormatter` for the backend's tagged wire and stderr lines |
| `XTransport.swift`, parser | *(optional)* Process or socket I/O and protocol parsing, kept out of the actor |

## Descriptor

```swift
BackendDescriptor(
    id: "x-proto",                       // stable: saved configs and `--backend` use it
    displayName: "X", subtitle: "…",
    capabilities: [.memoryWrite, …],     // only what really works
    iconName: "…",                       // SF Symbol
    connectionFields: XConnectionSettings.fields,
    logFormatter: XLogFormatter(),
    factory: { XBackend() }
)
```

## Rules

- **Settings are fields.** Each setting is a `ConnectionField`, and that one declaration gives you:
  - the connection form control
  - the `--flag` option (the key in kebab case, or `flag:`)
  - the `--help` text
  - the stored default
- **Settings conventions:**
  - Read values only through `XConnectionSettings(config)`, never `config.settings["…"]`.
  - Use the shared fields (`.architecture(…)`, `.x86DisassemblySyntax`, `.workingDirectory()`) instead of redefining them.
  - Give choices short `aliases:` for the command line.
  - Choices that set other settings use `implies:`.
- **Never rename a key.** Saved configs store keys as they are. To retire one, keep decoding it.
- **Capabilities are the contract.** If a capability is in the descriptor, its protocol methods must work. Methods you don't support throw `BackendError.unsupportedCapability`.
- **Events.** Report state changes through `events` (`.stopped`, `.consoleOutput`, …), not as return values the UI has to poll.
- **Wire logs.** Tag each line `[BADGE dir] …` using constants from the log formatter, so the console can format it.
- **`testConnection`** checks every setting without connecting and returns one `ConnectionTestCheck` per setting.

## Checklist

1. Add the target in `Package.swift`, plus a dependency from `GDBUIApp`.
2. Add a `BackendXTests` target; `scripts/test.sh` picks it up automatically. Test settings decoding, the parser and the log formatter.
3. Register the descriptor in `GDBUIApp.swift`: `registry.register(XBackend.descriptor)`.
4. Optionally add `scripts/run_x.sh`, which wraps `run.sh --backend x-proto …`.
5. Add the backend's column to `docs/feature_checklist.md`.

Examples: `BackendMock/` (minimal), `BackendGDBMI3/`, `BackendLLDB/`.
