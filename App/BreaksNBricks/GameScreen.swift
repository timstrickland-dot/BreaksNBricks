import BrickCore
import SpriteKit
import StageFiles
import SwiftUI

/// The gameplay screen, top to bottom as in the UI doc (5.4): the header
/// sign, then the station wall (with the tile band at its top, directly under
/// the header) running down to the board, and the controls.
///
/// The board's shape is fixed, so tall phones have height to spare. The board
/// sits centered between the header and the controls, with the station wall
/// above and below it (anchoring it at the bottom read as a board
/// pushed down the screen). The playing area keeps its own subtle edge, so the
/// wall around it doesn't look like part of the board.
struct GameScreen: View {
    @State private var model: GameModel
    @State private var scene: BoardScene
    let next: StageFileContents?
    var onNext: ((StageFileContents) -> Void)?
    var onExit: (() -> Void)?

    init(stage: StageFileContents, next: StageFileContents? = nil, onNext: ((StageFileContents) -> Void)? = nil,
         onExit: (() -> Void)? = nil) {
        let model = GameModel(stage: stage)
        _model = State(initialValue: model)
        _scene = State(initialValue: BoardScene(model: model))
        self.next = next
        self.onNext = onNext
        self.onExit = onExit
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(Color(Palette.line(model.subwayLine)))
                .frame(height: 8)
                .accessibilityHidden(true)
            board
                .frame(maxHeight: .infinity, alignment: .center)
                .background(StationWall(tileSize: tileSize, tile: Palette.wallTile, wall: Palette.wall))
            ControlBar(model: model)
        }
        .background(Color(Palette.wall))
        .background(Palette.signBlack.ignoresSafeArea(edges: .top))
        .overlay {
            if model.play.phase == .won || model.play.phase == .lost {
                ResultPanel(model: model, next: next, onNext: onNext, onExit: onExit)
            }
        }
        .preferredColorScheme(.dark)
    }

    #if DEBUG
    @State private var showingSpeed = false
    #endif

    @ViewBuilder private var header: some View {
        let sign = HeaderSign(stopName: StopName.of(model.stageName), linesToGo: model.play.lineCounter,
                              lineColor: Palette.line(model.subwayLine), onExit: onExit)
        #if DEBUG
        // Debug only: long-press the sign to tune playback speed.
        sign
            .onLongPressGesture { showingSpeed = true }
            .sheet(isPresented: $showingSpeed) { DebugSpeedPanel(model: model) }
        #else
        sign
        #endif
    }

    /// The board's wall tiles are half a cell; the wall above uses the same size.
    @State private var tileSize: CGFloat = 21

    private var board: some View {
        GeometryReader { geometry in
            SpriteView(scene: scene, preferredFramesPerSecond: 120)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { model.dragMoved(to: $0.location, in: geometry.size) }
                        .onEnded { _ in model.dragEnded() }
                )
                .overlay(Rectangle().stroke(Color.white.opacity(0.18), lineWidth: 1)) // the playing area's own edge
                .accessibilityIdentifier("board")
                .onAppear { tileSize = geometry.size.width / CGFloat(model.play.board.columns) / 2 }
        }
        .aspectRatio(CGFloat(model.play.board.columns) / CGFloat(model.play.board.rows), contentMode: .fit)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

/// The dark tiled station wall around and above the board.
struct StationWall: View {
    let tileSize: CGFloat
    let tile: UIColor
    let wall: UIColor

    var body: some View {
        Canvas { context, size in
            let grout: CGFloat = 1
            var y: CGFloat = 0
            while y < size.height {
                var x: CGFloat = 12 // line the tiles up with the board's left edge
                    .truncatingRemainder(dividingBy: tileSize) - tileSize
                while x < size.width {
                    context.fill(Path(CGRect(x: x + grout / 2, y: y + grout / 2, width: tileSize - grout, height: tileSize - grout)),
                                 with: .color(Color(tile)))
                    x += tileSize
                }
                y += tileSize
            }
        }
        .background(Color(wall))
        .accessibilityHidden(true)
    }
}

/// The black station sign: the line's color circle, the stop's name ("10th St"),
/// and the lines still to come.
struct HeaderSign: View {
    let stopName: String
    let linesToGo: Int
    var lineColor = Palette.line(1)
    var onExit: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(.white).frame(height: 1.5) // the thin white line along the top of a sign
            HStack(spacing: 10) {
                if let onExit {
                    Button(action: onExit) { Image(systemName: "chevron.left") }
                        .accessibilityIdentifier("exit")
                        .foregroundStyle(.white)
                }
                Circle().fill(Color(lineColor)).frame(width: 22, height: 22)
                Text(stopName) // the stop's name alone, "10th St"
                    .font(.custom("HelveticaNeue-Bold", size: 20))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer()
                Text(linesToGo == 1 ? "1 line to go" : "\(linesToGo) lines to go")
                    .font(.custom("HelveticaNeue-Medium", size: 15))
                    .accessibilityIdentifier("linesToGo")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(Palette.signBlack)
    }
}

