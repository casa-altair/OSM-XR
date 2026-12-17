import UIKit

enum Homography {
    /// Transform that maps a view of `size` (anchor point at its top-left) onto the screen quad
    /// tl, tr, br, bl. Returns nil for degenerate quads.
    static func transform(size: CGSize, tl: CGPoint, tr: CGPoint, br: CGPoint, bl: CGPoint) -> CATransform3D? {
        let (x0, y0, x1, y1) = (Double(tl.x), Double(tl.y), Double(tr.x), Double(tr.y))
        let (x2, y2, x3, y3) = (Double(br.x), Double(br.y), Double(bl.x), Double(bl.y))
        let dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3
        let dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3
        let den = dx1 * dy2 - dx2 * dy1
        guard abs(den) > 1e-9, size.width > 0, size.height > 0 else { return nil }
        let g = (dx3 * dy2 - dx2 * dy3) / den
        let h = (dx1 * dy3 - dx3 * dy1) / den
        let a = x1 - x0 + g * x1, b = x3 - x0 + h * x3, c = x0
        let d = y1 - y0 + g * y1, e = y3 - y0 + h * y3, f = y0
        let w = Double(size.width), ht = Double(size.height)

        var t = CATransform3DIdentity
        t.m11 = CGFloat(a / w); t.m12 = CGFloat(d / w); t.m13 = 0; t.m14 = CGFloat(g / w)
        t.m21 = CGFloat(b / ht); t.m22 = CGFloat(e / ht); t.m23 = 0; t.m24 = CGFloat(h / ht)
        t.m31 = 0; t.m32 = 0; t.m33 = 1; t.m34 = 0
        t.m41 = CGFloat(c); t.m42 = CGFloat(f); t.m43 = 0; t.m44 = 1
        return t
    }
}
