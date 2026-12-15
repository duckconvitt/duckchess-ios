import CoreGraphics
import UIKit

/// Renders crisp vector chess pieces in CoreGraphics (used by PiP mini-board & preview).
enum PieceVectorRenderer {
    static func drawPiece(_ piece: Character, in rect: CGRect, context: CGContext) {
        let isWhite = piece.isUppercase
        let fillColor = isWhite ? UIColor.white.cgColor : UIColor(red: 0.22, green: 0.21, blue: 0.20, alpha: 1.0).cgColor
        let strokeColor = isWhite ? UIColor(red: 0.15, green: 0.14, blue: 0.13, alpha: 1.0).cgColor : UIColor(red: 0.85, green: 0.84, blue: 0.80, alpha: 1.0).cgColor

        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / 45.0, y: rect.height / 45.0)
        context.setFillColor(fillColor)
        context.setStrokeColor(strokeColor)
        context.setLineWidth(1.8)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let path = CGMutablePath()
        switch piece.lowercased() {
        case "p":
            path.addEllipse(in: CGRect(x: 17.5, y: 9.0, width: 10.0, height: 10.0))
            path.move(to: CGPoint(x: 13.5, y: 38.0))
            path.addLine(to: CGPoint(x: 31.5, y: 38.0))
            path.addQuadCurve(to: CGPoint(x: 25.0, y: 20.0), control: CGPoint(x: 30.0, y: 26.0))
            path.addLine(to: CGPoint(x: 20.0, y: 20.0))
            path.addQuadCurve(to: CGPoint(x: 13.5, y: 38.0), control: CGPoint(x: 15.0, y: 26.0))
            path.closeSubpath()
        case "r":
            path.addRect(CGRect(x: 11.0, y: 34.0, width: 23.0, height: 5.0))
            path.addRect(CGRect(x: 14.5, y: 17.0, width: 16.0, height: 17.0))
            path.addRect(CGRect(x: 11.5, y: 10.0, width: 22.0, height: 7.0))
        case "n":
            path.addRect(CGRect(x: 12.0, y: 34.0, width: 21.0, height: 5.0))
            path.move(to: CGPoint(x: 15.0, y: 34.0))
            path.addCurve(to: CGPoint(x: 14.0, y: 16.0), control1: CGPoint(x: 14.0, y: 24.0), control2: CGPoint(x: 12.0, y: 21.0))
            path.addLine(to: CGPoint(x: 23.0, y: 9.5))
            path.addCurve(to: CGPoint(x: 32.0, y: 34.0), control1: CGPoint(x: 33.0, y: 12.0), control2: CGPoint(x: 34.0, y: 25.0))
            path.closeSubpath()
        case "b":
            path.addRect(CGRect(x: 12.0, y: 34.0, width: 21.0, height: 5.0))
            path.addEllipse(in: CGRect(x: 20.0, y: 7.0, width: 5.0, height: 5.0))
            path.addEllipse(in: CGRect(x: 14.5, y: 13.0, width: 16.0, height: 21.0))
        case "q":
            path.addRect(CGRect(x: 11.5, y: 34.0, width: 22.0, height: 5.0))
            path.move(to: CGPoint(x: 13.0, y: 34.0))
            path.addLine(to: CGPoint(x: 8.0, y: 14.0))
            path.addLine(to: CGPoint(x: 16.0, y: 23.0))
            path.addLine(to: CGPoint(x: 22.5, y: 10.0))
            path.addLine(to: CGPoint(x: 29.0, y: 23.0))
            path.addLine(to: CGPoint(x: 37.0, y: 14.0))
            path.addLine(to: CGPoint(x: 32.0, y: 34.0))
            path.closeSubpath()
        default: // k
            path.addRect(CGRect(x: 11.5, y: 34.0, width: 22.0, height: 5.0))
            path.addRoundedRect(in: CGRect(x: 12.5, y: 16.0, width: 20.0, height: 18.0), cornerWidth: 6.0, cornerHeight: 6.0)
            path.move(to: CGPoint(x: 22.5, y: 7.0))
            path.addLine(to: CGPoint(x: 22.5, y: 15.0))
            path.move(to: CGPoint(x: 18.5, y: 10.5))
            path.addLine(to: CGPoint(x: 26.5, y: 10.5))
        }

        context.addPath(path)
        context.drawPath(using: .fillStroke)
        context.restoreGState()
    }
}
