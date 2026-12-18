import SwiftUI

struct PasswordSheet: View {
    @EnvironmentObject var model: AppModel
    let request: PasswordRequest

    @State private var password = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: request.isRetry ? "exclamationmark.lock.fill" : "lock.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(request.isRetry ? Color.orange : Color.accentColor)
                    .frame(width: 38, height: 38)
                    .background(
                        (request.isRetry ? Color.orange : Color.accentColor).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 9)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.title)
                        .font(.headline)
                    Text(request.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .onSubmit {
                    submit()
                }
                .onAppear {
                    DispatchQueue.main.async {
                        fieldFocused = true
                    }
                }

            HStack {
                Spacer()
                Button("Cancel") {
                    model.cancelPasswordPrompt()
                }
                .keyboardShortcut(.cancelAction)
                Button("OK") {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(password.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 430)
    }

    private func submit() {
        guard !password.isEmpty else { return }
        model.submitPassword(password)
    }
}
