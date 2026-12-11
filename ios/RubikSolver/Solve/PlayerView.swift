import RubikCore
import RubikSession
import SwiftUI

/// The 2D net player (TDD §2.3, §8): grip reminder, the cube at the current step with the
/// turning face marked, the move as arrow, sentence and notation, a scrubber with one tick per
/// move, the move list and step controls. Keeps the screen awake while shown. Autoplay and
/// spoken moves are hands-free playback (S2-05).
struct PlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(InstructionStyle.key) private var style: InstructionStyle = .sentences
    @AppStorage(PlaybackSpeed.key) private var speed = PlaybackSpeed.defaultValue
    @AppStorage(HandsFree.dwellKey) private var dwell = HandsFree.dwellDefault
    @AppStorage(HandsFree.speakKey) private var speak = false
    @AppStorage(HandsFree.tapAnywhereKey) private var tapAnywhere = false
    /// Hands-free playback: opt-in, never restored, paused when the app loses focus (TDD §8).
    @State private var autoplaying = false
    @State private var showingGlossary = false
    @State private var showingMismatch = false
    /// Set after a pause, so the grip reminder asks the user to check their hold.
    @State private var checkGrip = false
    /// The position last drawn, so a one-step change animates as a turn.
    @State private var drawnPosition: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Compact height is a phone in landscape: cube and controls side by side (TDD §3.5).
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// A pause longer than this makes the grip reminder prominent again (TDD §8).
    static let gripPause: Duration = .seconds(30)

    var body: some View {
        let session = model.session
        if let player = session.state.player {
            let facelets = CubeMath.state(from: player.start, moves: player.moves, count: player.position) ?? player.start
            let current = player.moves.indices.contains(player.position) ? MoveInstruction(player.moves[player.position]) : nil
            let wide = verticalSizeClass == .compact
            // One layout switched in place, so the cube keeps its state when the phone rotates.
            let layout = wide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: Tokens.Spacing.unit * 6))
                : AnyLayout(VStackLayout(spacing: Tokens.Spacing.unit * 4))
            ScrollView {
                layout {
                    VStack(spacing: Tokens.Spacing.unit * 4) {
                        GripReminder(start: player.start, emphasized: checkGrip)
                        PlayerCube(facelets: facelets, turn: turn(player, to: facelets), arrow: current.flatMap(Self.renderMove),
                                   highlighted: current.map { Self.positions(of: $0.face) } ?? [],
                                   progress: progress(player), compact: wide)
                    }
                    .frame(maxWidth: wide ? .infinity : nil)
                    VStack(spacing: Tokens.Spacing.unit * 4) {
                        Text(progress(player))
                            .font(.subheadline)
                            .foregroundStyle(Tokens.Colors.textSecondary)
                            .accessibilityIdentifier("player.progress")
                        if let current {
                            CurrentMove(instruction: current, style: style)
                        }
                        Scrubber(position: player.position, count: player.moves.count) { seek(to: $0) }
                        MoveList(moves: player.moves, position: player.position) { seek(to: $0) }
                        Transport(position: player.position, autoplaying: $autoplaying,
                                  back: { session.send(.stepBack) },
                                  forward: { session.send(.stepForward) })
                        Button {
                            autoplaying = false
                            showingMismatch = true
                        } label: {
                            Label { Text(Strings.playerMismatch) } icon: { Image(systemName: "questionmark.square.dashed") }
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("player.mismatch")
                    }
                    .frame(maxWidth: wide ? .infinity : nil)
                }
                .padding(Tokens.Spacing.unit * 4)
                .contentShape(Rectangle())
                .onTapGesture { if tapAnywhere { session.send(.stepForward) } }
            }
            .navigationTitle(Text(Strings.playerTitle))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(Strings.playerClose) { session.send(.reset) }
                        .accessibilityIdentifier("player.close")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Picker(selection: $style) {
                            ForEach(InstructionStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                        } label: { Text(Strings.playerStyle) }
                        Picker(selection: $speed) {
                            ForEach(PlaybackSpeed.options, id: \.self) { Text(PlaybackSpeed.label($0)).tag($0) }
                        } label: { Text(Strings.playerSpeed) }
                    } label: {
                        Label { Text(Strings.playerStyle) } icon: { Image(systemName: "textformat") }
                    }
                    .accessibilityIdentifier("player.style")
                    Button { showingGlossary = true } label: {
                        Label { Text(Strings.playerGlossary) } icon: { Image(systemName: "questionmark.circle") }
                    }
                    .accessibilityIdentifier("player.glossary")
                }
            }
            .sheet(isPresented: $showingGlossary) { NotationGlossary() }
            .sheet(isPresented: $showingMismatch) {
                MismatchView(expected: facelets, start: player.start, progress: progress(player),
                             canStepBack: player.position > 0,
                             stepBack: { session.send(.stepBack) },
                             reenter: { session.send(.mismatch(facelets: facelets)) })
            }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .onChange(of: scenePhase) { _, phase in
                UIApplication.shared.isIdleTimerDisabled = phase == .active
                if phase != .active {
                    autoplaying = false
                    MoveSpeaker.shared.stop()
                }
                if phase == .background { checkGrip = true }
            }
            .onChange(of: player.position, initial: true) { old, position in
                if abs(position - old) == 1 { Feedback.play(.turn) }
                drawnPosition = position
            }
            .task(id: AutoplayStep(on: autoplaying, position: player.position)) {
                guard autoplaying, let current, let move = Self.renderMove(current) else { return }
                let turn = reduceMotion ? 0 : PlaybackSpeed.duration(of: move, speed: speed)
                try? await Task.sleep(for: HandsFree.wait(dwell: dwell, turn: turn))
                guard !Task.isCancelled, autoplaying, scenePhase == .active else { return }
                session.send(.stepForward)
            }
            .onDisappear { MoveSpeaker.shared.stop() }
            .task(id: player.position) {
                checkGrip = false
                if let current, UIAccessibility.isVoiceOverRunning {
                    UIAccessibility.post(notification: .announcement, argument: String(localized: current.sentence))
                } else if let current, speak {
                    MoveSpeaker.shared.speak(String(localized: current.sentence))
                }
                try? await Task.sleep(for: Self.gripPause)
                if !Task.isCancelled { checkGrip = true }
            }
        }
    }

    /// The turn from the drawn position to the current one when they are one step apart;
    /// nil (draw at once) for a seek, a restore, or with Reduce Motion (TDD §3.4).
    private func turn(_ player: Playback, to facelets: String) -> CubeTurn? {
        guard !reduceMotion, let drawn = drawnPosition, abs(drawn - player.position) == 1 else { return nil }
        let forward = player.position > drawn
        let token = player.moves[forward ? drawn : player.position]
        guard case .moves(let parsed)? = try? RubikCore.parseMoves(token), let move = parsed.first,
              let cubeMove = CubeModel.Move(move) else { return nil }
        let renderMove = forward ? cubeMove : CubeModel.Move(face: cubeMove.face, quarterTurns: 4 - cubeMove.quarterTurns)
        return CubeTurn(move: renderMove, target: facelets, duration: PlaybackSpeed.duration(of: renderMove, speed: speed))
    }

    /// The renderer's move for the current instruction, for the arrow.
    static func renderMove(_ instruction: MoveInstruction) -> CubeModel.Move? {
        guard case .moves(let parsed)? = try? RubikCore.parseMoves(instruction.notation), let move = parsed.first else {
            return nil
        }
        return CubeModel.Move(move)
    }

    /// Steps one move at a time, so every committed move is persisted as usual. Stops short of
    /// the end: the last move is committed with Next, which leads to Solved.
    private func seek(to target: Int) {
        let session = model.session
        guard let player = session.state.player else { return }
        let goal = max(0, min(target, player.moves.count - 1))
        for _ in 0..<abs(goal - player.position) {
            session.send(goal > player.position ? .stepForward : .stepBack)
        }
    }

    private func progress(_ player: Playback) -> LocalizedStringResource {
        player.position == 0 ? Strings.playerStart : Strings.playerProgress(player.position + 1, player.moves.count)
    }

    /// The nine stickers of a face, marked while that face is the one to turn.
    static func positions(of face: FaceLetter) -> Set<Int> {
        Set(face.index * 9 ..< face.index * 9 + 9)
    }
}

