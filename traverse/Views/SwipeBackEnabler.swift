//
//  SwipeBackEnabler.swift
//  traverse
//
//  The main screens hide the system navigation bar (the sticky quick-glance
//  headers replace it), and hiding the bar also disables UIKit's interactive
//  pop gesture — which broke swipe-back on every pushed screen (All Solves,
//  Mistake Analysis, Settings, profiles...).
//
//  Re-enabling the pop gesture app-wide restores the swipe. The delegate
//  guard keeps the gesture from popping the root view controller.
//

import UIKit

extension UINavigationController: UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let popGesture = interactivePopGestureRecognizer,
              gestureRecognizer === popGesture else {
            return true
        }
        // Only pop when there is actually something to pop back to, and not
        // while a sheet/modal presentation is in charge of the screen.
        return viewControllers.count > 1 && presentedViewController == nil
    }
}
