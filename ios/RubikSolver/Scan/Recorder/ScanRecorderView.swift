#if DEBUG
import RubikCore
import SwiftUI
import UIKit

/// Developer screen that records scan sessions for calibration and evaluation (S3-05,
/// docs/scan-recordings.md): setup, scramble, one verified burst per face in scan order,
/// optional condition bursts (development set), save. Debug builds only; not localized.
struct ScanRecorderView: View {
    private enum Step: Equatable {
        case setup
        case enter
        case scramble
        case face(Int)
        case conditions
        case saved(URL)
    }

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("recorder.cubeLabel") private var lastLabel = "A"
    /// The set of the last session: it no longer falls back to Trial for every new session.
    @AppStorage("recorder.set") private var lastSet = "trial"
    @State private var pipeline = CameraPipeline()
    @State private var cameraState: CameraPipeline.State = .idle
    @State private var last: CameraPipeline.Update?
    @State private var setup = ScanRecorder.Setup()
    @State private var recorder: ScanRecorder?
    @State private var step = Step.setup
    @State private var recording = false
    @State private var message: String?
    @State private var confirmDiscard = false
    @State private var torch = false
    @State private var locked = false
    @State private var conditionFace: Character = "F"
    @State private var saved: [RecordedSession] = []
    /// The state being entered by hand (rule 5), kept while the screen is open.
    @State private var draft = FaceEditing.blank
    @State private var entryFace: FaceLetter = .f
    @State private var entryColour: FaceLetter = .u
    @State private var entryProblem: String?

    private static let kinds = ["stickered", "stickerless", "tiled", "other"]
    private static let lightings = ["daylight", "warm-lamp", "cool-ceiling"]

