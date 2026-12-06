// OneLiner 카드 공용 타입·EffectTextView
//
// 이 파일에 정의된 타입은 OneLiner·Placeable·Stamp 카드에서 공용으로 사용됩니다.
// OneLinerCard 렌더러는 OneLinerCard.swift 에 있습니다.
//
// ⚠️ 이 파일은 공용 타입 전용. 특정 카드 렌더링 코드 작성 금지.

import SwiftUI
import UIKit

// MARK: - OneLinerFont
//
// 3종 폰트: 나눔펜(손글씨 감성) + Apple SD Gothic Neo 2종(가독성).
// Apple SD Gothic Neo는 iOS 시스템 번들 폰트 — 앱 내 파일 불필요.
//
// | Case        | PostScript name          | capH@30pt | sizeScale | Style                |
// |-------------|--------------------------|-----------|-----------|----------------------|
// | pen         | NanumPen-Regular         | 20.22     | 1.000     | 펜글씨/차분한        |
// | gothic      | AppleSDGothicNeo-Bold    | 21.45     | 0.943     | 고딕/가독성          |
// | blackGothic | AppleSDGothicNeo-Heavy   | 21.03     | 0.961     | 블랙고딕/테두리 최적 |
//
// sizeScale = pen.capH / font.capH (CoreText 실측값 기준).
//   같은 sizeLevel에서 세 폰트의 시각적 대문자 높이가 동일해짐.
//   pen은 획이 얇아 광학적으로 작아 보일 수 있으므로 필요 시 소폭 상향 가능(현재 1.000).
// 테두리(hasBorder)는 gothic/blackGothic 전용. pen + 테두리 → blackGothic 자동 스냅(ClipTrimView).
// boldSwiftUIFont/boldUIFont: pen=Regular(볼드 없음), gothic/blackGothic=동일 폰트(이미 최대 굵기).

enum OneLinerFont: String, CaseIterable, Codable {
    case pen         // NanumPen              — 손글씨/차분한
    case gothic      // AppleSDGothicNeo-Bold  — 고딕/가독성
    case blackGothic // AppleSDGothicNeo-Heavy — 블랙고딕/테두리 최적

    // PostScript 이름
    var fontName: String {
        switch self {
        case .pen:         return "NanumPen-Regular"
        case .gothic:      return "AppleSDGothicNeo-Bold"
        case .blackGothic: return "AppleSDGothicNeo-Heavy"
        }
    }

    var chipLabel: String {
        switch self {
        case .pen:         return "나눔펜"
        case .gothic:      return "고딕"
        case .blackGothic: return "블랙고딕"
        }
    }

    // 나눔펜 capH(20.22pt @30pt) 기준 정규화 — CoreText 실측.
    // scale = penCapH / fontCapH → 같은 sizeLevel에서 세 폰트의 capH 픽셀이 동일.
    var sizeScale: CGFloat {
        switch self {
        case .pen:         return 1.000  // capH 20.22 (기준)
        case .gothic:      return 0.943  // capH 21.45 → 20.22/21.45 = 0.9427
        case .blackGothic: return 0.961  // capH 21.03 → 20.22/21.03 = 0.9615
        }
    }

    /// 기준 폰트 크기(pt) — scale=1(카드폭 300pt / vScale=1)에서의 값.
    /// 클립 텍스트·타이틀·편집 프리뷰·export 모두 이 상수를 공유.
    static let basePt: CGFloat = 20

    // SwiftUI Font
    func swiftUIFont(size: CGFloat) -> Font {
        .custom(fontName, size: size)
    }

