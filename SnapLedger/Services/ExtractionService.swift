import Foundation
import FoundationModels

protocol ExtractionService: Sendable {
    var isAvailable: Bool { get }
    func extract(from text: String) async throws -> PaymentExtraction
    /// Extracts from text that was shared or passed in as text, not read off a screen.
    func extractSharedText(_ text: String) async throws -> PaymentExtraction
}

extension ExtractionService {
    func extractSharedText(_ text: String) async throws -> PaymentExtraction {
        try await extract(from: text)
    }
}

struct FoundationModelsExtractionService: ExtractionService {
    let customGuide: String
    let categories: [String]

    init(customGuide: String = "", categories: [String] = AppSettings.defaultPresets) {
        self.customGuide = customGuide
        self.categories = categories
    }

    static var isAvailable: Bool { AppleIntelligenceStatus.current.isAvailable }

    var isAvailable: Bool { Self.isAvailable }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    // MARK: - Category prompt parts

    private struct CategoryPromptParts {
        let line: String
        let example1: String
        let example2: String
    }

    private static func bestCategoryMatch(in categories: [String], keywords: [String]) -> String {
        for keyword in keywords {
            if let match = categories.first(where: { $0.contains(keyword) }) {
                return match
            }
        }
        return categories.first ?? ""
    }

