//
//  ConnectShapeOutline.swift
//  URnetwork
//
//  The connect shape's silhouette as a shape: the globe mask's own path
//  (Assets.xcassets/Icons/ur.symbols.globe.imageset/ur.symbols.globe.svg), a
//  32 by 32 stepped outline with rounded steps, scaled to fit the rect as the
//  mask's image is (aspect fit, centered). The connect screen strokes it for
//  the shape's hairline under the light appearance (owner, 2026-12-07: "i
//  thought you were putting a light gray outline around the connect shape on
//  the connect screen?"): the outer edge alone, never the button's circle or
//  its ring gap inside.
//

import SwiftUI

struct ConnectShapeOutline: Shape {

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 32
        let originX = rect.midX - 16 * scale
        let originY = rect.midY - 16 * scale
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: originX + x * scale, y: originY + y * scale)
        }
        var path = Path()
        path.move(to: point(30, 8))
        path.addCurve(to: point(28, 6), control1: point(28.8955, 8), control2: point(28, 7.10453))
        path.addCurve(to: point(26, 4), control1: point(28, 4.89547), control2: point(27.1045, 4))
        path.addCurve(to: point(24, 2), control1: point(24.8955, 4), control2: point(24, 3.10453))
        path.addCurve(to: point(22, 0), control1: point(24, 0.895469), control2: point(23.1045, 0))
        path.addLine(to: point(10, 0))
        path.addCurve(to: point(8, 2), control1: point(8.89547, 0), control2: point(8, 0.895469))
        path.addCurve(to: point(6, 4), control1: point(8, 3.10453), control2: point(7.10453, 4))
        path.addCurve(to: point(4, 6), control1: point(4.89547, 4), control2: point(4, 4.89547))
        path.addCurve(to: point(2, 8), control1: point(4, 7.10453), control2: point(3.10453, 8))
        path.addCurve(to: point(0, 10), control1: point(0.895469, 8), control2: point(0, 8.89547))
        path.addLine(to: point(0, 22))
        path.addCurve(to: point(2, 24), control1: point(0, 23.1045), control2: point(0.895469, 24))
        path.addCurve(to: point(4, 26), control1: point(3.10453, 24), control2: point(4, 24.8955))
        path.addCurve(to: point(6, 28), control1: point(4, 27.1045), control2: point(4.89547, 28))
        path.addCurve(to: point(8, 30), control1: point(7.10453, 28), control2: point(8, 28.8955))
        path.addCurve(to: point(10, 32), control1: point(8, 31.1045), control2: point(8.89547, 32))
        path.addLine(to: point(22, 32))
        path.addCurve(to: point(24, 30), control1: point(23.1045, 32), control2: point(24, 31.1045))
        path.addCurve(to: point(26, 28), control1: point(24, 28.8955), control2: point(24.8955, 28))
        path.addCurve(to: point(28, 26), control1: point(27.1045, 28), control2: point(28, 27.1045))
        path.addCurve(to: point(30, 24), control1: point(28, 24.8955), control2: point(28.8955, 24))
        path.addCurve(to: point(32, 22), control1: point(31.1045, 24), control2: point(32, 23.1045))
        path.addLine(to: point(32, 10))
        path.addCurve(to: point(30, 8), control1: point(32, 8.89547), control2: point(31.1045, 8))
        path.closeSubpath()
        return path
    }
}