    // UIKit Font — 영상/슬라이드 렌더러용
    func uiFont(size: CGFloat) -> UIFont {
        switch self {
        case .pen:
            return UIFont(name: fontName, size: size) ?? UIFont.systemFont(ofSize: size)
        case .gothic:
            return UIFont(name: fontName, size: size) ?? UIFont.systemFont(ofSize: size, weight: .bold)
        case .blackGothic:
            return UIFont(name: "AppleSDGothicNeo-Heavy", size: size)
                ?? UIFont(name: "AppleSDGothicNeo-ExtraBold", size: size)
                ?? UIFont.systemFont(ofSize: size, weight: .heavy)
        }
    }

    // 멀티 클립용 — 최대 굵기. pen=Regular(볼드 없음), gothic/blackGothic=동일.
    func boldSwiftUIFont(size: CGFloat) -> Font { .custom(fontName, size: size) }

    func boldUIFont(size: CGFloat) -> UIFont { uiFont(size: size) }

    /// 합성 볼드 stroke 폭 (음수 = fill+동색 stroke → 잉크 두께 증가).
    /// pen만 적용 (NanumPen은 볼드 웨이트 없음).
    /// gothic/blackGothic은 실제 굵은 웨이트 → 0 반환.
    /// 1080px export 기준: basePt=20 × vScale=3.6 = 72px → stroke ≈ −2.45
    func syntheticBoldStroke(for size: CGFloat) -> CGFloat {
        self == .pen ? -(size * 0.034) : 0
    }

    // 구 rawValue 마이그레이션: round → gothic, brush → blackGothic
    static func migrate(_ rawValue: String?) -> OneLinerFont {
        switch rawValue {
        case "round":  return .gothic
        case "brush":  return .blackGothic
        default:       return rawValue.flatMap { OneLinerFont(rawValue: $0) } ?? .pen
        }
    }
}

// MARK: - OneLinerTextColor

enum OneLinerTextColor: String, CaseIterable, Codable {
    case white, violet, gold, lime, blue

    var color: Color {
        switch self {
        case .white:  return .white
        case .violet: return Color(hex: "D0C2FF")   // 2026-10-11 5E35B1→A48BFF, 2026-12-07 →D0C2FF(밝기 0.34→0.59, 금·라임과 같은 수준 — 흐린 하늘 위에서 묻힘)
        case .gold:   return Color(hex: "FFC74D")
        case .lime:   return Theme.power
        case .blue:   return Color(hex: "9ED3FF")   // 2026-10-11 1976D2→5AB0FF, 2026-12-07 →9ED3FF(밝기 0.40→0.61)
        }
    }

    var uiColor: UIColor {
        switch self {
        case .white:  return .white
        case .violet: return UIColor(red: 0xD0/255.0, green: 0xC2/255.0, blue: 0xFF/255.0, alpha: 1)
        case .gold:   return UIColor(red: 0xFF/255.0, green: 0xC7/255.0, blue: 0x4D/255.0, alpha: 1)
        case .lime:   return UIColor(red: 0xA3/255.0, green: 0xE6/255.0, blue: 0x35/255.0, alpha: 1)
        case .blue:   return UIColor(red: 0x9E/255.0, green: 0xD3/255.0, blue: 0xFF/255.0, alpha: 1)
        }
    }

    /// 실제 렌더 색 — 테두리 유무로 고른다(2026-12-07).
    /// 테두리 있음 = 밝은 색(`color`, 희미한 검정 테두리가 가장자리를 잡아 줌).
    /// 테두리 없음 = 채도 높은 색(같은 색상, 채도 0.6~0.94) — 테두리 없이 밝은 사진 위에서 색 자체로 구분되게(사용자 요청).
    /// 흰색은 두 경우 같다. 색 칩(스와치)은 `color` 그대로. 파랑은 스탬프 블루(StampSwatch.blue)와 같은 값.
    func color(bordered: Bool) -> Color {
        guard !bordered else { return color }
        switch self {
        case .white:  return .white
        case .violet: return Color(hex: "9166FF")   // 채도 0.24(테두리) / 0.60
        case .gold:   return Color(hex: "FFBA1A")   // 0.70 → 0.90
        case .lime:   return Color(hex: "9EF20F")   // 0.77 → 0.94
        case .blue:   return StampSwatch.blue       // 2E9BFF, 0.82
        }
    }

