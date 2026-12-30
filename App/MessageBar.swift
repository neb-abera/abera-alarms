import AlarmCore
import SwiftUI

extension View {
    /// The last delete's Undo and the last error, above the tab bar. An
    /// error at the top of the list moved every row down 70 pt under Neb's
    /// finger, and scrolled down he could not see it (2026-12-29).
    ///
    /// It goes on a tab's list, inside its navigation stack.
    func messageBar(_ model: AppModel) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { MessageInset(model: model) }
    }
}

/// Reads the messages in a body of its own, so the list does not draw again
/// when one comes or goes.
private struct MessageInset: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.errorMessage {
                ErrorBar(message: message) { model.dismissError() }
            }
            if let deleted = model.deleted {
                UndoDeleteBar(model: model, deleted: deleted)
            }
        }
    }
}

private struct ErrorBar: View {
    let message: AppModel.ErrorMessage
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label {
                Text(message.text).foregroundStyle(.white)
            } icon: {
                Image(systemName: message.offline ? "wifi.slash" : "exclamationmark.triangle.fill")
                    .foregroundStyle(message.offline ? .white : .yellow)
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(message.id)
            Spacer(minLength: 0)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .fontWeight(.semibold)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .tint(.white)
            .accessibilityLabel("Dismiss")
            .accessibilityIdentifier("dismiss-error")
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        // Solid: rows showed through behind a reason five lines long.
        .background(Color(white: 0.15), in: RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal)
        .padding(.bottom, 8)
        // At the largest sizes a long reason would cover the list.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}