    var body: some View {
        content
            .navigationTitle("Scan recorder")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                setup.cubeLabel = lastLabel
                if ["heldout", "development", "trial"].contains(lastSet) { setup.set = lastSet }
                pipeline.setGuide(CameraPipeline.scanGuide)
                pipeline.onUpdate = { last = $0 }
                pipeline.onState = { cameraState = $0 }
                UIApplication.shared.isIdleTimerDisabled = true
                if usesCamera { pipeline.start() }
            }
            .onDisappear {
                pipeline.setFrameTap(nil)
                pipeline.stop()
                UIApplication.shared.isIdleTimerDisabled = false
            }
            .onChange(of: scenePhase) { _, phase in
                // TDD §7.1 step 6: the camera stops when the app leaves the foreground.
                if phase == .active { if usesCamera { pipeline.start() } } else { pipeline.stop() }
            }
            .onChange(of: usesCamera) { _, uses in
                if uses { pipeline.start() } else { pipeline.stop() }
            }
            .confirmationDialog("Discard this session?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard session", role: .destructive) { discard() }
            } message: {
                Text("A face that does not match the expected state makes the ground truth unreliable.")
            }
    }

    private var usesCamera: Bool {
        switch step {
        case .face, .conditions: return true
        default: return false
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .setup: setupForm
        case .enter: entryScreen
        case .scramble: scrambleScreen
        case .face(let index): faceScreen(index)
        case .conditions: conditionsScreen
        case .saved(let url): savedScreen(url)
        }
    }

    // MARK: Setup

    private var setupForm: some View {
        Form {
            Section("Session") {
                Picker("Set", selection: $setup.set) {
                    Text("Held-out").tag("heldout")
                    Text("Development").tag("development")
                    Text("Trial").tag("trial")
                }
                .pickerStyle(.segmented)
                TextField("Cube label", text: $setup.cubeLabel)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Picker("Cube kind", selection: $setup.cubeKind) {
                    ForEach(Self.kinds, id: \.self) { Text($0).tag($0) }
                }
                Picker("Lighting", selection: $setup.lighting) {
                    ForEach(Self.lightings, id: \.self) { Text($0).tag($0) }
                }
                TextField("Note (optional)", text: $setup.note)
            }
            Section {
                Button("New scramble") { begin() }
                Button("Enter colours") {
                    entryProblem = nil
                    step = .enter
                }
            } footer: {
                if let message { Text(message) } else {
                    Text("Enter colours: scramble the cube your own way and type in every face instead.")
                }
            }
            .disabled(setup.cubeLabel.trimmingCharacters(in: .whitespaces).isEmpty)
            let label = setup.cubeLabel.trimmingCharacters(in: .whitespaces)
            let earlier = saved.filter {
                $0.cube.label == label && RecordingFormat.mayReuseState(of: $0.set, in: setup.set)
            }
            if !earlier.isEmpty {
                Section {
                    ForEach(earlier, id: \.id) { session in
                        Button {
                            begin(reusing: session)
                        } label: {
                            VStack(alignment: .leading) {
                                Text("\(session.set), \(session.lighting)")
                                Text(session.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Same state as an earlier session of cube \(label)")
                } footer: {
                    Text(setup.set == "development"
                         ? "Development sessions may only keep a development state, never a held-out one."
                         : "Leave the cube as it was; every face is still checked before it is recorded.")
                }
            }
        }
        .onAppear {
            saved = RecordingFormat.savedSessions()
            setup.cubeKind = RecordingFormat.knownKind(of: setup.cubeLabel, in: saved) ?? setup.cubeKind
        }
        .onChange(of: setup.set) { _, set in lastSet = set }
        .onChange(of: setup.cubeLabel) { _, label in
            if let kind = RecordingFormat.knownKind(of: label, in: saved) { setup.cubeKind = kind }
        }
    }

    private func begin(reusing earlier: RecordedSession? = nil, entered: String? = nil) {
        setup.cubeLabel = setup.cubeLabel.trimmingCharacters(in: .whitespaces)
        lastLabel = setup.cubeLabel
        do {
            recorder = try ScanRecorder(setup: setup, reusing: earlier, entered: entered)
            message = nil
            step = .scramble
        } catch {
            message = "Could not start a session: \(error)"
        }
    }

    // MARK: Entered by hand

    private var entryScreen: some View {
        let unset = FaceEditing.unsetCount(draft)
        return ScrollView {
            VStack(spacing: Tokens.Spacing.unit * 3) {
                Text("Scramble the cube your own way. Hold it with the white centre (U) on top and the "
                     + "green centre (F) towards you, and enter every face. Each face is checked against "
                     + "the cube again before it is recorded.")
                    .font(.callout)
                CubeNetView(facelets: draft, stickerSize: 11, showGlyphs: false,
                            selectedFace: entryFace, onSelectFace: { entryFace = $0 })
                Text(entryFace.faceName).font(.title3.bold())
                Text(entryFace == .u ? Strings.editorHintU : entryFace == .d ? Strings.editorHintD : Strings.editorHintSide)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                LargeFace(face: entryFace, facelets: draft, colour: entryColour, size: 64) { index in
                    draft = FaceEditing.setting(draft, at: index, to: entryColour.rawValue)
                    entryProblem = nil
                }
                Palette(counts: FaceEditing.counts(draft), selection: $entryColour)
                HStack {
                    Button("Rotate face") { draft = FaceEditing.rotatingClockwise(draft, face: entryFace) }
                    Button("Clear face", role: .destructive) { draft = FaceEditing.clearing(draft, face: entryFace) }
                    Button("Clear all", role: .destructive) { draft = FaceEditing.blank }
                }
                .buttonStyle(.bordered)
                if let entryProblem {
                    Text(entryProblem).font(.callout).foregroundStyle(Tokens.Colors.error)
                }
                HStack {
                    Button(unset > 0 ? "\(unset) stickers left" : "Use this state") { useEntered() }
                        .prominentButton()
                        .disabled(unset > 0)
                    Button("Back") { step = .setup }.buttonStyle(.bordered)
                }
            }
            .padding()
        }
    }

    private func useEntered() {
        // Development states must not be states of the other sets (rule 6).
        let others = Set(saved.filter { $0.set != "development" }.map(\.facelets))
        if let problem = RecordingFormat.enteredStateProblem(draft, set: setup.set, heldoutStates: others) {
            entryProblem = problem
            return
        }
        begin(entered: draft)
    }

    // MARK: Scramble

    private var scrambleScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 2) {
                if let earlier = recorder?.reusing {
                    Text("Keep the cube in the state of session \(earlier.id) (\(earlier.set), \(earlier.lighting)). "
                         + (earlier.scramble.isEmpty
                            ? "Its colours were entered by hand; U centre (white) on top, F centre (green) towards you."
                            : "It was reached from solved, U centre (white) on top, F centre (green) towards you, with:"))
                } else if recorder?.isEntered == true {
                    Text("Colours entered by hand. Keep the cube in this state, U centre (white) on top, "
                         + "F centre (green) towards you.")
                } else {
                    Text("Start from a solved cube, U centre (white) on top, F centre (green) towards you. "
                         + "Apply these moves:")
                }
                if recorder?.isEntered == false {
                    Text(recorder?.scramble ?? "")
                        .font(.title2.monospaced().bold())
                        .textSelection(.enabled)
                }
                Text("Expected state").font(.headline)
                if let recorder {
                    CubeNetView(facelets: recorder.facelets)
                }
                Text("Session \(recorder?.id ?? "")").font(.caption.monospaced())
                HStack {
                    Button(recorder?.reusing == nil && recorder?.isEntered == false ? "Scrambled" : "Cube is in this state") {
                        recorder?.startClock()
                        step = .face(0)
                    }
                    .prominentButton()
                    Button("Cancel", role: .destructive) { discard() }
                        .buttonStyle(.bordered)
                }
            }
            .padding()
        }
    }

    // MARK: Faces

    private static let poses: [Character: String] = [
        "F": "U on top, F towards the camera.",
        "R": "Turn the whole cube a quarter to the left, U staying on top: R faces the camera.",
        "B": "Turn the whole cube a quarter to the left again, U staying on top: B faces the camera.",
        "L": "Turn the whole cube a quarter to the left again, U staying on top: L faces the camera.",
        "U": "Back to F, then tip the top towards you (B is now at the top of the picture).",
        "D": "Back to F, then tip the bottom towards you (F is now at the top of the picture).",
    ]

    private func faceScreen(_ index: Int) -> some View {
        let face = RecordingFormat.faceOrder[index]
        let done = recorder?.hasNormalBurst(face) ?? false
        return VStack(spacing: 0) {
            camera
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: Tokens.Spacing.unit) {
                        Text("Face \(String(face)) (\(index + 1) of 6)").font(.headline)
                        Text(Self.poses[face] ?? "").font(.callout)
                        statusText
                    }
                    Spacer()
                    expectedFace(face)
                }
                HStack {
                    Button(done ? "Matches – record again" : "Matches – record") {
                        record(face: face, condition: "normal")
                    }
                    .prominentButton()
                    Button("Doesn't match", role: .destructive) { confirmDiscard = true }
                        .buttonStyle(.bordered)
                }
                .disabled(recording)
                HStack {
                    if index > 0 { Button("Back") { step = .face(index - 1) } }
                    Spacer()
                    if index < 5 {
                        Button("Next face") { step = .face(index + 1) }.disabled(!done || recording)
                    } else if setup.set != "heldout" {
                        Button("Conditions") { step = .conditions }.disabled(!done || recording)
                        Button("Save") { save() }.disabled(!done || recording)
                    } else {
                        Button("Save") { save() }.disabled(!done || recording)
                    }
                }
                .buttonStyle(.bordered)
            }
            .padding()
        }
    }

    private var conditionsScreen: some View {
        VStack(spacing: 0) {
            camera
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: Tokens.Spacing.unit) {
                        Text("Conditions").font(.headline)
                        Picker("Face held", selection: $conditionFace) {
                            ForEach(RecordingFormat.faceOrder, id: \.self) { Text(String($0)).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Text("Hold any face, pick it above, check it matches, then record a condition.")
                            .font(.caption)
                        statusText
                    }
                    Spacer()
                    expectedFace(conditionFace)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                    ForEach(RecordingFormat.conditions, id: \.self) { condition in
                        let existing = recorder?.burst(condition: condition)
                        Button {
                            record(face: conditionFace, condition: condition)
                        } label: {
                            Text(existing.map { "\(condition) ✓\($0.face)" } ?? condition).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .disabled(recording)
                HStack {
                    Button("Back") { step = .face(5) }
                    Spacer()
                    Button("Save") { save() }.prominentButton()
                }
                .disabled(recording)
            }
            .padding()
        }
    }

    private var camera: some View {
        ZStack(alignment: .bottom) {
            CameraPreview(session: pipeline.session)
            GuideOverlay(guide: CameraPipeline.scanGuide, analysis: last?.analysis)
            HStack {
                Button(torch ? "Torch off" : "Torch on") {
                    torch.toggle()
                    pipeline.setTorch(torch)
                }
                .disabled(!pipeline.hasTorch)
                Button(locked ? "Unlock AE/AWB" : "Lock AE/AWB") {
                    locked.toggle()
                    locked ? pipeline.lockCapture() : pipeline.unlockCapture()
                }
            }
            .buttonStyle(.bordered)
            .padding(Tokens.Spacing.unit)
        }
        .frame(maxHeight: .infinity)
        .clipped()
    }

    private var statusText: some View {
        let quality = last.map { $0.analysis.isUsable ? "usable" : "quality \($0.analysis.quality.rawValue)" } ?? "-"
        let text = recording ? "Recording…" : (message ?? "camera \(cameraState), \(quality)")
        return Text(text).font(.caption.monospaced())
    }

    /// The expected face from the ground truth: letters on the default colours.
    private func expectedFace(_ face: Character) -> some View {
        let stickers = RecordingFormat.stickers(of: face, in: recorder?.facelets ?? "")
        let size: CGFloat = 30
        return VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { column in
                        let index = row * 3 + column
                        let letter: Character = index < stickers.count ? stickers[index] : "?"
                        StickerView(letter: letter, size: size, showGlyph: false)
                            .overlay {
                                Text(String(letter))
                                    .font(.headline.monospaced())
                                    .foregroundStyle(FaceLetter(rawValue: letter)?.sticker.glyphColor
                                                     ?? Tokens.Colors.textPrimary)
                            }
                    }
                }
            }
        }
    }

    // MARK: Actions

    private func record(face: Character, condition: String) {
        guard let recorder, !recording else { return }
        recording = true
        message = nil
        Task {
            do {
                try await recorder.record(face: face, condition: condition, pipeline: pipeline)
                message = "Recorded \(String(face))-\(condition)"
            } catch {
                message = "Recording failed: \(error)"
            }
            recording = false
        }
    }

    private func save() {
        guard let recorder, recorder.isComplete else { return }
        do {
            let url = try recorder.save()
            message = nil
            step = .saved(url)
        } catch {
            message = "Save failed: \(error)"
        }
    }

    private func discard() {
        recorder?.discard()
        recorder = nil
        message = "Session discarded."
        step = .setup
    }

    // MARK: Saved

    private func savedScreen(_ url: URL) -> some View {
        let session = recorder?.session
        let files = session?.bursts.reduce(0) { $0 + $1.frames.count } ?? 0
        let bytes = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey]))?
            .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) } ?? 0
        return VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 2) {
            Text("Saved").font(.title2.bold())
            Text("""
                \(session?.set ?? "") / \(session?.id ?? "")
                cube \(session?.cube.label ?? "") (\(session?.cube.kind ?? "")), \(session?.lighting ?? "")
                \(session?.bursts.count ?? 0) bursts, \(files) frames, \(bytes / 1024) KB
                """)
                .font(.callout.monospaced())
            Text(url.path).font(.caption.monospaced()).textSelection(.enabled)
            Button("New session") {
                recorder = nil
                message = nil
                step = .setup
            }
            .prominentButton()
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