    func uiColor(bordered: Bool) -> UIColor {
        guard !bordered else { return uiColor }
        switch self {
        case .white:  return .white
        case .violet: return UIColor(red: 0x91/255.0, green: 0x66/255.0, blue: 0xFF/255.0, alpha: 1)
        case .gold:   return UIColor(red: 0xFF/255.0, green: 0xBA/255.0, blue: 0x1A/255.0, alpha: 1)
        case .lime:   return UIColor(red: 0x9E/255.0, green: 0xF2/255.0, blue: 0x0F/255.0, alpha: 1)
        case .blue:   return UIColor(red: 0x2E/255.0, green: 0x9B/255.0, blue: 0xFF/255.0, alpha: 1)
        }
    }

    var chipLabel: String {
        switch self {
        case .white:  return AppLanguage.shared.s("흰색", "White", ja: "ホワイト")
        case .violet: return AppLanguage.shared.s("바이올렛", "Violet", ja: "バイオレット")
        case .gold:   return AppLanguage.shared.s("골드", "Gold", ja: "ゴールド")
        case .lime:   return AppLanguage.shared.s("라임", "Lime", ja: "ライム")
        case .blue:   return AppLanguage.shared.s("블루", "Blue", ja: "ブルー")
        }
    }

    // 글자 테두리 — 모든 글자색이 '밝은 글자 + 검정 테두리' 한 규칙(2026-10-11).
    // 어두운 바이올렛·블루 + 흰 테두리는 사진 위에서 묻혔고(60%·100% 모두), 어두운 글자 + 검정 테두리는 테두리가 안 보였다.
    // 글자를 밝게 바꾸고 테두리는 검정 — 회색 테두리는 밝은 글자와도 배경과도 대비가 약해 쓰지 않는다.
    var borderSwiftColor: Color { .black }

    var borderUIColor: UIColor { .black }

    /// (2026-12-07부터 미사용 — 모든 문구 테두리는 stampOutlineOffset × 카드 폭/300) 테두리 두께 = 폰트 크기 × 이 값. 글자를 8방향으로 복제해 만들므로 실제로는 양쪽으로 퍼진다.
    /// 0.055는 40pt 글자에서 사방 2.2pt(= 글자가 4.4pt 두꺼워짐)로, 경로 영상처럼 글자가 커지면
    /// 테두리가 글자 모양을 갉아먹었다.
    var borderOffsetFactor: CGFloat { 0.040 }
}

// MARK: - TextSizeLevel

enum TextSizeLevel: String, CaseIterable, Codable {
    case small  = "small"
    case medium = "medium"
    case large  = "large"
    case xlarge = "xlarge"  // 특대

    var scale: CGFloat {
        switch self {
        case .small:  return 0.60   // 소: 8.0pt @ 211pt
        case .medium: return 0.75   // 중: 9.9pt @ 211pt  (대 대비 −25%)
        case .large:  return 1.00   // 대: 13.3pt @ 211pt (기준)
        case .xlarge: return 1.38   // 특대: 18.3pt @ 211pt (대 대비 +38%)
        }
    }

    var chipLabel: String {
        switch self {
        case .small:  return AppLanguage.shared.s("소", "S", ja: "小")
        case .medium: return AppLanguage.shared.s("중", "M", ja: "中")
        case .large:  return AppLanguage.shared.s("대", "L", ja: "大")
        case .xlarge: return AppLanguage.shared.s("특대", "XL", ja: "特大")
        }
    }
}

// MARK: - AppearanceMode
//
// 텍스트 등장 방식 (택1). 타이핑=기본(MIMO 정체성). 페이드=문장 전체 투명→불투명.

