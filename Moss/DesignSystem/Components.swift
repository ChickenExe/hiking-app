import SwiftUI

/// Round translucent icon used over maps and photos (close, more, share).
struct CircleIcon: View {
    let systemName: String
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(.black.opacity(0.28)))
            .background(Circle().fill(.ultraThinMaterial))
            .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
            .contentShape(Circle())
    }
}

struct CircleIconButton: View {
    let systemName: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { CircleIcon(systemName: systemName) }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel)
    }
}

/// "3 of 5 discoveries" bar: one segment per discovery.
struct SegmentedProgressBar: View {
    let total: Int
    let filled: Int
    var filledColor: Color = .mossLime
    var emptyColor: Color = .white.opacity(0.18)

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<max(total, 1), id: \.self) { index in
                Capsule()
                    .fill(index < filled ? filledColor : emptyColor)
                    .frame(height: 6)
            }
        }
        .animation(.spring(duration: 0.4), value: filled)
        .accessibilityElement()
        .accessibilityLabel("\(filled) of \(total)")
    }
}

/// Small pill label, e.g. "Added to journal".
struct TagPill: View {
    let text: String
    var foreground: Color = .mossLime
    var background: Color = .mossLime.opacity(0.14)

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(background))
            .overlay(Capsule().stroke(foreground.opacity(0.25), lineWidth: 1))
    }
}

/// Placeholder body for tabs that are not designed yet.
struct ComingSoonView: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(Color.mossInk)
                .frame(width: 76, height: 76)
                .background(Circle().fill(Color.mossLime.opacity(0.45)))
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color.mossMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.mossPaper)
    }
}