    /// Sanitizes category labels included in the prompt.
    static func sanitizeCategoryLabel(_ label: String) -> String {
        label
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func categoryPromptParts(for categories: [String]) -> CategoryPromptParts {
        let cleaned = categories.map(sanitizeCategoryLabel).filter { !$0.isEmpty }
        guard !cleaned.isEmpty else {
            return CategoryPromptParts(
                line: "- category: 사용 가능한 카테고리 목록이 비어 있어요. 항상 빈 문자열로 두세요.",
                example1: "", example2: ""
            )
        }
        let list = cleaned.map { "\"\($0)\"" }.joined(separator: ", ")
        let line = "- category: 다음 라벨 중 가장 잘 맞는 것 하나를 그대로 복사 (양옆 따옴표 제외): \(list). 라벨의 '0.', '1.' 접두 번호나 '・' 구분 기호도 라벨의 일부 — 잘라내지 말고 함께 복사. 맞는 라벨이 없거나 헷갈리면 빈 문자열. 첫 번째 라벨을 기본값으로 쓰지 마세요. 목록 밖 단어 금지."
        return CategoryPromptParts(
            line: line,
            example1: bestCategoryMatch(in: cleaned, keywords: ["쇼핑", "생활"]),
            example2: bestCategoryMatch(in: cleaned, keywords: ["카페", "식비"])
        )
    }

    // MARK: - Prompt text

    private static func coreRules(today: Date, categoryLine: String) -> String {
        """
        한국어 카드 결제 알림 또는 영수증의 OCR 텍스트에서 거래 목록(transactions)을 추출하세요.

        **중요**: 응답은 입력 OCR 텍스트에서만 추출. 아래 예시는 형식 설명용 가짜 데이터이므로 예시의 이름·금액·품목을 응답에 절대 복사하지 마세요.

        타입 판단:
        A) 영수증: 합계/총금액/결제금액 같은 최종 합산 라인 + 품목 단가가 보임.
           → transaction 정확히 1개, 품목은 items 배열로만. 합산 라인이 여러 라벨로 반복돼도 한 번만 — 절대 더하지 마세요.
        B) 결제 알림: "<금액>원 일시불/할부/승인/일반승인" 라인이 1개 이상.
           → 서로 다른 결제(가맹점·금액·시각이 다름)마다 transaction 1개, items는 항상 []. 카드사명 헤더(현대카드·신한카드 등)는 별도 transaction 아님.
           → 결제 1건이 여러 줄로 나뉘거나 같은 금액이 반복 표기돼도(예: 한 금액에 '일시불'과 '승인'이 함께 등장) transaction은 1개로 합치세요. '취소·부분취소' 표기가 붙은 금액은 별도 거래로 만들지 마세요.
           → 반대로 가맹점이나 결제 시각이 서로 다르면 금액이 같아도 별개 거래입니다 — 합치지 마세요.

        공통: '누적·한도·잔액·월 사용액·부가세·과세물품가액·포인트·적립·캐시백·마일리지·사용가능' 라인의 숫자는 amount로 절대 사용 금지. 광고 배너 무시. 거래 못 찾으면 transactions=[].

        각 transaction 필드:
        - date: YYYY-MM-DD. 입력이 'YYYY-MM-DD', 'YYYY/MM/DD', 'YYYY.MM.DD', 'M/D HH:mm' 등 어떤 형식이든 정규화. 연도 누락이면 오늘(\(dateFormatter.string(from: today)))의 연도. **입력 텍스트에 날짜 표기가 전혀 없으면 빈 문자열 — 오늘 날짜나 임의의 날짜를 절대 지어내지 마세요.**
        - amount: KRW 정수, 결제 한 건. 영수증은 합계/총금액/결제금액 라인 숫자, 알림은 "<금액>원" 패턴. 입력에 결제 금액이 보이면 amount는 0 금지.
        - merchant: 가맹점 상호만. 카드사명·결제처리사명·캐셔/서명 이름·대괄호 결제수단 표기는 merchant 아님. 매장 상호가 전혀 없으면 빈 문자열.
        \(categoryLine)
        - items: 영수증의 품목별 분해만. 알림은 빈 배열.
        """
    }

    private static func examplesBlock(
        example1Category: String,
        example2Category: String
    ) -> String {
        """
        === 아래 예시는 형식 설명용 가짜 데이터. merchant/items.name은 placeholder('예시상호N', '예시품목N')입니다.
        응답에 예시 데이터를 복사하지 말고 입력에서만 추출하세요. 입력에 동일 placeholder가 없으면 '예시상호'·'예시품목'으로 시작하는 값은 출력 금지. ===

        예시 1 (알림 리스트, 여러 행 → N개):
        입력: "현대카드  1,111원 일시불, 5/17  예시상호1  누적999,999원  /  2,222원 일시불, 5/17  예시상호2"
        출력: transactions=[
          {date="2026-05-17", amount=1111, merchant="예시상호1", category="\(example1Category)", items=[]},
          {date="2026-05-17", amount=2222, merchant="예시상호2", category="\(example1Category)", items=[]}
        ]

        예시 2 (영수증 한 장 → transaction 1개, 품목은 items로):
        입력: "예시상호3  2026-05-17  예시품목1 3,333  예시품목2 4,444  합계 7,777  부가세 707"
        출력: transactions=[
          {date="2026-05-17", amount=7777, merchant="예시상호3", category="\(example2Category)",
            items=[{name="예시품목1", amount=3333}, {name="예시품목2", amount=4444}]}
        ]

        예시 3 (알림 1건인데 같은 금액이 반복 표기 → 나누지 말고 1개로 합침):
        입력: "현대카드 승인  9,900원 일시불  9,900원 승인완료  5/17  예시상호4  누적 12,345원"
        출력: transactions=[
          {date="2026-05-17", amount=9900, merchant="예시상호4", category="\(example1Category)", items=[]}
        ]

        불확실하면 빈 문자열 또는 0.
        """
    }

    static func instructions(today: Date, customGuide: String, categories: [String]) -> String {
        let parts = categoryPromptParts(for: categories)
        let core = coreRules(today: today, categoryLine: parts.line)
        let examples = examplesBlock(
            example1Category: parts.example1,
            example2Category: parts.example2
        )
        return appendingCustomGuide(customGuide, to: core + "\n\n" + examples)
    }

    static func appendingCustomGuide(_ guide: String, to base: String) -> String {
        let trimmedGuide = guide.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedGuide.isEmpty else { return base }
        return base + """


        사용자 가이드 (위 규칙보다 우선 적용):
        \(trimmedGuide)
        """
    }

    // MARK: - Source text budget

    /// Tokens kept free for the response, which the schema's array caps keep within this.
    static let responseTokenReserve = 1_000
    /// Source characters used when the prompt cannot be measured (before iOS 26.4).
    static let fallbackSourceCharacterLimit = 1_000
    static let minimumSourceCharacterLimit = 500

    /// Source characters left beside the prompt and response, at one token per character as Korean text measures.
    static func sourceCharacterLimit(contextSize: Int, promptTokens: Int) -> Int {
        max(contextSize - promptTokens - responseTokenReserve, minimumSourceCharacterLimit)
    }

    /// Keeps whole lines from the head and tail of over-long text, since receipts put the total and approval lines last.
    static func clampSourceText(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        // One character goes to the joining newline.
        let budget = max(limit - 1, 0)
        let headBudget = budget / 2
        var head = text.prefix(headBudget)
        if let cut = head.lastIndex(where: \.isNewline) {
            head = head[..<cut]
        }
        var tail = text.suffix(budget - headBudget)
        if let cut = tail.firstIndex(where: \.isNewline) {
            tail = tail[tail.index(after: cut)...]
        }
        return "\(head)\n\(tail)"
    }

    private static func sourceCharacterLimit(instructions: String) async -> Int {
        guard #available(iOS 26.4, *) else { return fallbackSourceCharacterLimit }
        let model = SystemLanguageModel.default
        do {
            let promptTokens = try await model.tokenCount(for: Instructions(instructions))
                + model.tokenCount(for: PaymentExtraction.generationSchema)
            return sourceCharacterLimit(contextSize: model.contextSize, promptTokens: promptTokens)
        } catch {
            return fallbackSourceCharacterLimit
        }
    }

    func extract(from text: String) async throws -> PaymentExtraction {
        let today = Date.now
        let instructions = Self.instructions(
            today: today, customGuide: customGuide, categories: categories
        )
        let limit = await Self.sourceCharacterLimit(instructions: instructions)
        let source = Self.clampSourceText(text, limit: limit)
        let content = try await Self.retryingOnExampleLeak {
            try await LanguageModelSession(instructions: instructions)
                .respond(to: source, generating: PaymentExtraction.self).content
        }
        let normalized = ExtractionRules.normalize(content, today: today, ocrText: source)
        return ExtractionRules.dropPartialItems(normalized, sourceClamped: source.count < text.count)
    }
}
