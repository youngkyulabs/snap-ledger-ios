import Foundation
import SwiftUI

/// Section displaying shared items that failed automated processing.
struct FailedImagesSection: View {
    let failed: [PendingImage]
    var onSelect: (PendingImage) -> Void
    var onDelete: (PendingImage) -> Void
    var onRetry: (PendingImage) -> Void
    var onClearAll: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isConfirmingClear = false

    var body: some View {
        Section {
            ForEach(failed) { pending in
                row(pending)
            }
        } header: {
            header
        } footer: {
            Text("누르면 직접 입력할 수 있어요. 잘못 들어온 항목은 옆으로 밀어 삭제하세요.")
        }
    }

    private var header: some View {
        HStack {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
            Text("자동 처리되지 않은 항목 \(failed.count)건")
                .contentTransition(.numericText())
            Spacer()
            Button("모두 정리") { isConfirmingClear = true }
                .font(.caption)
                .alert("\(failed.count)건을 모두 삭제할까요?", isPresented: $isConfirmingClear) {
                    Button("삭제", role: .destructive) {
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                            onClearAll()
                        }
                    }
                    Button("취소", role: .cancel) { }
                } message: {
                    Text("앱에 보관된 사진과 문구도 지워지고 되돌릴 수 없어요.")
                }
        }
    }

    @ViewBuilder
    private func row(_ pending: PendingImage) -> some View {
        let retryable = pending.isRetryable
        Button {
            onSelect(pending)
        } label: {
            FailedImageRow(filename: pending.filename, retryable: retryable)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                    onDelete(pending)
                }
            } label: {
                Label("삭제", systemImage: "trash")
            }
            .tint(.red)
            if retryable {
                Button {
                    onRetry(pending)
                } label: {
                    Label("다시 시도", systemImage: "arrow.clockwise")
                }
                .tint(.blue)
            }
        }
    }
}

/// Context DTO for manual entry from a failed image.
struct FailedManualContext: Identifiable {
    let pending: PendingImage
    let entry: ParsedEntry
    var id: UUID { pending.id }
}

private struct FailedImageRow: View {
    let filename: String
    let retryable: Bool

    var body: some View {
        HStack(spacing: 12) {
            InboxThumbnail(filename: filename)
            VStack(alignment: .leading, spacing: 4) {
                Text(retryable ? "처리 중 문제가 생겼어요" : "결제 정보를 찾지 못했어요")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Image(systemName: "square.and.pencil")
                .font(.callout)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
    }

    private var hint: String {
        if retryable {
            return "눌러서 직접 입력하거나, 옆으로 밀어 다시 시도할 수 있어요."
        }
        return InboxPayload.isText(filename: filename)
            ? "결제 알림 문구가 맞는지 확인하세요. 눌러서 직접 입력할 수 있어요."
            : "결제 화면 스크린샷이 맞는지 확인하세요. 눌러서 직접 입력할 수 있어요."
    }
}
