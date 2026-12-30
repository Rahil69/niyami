//
//  MapCard.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI
import UIKit
import Observation

/// How far the card is pulled down: 0 covers the map, 1 shows it. Its own object
/// so only the views that read it redraw while a finger is moving.
@MainActor
@Observable
final class MapCardProgress {
    var value: CGFloat = 0
}

/// A page that scrolls as usual, and pulls down from its top like a card to
/// uncover whatever is behind it. Touches above the card go to what's behind.
struct MapCard<Content: View>: UIViewControllerRepresentable {
    @Binding var isOpen: Bool
    /// How much of the card stays on screen when it's down.
    let peek: CGFloat
    let progress: MapCardProgress
    @ViewBuilder let content: Content

    func makeUIViewController(context: Context) -> MapCardController {
        let controller = MapCardController(content: AnyView(content), peek: peek, isOpen: isOpen)
        controller.onProgress = { progress.value = $0 }
        return controller
    }

    func updateUIViewController(_ controller: MapCardController, context: Context) {
        controller.onOpenChange = { isOpen = $0 }
        withTransaction(context.transaction) { controller.host.rootView = AnyView(content) }
        controller.setPeek(peek)
        controller.setOpen(isOpen)
    }
}

final class MapCardController: UIViewController, UIScrollViewDelegate {
    let host: UIHostingController<AnyView>
    var onProgress: (CGFloat) -> Void = { _ in }
    var onOpenChange: (Bool) -> Void = { _ in }

    private let scroll = CardScrollView()
    private let backdrop = CardBackdrop()
    private var peek: CGFloat
    private var isOpen: Bool
    private var laidOutReveal: CGFloat?
    private var dragStart: CGFloat = 0
    private var gap: NSLayoutConstraint?

    /// How far down the card goes: the clear gap above it in the scroll content.
    /// Scrolled to 0 the map shows; scrolled to `reveal` the card covers it.
    private var reveal: CGFloat { max(scroll.bounds.height - peek, 0) }
    private var restingOffset: CGPoint { CGPoint(x: 0, y: isOpen ? 0 : reveal) }

    init(content: AnyView, peek: CGFloat, isOpen: Bool) {
        host = UIHostingController(rootView: content)
        self.peek = peek
        self.isOpen = isOpen
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() { view = scroll }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.delegate = self
        scroll.backgroundColor = .clear
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.scrollsToTop = false
        scroll.addSubview(backdrop)

        host.safeAreaRegions = []
        host.sizingOptions = .intrinsicContentSize
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        scroll.addSubview(host.view)
        host.didMove(toParent: self)
        let gap = host.view.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor)
        self.gap = gap
        NSLayoutConstraint.activate([
            gap,
            host.view.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            host.view.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            host.view.heightAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.heightAnchor),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if laidOutReveal != reveal {
            laidOutReveal = reveal
            gap?.constant = reveal
            scroll.cardTop = reveal
            scroll.layoutIfNeeded()
            scroll.contentOffset = restingOffset
        }
        backdrop.layOut(top: reveal, width: scroll.bounds.width, page: scroll.bounds.height,
                        content: host.view.frame.height)
    }

    func setPeek(_ value: CGFloat) {
        guard value != peek else { return }
        peek = value
        scroll.setNeedsLayout()
    }

    func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        guard laidOutReveal != nil else { return }
        scroll.setContentOffset(restingOffset, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: UIScrollViewDelegate

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let pulled = max(reveal - scrollView.contentOffset.y, 0)
        backdrop.setPulled(pulled)
        onProgress(reveal > 0 ? min(pulled / reveal, 1) : 0)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        dragStart = scrollView.contentOffset.y
    }

    /// Settle fully open or fully closed, never in between.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
        let y = scrollView.contentOffset.y
        var open = false
        if target.pointee.y < reveal {
            if dragStart > reveal + 1, y > reveal - 60 {
                open = false            // flicking back up the page stops at its top
            } else if abs(velocity.y) > 0.3 {
                open = velocity.y < 0
            } else {
                open = y < reveal / 2
            }
            target.pointee.y = open ? 0 : reveal
        } else if dragStart < reveal - 1 {
            target.pointee.y = reveal   // closing the card stops at the page's top
        }
        guard open != isOpen else { return }
        isOpen = open
        onOpenChange(open)
    }
}

/// Lets touches above the card fall through to the map.
private final class CardScrollView: UIScrollView {
    var cardTop: CGFloat = 0

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        point.y >= cardTop && super.point(inside: point, with: event)
    }
}

/// The card's face: the app's canvas gradient, square when closed so it reads as
/// a plain page, rounding off as it's pulled down.
private final class CardBackdrop: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        guard let gradient = layer as? CAGradientLayer else { return }
        let foot = UIColor(Theme.canvasDeep).cgColor
        gradient.colors = [UIColor(Theme.canvas).cgColor, foot, foot]
        gradient.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        gradient.shadowColor = UIColor.black.cgColor
        gradient.shadowRadius = 16
        gradient.shadowOffset = CGSize(width: 0, height: -4)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Runs on past the content, so a bounce at the bottom never shows the map.
    func layOut(top: CGFloat, width: CGFloat, page: CGFloat, content: CGFloat) {
        let height = content + page
        guard height > 0 else { return }
        frame = CGRect(x: 0, y: top, width: width, height: height)
        (layer as? CAGradientLayer)?.locations = [0, NSNumber(value: Double(page / height)), 1]
    }

    func setPulled(_ pulled: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.cornerRadius = min(pulled * 0.4, 28)
        layer.shadowOpacity = Float(min(pulled / 80, 1)) * 0.12
        CATransaction.commit()
    }
}
