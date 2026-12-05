# New UI component

Each component is three files in its own folder, under `Panels/`, `Panes/`, `Canvases/` or `Shell/`.

| File | Contains | Imports |
|---|---|---|
| `XPresentation.swift` | `XModel` with `static make(...)`, an `XAction` enum, and pure helpers | Foundation, DebuggerCore |
| `X.swift` | A dumb view, `init(model:onAction:)`, plus private subviews and a `#if DEBUG` preview | SwiftUI |
| `XContainer.swift` | The store adapter, plus `extension DebugStore { func handle(_: XAction) }` | SwiftUI, Observation |

## Rules

- **Model.** A `Hashable, Sendable` struct of display-ready values: text, flags and enabled states. `make` takes plain values such as `status`, `capabilities` and arrays, never the store.
- **Action.** One case per user intent, named for the intent (`setMemorySpace`), not the control (`pickerChanged`).
- **View.** Reads only `model`, emits only `onAction`. Purely visual state (text drafts, popover visibility, filters, hover) stays in `@State`. AppKit panels such as `NSOpenPanel` stay in the view; send the result as an action.
- **Container.** The only file that touches `DebugStore`. `body` is `X(model: .make(...from store...), onAction: { store.handle($0) })`.
- **Handler.** Each case does one thing: it calls a feature store (`store.memory…`) or a `DebugStore` method. Put any logic in the feature store, not the handler.
- **Children.** A component that embeds another takes it as a `@ViewBuilder` closure (`grid: { HexGridContainer(store:) }`), so the view never sees the store.
- **Capabilities.** Gate features with `capabilities.contains(.x)` inside `make`. Never check a backend id.

## Checklist

1. Write the three files above.
2. Use `XContainer(store:)` from the parent, such as `WorkspaceLayout`.
3. Add `Tests/DebuggerUITests/XPresentationTests.swift`, covering `make` for each status and capability that matters.
4. If the component needs new store state, add it to the matching `State/Features/<Feature>Store`, not to `DebugStore`.

Example: `Panes/Hex/` (`HexPanePresentation`, `HexPane`, `HexPaneContainer`).
