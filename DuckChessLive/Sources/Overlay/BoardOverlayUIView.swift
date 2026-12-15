import UIKit

/// 100% Auto click-through transparent overlay view pinned directly over the chess WKWebView.
/// Draws glowing !! arrows, ★/✓ suggestions, red premove arrows, and adaptive vertical/horizontal EvalBar.
final class BoardOverlayUIView: UIView {
    private(set) var boardNormRect: NormalizedRect?
    private var orientation: String = "white"
    private var showArrows: Bool = true
    private var arrowsSuppressed: Bool = false
    private var showEvalBar: Bool = true
    private var arrowAlpha: CGFloat = 0.88
    private var evaluation: EvalScore?
    private var suggestions: [MoveSuggestion] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setBoardNormRect(_ norm: NormalizedRect?) {
        boardNormRect = norm
        setNeedsDisplay()
    }

    func setArrowsSuppressed(_ suppressed: Bool) {
        if arrowsSuppressed == suppressed { return }
        arrowsSuppressed = suppressed
        setNeedsDisplay()
    }

    func updateDisplay(
        suggestions: [MoveSuggestion],
        evaluation: EvalScore?,
        orientation: String,
        showArrows: Bool,
        showEvalBar: Bool,
        arrowOpacityPercent: Int
    ) {
        self.suggestions = suggestions
        self.evaluation = evaluation
        self.orientation = orientation == "black" ? "black" : "white"
        self.showArrows = showArrows
        self.showEvalBar = showEvalBar
        self.arrowAlpha = CGFloat(max(20, min(100, arrowOpacityPercent))) / 100.0
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let norm = boardNormRect, let ctx = UIGraphicsGetCurrentContext() else { return }
        let left = CGFloat(norm.left) * bounds.width
        let top = CGFloat(norm.top) * bounds.height
        let bw = CGFloat(norm.width) * bounds.width
        let bh = CGFloat(norm.height) * bounds.height
        guard bw >= 40, bh >= 40 else { return }

        if showArrows && !arrowsSuppressed && !suggestions.isEmpty {
            ctx.saveGState()
            ctx.setStrokeColor(UIColor(red: 0.36, green: 0.81, blue: 0.42, alpha: 0.52).cgColor)
            ctx.setLineWidth(1.4)
            ctx.stroke(CGRect(x: left, y: top, width: bw, height: bh))
            ctx.restoreGState()
        }

        if showEvalBar, let eval = evaluation {
            drawAdaptiveEvalBar(ctx: ctx, left: left, top: top, bw: bw, bh: bh, eval: eval)
        }

        guard showArrows, !arrowsSuppressed, !suggestions.isEmpty else { return }
        let cell = min(bw, bh) / 8.0

        for idx in stride(from: suggestions.count - 1, through: 0, by: -1) {
            let s = suggestions[idx]
            guard s.move.count >= 4 else { continue }
            let chars = Array(s.move)
            let fromTo = String(chars[0...3])
            guard let p1 = squareCenter(String(chars[0...1]), left: left, top: top, bw: bw, bh: bh),
                  let p2 = squareCenter(String(chars[2...3]), left: left, top: top, bw: bw, bh: bh) else { continue }

            let promo = s.promotionBadgeLabel()
            let dupRank: Int
            if promo != nil && idx > 0 {
                var count = 0
                for prevIdx in 0..<idx {
                    let prevMove = suggestions[prevIdx].move
                    if prevMove.count >= 4 && String(prevMove.prefix(4)) == fromTo {
                        count += 1
                    }
                }
                dupRank = count
            } else {
                dupRank = 0
            }

            let baseColor: UIColor
            let widthScale: CGFloat
            switch s.category {
            case .brilliant:
                baseColor = UIColor(red: 38/255.0, green: 194/255.0, blue: 163/255.0, alpha: arrowAlpha)
                widthScale = 0.125
            case .best:
                baseColor = idx == 0
                    ? UIColor(red: 217/255.0, green: 1.0, blue: 72/255.0, alpha: arrowAlpha)
                    : UIColor(red: 91/255.0, green: 207/255.0, blue: 106/255.0, alpha: arrowAlpha)
                widthScale = idx == 0 ? 0.12 : 0.105
            case .good:
                baseColor = UIColor(red: 91/255.0, green: 207/255.0, blue: 106/255.0, alpha: arrowAlpha)
                widthScale = 0.10
            case .premove:
                baseColor = UIColor(red: 1.0, green: 92/255.0, blue: 85/255.0, alpha: arrowAlpha)
                widthScale = 0.12
            }

            if s.category == .premove {
                drawSquareTint(ctx: ctx, sqName: String(chars[0...1]), left: left, top: top, bw: bw, bh: bh, alpha: 0.25)
                drawSquareTint(ctx: ctx, sqName: String(chars[2...3]), left: left, top: top, bw: bw, bh: bh, alpha: 0.40)
            }

            let dx = p2.x - p1.x
            let dy = p2.y - p1.y
            let len = hypot(dx, dy)
            guard len >= 1.0 else { continue }
            let ux = dx / len
            let uy = dy / len

            let perpShift: CGFloat = dupRank > 0
                ? ((dupRank % 2 == 1 ? 1.0 : -1.0) * CGFloat((dupRank + 1) / 2) * (cell * 0.055))
                : 0.0
            let s1 = CGPoint(x: p1.x - uy * perpShift, y: p1.y + ux * perpShift)
            let s2 = CGPoint(x: p2.x - uy * perpShift, y: p2.y + ux * perpShift)

            let tipBack = cell * (0.13 + 0.04 * CGFloat(min(2, dupRank)))
            let tip = CGPoint(x: s2.x - ux * tipBack, y: s2.y - uy * tipBack)
            let lineEnd = CGPoint(x: tip.x - ux * (cell * 0.23), y: tip.y - uy * (cell * 0.23))

            if s.category == .brilliant {
                ctx.saveGState()
                ctx.setStrokeColor(baseColor.withAlphaComponent(arrowAlpha * 0.28).cgColor)
                ctx.setLineWidth(max(7.0, cell * widthScale * 2.1))
                ctx.setLineCap(.round)
                ctx.move(to: s1)
                ctx.addLine(to: lineEnd)
                ctx.strokePath()
                ctx.restoreGState()
            }

            ctx.saveGState()
            ctx.setStrokeColor(baseColor.cgColor)
            ctx.setLineWidth(max(3.5, cell * widthScale))
            ctx.setLineCap(.round)
            ctx.move(to: s1)
            ctx.addLine(to: lineEnd)
            ctx.strokePath()

            let nx = -uy * (cell * 0.20)
            let ny = ux * (cell * 0.20)
            ctx.setFillColor(baseColor.cgColor)
            ctx.move(to: tip)
            ctx.addLine(to: CGPoint(x: lineEnd.x + nx, y: lineEnd.y + ny))
            ctx.addLine(to: CGPoint(x: lineEnd.x - nx, y: lineEnd.y - ny))
            ctx.closePath()
            ctx.fillPath()
            ctx.restoreGState()

            if let promo = promo {
                drawPromotionBadge(
                    ctx: ctx,
                    end: p2,
                    cell: cell,
                    promo: promo,
                    promoChar: s.promotionPieceChar(),
                    dupRank: dupRank
                )
            } else {
                let marker: String
                if s.category == .brilliant { marker = "!!" }
                else if s.category == .best && idx == 0 { marker = "★" }
                else if s.category == .best || s.category == .good { marker = "✓" }
                else { marker = "" }

                if !marker.isEmpty {
                    drawMarkerBadge(ctx: ctx, end: p2, cell: cell, marker: marker)
                }
            }
        }
    }

