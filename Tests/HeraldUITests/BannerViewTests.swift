#if os(iOS)
import HeraldSDK
import SwiftUI
import XCTest
@testable import HeraldUI

@MainActor
final class BannerViewTests: XCTestCase {
    /// With no banner for the placement the view takes no space, whatever `height` asks for.
    func testEmptyPlacementCollapsesToZeroHeight() {
        for height in [nil, 100] as [CGFloat?] {
            let host = UIHostingController(rootView: BannerView(placement: "home_top", height: height))
            let size = host.sizeThatFits(in: CGSize(width: 390, height: 800))
            XCTAssertEqual(size.height, 0, "height \(String(describing: height))")
        }
    }
}
#endif
