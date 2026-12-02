import SwiftUI

/// Walks through building a Shortcuts notification automation that runs the text intent.
@available(iOS 27.0, *)
struct AutomationGuideView: View {
    @Environment(\.openURL) private var openURL

    private struct Step {
        let title: String
        let detail: String
    }

    private static let steps: [Step] = [
        Step(title: "알림 자동화 만들기", detail: "새 자동화 → '알림' → 카드 앱 선택"),
        Step(
            title: "찰칵가계부 동작 넣기",
            detail: "'\(String(localized: AddExpenseFromTextIntent.title))' 추가\n텍스트 칸은 '단축어 입력'으로"
        ),
        Step(title: "바로 실행하기", detail: "'실행 시 보기'를 끄면 결과 창이 뜨지 않아요"),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title)
                                .font(.body.weight(.semibold))
                            Text(step.detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "\(index + 1).circle.fill")
                    }
                }
            } footer: {
                Text("카드 앱 알림이 오면 결제 내용을 읽어 검토 목록에 넣어요. 결제 내용이 없는 알림은 건너뛰어요.")
            }

            Section {
                Label("결제 문자는 '메시지' 자동화로도 돼요", systemImage: "message")
                Label("알림·문자를 둘 다 걸면 두 번 들어와요", systemImage: "square.on.square")
            } header: {
                Text("참고")
            }
            .font(.subheadline)

            Section {
                Button {
                    if let url = URL(string: "shortcuts://") {
                        openURL(url)
                    }
                } label: {
                    Label("단축어 앱 열기", systemImage: "arrow.up.right.square")
                }
            }
        }
        .navigationTitle("카드 알림으로 자동 추가")
        .navigationBarTitleDisplayMode(.inline)
    }
}
