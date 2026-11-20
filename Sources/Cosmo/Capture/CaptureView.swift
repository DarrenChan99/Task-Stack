import SwiftUI

/// Sizes and colours from docs/design/CaptureNudges.html. No ✕, no hotkey hints, no checkmark.
struct CaptureView: View {
    @Bindable var model: CaptureModel
    let onSubmit: () -> Void
    let onUndo: () -> Void
    let onType: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 10) {
            switch model.phase {
            case .listening, .typing: input
            case .saved, .shrinking: saved
            case .chip: chip
            }
            if model.phase == .typing || (model.phase == .listening && !model.text.isEmpty) {
                HStack(spacing: 6) {
                    ForEach(model.tags, id: \.self) { tag in
                        Text(tag).font(Theme.mono(11)).foregroundStyle(Theme.text.opacity(0.75))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                    }
                    Spacer()
                }
                .padding(.leading, 14)
                .frame(width: 300)
            }
            Spacer(minLength: 0)
        }
        .frame(width: CaptureController.size.width, height: CaptureController.size.height)
        .foregroundStyle(Theme.text)
        .animation(.easeInOut(duration: 0.4), value: model.phase)
        .onAppear { focused = true }
        .onChange(of: model.phase) { focused = model.phase == .listening || model.phase == .typing }
    }

    private var input: some View {
        HStack(spacing: 16) {
            if model.phase == .listening {
                Circle().fill(Theme.pink).frame(width: 11, height: 11)
                    .shadow(color: Theme.pink.opacity(0.7), radius: 6)
                    .background(Circle().fill(Theme.pink.opacity(0.2)).frame(width: 19, height: 19))
            }
            ZStack {
                TextField("", text: $model.text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .tint(Theme.pink)
                    .focused($focused)
                    .onSubmit(onSubmit)
                    .onChange(of: model.text) { _, new in
                        if model.phase == .listening && new != model.transcript { onType() }
                    }
                    .opacity(model.phase == .listening && model.text.isEmpty ? 0 : 1)
                if model.phase == .listening && model.text.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(model.levels.indices, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 3).fill(Theme.pink)
                                .frame(width: 6, height: 6 + CGFloat(model.levels[i]) * 14)
                        }
                    }
                    .animation(.easeOut(duration: 0.08), value: model.levels)
                    .allowsHitTesting(false)
                }
            }
        }
        .padding(.horizontal, 22)
        .frame(width: 300, height: 60)
        .background(Theme.pillBG, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(model.phase == .typing ? 0.14 : 0.1)))
        .shadow(color: .black.opacity(0.45), radius: 20, y: 16)
        .contentShape(Capsule())
        .onTapGesture { onType(); focused = true }
    }

    private var saved: some View {
        let shrunk = model.phase == .shrinking
        let p = model.saved
        let tag = p.flatMap { $0.tags(now: .now).dropFirst().first }
        return HStack(spacing: 10) {
            (Text(p?.title ?? "").bold() + Text(!shrunk && tag != nil ? " · \(tag!)" : ""))
                .font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Undo", action: onUndo).buttonStyle(CosmoButtonStyle(height: shrunk ? 30 : 32, fontSize: 12, radius: 16))
        }
        .padding(.leading, shrunk ? 18 : 20).padding(.trailing, 8)
        .frame(width: shrunk ? 200 : 300, height: shrunk ? 44 : 48)
        .background(Theme.pillBG.opacity(shrunk ? 0.85 : 1), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.green.opacity(shrunk ? 0.45 : 1), lineWidth: shrunk ? 1 : 1.5))
        .shadow(color: Theme.green.opacity(shrunk ? 0 : 0.45), radius: 9)
        .shadow(color: .black.opacity(0.45), radius: 20, y: 16)
        .opacity(shrunk ? 0.85 : 1)
    }

    private var chip: some View {
        Button(action: onUndo) {
            HStack(spacing: 6) {
                Text("Undo")
                Text("⌘Z").font(Theme.mono(10, .semibold)).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.14)))
            }
        }
        .buttonStyle(CosmoButtonStyle(height: 30, fontSize: 12, radius: 15))
        .opacity(0.6)
    }
}
