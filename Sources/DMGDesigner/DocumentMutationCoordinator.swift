import Foundation
import SwiftUI

/// Single mutation/undo boundary for every editor feature. Views request bindings or named
/// transactions instead of taking their own configuration snapshots.
@MainActor
@Observable
final class DocumentMutationCoordinator {
    let document: DesignDocument
    weak var undoManager: UndoManager?

    private var transaction: Transaction?

    init(document: DesignDocument, undoManager: UndoManager? = nil) {
        self.document = document
        self.undoManager = undoManager
    }

    func updateUndoManager(_ undoManager: UndoManager?) {
        self.undoManager = undoManager
    }

    func perform(_ actionName: String, _ mutation: () -> Void) {
        let snapshot = document.configuration
        mutation()
        guard document.configuration != snapshot else { return }
        register(snapshot: snapshot, actionName: actionName)
    }

    func binding<Value: Equatable>(
        _ keyPath: ReferenceWritableKeyPath<DesignDocument, Value>,
        actionName: String
    ) -> Binding<Value> {
        Binding(
            get: { self.document[keyPath: keyPath] },
            set: { newValue in
                guard self.document[keyPath: keyPath] != newValue else { return }
                self.perform(actionName) {
                    self.document[keyPath: keyPath] = newValue
                }
            }
        )
    }

    func itemBinding(id: UUID, actionName: String = "Edit Layer") -> Binding<CanvasItem> {
        var fallback = CanvasItem(kind: .file, label: "", x: 0, y: 0)
        fallback.id = id
        return Binding(
            get: { self.document.items.first(where: { $0.id == id }) ?? fallback },
            set: { newValue in
                guard let index = self.document.items.firstIndex(where: { $0.id == id }),
                      self.document.items[index] != newValue else { return }
                self.perform(actionName) {
                    self.document.items[index] = newValue
                }
            }
        )
    }

    /// Starts a coalesced mutation such as a drag, resize, slider or color-plane gesture.
    func begin(_ actionName: String) {
        guard transaction == nil else { return }
        transaction = Transaction(snapshot: document.configuration, actionName: actionName)
    }

    /// Registers one undo operation for every change since `begin`.
    func commit() {
        guard let transaction else { return }
        self.transaction = nil
        guard document.configuration != transaction.snapshot else { return }
        register(snapshot: transaction.snapshot, actionName: transaction.actionName)
    }

    func cancel() {
        guard let transaction else { return }
        self.transaction = nil
        document.restore(transaction.snapshot, markEdited: true)
    }

    func register(snapshot: DesignConfiguration, actionName: String) {
        guard let undoManager else { return }
        registerDocumentUndo(
            undoManager,
            document: document,
            snapshot: snapshot,
            actionName: actionName
        )
    }

    private struct Transaction {
        let snapshot: DesignConfiguration
        let actionName: String
    }
}

@MainActor
func registerDocumentUndo(
    _ undoManager: UndoManager,
    document: DesignDocument,
    snapshot: DesignConfiguration,
    actionName: String
) {
    undoManager.registerUndo(withTarget: document) { target in
        let inverse = target.configuration
        target.restore(snapshot, markEdited: true)
        registerDocumentUndo(
            undoManager,
            document: target,
            snapshot: inverse,
            actionName: actionName
        )
    }
    undoManager.setActionName(actionName)
}
