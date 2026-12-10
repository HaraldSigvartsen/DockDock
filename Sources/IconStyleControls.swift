import SwiftUI

/// Reads and writes one item's colour adjustments in its `config` ("saturation", "brightness"). The neutral value
/// removes the key, so untouched items keep a clean config.
func itemColorBinding(_ id: UUID, _ key: String, neutral: Double, range: ClosedRange<Double>) -> Binding<Double> {
    Binding(
        get: {
            let item = Store.shared.config.profiles.lazy.flatMap(\.items).first { $0.id == id }
            return item?.config?[key].flatMap(Double.init).map { min(range.upperBound, max(range.lowerBound, $0)) } ?? neutral
        },
        set: { v in
            let clamped = min(range.upperBound, max(range.lowerBound, v))
            deSetConfig(id, key, abs(clamped - neutral) < 0.005 ? nil : String(format: "%.2f", clamped))
        })
}

func saturationText(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
func brightnessText(_ v: Double) -> String { let p = Int((v * 100).rounded()); return p > 0 ? "+\(p) %" : "\(p) %" }

/// Saturation and brightness sliders for one icon, with a reset, for small editors (the jiggle-mode popover).
struct ItemColorSliders: View {
    let itemID: UUID
    @ObservedObject var store = Store.shared

    var body: some View {
        let sat = itemColorBinding(itemID, "saturation", neutral: 1, range: 0...2)
        let bri = itemColorBinding(itemID, "brightness", neutral: 0, range: -0.5...0.5)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Saturation").font(.caption).foregroundStyle(.secondary).frame(width: 70, alignment: .leading)
                Slider(value: sat, in: 0...2, step: 0.05)
                Text(saturationText(sat.wrappedValue)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
            }
            HStack {
                Text("Brightness").font(.caption).foregroundStyle(.secondary).frame(width: 70, alignment: .leading)
                Slider(value: bri, in: -0.5...0.5, step: 0.02)
                Text(brightnessText(bri.wrappedValue)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
            }
            if sat.wrappedValue != 1 || bri.wrappedValue != 0 {
                Button("Reset Colours") {
                    deSetConfig(itemID, "saturation", nil)
                    deSetConfig(itemID, "brightness", nil)
                }
                .controlSize(.small)
            }
        }
    }
}
