import SwiftUI

/// Shows a cue's start or end time, with buttons that move it by fractions of a second.
struct SubtitleCueNudgeRow: View {

    let title: LocalizedStringKey
    let time: TimeInterval
    var timeWidth: CGFloat = 56
    let onNudge: (TimeInterval) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)
            Text(verbatim: SubtitleEditorModel.formatCueTime(time))
                .font(.caption.monospacedDigit().weight(.semibold))
                .frame(minWidth: timeWidth, alignment: .leading)
            Spacer()
            ForEach([-0.5, -0.1, 0.1, 0.5], id: \.self) { delta in
                Button {
                    onNudge(delta)
                } label: {
                    Text(verbatim: String(format: "%+.1f", delta))
                        .font(.caption2.monospacedDigit())
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
    }
}
