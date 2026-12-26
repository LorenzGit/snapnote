import SwiftUI

struct TextPanel: View {
    let title: String
    @State var value: String
    let placeholder: String
    var allowsEmpty = false
    let apply: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack {
                TextField(placeholder, text: $value, axis: .vertical)
                    .font(.body).lineLimit(3...8).focused($focused)
                    .padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel(title).accessibilityIdentifier("annotationField")
                Spacer()
            }
            .padding()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { apply(value.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                        .disabled(!allowsEmpty && value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large]).onAppear { focused = true }
    }
}

struct StylePanel: View {
    @ObservedObject var doc: Document
    @Binding var constrain: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var editingLabel = false
    var active: Tool { doc.selectedMark?.tool ?? doc.tool }
    let palette: [(String, UIColor)] = [("Red",.systemRed),("Orange",.systemOrange),("Green",.systemGreen),
        ("Blue",.systemBlue),("Purple",.systemPurple),("Black",.black),("White",.white)]

    private var detents: Set<PresentationDetent> {
        switch active {
        case .loupe: return [.large]
        case .arrow: return [.height(540), .large]
        default: return [.medium, .large]
        }
    }

    var ink: UIColor { doc.selectedMark?.color ?? doc.color }
    func setInk(_ color: UIColor) {
        doc.color = color
        if var mark = doc.selectedMark {
            mark.color = color
            doc.commit(doc.marks.map { $0.id == mark.id ? mark : $0 })
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if active == .loupe {
                    Section {
                        LoupeSettings(document: doc)
                    } header: { Text("Loupe") } footer: {
                        Text("Drag the lens to move it or the round handle to resize it. Drag the arrow tip or dashed area to magnify a different detail.")
                    }
                }
                Section("Ink") {
                    HStack(spacing: 2) {
                        ForEach(palette, id: \.0) { name, color in
                            Button { setInk(color) } label: {
                                Circle().fill(Color(uiColor: color)).frame(width: 25, height: 25)
                                    .overlay(Circle().stroke(.gray.opacity(0.45), lineWidth: 1))
                                    .overlay {
                                        if ink.isEqual(color) {
                                            Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(name == "White" ? .black : .white)
                                        }
                                    }.frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(.plain).accessibilityLabel("\(name) ink")
                        }
                        ColorPicker("Custom ink", selection: Binding(get: { Color(uiColor: ink) }, set: { setInk(UIColor($0)) }), supportsOpacity: false)
                            .labelsHidden()
                    }
                }
                Section(active == .text ? "Text size" : "Stroke width") {
                    Picker(active == .text ? "Text size" : "Stroke width", selection: Binding(get: { doc.activeSize }, set: doc.setSize)) {
                        ForEach(doc.sizeChoices, id: \.self) { Text("\(Int($0))").tag($0) }
                    }.pickerStyle(.segmented)
                }
                if active == .arrow || active == .loupe {
                    Section(active == .loupe ? "Loupe label" : "Arrow label") {
                        let label = doc.activeLabel
                        Button { editingLabel = true } label: {
                            HStack {
                                Text(label.isEmpty ? "Add label" : "Edit label").layoutPriority(1)
                                Spacer()
                                Text(label).foregroundStyle(.secondary).lineLimit(1)
                                Image(systemName: "pencil")
                            }
                        }
                        .accessibilityLabel(label.isEmpty ? "Add label" : "Edit label")
                        .accessibilityValue(label)
                        Picker("Label size", selection: Binding(get: { doc.activeLabelSize }, set: doc.setLabelSize)) {
                            ForEach([12,16,20,24,32], id: \.self) { Text("\($0) pt").tag(CGFloat($0)) }
                        }
                        Toggle("Black background", isOn: Binding(get: { doc.activeLabelBackground }, set: doc.setLabelBackground))
                    }
                }
                if active == .guide {
                    Section("Guide") {
                        Picker("Direction", selection: Binding(get: { doc.selectedGuide?.guideAxis ?? doc.guideAxis }, set: doc.setGuideAxis)) {
                            ForEach(GuideAxis.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        Toggle("Show percentage", isOn: Binding(get: { doc.selectedGuide?.showsPercentage ?? doc.guidePercentage }, set: doc.setGuidePercentage))
                    }
                }
                if active == .text {
                    Toggle("Black background", isOn: Binding(get: { doc.activeTextBackground }, set: doc.setTextBackground))
                }
                if doc.tool == .rectangle || doc.tool == .ellipse {
                    Toggle(doc.tool == .rectangle ? "Draw squares" : "Draw circles", isOn: $constrain)
                }
            }
            .navigationTitle("\(active == .select ? "Ink" : active.rawValue) style").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $editingLabel) {
                TextPanel(title: active == .loupe ? "Loupe label" : "Arrow label", value: doc.activeLabel,
                          placeholder: "Add a label", allowsEmpty: true, apply: doc.setLabel)
            }
        }.presentationDetents(detents).presentationDragIndicator(.visible)
    }
}
