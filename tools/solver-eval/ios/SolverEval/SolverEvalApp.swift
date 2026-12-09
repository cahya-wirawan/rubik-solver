// Throwaway on-device harness for D-003: runs the Rust benchmark on the bundled corpus once
// per launch and writes results.tsv and summary.txt to Documents. run.sh copies them back.
import SwiftUI

@main
struct SolverEvalApp: App {
    @State private var status = "Running…"

    var body: some Scene {
        WindowGroup {
            Text(status)
                .padding()
                .task {
                    let docs = URL.documentsDirectory
                    let states = Bundle.main.path(forResource: "states", ofType: "tsv")!
                    let code = await Task.detached(priority: .userInitiated) {
                        solver_eval_run(states,
                                        docs.appending(path: "results.tsv").path,
                                        docs.appending(path: "summary.txt").path)
                    }.value
                    status = "Done (\(code))"
                    print("SOLVER_EVAL_DONE \(code)")
                    fflush(stdout)
                }
        }
    }
}
