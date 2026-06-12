//
//  DesignSystem.swift
//  PantryPal · DesignSystem
//
//  Visual language derived from the v2.2 web design, elevated for native:
//    · Charcoal editorial base + brushed-gold accent, serif/sans pairing
//    · A disciplined 4-pt spacing scale and 3-tier elevation system
//      (the web version used flat 1px borders everywhere; we add depth)
//    · System serif (New York) for display type so we ship zero font
//      assets; swap in Playfair Display via Info.plist if brand requires.
//
//  Windows port: these tokens transpose to a WinUI 3 ResourceDictionary
//  (Color/Thickness/FontFamily resources) one-for-one.
//

import SwiftUI

// MARK: - Tokens

enum PPTheme {

    // Palette (hex values lifted from the design file's PP constant)
    enum Palette {
        static let charcoal   = Color(hex: 0x141312)   // app background (slightly deepened from #161616)
        static let surface    = Color(hex: 0x1F1E1D)   // card tier 1
        static let surface2   = Color(hex: 0x282623)   // card tier 2 / pressed
        static let gold       = Color(hex: 0xC9A96E)   // primary accent
        static let goldLight  = Color(hex: 0xE8D5A8)   // gradient partner / highlights
        static let goldDeep   = Color(hex: 0xA8854B)   // pressed / borders on gold
        static let offWhite   = Color(hex: 0xFAF8F5)   // primary text
        static let warmGray   = Color(hex: 0x8A8275)   // secondary text
        static let hairline   = Color.white.opacity(0.07)
        static let danger     = Color(hex: 0xD06A5C)
        static let success    = Color(hex: 0x8FB98B)

        static let goldGradient = LinearGradient(
            colors: [gold, goldLight],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        static let heroScrim = LinearGradient(
            stops: [
                .init(color: .black.opacity(0.85), location: 0),
                .init(color: .black.opacity(0.15), location: 0.55),
                .init(color: .clear, location: 1)
            ],
            startPoint: .bottom, endPoint: .top
        )
    }

    // 4-pt spacing scale
    enum Space {
        static let xs: CGFloat = 4
        static let s:  CGFloat = 8
        static let m:  CGFloat = 12
        static let l:  CGFloat = 16
        static let xl: CGFloat = 22   // page gutter (matches web's 22px)
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let chip: CGFloat = 100
        static let control: CGFloat = 12
        static let card: CGFloat = 16
        static let hero: CGFloat = 22
    }

    // Type ramp — Dynamic-Type friendly (relative styles, not fixed sizes)
    enum Typo {
        static func display(_ size: CGFloat = 30) -> Font { .system(size: size, weight: .bold, design: .serif) }
        static func title(_ size: CGFloat = 21)   -> Font { .system(size: size, weight: .semibold, design: .serif) }
        static func statNumeral(_ size: CGFloat = 24) -> Font { .system(size: size, weight: .bold, design: .serif) }
        static let body      = Font.system(.body, design: .default)
        static let secondary = Font.system(.subheadline, design: .default)
        static let eyebrow   = Font.system(size: 11, weight: .semibold).width(.expanded)
        static let buttonLabel = Font.system(size: 13, weight: .bold)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red:   Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue:  Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - Components

/// The signature uppercase gold eyebrow label from the web design.
struct EyebrowLabel: View {
    let text: String
    var color: Color = PPTheme.Palette.gold

    var body: some View {
        Text(text.uppercased())
            .font(PPTheme.Typo.eyebrow)
            .kerning(2.6)
            .foregroundStyle(color)
    }
}

/// Primary CTA — gold gradient, charcoal label (mirrors web GoldButton).
struct GoldButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PPTheme.Typo.buttonLabel)
            .kerning(1.4)
            .textCase(.uppercase)
            .foregroundStyle(PPTheme.Palette.charcoal)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(PPTheme.Palette.goldGradient, in: .rect(cornerRadius: PPTheme.Radius.control))
            .overlay(
                RoundedRectangle(cornerRadius: PPTheme.Radius.control)
                    .strokeBorder(PPTheme.Palette.goldDeep.opacity(0.45), lineWidth: 0.5)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.18), value: configuration.isPressed)
    }
}