/// "White on top, green in front", with glyph chips; emphasized after a pause (TDD §8).
struct GripReminder: View {
    let start: String
    let emphasized: Bool

    var body: some View {
        let top = FaceLetter(rawValue: Array(start)[4]) ?? .u
        let front = FaceLetter(rawValue: Array(start)[22]) ?? .f
        VStack(spacing: Tokens.Spacing.unit) {
            if emphasized {
                Text(Strings.playerGripAgain)
                    .font(.headline)
                    .accessibilityIdentifier("player.grip.again")
            }
            HStack(spacing: Tokens.Spacing.unit * 2) {
                StickerView(letter: top.rawValue, size: 22, showGlyph: true)
                StickerView(letter: front.rawValue, size: 22, showGlyph: true)
                Text(Strings.playerGrip(String(localized: top.colorName), String(localized: front.colorName)))
                    .font(emphasized ? .title3.bold() : .subheadline)
            }
        }
        .padding(Tokens.Spacing.unit * 2)
        .frame(maxWidth: .infinity)
        .background(emphasized ? Tokens.Colors.accent.opacity(0.15) : Color.clear,
                    in: RoundedRectangle(cornerRadius: Tokens.Radius.medium))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("player.grip")
    }
}

/// The move as arrow, sentence and notation (TDD §8). The sentence style shows both; the
/// notation style shows the token, and VoiceOver reads the sentence in either style.
struct CurrentMove: View {
    let instruction: MoveInstruction
    let style: InstructionStyle