enum AppearanceMode: String, CaseIterable, Codable {
    case typing = "typing"  // 글자 하나씩 순차 등장 (기본)
    case fade   = "fade"    // 문장 전체 페이드인 (배정 시간 앞 30%)
    case flyIn  = "flyIn"   // 옆에서 슬라이드 인 (0.3s easeOut)

    var chipLabel: String {
        switch self {
        case .typing: return AppLanguage.shared.s("타이핑", "Typing", ja: "タイピング")
        case .fade:   return AppLanguage.shared.s("페이드", "Fade", ja: "フェード")
        case .flyIn:  return AppLanguage.shared.s("날아오기", "Fly In", ja: "フライイン")
        }
    }
}

// MARK: - DecorEffect
//
// 페이드 모드 선택 시에만 활성화되는 꾸밈 효과.
// 타이핑 모드에서는 UI 숨김 (타이핑은 그 자체로 완결).
// wobble = 지속 반복 ±0.8° / pop = 페이드 완료 후 1회 1.2→1.0 스프링

enum DecorEffect: String, CaseIterable, Codable {
    case none   = "none"
    case wobble = "wobble"
    case pop    = "pop"

    var chipLabel: String {
        switch self {
        case .none:   return AppLanguage.shared.s("없음",   "None", ja: "なし")
        case .wobble: return AppLanguage.shared.s("흔들림", "Shake", ja: "揺れ")
        case .pop:    return AppLanguage.shared.s("팝",     "Pop", ja: "ポップ")
        }
    }
}

// MARK: - FlyInDirection
//
// 날아오기(flyIn) 모드 전용 방향 선택.
// 켄 번즈 방향 반대로 자동 설정(짝수=trailing, 홀수=leading); 사용자가 칩으로 변경 가능.

enum FlyInDirection: String, CaseIterable, Codable {
    case leading  = "leading"   // 왼쪽에서 슬라이드 인
    case trailing = "trailing"  // 오른쪽에서 슬라이드 인
    case bottom   = "bottom"    // 아래에서 슬라이드 인(위로)

    var chipLabel: String {
        switch self {
        case .leading:  return AppLanguage.shared.s("왼쪽에서", "From Left", ja: "左から")
        case .trailing: return AppLanguage.shared.s("오른쪽에서", "From Right", ja: "右から")
        case .bottom:   return AppLanguage.shared.s("아래에서", "From Below", ja: "下から")
        }
    }

    /// 세로(아래에서) 방향이면 true → 애니메이션을 y축으로.
    var isVertical: Bool { self == .bottom }
}

// MARK: - ReadabilityStyle
//
// 가독성 처리 배타 선택 (없음 / 외곽선). 한 번에 하나만 활성.

enum ReadabilityStyle: String, CaseIterable, Codable {
    case none    = "none"
    case outline = "outline"

    var chipLabel: String {
        switch self {
        case .none:    return AppLanguage.shared.s("없음",   "None", ja: "なし")
        case .outline: return AppLanguage.shared.s("테두리", "Border", ja: "縁取り")
        }
    }
}

// MARK: - EffectTextView
//
// appearanceMode: fade → 0.5s 페이드인 on appear (SwiftUI 미리보기용; 영상은 UIKit).
// decorEffect: fade 모드에서만 유효.
// hasBorder: 독립 토글 — 8방향 오프셋 복제(blur 0, 크리스프 글리프 외곽선).
// 소프트 그림자 없음.

struct EffectTextView: View {
    let text:             String
    let font:             Font
    let lineSpacing:      CGFloat
    let alignment:        TextAlignment
    let color:            Color
    let appearanceMode:   AppearanceMode
    let decorEffect:      DecorEffect
    var hasBorder:        Bool          = false
    var flyDirection:     FlyInDirection = .trailing
    var syntheticBoldStroke: CGFloat    = 0
    var borderColor:      Color         = .clear
    var borderOffset:     CGFloat       = 0     // 호출측: max(1.5, baseFontSize * 0.10)
    var isStaticPreview: Bool          = false
    /// 테두리를 스탬프와 같게 희미하게(농도·그림자) — 2026-12-07부터 문구 입력하는 모든 곳 기본값.
    /// 두께는 호출측이 글자 크기 × textOutlineFactor 전달
    var softBorder: Bool               = true

