import UIKit

/// Draws the ghost hand skeletons, the cursor, and progress rings for dwell-click and the palm launcher.
final class HandOverlayView: UIView {
    private let bones = CAShapeLayer()
    private let dots = CAShapeLayer()
    private let cursor = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let palmRing = CAShapeLayer()
    var showSkeleton = true

    private static let chains: [[Joint]] = [
        [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip],
        [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
        [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip],
        [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip],
        [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip],
        [.indexMCP, .middleMCP, .ringMCP, .littleMCP],
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        bones.strokeColor = UIColor(red: 0.85, green: 0.9, blue: 1, alpha: 0.55).cgColor
        bones.fillColor = nil
        bones.lineWidth = 3
        bones.lineCap = .round; bones.lineJoin = .round
        dots.fillColor = UIColor.white.cgColor
        cursor.fillColor = nil
        cursor.lineWidth = 3
        for l in [ring, palmRing] {
            l.fillColor = nil
            l.strokeColor = Theme.accent.cgColor
            l.lineCap = .round
        }
        ring.lineWidth = 5
        palmRing.lineWidth = 6
        for l in [bones, dots, palmRing, cursor, ring] { layer.addSublayer(l) }
        CATransaction.setDisableActions(true)
    }
    required init?(coder: NSCoder) { fatalError() }

    struct State {
        var hands: [TrackedHand] = []
        var cursor: CGPoint?
        var pointing = false
        var pinching = false
        var hot = false
        var dwell: CGFloat = 0
        var palm: (CGPoint, CGFloat, CGFloat)?   // center, radius, progress
    }

    func render(_ s: State) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let bp = UIBezierPath(), dp = UIBezierPath()
        if showSkeleton {
            for h in s.hands {
                for chain in Self.chains {
                    let pts = chain.compactMap { h.p($0) }
                    guard pts.count > 1 else { continue }
                    bp.move(to: pts[0]); pts.dropFirst().forEach { bp.addLine(to: $0) }
                }
                for p in h.joints.values { dp.append(UIBezierPath(arcCenter: p, radius: 3, startAngle: 0, endAngle: .pi * 2, clockwise: true)) }
            }
        }
        bones.path = bp.cgPath
        dots.path = dp.cgPath

        if let c = s.cursor {
            let r: CGFloat = s.pinching ? 10 : s.pointing ? 12 : 16
            cursor.path = UIBezierPath(arcCenter: c, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
            cursor.strokeColor = (s.hot || s.pinching ? Theme.accent : UIColor.white).cgColor
            cursor.fillColor = s.pinching ? Theme.accent.withAlphaComponent(0.9).cgColor : nil
            ring.path = s.dwell > 0.03
                ? UIBezierPath(arcCenter: c, radius: 24, startAngle: -.pi / 2, endAngle: -.pi / 2 + .pi * 2 * min(1, s.dwell), clockwise: true).cgPath
                : nil
        } else {
            cursor.path = nil; ring.path = nil
        }

        if let (c, r, prog) = s.palm, prog > 0.05 {
            palmRing.path = UIBezierPath(arcCenter: c, radius: r, startAngle: -.pi / 2, endAngle: -.pi / 2 + .pi * 2 * min(1, prog), clockwise: true).cgPath
        } else {
            palmRing.path = nil
        }
    }
}