/// The bottom bar: the aim slider, then the ball count sign and
/// fast-forward. A future setting, "Slider on the right," mirrors the bar
/// (UI doc 5.9); until the settings screen exists, `sliderOnRight` is the
/// single switch for it.
struct ControlBar: View {
    @Bindable var model: GameModel
    var sliderOnRight = false

    var body: some View {
        HStack(spacing: 12) {
            if sliderOnRight {
                countAndFastForward
                AimSlider(model: model)
            } else {
                AimSlider(model: model)
                countAndFastForward
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 18)
    }

    private var countAndFastForward: some View {
        HStack(spacing: 10) {
            Text(model.ballCountText)
                .font(.custom("HelveticaNeue-Bold", size: 15))
                .foregroundStyle(.white)
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Palette.signBlack, in: .rect(cornerRadius: 4))
                .overlay(alignment: .top) { Rectangle().fill(.white).frame(height: 1).padding(.horizontal, 4) } // a sign's top line
                .accessibilityIdentifier("ballCount")
            if model.fastForwardMode == .endTurn {
                // A plain "end turn" button, lit only while a volley can be ended.
                let canEnd = model.play.phase == .volley
                Button { model.endTurn() } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 44, height: 34)
                        .background(Color.white.opacity(canEnd ? 0.22 : 0.08), in: .rect(cornerRadius: 8))
                        .foregroundStyle(Color.white.opacity(canEnd ? 1 : 0.4))
                }
                .accessibilityIdentifier("fastForward")
                .accessibilityLabel("End turn")
            } else {
                Button { model.toggleFastForward() } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 44, height: 34)
                        .background(model.session.fastForward ? Color.white : Color.white.opacity(0.12), in: .rect(cornerRadius: 8))
                        .foregroundStyle(model.session.fastForward ? Color.black : Color.white)
                }
                .accessibilityIdentifier("fastForward")
                .accessibilityLabel("Fast-forward")
                .accessibilityValue(model.session.fastForward ? "on" : "off")
            }
        }
    }
}

/// The aim slider. Slide to aim, lift to launch; sliding the finger off the
/// slider while still touching the screen cancels (UI doc, Oct 22). SwiftUI's
/// own Slider can't tell when a finger leaves it, so this is drawn here.
struct AimSlider: View {
    let model: GameModel
    /// How far above or below the track the finger can stray before it counts
    /// as off the slider.
    private let reach: CGFloat = 36

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let thumb: CGFloat = 28
            let x = thumb / 2 + CGFloat(model.sliderPosition) * (width - thumb)
            let aiming = model.session.canAim
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18)).frame(height: 4)
                Capsule().fill(Color.white.opacity(aiming ? 0.9 : 0.35)).frame(width: x, height: 4)
                Circle()
                    .fill(model.session.drag == .cancelled ? Color.white.opacity(0.4) : Color.white)
                    .frame(width: thumb, height: thumb)
                    .shadow(radius: 2)
                    .offset(x: x - thumb / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let p = value.location
                        if p.x < -reach || p.x > width + reach || p.y < -reach || p.y > geometry.size.height + reach {
                            model.slideLeftTheSlider()
                        } else {
                            model.slide(to: Double((p.x - thumb / 2) / (width - thumb)))
                        }
                    }
                    .onEnded { _ in model.slideEnded() }
            )
            .opacity(aiming ? 1 : 0.5)
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityIdentifier("aim")
        .accessibilityLabel("Aim")
        .accessibilityValue("\(Int(model.sliderPosition * 100)) percent")
        .accessibilityAdjustableAction { direction in
            model.nudgeAim(by: direction == .increment ? -4 : 4)
        }
        .accessibilityAction(named: "Launch") { model.launch() }
    }
}

/// Placeholder win and loss panels; the real designs are still open in the
/// UI doc (5.5 and 5.7). Calm, with a quick way on, and only street and stop
/// names on screen, never "stage" (UI doc, Oct 23).
struct ResultPanel: View {
    let model: GameModel
    let next: StageFileContents?
    var onNext: ((StageFileContents) -> Void)?
    var onExit: (() -> Void)?

    var body: some View {
        let won = model.play.phase == .won
        VStack(spacing: 16) {
            Text(won ? "\(StopName.of(model.stageName)) cleared" : "End of the line")
                .font(.custom("HelveticaNeue-Bold", size: 28))
                .accessibilityIdentifier("result")
            if !won {
                Text("Bricks reached the platform edge")
                    .font(.custom("HelveticaNeue", size: 16))
                    .foregroundStyle(.white.opacity(0.75))
            }
            HStack(spacing: 12) {
                if won, let next, let onNext {
                    Button("Next stop: \(StopName.of(next.name))") { onNext(next) }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(Palette.line(model.subwayLine)))
                        .accessibilityIdentifier("nextStop")
                } else if !won {
                    Button("Try again") { model.retry() }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(Palette.line(model.subwayLine)))
                        .accessibilityIdentifier("retry")
                }
                if let onExit {
                    Button("Stops", action: onExit)
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .accessibilityIdentifier("stops")
                }
            }
            .font(.custom("HelveticaNeue-Bold", size: 16))
        }
        .foregroundStyle(.white)
        .padding(28)
        .background(Palette.signBlack, in: .rect(cornerRadius: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.55))
    }
}
