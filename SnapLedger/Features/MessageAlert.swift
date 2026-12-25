import SwiftUI

extension Binding {
    /// True while the optional holds a value; setting false clears it. For `isPresented:` of an alert about that value.
    func isPresent<Wrapped>() -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool>(
            get: { wrappedValue != nil },
            set: { if !$0 { wrappedValue = nil } }
        )
    }
}

extension View {
    /// Alert with a single 확인 button, shown while `message` holds text.
    func messageAlert(_ title: String, message: Binding<String?>) -> some View {
        alert(title, isPresented: message.isPresent(), presenting: message.wrappedValue) { _ in
            Button("확인", role: .cancel) { }
        } message: { text in
            Text(text)
        }
    }
}
