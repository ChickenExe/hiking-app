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

/// Centered message for a screen or section with nothing to show yet.
struct EmptyStateView: View {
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
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.mossInk)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color.mossMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}

/// Small line and large title at the top of each tab.
struct ScreenHeader: View {
    let eyebrow: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(eyebrow)
                .font(.subheadline)
                .foregroundStyle(Color.mossMuted)
            Text(title)
                .font(.system(size: 27, weight: .semibold))
                .foregroundStyle(Color.mossInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// White card with a hairline outline.
private struct MossCard: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(.white))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Color.mossHairline, lineWidth: 1))
    }
}

extension View {
    func mossCard(cornerRadius: CGFloat = 20) -> some View {
        modifier(MossCard(cornerRadius: cornerRadius))
    }

    /// Keeps content a comfortable width, centered, on large screens.
    func readableWidth() -> some View {
        frame(maxWidth: 640).frame(maxWidth: .infinity)
    }
}

/// Pill that filters or switches content.
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.mossInk)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(isSelected ? Color.mossLime : .white))
                .overlay(Capsule().stroke(isSelected ? .clear : Color.mossHairline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
