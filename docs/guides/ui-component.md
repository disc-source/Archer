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
2. Use `XContainer(store:)` from the parent. A top-level pane or panel instead gets a `WorkspaceComponent` case (title and `dataNeeds`) and a line in `ComponentHost`; perspectives then place it (see [Perspectives](#perspectives)).
3. Add `Tests/DebuggerUITests/XPresentationTests.swift`, covering `make` for each status and capability that matters.
4. If the component needs new store state, add it to the matching `State/Features/<Feature>Store`, not to `DebugStore`.

Example: `Panes/Hex/` (`HexPanePresentation`, `HexPane`, `HexPaneContainer`).

## Perspectives

A perspective is data: a `PerspectiveDescriptor` whose `LayoutNode` tree places components (`Shell/Workspace/`).

- `.component(c, size:)` shows one component; `.split(.horizontal | .vertical, [...])` is an `HSplitView` / `VSplitView`; `.tabs(id:, [...])` is a tab group with a tab bar. Groups that share an `id` across perspectives (the bottom drawer) share their selected tab.
- `SizeHints` carries the frame limits (`minWidth`, `idealHeight`, …).
- A component may appear once per layout; `register` rejects duplicates and empty splits or groups (`LayoutNode.issues`).
- Register in `ArcherApp.makePerspectives()`. Order sets the toolbar, the View menu and ⌘1…⌘9. Registering an existing `id` replaces it in place.
- The store loads data only for visible components (`WorkspaceComponent.dataNeeds`), so a new perspective needs no store changes.
- To bring a component forward from code, call `store.reveal(.hex)`: it selects its tab, or switches to the first perspective that has it.

```swift
registry.register(PerspectiveDescriptor(
    id: "console", title: "Console", subtitle: "Console beside breakpoints and registers",
    layout: .split(.horizontal, [
        .component(.console, size: SizeHints(minWidth: 500)),
        .tabs(id: "side", [.breakpoints, .registers]),
    ])
))
```
