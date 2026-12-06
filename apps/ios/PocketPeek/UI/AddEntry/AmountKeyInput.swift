import SwiftUI
import UIKit

/// Lets the keypad amount take a hardware keyboard and Command-V without showing the system keyboard.
///
/// An invisible view holds first responder with an empty input view. Typed text, backspace and paste are
/// passed on; the caller decides what is valid, so the amount can never hold anything but digits.
struct AmountKeyInput: UIViewRepresentable {
    /// False while a text field or a sheet owns the keyboard.
    let isActive: Bool
    let hasText: Bool
    let onInsert: (String) -> Void
    let onDelete: () -> Void
    let onPaste: (String) -> Void

    func makeUIView(context: Context) -> Catcher {
        let view = Catcher()
        view.isAccessibilityElement = false
        apply(to: view)
        return view
    }

    func updateUIView(_ view: Catcher, context: Context) {
        let wasActive = view.active
        apply(to: view)
        // Take the keyboard back only when the screen hands it over, never while a field is being tapped.
        if isActive, !wasActive { view.claim() }
        if !isActive, view.isFirstResponder { view.resignFirstResponder() }
    }

    private func apply(to view: Catcher) {
        view.active = isActive
        view.holdsText = hasText
        view.onInsert = onInsert
        view.onDelete = onDelete
        view.onPaste = onPaste
    }

    final class Catcher: UIView, UIKeyInput {
        var active = false
        var holdsText = false
        var onInsert: (String) -> Void = { _ in }
        var onDelete: () -> Void = {}
        var onPaste: (String) -> Void = { _ in }
        private let emptyInput = UIView()

        override var canBecomeFirstResponder: Bool { active }
        override var inputView: UIView? { emptyInput }
        var hasText: Bool { holdsText }
        var keyboardType: UIKeyboardType {
            get { .numberPad }
            set { _ = newValue }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { claim() }
        }

        func claim() {
            guard active, window != nil, !isFirstResponder else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active, self.window != nil else { return }
                _ = self.becomeFirstResponder()
            }
        }

        func insertText(_ text: String) { onInsert(text) }
        func deleteBackward() { onDelete() }

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            action == #selector(paste(_:)) && UIPasteboard.general.hasStrings
        }

        override func paste(_ sender: Any?) {
            if let text = UIPasteboard.general.string { onPaste(text) }
        }
    }
}
