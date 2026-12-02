import SwiftUI

/// Walks through building a Shortcuts notification automation that runs the text intent.
@available(iOS 27.0, *)
struct AutomationGuideView: View {
    @Environment(\.openURL) private var openURL

    private static let steps: [(symbol: String, text: String)] = [
        ("bell.badge", "단축어 앱에서 새 자동화를 만들고, 트리거로 '알림'을 고른 뒤 카드 앱을 선택해요."),
        ("plus.square", "찰칵가계부의 '\(String(localized: AddExpenseFromTextIntent.title))' 동작을 넣고, 텍스트 칸을 '단축어 입력'으로 지정해요."),
        ("bolt", "확인 없이 바로 실행되게 하고 '실행 시 보기'를 끄면, 알림마다 결과 창이 뜨지 않아요."),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    Label {
                        Text("\(index + 1). \(step.text)")
                    } icon: {
                        Image(systemName: step.symbol)
                    }
                }
            } footer: {
                Text("카드 앱 알림이 오면 결제 내용을 읽어 검토 목록에 넣어요. 결제 내용이 없는 알림은 건너뛰어요.")
            }

            Section {
                Text("결제 문자를 받는 카드는 '메시지' 자동화에 같은 동작을 붙이면 돼요.")
                Text("같은 카드에 알림과 문자를 둘 다 걸면 한 결제가 두 번 들어와요.")
            } header: {
                Text("참고")
            }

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
