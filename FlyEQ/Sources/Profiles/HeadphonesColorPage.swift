import RaceKit
import SwiftUI

/// Settings › Experimental Settings › "Headphone Color": writes the real colour into a Max V3 TB whose maker stored a wrong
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
                    // Cups, cushions and headband in their own tones, to hold next to the real ones.
                    ModelPicture(model: BudsModel(part: .headphones, color: shown)) { HeadphonesPicture(color: shown) }
                        .frame(height: 160)
                        .accessibilityHidden(true)
                    swatches
                    Text(shown.title)
                        .font(.app(.headline, weight: .demiBold))
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .animation(.smooth, value: shown)
                .liveRow()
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
        ColorPickerBar(selection: Binding(get: { shown }, set: { color in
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
            let problem = await model.writeColor(color)
            withAnimation(.smooth) {
                failure = problem
                written = problem == nil ? color : nil
            }
        }
    }
}

#if os(iOS)
/// The colours in UIKit's own segmented control: from iOS 26 the selection lifts as the system's glass lens when
/// pressed or dragged, with its animation, haptics and accessibility.
private struct ColorPickerBar: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var selection: HeadsetColor

    var body: some View {
        ColorSegments(selection: $selection, scheme: scheme).frame(maxWidth: 320).frame(height: 52)
    }
}

private struct ColorSegments: UIViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    @Binding var selection: HeadsetColor
    let scheme: ColorScheme

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl(items: images)
        context.coordinator.scheme = scheme
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.scheme != scheme {
            context.coordinator.scheme = scheme
            for (i, image) in images.enumerated() { control.setImage(image, forSegmentAt: i) }
        }
        let index = HeadsetColor.usbC.firstIndex(of: selection) ?? UISegmentedControl.noSegment
        if control.selectedSegmentIndex != index { control.selectedSegmentIndex = index }
        control.isEnabled = isEnabled
    }

    /// Takes the size SwiftUI offers; by itself the control insists on its standard height.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 52))
    }

    private var images: [UIImage] {
        HeadsetColor.usbC.map { color in
            let size = CGSize(width: 30, height: 30)
            let image = UIGraphicsImageRenderer(size: size).image { _ in
                let circle = UIBezierPath(ovalIn: CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5))
                UIColor(color.cup).setFill()
                circle.fill()
                (scheme == .dark ? UIColor.white : .black).withAlphaComponent(0.15).setStroke()
                circle.stroke()
            }.withRenderingMode(.alwaysOriginal)
            image.accessibilityLabel = String(localized: color.title)
            return image
        }
    }

    @MainActor final class Coordinator: NSObject {
        var parent: ColorSegments
        var scheme: ColorScheme?
        init(_ parent: ColorSegments) { self.parent = parent }

        @objc func changed(_ control: UISegmentedControl) {
            guard HeadsetColor.usbC.indices.contains(control.selectedSegmentIndex) else { return }
            parent.selection = HeadsetColor.usbC[control.selectedSegmentIndex]
        }
    }
}
#else
/// The colours in a row with a glass bubble over the chosen one: press a colour, or drag the bubble along.
private struct ColorPickerBar: View {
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
                    .fill(color.cup)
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
#endif
