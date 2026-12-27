//
//  UIImage+AppleTV.swift
//  Feather
//

import CoreGraphics
import ObjectiveC
import UIKit

extension UIImage {
	private static let _wideKey = UnsafeRawPointer(UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1))
	
	static var unknownAppleTVIcon: UIImage {
		(UIImage(named: "App_Unknown") ?? UIImage()).appleTVIcon
	}
	
	/// This as a small 5:3 icon, for `appleTVIconStyle`. It's drawn once and kept with
	/// the image, as blurring it on screen would be done again for every frame that moves.
	var appleTVIcon: UIImage {
		if let known = objc_getAssociatedObject(self, Self._wideKey) as? UIImage { return known }
		
		let icon = cgImage.flatMap(AppleTVIconDrawing.draw).map { UIImage(cgImage: $0) } ?? self
		if icon !== self {
			objc_setAssociatedObject(self, Self._wideKey, icon, .OBJC_ASSOCIATION_RETAIN)
		}
		return icon
	}
}
