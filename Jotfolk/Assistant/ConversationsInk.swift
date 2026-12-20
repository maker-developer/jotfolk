import SwiftUI
import JotfolkDesign

/// Before the first conversation: a bubble with a few lines written, a reply on its way (the
/// three dots of someone typing), a pencil left on the table and a sprig, in the same ink and
/// watercolor as the other quiet pictures (`InkScene`).
extension InkScene {
    static let chat: InkScene = {
        // The first bubble, four degrees to the left, its tail at the bottom left.
        var question = Path()
        question.move(to: CGPoint(x: 72, y: 54))
        question.addLine(to: CGPoint(x: 164, y: 54))
        question.addQuadCurve(to: CGPoint(x: 178, y: 68), control: CGPoint(x: 178, y: 54))
        question.addLine(to: CGPoint(x: 178, y: 120))
        question.addQuadCurve(to: CGPoint(x: 164, y: 134), control: CGPoint(x: 178, y: 134))
        question.addLine(to: CGPoint(x: 102, y: 134))
        question.addLine(to: CGPoint(x: 76, y: 156))
        question.addLine(to: CGPoint(x: 84, y: 134))
        question.addLine(to: CGPoint(x: 72, y: 134))
        question.addQuadCurve(to: CGPoint(x: 58, y: 120), control: CGPoint(x: 58, y: 134))
        question.addLine(to: CGPoint(x: 58, y: 68))
        question.addQuadCurve(to: CGPoint(x: 72, y: 54), control: CGPoint(x: 58, y: 54))
        question.closeSubpath()
        // Its words: two lines, and a third only begun.
        question.move(to: CGPoint(x: 76, y: 80))
        question.addLine(to: CGPoint(x: 156, y: 80))
        question.move(to: CGPoint(x: 76, y: 98))
        question.addLine(to: CGPoint(x: 146, y: 98))
        var begun = Path()
        begun.move(to: CGPoint(x: 76, y: 116))
        begun.addLine(to: CGPoint(x: 124, y: 116))
        let questionTilt = inkTurn(-4, about: CGPoint(x: 118, y: 94))

        // The reply, five degrees to the right, its tail at the bottom right.
        var reply = Path()
        reply.move(to: CGPoint(x: 200, y: 114))
        reply.addLine(to: CGPoint(x: 262, y: 114))
        reply.addQuadCurve(to: CGPoint(x: 276, y: 128), control: CGPoint(x: 276, y: 114))
        reply.addLine(to: CGPoint(x: 276, y: 156))
        reply.addQuadCurve(to: CGPoint(x: 262, y: 170), control: CGPoint(x: 276, y: 170))
        reply.addLine(to: CGPoint(x: 258, y: 170))
        reply.addLine(to: CGPoint(x: 266, y: 190))
        reply.addLine(to: CGPoint(x: 240, y: 170))
        reply.addLine(to: CGPoint(x: 200, y: 170))
        reply.addQuadCurve(to: CGPoint(x: 186, y: 156), control: CGPoint(x: 186, y: 170))
        reply.addLine(to: CGPoint(x: 186, y: 128))
        reply.addQuadCurve(to: CGPoint(x: 200, y: 114), control: CGPoint(x: 186, y: 114))
        reply.closeSubpath()
        // Someone typing.
        var typing = Path()
        for x in [213.0, 231.0, 249.0] {
            typing.addEllipse(in: CGRect(x: x - 4, y: 138, width: 8, height: 8))
        }
        let replyTilt = inkTurn(5, about: CGPoint(x: 231, y: 142))

        var path = Path()
        // The ground.
        path.move(to: CGPoint(x: 36, y: 214))
        path.addCurve(to: CGPoint(x: 290, y: 213), control1: CGPoint(x: 120, y: 212), control2: CGPoint(x: 220, y: 215))
        // A pencil lying on it: its two sides, the band, the end and the point.
        path.move(to: CGPoint(x: 128, y: 204))
        path.addLine(to: CGPoint(x: 196, y: 198))
        path.move(to: CGPoint(x: 129, y: 212))
        path.addLine(to: CGPoint(x: 197, y: 206))
        path.move(to: CGPoint(x: 128, y: 204))
        path.addLine(to: CGPoint(x: 129, y: 212))
        path.move(to: CGPoint(x: 139, y: 203))
        path.addLine(to: CGPoint(x: 140, y: 211))
        path.move(to: CGPoint(x: 196, y: 198))
        path.addLine(to: CGPoint(x: 213, y: 202.5))
        path.addLine(to: CGPoint(x: 197, y: 206))
        // A sprig by the ground.
        path.move(to: CGPoint(x: 44, y: 214))
        path.addCurve(to: CGPoint(x: 46, y: 168), control1: CGPoint(x: 42, y: 196), control2: CGPoint(x: 42, y: 182))
        path.move(to: CGPoint(x: 44, y: 194))
        path.addCurve(to: CGPoint(x: 24, y: 176), control1: CGPoint(x: 32, y: 193), control2: CGPoint(x: 24, y: 186))
        path.addCurve(to: CGPoint(x: 44, y: 194), control1: CGPoint(x: 36, y: 176), control2: CGPoint(x: 44, y: 184))
        path.closeSubpath()
        path.move(to: CGPoint(x: 45, y: 182))
        path.addCurve(to: CGPoint(x: 64, y: 160), control1: CGPoint(x: 58, y: 180), control2: CGPoint(x: 66, y: 170))
        path.addCurve(to: CGPoint(x: 45, y: 182), control1: CGPoint(x: 54, y: 161), control2: CGPoint(x: 45, y: 172))
        path.closeSubpath()
        // Specks.
        path.move(to: CGPoint(x: 208, y: 64))
        path.addLine(to: CGPoint(x: 208, y: 76))
        path.move(to: CGPoint(x: 202, y: 70))
        path.addLine(to: CGPoint(x: 214, y: 70))
        path.addEllipse(in: CGRect(x: 282.5, y: 84.5, width: 7, height: 7))
        path.addPath(question.applying(questionTilt))
        path.addPath(reply.applying(replyTilt))

        let wobble: [CGFloat] = [0.07, -0.05, 0.09, -0.08, 0.03, 0.1, -0.06, 0.02, -0.09, 0.05]
        let calm: [CGFloat] = [-0.04, 0.06, -0.02, 0.08, -0.07, 0.04, 0.07, -0.05, 0.03, -0.06]
        return InkScene(
            grid: CGSize(width: 320, height: 240),
            ground: 214,
            patches: [
                Patch(paint: .sky,
                      base: inkBlob(CGPoint(x: 116, y: 96), 50, 30, wobble),
                      inner: inkBlob(CGPoint(x: 112, y: 92), 28, 16, calm)),
                Patch(paint: .peach,
                      base: inkBlob(CGPoint(x: 233, y: 144), 36, 22, calm),
                      inner: inkBlob(CGPoint(x: 231, y: 142), 18, 11, wobble)),
                Patch(paint: .sage,
                      base: inkBlob(CGPoint(x: 44, y: 182), 18, 20, wobble),
                      inner: inkBlob(CGPoint(x: 44, y: 180), 9, 10, calm)),
                Patch(paint: .honey,
                      base: inkBlob(CGPoint(x: 168, y: 206), 34, 9, calm),
                      inner: inkBlob(CGPoint(x: 164, y: 205), 18, 5, wobble)),
            ],
            lines: path,
            dashed: begun.applying(questionTilt),
            dots: typing.applying(replyTilt)
        )
    }()
}