/// Quiet secondary action — hairline outline.
struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PPTheme.Typo.buttonLabel)
            .kerning(1.2)
            .textCase(.uppercase)
            .foregroundStyle(PPTheme.Palette.warmGray)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: PPTheme.Radius.control)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
            .contentShape(.rect(cornerRadius: PPTheme.Radius.control))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.18), value: configuration.isPressed)
    }
}

/// Elevated card container — tier-1 surface with soft shadow (new vs. web).
struct PPCard<Content: View>: View {
    var padding: CGFloat = PPTheme.Space.l
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PPTheme.Palette.surface, in: .rect(cornerRadius: PPTheme.Radius.card))
            .overlay(
                RoundedRectangle(cornerRadius: PPTheme.Radius.card)
                    .strokeBorder(PPTheme.Palette.hairline, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
}

/// Ingredient chip — the core of the "smart visual chip system".
/// Long-press toggles the gold "expiring soon" priority ring.
struct IngredientChip: View {
    let title: String
    var isExpiring: Bool = false
    var onDelete: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            if isExpiring {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PPTheme.Palette.gold)
            }
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(PPTheme.Palette.offWhite)
                .lineLimit(1)
            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(PPTheme.Palette.warmGray)
                        .frame(width: 18, height: 18)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(title)")
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(
            Capsule().fill(isExpiring ? PPTheme.Palette.gold.opacity(0.16) : Color.white.opacity(0.05))
        )
        .overlay(
            Capsule().strokeBorder(
                isExpiring ? PPTheme.Palette.gold.opacity(0.55) : PPTheme.Palette.hairline,
                lineWidth: 1
            )
        )
    }
}

/// Wrapping chip layout (iOS 16+ Layout protocol) — replaces flex-wrap.
struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                proposal: .unspecified
            )
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }
        return (CGSize(width: min(usedWidth, maxWidth), height: y + rowHeight), positions)
    }
}

/// Recipe stat (time · cal · protein · difficulty) strip.
struct RecipeStatStrip: View {
    let recipe: Recipe

    var body: some View {
        HStack(spacing: PPTheme.Space.l) {
            stat("clock", "\(recipe.minutes) min")
            stat("flame", "\(recipe.calories) cal")
            stat("bolt", "\(recipe.proteinGrams)g protein")
            stat("chart.bar", recipe.difficulty.displayName)
        }
        .font(.system(size: 12.5))
        .foregroundStyle(PPTheme.Palette.warmGray)
    }

    private func stat(_ icon: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11))
            Text(label)
        }
    }
}

/// Gold premium lock badge.
struct PremiumBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "crown.fill").font(.system(size: 9, weight: .bold))
            Text("PREMIUM").font(.system(size: 9, weight: .bold)).kerning(1.4)
        }
        .foregroundStyle(PPTheme.Palette.charcoal)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(PPTheme.Palette.goldGradient, in: .capsule)
    }
}

/// Full-screen gold-spinner overlay used during AI calls.
struct GeneratingOverlay: View {
    let message: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            VStack(spacing: PPTheme.Space.l) {
                ProgressView()
                    .controlSize(.large)
                    .tint(PPTheme.Palette.gold)
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(PPTheme.Palette.goldLight)
                    Text(message).font(PPTheme.Typo.secondary).foregroundStyle(.white)
                }
            }
        }
        .transition(.opacity)
    }
}

/// Inline error banner.
struct ErrorBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PPTheme.Palette.danger)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(PPTheme.Palette.offWhite)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(PPTheme.Space.m)
        .background(PPTheme.Palette.danger.opacity(0.12), in: .rect(cornerRadius: PPTheme.Radius.control))
        .overlay(
            RoundedRectangle(cornerRadius: PPTheme.Radius.control)
                .strokeBorder(PPTheme.Palette.danger.opacity(0.35), lineWidth: 1)
        )
    }
}
