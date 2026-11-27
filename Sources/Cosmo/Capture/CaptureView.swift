import SwiftUI

/// Sizes and colours from docs/design/CaptureNudges.html. No ✕, no hotkey hints, no checkmark.
struct CaptureView: View {
    @Bindable var model: CaptureModel
    let onSubmit: () -> Void
    let onUndo: () -> Void
    let onType: () -> Void
    @FocusState private var focused: Bool
    @AppStorage("accent") private var accent = "crimson"   // re-render when the theme changes

    var body: some View {
        // Bottom-aligned: the pill stays put above the Dock and one tag row per parsed item stacks above it.
        VStack(spacing: 4) {
            Spacer(minLength: 0)
            if model.phase == .typing || (model.phase == .listening && !model.text.isEmpty) {
                ForEach(Array(model.tagRows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 5) {
                        if let title = row.title {
                            Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.tail)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Theme.pillBG, in: RoundedRectangle(cornerRadius: 6))
                        }
                        ForEach(row.tags, id: \.self) { tag in
                            Text(tag).font(Theme.mono(11)).foregroundStyle(Theme.text.opacity(0.75)).fixedSize()
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.pillBG, in: RoundedRectangle(cornerRadius: 6))
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: CaptureController.size.width - 12)
                }
            }
            switch model.phase {
            case .listening, .typing: input
            case .saved, .shrinking: saved
            case .chip: chip
            }
        }
        .frame(width: CaptureController.size.width, height: CaptureController.size.height)
        .foregroundStyle(Theme.text)
        .animation(.easeInOut(duration: 0.4), value: model.phase)
        .onAppear { focused = true }
        .onChange(of: model.phase) { focused = model.phase == .listening || model.phase == .typing }
    }

    private var input: some View {
        HStack(spacing: 10) {
            if model.phase == .listening {
                // Star, not a dot, so it doesn't look like the system/other dictation indicator.
                Image(systemName: "star.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.accent)
                    .shadow(color: Theme.accent.opacity(0.7), radius: 4)
                    .background(Circle().fill(Theme.accent.opacity(0.2)).frame(width: 16, height: 16))
            }
            ZStack {
                TextField("", text: $model.text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .tint(Theme.accent)
                    .focused($focused)
                    .onSubmit(onSubmit)
                    .onChange(of: model.text) { _, new in
                        if model.phase == .listening && new != model.transcript { onType() }
                    }
                    .opacity(model.phase == .listening && model.text.isEmpty ? 0 : 1)
                if model.phase == .listening && model.text.isEmpty {
                    HStack(spacing: 3.5) {
                        ForEach(model.levels.indices, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 2).fill(Theme.accent)
                                .frame(width: 4, height: 4 + CGFloat(model.levels[i]) * 10)
                        }
                    }
                    .animation(.easeOut(duration: 0.08), value: model.levels)
                    .allowsHitTesting(false)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(width: 220, height: 40)
        .background(Theme.pillBG, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(model.phase == .typing ? 0.14 : 0.1)))
        .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
        .contentShape(Capsule())
        .onTapGesture { onType(); focused = true }
    }

    private var saved: some View {
        let shrunk = model.phase == .shrinking
        let p = model.saved.count == 1 ? model.saved.first : nil
        let tag = p.flatMap { $0.tags(now: .now).dropFirst().first }
        return HStack(spacing: 10) {
            (Text(p?.title ?? "\(model.saved.count) saved").bold() + Text(!shrunk && tag != nil ? " · \(tag!)" : ""))
                .font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Undo", action: onUndo).buttonStyle(CosmoButtonStyle(height: shrunk ? 24 : 26, fontSize: 11, radius: 13))
        }
        .padding(.leading, shrunk ? 14 : 16).padding(.trailing, 6)
        .frame(width: shrunk ? 160 : 220, height: shrunk ? 34 : 40)
        .background(Theme.pillBG.opacity(shrunk ? 0.85 : 1), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.green.opacity(shrunk ? 0.45 : 1), lineWidth: shrunk ? 1 : 1.5))
        .shadow(color: Theme.green.opacity(shrunk ? 0 : 0.45), radius: 9)
        .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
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
        .buttonStyle(CosmoButtonStyle(height: 26, fontSize: 11, radius: 13))
        .opacity(0.6)
    }
}
