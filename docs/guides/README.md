# Guides

- [New UI component](ui-component.md)
- [New backend](backend.md)

## General

- **Layers.** `DebuggerCore` knows nothing about UI or a backend. `DebuggerUI` depends on Core only. Backends depend on Core only. `GDBUIApp` is the only place that wires them together.
- **Data over code.** Describe behavior as data the shared code renders, like `ConnectionField`, menus and capabilities. Don't add a backend-specific branch in shared code.
- **Pure first.** Put rules in pure, `Sendable` types with a `static make(...)` and test them there. Views and stores stay thin.
- **Tests.** Every rule gets a test in its module's `*Tests` target. Run `scripts/test.sh` before every commit; it must pass with no new warnings.
- **Concurrency.** Backends are actors, stores are `@MainActor`, and models are `Sendable` values. No `@unchecked Sendable` without a lock.
- **Comments.** A `///` comment says what something is for, not how it works. Leave out comments that only restate the code.