    @State private var opacity:     Double    = 1.0
    @State private var popAppeared: Bool      = false
    @State private var wobblePhase: Bool      = false
    @State private var lineOffsets: [CGFloat] = []
    @State private var typedCount:  Int       = 0

    // typing 모드 미리보기용: 표시할 텍스트 (export는 UIKit CALayer 사용)
    private var renderText: String {
        if isStaticPreview { return text }
        guard appearanceMode == .typing else { return text }
        return String(text.prefix(typedCount))
    }

    // fill 색으로 Text 반환 (합성 볼드 포함, stroke 없음)
    private func baseText(_ string: String) -> Text {
        guard syntheticBoldStroke != 0 else {
            return Text(string).font(font).foregroundStyle(color)
        }
        var attr = AttributedString(string)
        attr.font = font
        attr.foregroundColor = color
        attr.uiKit.strokeWidth = syntheticBoldStroke
        attr.uiKit.strokeColor = UIColor(color)
        return Text(attr)
    }

    // 테두리색으로 채운 Text (8방향 배경용, blur 없음)
    private func borderText(_ string: String) -> Text {
        guard syntheticBoldStroke != 0 else {
            return Text(string).font(font).foregroundStyle(borderColor)
        }
        var attr = AttributedString(string)
        attr.font = font
        attr.foregroundColor = borderColor
        attr.uiKit.strokeWidth = syntheticBoldStroke
        attr.uiKit.strokeColor = UIColor(borderColor)
        return Text(attr)
    }

    // 8방향 오프셋 복제 — 크리스프 글리프 외곽선(blur 0)
    // baseText를 anchor로 .background에 테두리 복사본을 렌더.
    // ZStack 대신 background 사용 → 오프셋 복제가 텍스트 layout frame에 영향 없음.
    @ViewBuilder
    private func borderedContent(_ string: String) -> some View {
        let o = borderOffset
        baseText(string)
            .background {
                // ZStack: 농도를 8개 복사본에 한 번만 건다(Group이면 복사본마다 따로 걸려 겹친 곳이 진해진다)
                ZStack {
                    borderText(string).offset(x: -o, y: -o)
                    borderText(string).offset(x:  o, y: -o)
                    borderText(string).offset(x: -o, y:  o)
                    borderText(string).offset(x:  o, y:  o)
                    borderText(string).offset(x: -o, y:  0)
                    borderText(string).offset(x:  o, y:  0)
                    borderText(string).offset(x:  0, y: -o)
                    borderText(string).offset(x:  0, y:  o)
                }
                .opacity(softBorder ? stampOutlineOpacity : 1)
                .shadow(color: softBorder ? borderColor.opacity(stampOutlineShadowOpacity) : .clear,
                        radius: softBorder ? stampOutlineShadowRadius : 0, x: 0, y: 0)
            }
    }

    // 한 줄 텍스트 콘텐츠 (hasBorder 처리 통합)
    @ViewBuilder
    private func lineContent(_ line: String) -> some View {
        if hasBorder { borderedContent(line) } else { baseText(line) }
    }

