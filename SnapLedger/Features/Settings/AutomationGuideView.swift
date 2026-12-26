import SwiftUI

/// Walks through building a Shortcuts notification automation that runs the text intent.
@available(iOS 27.0, *)
struct AutomationGuideView: View {
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .title2) private var iconTile: CGFloat = 48

    private struct Step {
        let title: String
        let detail: String
    }

    private static let steps: [Step] = [
        Step(title: "알림 자동화 만들기", detail: "'자동화' → '알림' → 카드·은행 앱 선택"),
        Step(
            title: "찰칵가계부 동작 넣기",
            detail: "'\(String(localized: AddExpenseFromTextIntent.title))'를 고르고\n텍스트 칸에는 '알림' 변수를 그대로"
        ),
        Step(title: "조용히 실행하기", detail: "'자동화'는 켜고 '알리기'·'실행 시 보기'는 끄면\n결과 창 없이 실행돼요"),
    ]

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "square.2.layers.3d.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: iconTile, height: iconTile)
                        .background(Color.accentColor.gradient, in: .rect(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("단축어 앱에서 설정해요")
                            .font(.headline)
                        Text("아래 세 단계를 따라 자동화를 만들어요")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                Button {
                    if let url = URL(string: "shortcuts://") {
                        openURL(url)
                    }
                } label: {
                    Label("단축어 앱 열기", systemImage: "arrow.up.right.square")
                }
            }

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
                Text("알림이 오면 결제나 출금 내용을 읽어 검토 목록에 넣어요. 입금, 카드대금, 적금처럼 지출이 아닌 알림은 건너뛰어요.")
            }

            Section {
                Label(
                    "알림 제목에 늘 '승인'이나 '출금'이 있다면 '필터 추가'로 다른 알림을 거를 수 있어요",
                    systemImage: "line.3.horizontal.decrease.circle"
                )
                .font(.subheadline)
                Label(
                    "체크카드처럼 카드 앱과 은행 앱이 같은 결제를 모두 알리면 한쪽만 연결해 주세요",
                    systemImage: "square.on.square"
                )
                .font(.subheadline)
            } header: {
                Text("팁")
            }
        }
        .navigationTitle("알림으로 자동 추가")
        .navigationBarTitleDisplayMode(.inline)
    }
}