    private func drawPromotionBadge(
        ctx: CGContext,
        end: CGPoint,
        cell: CGFloat,
        promo: String,
        promoChar: Character?,
        dupRank: Int
    ) {
        let baseR = max(8.0, cell * 0.19)
        let r = dupRank > 0 ? max(7.2, baseR * 0.86) : baseR
        let shiftX: CGFloat = dupRank > 0
            ? ((dupRank % 2 == 1 ? -1.0 : 1.0) * (cell * 0.045))
            : 0.0
        let center = CGPoint(x: end.x + cell * 0.21 + shiftX, y: end.y - cell * 0.21)

        let accent: UIColor
        switch promoChar {
        case "n":
            accent = UIColor(red: 0x26/255.0, green: 0xC2/255.0, blue: 0xA3/255.0, alpha: 1.0)
        case "r":
            accent = UIColor(red: 0x64/255.0, green: 0xB5/255.0, blue: 0xF6/255.0, alpha: 1.0)
        case "b":
            accent = UIColor(red: 0xFF/255.0, green: 0xB7/255.0, blue: 0x4D/255.0, alpha: 1.0)
        default:
            accent = UIColor(red: 0xFF/255.0, green: 0xD5/255.0, blue: 0x4F/255.0, alpha: 1.0)
        }

        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        ctx.saveGState()
        ctx.setFillColor(UIColor(red: 20/255.0, green: 25/255.0, blue: 17/255.0, alpha: 0.97).cgColor)
        ctx.fillEllipse(in: rect)
        ctx.setStrokeColor(accent.withAlphaComponent(0.98).cgColor)
        ctx.setLineWidth(max(1.6, cell * 0.032))
        ctx.strokeEllipse(in: rect)

        let fontSize = min(r * 1.16, max(8.5, r * 1.02))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: fontSize),
            .foregroundColor: accent
        ]
        let ns = promo as NSString
        let sz = ns.size(withAttributes: attrs)
        ns.draw(at: CGPoint(x: center.x - sz.width * 0.5, y: center.y - sz.height * 0.5), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawMarkerBadge(ctx: CGContext, end: CGPoint, cell: CGFloat, marker: String) {
        let r = max(7.0, cell * 0.17)
        let center = CGPoint(x: end.x + cell * 0.21, y: end.y - cell * 0.21)
        let fill: UIColor
        switch marker {
        case "★": fill = UIColor(red: 0x81/255.0, green: 0xB6/255.0, blue: 0x4C/255.0, alpha: 0.95)
        case "✓": fill = UIColor(red: 0x5B/255.0, green: 0xCF/255.0, blue: 0x6A/255.0, alpha: 0.95)
        default: fill = UIColor(red: 0x26/255.0, green: 0xC2/255.0, blue: 0xA3/255.0, alpha: 0.95)
        }
        ctx.saveGState()
        ctx.setFillColor(fill.cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.92).cgColor)
        ctx.setLineWidth(max(1.4, cell * 0.025))
        ctx.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))

        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: max(9.0, r * 1.15)),
            .foregroundColor: UIColor.white
        ]
        let ns = marker as NSString
        let sz = ns.size(withAttributes: attrs)
        ns.draw(at: CGPoint(x: center.x - sz.width * 0.5, y: center.y - sz.height * 0.5), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawAdaptiveEvalBar(ctx: CGContext, left: CGFloat, top: CGFloat, bw: CGFloat, bh: CGFloat, eval: EvalScore) {
        let whiteFrac = CGFloat(eval.whiteFraction())
        let label = eval.formatText()
        let barThickness: CGFloat = 14.0
        let gap: CGFloat = 3.0

        ctx.saveGState()
        if left >= barThickness + gap {
            let bx = left - gap - barThickness
            let bgPath = UIBezierPath(roundedRect: CGRect(x: bx, y: top, width: barThickness, height: bh), cornerRadius: 4)
            UIColor(red: 0.15, green: 0.14, blue: 0.13, alpha: 0.92).setFill()
            bgPath.fill()

            let whiteH = bh * whiteFrac
            let wy = orientation == "white" ? (top + bh - whiteH) : top
            let wPath = UIBezierPath(roundedRect: CGRect(x: bx, y: wy, width: barThickness, height: whiteH), cornerRadius: 3)
            UIColor(red: 0.94, green: 0.95, blue: 0.92, alpha: 1.0).setFill()
            wPath.fill()
        } else {
            let barH: CGFloat = 12.0
            let by = top >= barH + gap + 4 ? (top - barH - gap) : (top + bh + gap)
            let rect = CGRect(x: left + 2, y: by, width: bw - 4, height: barH)
            UIColor(red: 0.15, green: 0.14, blue: 0.13, alpha: 0.92).setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: 4).fill()

            let wRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width * whiteFrac, height: barH)
            UIColor(red: 0.94, green: 0.95, blue: 0.92, alpha: 1.0).setFill()
            UIBezierPath(roundedRect: wRect, cornerRadius: 4).fill()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 9.5),
                .foregroundColor: UIColor(red: 0.85, green: 1.0, blue: 0.38, alpha: 1.0)
            ]
            let ns = label as NSString
            let sz = ns.size(withAttributes: attrs)
            ns.draw(at: CGPoint(x: rect.maxX - sz.width - 4, y: rect.minY + (barH - sz.height) * 0.5), withAttributes: attrs)
        }
        ctx.restoreGState()
    }

    private func drawSquareTint(ctx: CGContext, sqName: String, left: CGFloat, top: CGFloat, bw: CGFloat, bh: CGFloat, alpha: CGFloat) {
        let sq = ChessPosition.parseSquare(sqName)
        guard sq >= 0 else { return }
        let vis = ChessPosition.squareToVisualIndex(sq, orientation: orientation)
        let col = CGFloat(vis % 8)
        let row = CGFloat(vis / 8)
        let cw = bw / 8.0
        let ch = bh / 8.0
        ctx.saveGState()
        ctx.setFillColor(UIColor(red: 0.96, green: 0.27, blue: 0.31, alpha: alpha).cgColor)
        ctx.fill(CGRect(x: left + col * cw, y: top + row * ch, width: cw, height: ch))
        ctx.restoreGState()
    }

    private func squareCenter(_ sqName: String, left: CGFloat, top: CGFloat, bw: CGFloat, bh: CGFloat) -> CGPoint? {
        let sq = ChessPosition.parseSquare(sqName)
        guard sq >= 0 else { return nil }
        let vis = ChessPosition.squareToVisualIndex(sq, orientation: orientation)
        let col = CGFloat(vis % 8)
        let row = CGFloat(vis / 8)
        return CGPoint(x: left + (col + 0.5) * (bw / 8.0), y: top + (row + 0.5) * (bh / 8.0))
    }
}