    var body: some View {
        Group {
            if appearanceMode == .flyIn {
                perLineFlyView()
            } else {
                singleTextView()
            }
        }
        // pop/wobble은 fade 모드 전용 — 다른 애니메이션 모드 또는 isStaticPreview 시 잔여 변형 없이 1.0 고정
        // isStaticPreview: true이면 onAppear 애니메이션이 실행되지 않아 초기값(1.4·-2.5°)이 고착되므로 중립값 사용
        .scaleEffect(appearanceMode == .fade && !isStaticPreview && decorEffect == .pop
            ? (popAppeared ? 1.0 : 1.4)
            : 1.0)
        .rotationEffect(appearanceMode == .fade && !isStaticPreview && decorEffect == .wobble
            ? .degrees(wobblePhase ? 2.5 : -2.5)
            : .zero)
        .opacity(isStaticPreview ? 1.0 : opacity)
        .onAppear {
            guard !isStaticPreview else { return }
            if appearanceMode == .fade {
                opacity = 0
                withAnimation(.easeIn(duration: 0.5)) { opacity = 1.0 }
                if decorEffect == .pop {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.45).delay(0.5)) {
                        popAppeared = true
                    }
                }
            }
            if decorEffect == .wobble {
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                    wobblePhase = true
                }
            }
        }
        .task(id: text) {
            guard !isStaticPreview else { return }
            guard appearanceMode == .typing, !text.isEmpty else { return }
            typedCount = 0
            try? await Task.sleep(for: .seconds(0.8))
            let chars = Array(text)
            for (i, ch) in chars.enumerated() {
                guard !Task.isCancelled else { return }
                typedCount = i + 1
                let delay: Double = (ch.isWhitespace || ch.isNewline) ? 0.05 : 0.13
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    // 날아오기 모드: 줄별 stagger offset
    @ViewBuilder
    private func perLineFlyView() -> some View {
        let lines  = text.components(separatedBy: "\n")
        let hAlign: HorizontalAlignment = alignment == .trailing ? .trailing
            : alignment == .leading ? .leading : .center
        let frameAlign: Alignment = alignment == .trailing ? .trailing
            : alignment == .leading ? .leading : .center
        let vertical: Bool  = flyDirection.isVertical
        let initX:  CGFloat = vertical ? 280 : (flyDirection == .trailing ? 280 : -280)
        VStack(alignment: hAlign, spacing: lineSpacing) {
            ForEach(lines.indices, id: \.self) { i in
                let line = lines[i]
                if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let off: CGFloat = isStaticPreview ? 0 : (i < lineOffsets.count ? lineOffsets[i] : initX)
                    lineContent(line)
                        .multilineTextAlignment(alignment)
                        .frame(maxWidth: .infinity, alignment: frameAlign)
                        .offset(x: vertical ? 0 : off, y: vertical ? off : 0)
                }
            }
        }
        .onAppear {
            guard !isStaticPreview else { return }
            let initOff: CGFloat = flyDirection.isVertical ? 280 : (flyDirection == .trailing ? 280 : -280)
            lineOffsets = Array(repeating: initOff, count: lines.count)
            for i in lines.indices {
                guard !lines[i].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                withAnimation(.easeOut(duration: 0.45).delay(Double(i) * 0.25)) {
                    lineOffsets[i] = 0
                }
            }
        }
    }

    // 테두리/없음: 줄별 VStack, lineLimit 없음 → 각 입력줄이 카드 폭에서 자유롭게 줄바꿈.
    // lineLimit(1): 긴 줄이 축소(minimumScaleFactor)되어 작게 표시되는 문제 → 제거.
    // VideoExportService(NSAttributedString)와 동일하게 줄바꿈으로 처리.
    @ViewBuilder
    private func singleTextView() -> some View {
        let lines  = renderText.components(separatedBy: "\n")
        let hAlign: HorizontalAlignment = alignment == .trailing ? .trailing
            : alignment == .leading ? .leading : .center
        let frameAlign: Alignment = alignment == .trailing ? .trailing
            : alignment == .leading ? .leading : .center
        VStack(alignment: hAlign, spacing: lineSpacing) {
            ForEach(lines.indices, id: \.self) { i in
                if !lines[i].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    lineContent(lines[i])
                        .multilineTextAlignment(alignment)
                        .frame(maxWidth: .infinity, alignment: frameAlign)
                }
            }
        }
    }
}
