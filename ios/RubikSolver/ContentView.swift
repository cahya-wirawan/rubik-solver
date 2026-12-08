import RubikCore
import SwiftUI

/// Placeholder home screen for the M0 skeleton. Shows that the app links the core.
struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("Rubik Solver")
                .font(.largeTitle)
            Text("Core API \(RubikCore.apiVersion)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
