import Foundation

/// UIResponder undo and redo consult the same history as the toolbar.
final class EditorUndoManager: UndoManager {
    var undoAvailable = false
    var redoAvailable = false
    var undoAction: (() -> Void)?
    var redoAction: (() -> Void)?

    override init() {
        super.init()
        disableUndoRegistration()
    }

    override var canUndo: Bool { undoAvailable }
    override var canRedo: Bool { redoAvailable }

    override func undo() {
        if canUndo { undoAction?() }
    }

    override func redo() {
        if canRedo { redoAction?() }
    }
}