    var body: some View {
        HStack(alignment: .center, spacing: Tokens.Spacing.unit * 3) {
            Image(systemName: instruction.direction.symbol)
                .font(.largeTitle.bold())
                .frame(minWidth: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit) {
                if style == .sentences {
                    Text(instruction.sentence)
                        .font(.title3.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("player.sentence")
                }
                Text(instruction.notation)
                    .font(style == .notation ? .system(.largeTitle, design: .monospaced).bold() : .body.monospaced())
                    .foregroundStyle(style == .notation ? Tokens.Colors.textPrimary : Tokens.Colors.textSecondary)
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityIdentifier("player.move")
            }
            Spacer(minLength: 0)
        }
        .padding(Tokens.Spacing.unit * 3)
        .background(Tokens.Colors.surface, in: RoundedRectangle(cornerRadius: Tokens.Radius.large))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(instruction.sentence))
        .accessibilityValue(Text(verbatim: instruction.notation))
        .accessibilityIdentifier("player.current")
    }
}

/// One tick per move; dragging or VoiceOver adjust seeks (TDD §8). Left to right in every
/// locale, since it is the direction of time.
struct Scrubber: View {
    let position: Int
    let count: Int
    let seek: (Int) -> Void

    var body: some View {
        if count > 1 {
            VStack(spacing: Tokens.Spacing.unit) {
                Slider(value: Binding(get: { Double(position) }, set: { seek(Int($0.rounded())) }),
                       in: 0...Double(count - 1), step: 1)
                    .accessibilityLabel(Text(Strings.playerScrubber))
                    .accessibilityValue(Text(Strings.playerProgress(position + 1, count)))
                    .accessibilityIdentifier("player.scrubber")
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { index in
                        Rectangle()
                            .fill(index <= position ? Tokens.Colors.accent : Tokens.Colors.textSecondary.opacity(0.4))
                            .frame(width: 2, height: 6)
                        if index < count - 1 { Spacer(minLength: 0) }
                    }
                }
                .padding(.horizontal, 12)
                .accessibilityHidden(true)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

struct Transport: View {
    let position: Int
    /// Hands-free playback switch; nil hides it (replay).
    var autoplaying: Binding<Bool>?
    let back: () -> Void
    let forward: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility text sizes three buttons in a row leave each label a sliver, so
        // they stack (TDD §4).
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Tokens.Spacing.unit * 2))
            : AnyLayout(HStackLayout(spacing: Tokens.Spacing.unit * 3))
        layout {
            Button(action: back) {
                Label { Text(Strings.playerPrevious) } icon: { Image(systemName: "backward.end.fill") }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(position == 0)
            .accessibilityIdentifier("player.previous")
            if let autoplaying {
                Button { autoplaying.wrappedValue.toggle() } label: {
                    Label { Text(autoplaying.wrappedValue ? Strings.playerPause : Strings.playerPlay) } icon: {
                        Image(systemName: autoplaying.wrappedValue ? "pause.fill" : "play.fill")
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("player.play")
            }
            Button(action: forward) {
                Label { Text(Strings.playerNext) } icon: { Image(systemName: "forward.end.fill") }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .prominentButton()
            .accessibilityIdentifier("player.next")
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Notation explained once, reachable from the player (TDD §4): every move with its arrow,
/// token and sentence.
struct NotationGlossary: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section { Text(Strings.playerGlossaryIntro) }
                Section {
                    ForEach(MoveInstruction.all, id: \.notation) { move in
                        HStack(spacing: Tokens.Spacing.unit * 3) {
                            Text(verbatim: move.notation)
                                .font(.body.monospaced().bold())
                                .frame(minWidth: 36, alignment: .leading)
                            Image(systemName: move.direction.symbol).accessibilityHidden(true)
                            Text(move.sentence)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .navigationTitle(Text(Strings.playerGlossary))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Strings.playerDone) { dismiss() }.accessibilityIdentifier("glossary.done")
                }
            }
        }
    }
}

/// The solution's moves with the current one highlighted (TDD §8).
struct MoveList: View {
    let moves: [String]
    let position: Int
    var select: ((Int) -> Void)?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Tokens.Spacing.unit * 2) {
                    ForEach(Array(moves.enumerated()), id: \.offset) { index, move in
                        Text(move)
                            .font(.body.monospaced())
                            .padding(.horizontal, Tokens.Spacing.unit * 2)
                            .padding(.vertical, Tokens.Spacing.unit)
                            .background(index == position ? Tokens.Colors.accent : Color.clear,
                                        in: RoundedRectangle(cornerRadius: Tokens.Radius.small))
                            .foregroundStyle(index == position ? Tokens.Colors.onAccent :
                                                index < position ? Tokens.Colors.textSecondary : Tokens.Colors.textPrimary)
                            .id(index)
                            .onTapGesture { select?(index) }
                    }
                }
            }
            .onChange(of: position) { _, new in
                withAnimation { proxy.scrollTo(min(new, max(0, moves.count - 1)), anchor: .center) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(moves.joined(separator: " ")))
    }
}

/// The player's cube: 3D with orbit buttons and "Show hidden faces" (S2-01), or the net when
/// 3D is off, unsupported, or fell back because turns were not smooth (TDD §3.3).
struct PlayerCube: View {
    static let key = "player.cube3d"
    static let defaultValue = true

    let facelets: String
    let turn: CubeTurn?
    let arrow: CubeModel.Move?
    let highlighted: Set<Int>
    let progress: LocalizedStringResource
    /// Landscape on a phone: less height for the 3D view and the net.
    var compact = false
    @AppStorage(PlayerCube.key) private var use3D = PlayerCube.defaultValue
    @State private var showHidden = false
    @State private var yawSteps = 0
    @State private var fellBack = false

    var body: some View {
        VStack(spacing: Tokens.Spacing.unit * 2) {
            if use3D && Cube3DView.isSupported {
                Cube3DView(facelets: facelets, turn: turn, arrow: arrow, showHidden: $showHidden, yawSteps: yawSteps) {
                    use3D = false
                    fellBack = true
                }
                .frame(height: compact ? 200 : 260)
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel(Text(Strings.cube3dA11y))
                .accessibilityValue(Text(progress))
                .accessibilityIdentifier("player.cube3d")
                HStack(spacing: Tokens.Spacing.unit * 2) {
                    Button { yawSteps -= 1 } label: {
                        Label { Text(Strings.cube3dLeft) } icon: { Image(systemName: "rotate.left") }
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityIdentifier("cube3d.left")
                    Button { showHidden.toggle() } label: {
                        Text(showHidden ? Strings.cube3dFront : Strings.cube3dHidden).frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("cube3d.hidden")
                    Button { yawSteps += 1 } label: {
                        Label { Text(Strings.cube3dRight) } icon: { Image(systemName: "rotate.right") }
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityIdentifier("cube3d.right")
                }
            } else {
                CubeNetView(facelets: facelets, stickerSize: compact ? 16 : 20, highlighted: highlighted)
                    .accessibilityElement()
                    .accessibilityLabel(Text(Strings.playerTitle))
                    .accessibilityValue(Text(progress))
                    .accessibilityIdentifier("player.net")
                if fellBack {
                    Text(Strings.cube3dFallback)
                        .font(.footnote)
                        .foregroundStyle(Tokens.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("cube3d.fallback")
                }
            }
        }
    }
}

/// Playback speed of the 3D turns, 0.5× to 3× (TDD §3.4): 280 ms for a quarter turn and
/// 400 ms for a half turn at 1×.
enum PlaybackSpeed {
    static let key = "player.speed"
    static let defaultValue = 1.0
    static let options: [Double] = [0.5, 1, 1.5, 2, 3]

    static func duration(of move: CubeModel.Move, speed: Double) -> TimeInterval {
        let base = move.quarterTurns == 2 ? 0.40 : 0.28
        return base / min(3, max(0.5, speed))
    }

    static func label(_ speed: Double) -> LocalizedStringResource {
        Strings.playerSpeedValue(speed.formatted(.number.precision(.fractionLength(0...1))))
    }
}

/// Restarts the autoplay wait whenever playback is switched or a move is committed.
private struct AutoplayStep: Hashable {
    let on: Bool
    let position: Int
}
