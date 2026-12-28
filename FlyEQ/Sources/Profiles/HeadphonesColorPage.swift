import RaceKit
import SwiftUI

/// Settings › Advanced Settings › "Headphone Color": writes the real colour into a Max V3 TB whose maker stored a wrong
/// one, so that iPhone and Mac show the right picture too. Only the USB-C colours (`HeadsetColor.canChange`).
struct HeadphonesColorEntry: View {
    @Environment(AppModel.self) private var model
    @State private var opens = false

    static func isShown(_ model: AppModel) -> Bool { model.hasBassLimiter }

    var body: some View {
        #if os(iOS)
        NavigationLink { HeadphonesColorPage().auraPage() } label: {
            SettingsIconLabel(title: "Headphone Color", symbol: "paintpalette.fill")
        }
        #else
        Button("Headphone Color …") { opens = true }
            .sheet(isPresented: $opens) { MacSheet(height: 660, blocked: model.isWritingColor) { HeadphonesColorPage() } }
        #endif
    }
}

struct HeadphonesColorPage: View {
    @Environment(AppModel.self) private var model
    @State private var choice: HeadsetColor?
    @State private var asks = false
    @State private var written: HeadsetColor?
    @State private var failure: String?

    private var stored: HeadsetColor? { model.reportedColor }
    private var shown: HeadsetColor { choice ?? stored ?? .starlight }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 18) {
                    HeadphonesPicture(color: shown)
                        .frame(height: 150)
                    swatches
                    Text(shown.title)
                        .font(.app(.headline, weight: .demiBold))
                        .contentTransition(.opacity)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .animation(.smooth, value: shown)
            } footer: {
                Text("Some headphones were given the wrong color by their maker, so iPhone and Mac show the wrong picture. Pick the color yours really have.")
            }
            .auraRows()
            Section {
                if let stored {
                    LabeledContent("Stored in the Headphones") { Text(stored.title) }
                }
                if let before = model.colorBeforeChange, before != stored {
                    LabeledContent("Before Your First Change") { Text(before.title) }
                }
                Button { asks = true } label: {
                    HStack {
                        Text("Write to Headphones")
                        Spacer()
                        if model.isWritingColor { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(!canWrite)
            } footer: {
                footer.fixedSize(horizontal: false, vertical: true)
            }
            .auraRows()
        }
        .formStyle(.grouped)
        .navigationTitle("Headphone Color")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.isWritingColor)
        #endif
        .sensoryFeedback(.selection, trigger: choice)
        .sensoryFeedback(.success, trigger: written) { $1 != nil }
        .onAppear { if choice == nil, let picked = model.pickedColor, picked.isUSBC { choice = picked } }
        .confirmationDialog("Write this color to the headphones?", isPresented: $asks, titleVisibility: .visible) {
            Button("Write to Headphones") { write() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only the stored color changes, not the sound. You can change it again here at any time.")
        }
    }

    private var swatches: some View {
        ColorBubblePicker(selection: Binding(get: { shown }, set: { color in
            choice = color
            written = nil
            failure = nil
        }))
        .disabled(model.isWritingColor)
    }

    private var canWrite: Bool {
        model.canWriteColor && !model.isWritingColor && choice != nil && choice != stored
    }

    @ViewBuilder private var footer: some View {
        if let failure {
            Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(AppColor.warn)
        } else if written != nil {
            Label("Done, the headphones confirmed the new color. iPhone and Mac may show the old picture until the next connection.",
                  systemImage: "checkmark.circle").foregroundStyle(AppColor.good)
        } else if !model.isReady {
            Text("Connect your headphones to change their color.")
        } else if !model.canWriteColor {
            Text("The color of these headphones can’t be changed yet. You can still pick the one FlyEQ shows: tap the name of your headphones at the top, then “Color”.")
        } else {
            Text("FlyEQ reads the color back after writing it.")
        }
    }

    private func write() {
        guard let color = choice else { return }
        Task {
            failure = await model.writeColor(color)
            written = failure == nil ? color : nil
        }
    }
}

/// The colours in a row with a glass bubble over the chosen one: press a colour, or drag the bubble along.
private struct ColorBubblePicker: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var selection: HeadsetColor
    /// While dragging: where the bubble started and how far the finger went. Resets by itself, also when cancelled.
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.35, dampingFraction: 0.8)))
    private var drag: Drag?

    private struct Drag: Equatable {
        var start: Int
        var x: CGFloat
    }

    private let colors = HeadsetColor.usbC
    private let cell: CGFloat = 54

    /// Middle of the bubble in cells; past the ends it follows the finger less and less.
    private var position: CGFloat? {
        guard let drag else { return colors.firstIndex(of: selection).map(CGFloat.init) }
        let last = CGFloat(colors.count - 1), at = CGFloat(drag.start) + drag.x / cell
        let over = at < 0 ? at : max(0, at - last)
        return min(max(at, 0), last) + over / (1 + abs(over) * 2.5)
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(colors) { color in
                Circle()
                    .fill(color.color(in: scheme))
                    .overlay { Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 1) }
                    .frame(width: 32, height: 32)
                    .scaleEffect(color == selection ? 1.12 : 1)
                    .frame(width: cell, height: cell)
                    .accessibilityElement()
                    .accessibilityLabel(Text(color.title))
                    .accessibilityAddTraits(color == selection ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { selection = color }
            }
        }
        .overlay(alignment: .leading) {
            if let position {
                Color.clear
                    .frame(width: 50, height: 50)
                    .appGlass(.clear, in: .circle)
                    .scaleEffect(drag == nil ? 1 : 1.16)
                    .offset(x: position * cell + (cell - 50) / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
        // One gesture for both: pressing brings the bubble to the finger, moving takes it along.
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($drag) { value, state, transaction in
                    if state == nil { transaction.animation = .spring(response: 0.3, dampingFraction: 0.85) }
                    state = Drag(start: start(value), x: value.translation.width)
                }
                .onChanged(choose)
                .onEnded(choose)
        )
        .padding(4)
        .background(.primary.opacity(0.05), in: .capsule)
    }

    /// The colour under the finger as the gesture began.
    private func start(_ value: DragGesture.Value) -> Int {
        min(max(Int(value.startLocation.x / cell), 0), colors.count - 1)
    }

    private func choose(_ value: DragGesture.Value) {
        let at = Int((CGFloat(start(value)) + value.translation.width / cell).rounded())
        let color = colors[min(max(at, 0), colors.count - 1)]
        if color != selection { selection = color }
    }
}
