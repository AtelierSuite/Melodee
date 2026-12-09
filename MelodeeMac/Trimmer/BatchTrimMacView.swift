//
//  BatchTrimMacView.swift
//  Melodee
//

import SwiftUI

struct BatchTrimMacView: View {

    var fileCount: Int
    var onTrim: (BatchTrimCuts) -> Void
    var onClose: () -> Void

    @State private var cuts = BatchTrimCuts()

    private var isValid: Bool {
        !cuts.isEmpty && cuts.startCut >= 0 && cuts.endCut >= 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Trim.Batch.Title.\(fileCount)")
                .font(.headline)
            Form {
                secondsRow("Trim.Batch.FromStart", value: $cuts.startCut)
                secondsRow("Trim.Batch.FromEnd", value: $cuts.endCut)
            }
            Text("Trim.Batch.Footer")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Shared.Cancel", role: .cancel) {
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                Button("Trim.Action") {
                    onClose()
                    onTrim(cuts)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func secondsRow(_ title: LocalizedStringKey, value: Binding<TimeInterval>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: value, format: .number.precision(.fractionLength(0...3)))
                    .multilineTextAlignment(.trailing)
                    .labelsHidden()
                    .frame(width: 80)
                Text("Trim.Batch.Seconds")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

@Observable
@MainActor
final class TrimProgressModel {
    var progress: Double = 0
}

struct TrimProgressMacView: View {

    var model: TrimProgressModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Trim.Saving")
                .font(.headline)
            ProgressView(value: model.progress)
        }
        .padding(20)
        .frame(width: 320)
    }
}
