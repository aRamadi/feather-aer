//
//  AppleTVIconDrawing.swift
//  Feather
//

import Accelerate
import CoreGraphics

/// Apple TV icons are 5:3. Others are shown whole, over a blurred copy of themselves.
enum AppleTVIconDrawing {
	// Enough for the largest place it's shown, at 3x.
	private static let _width = 400, _height = 240
	
	static func draw(_ image: CGImage) -> CGImage? {
		guard image.width > 0, image.height > 0, let context = _context(_width, _height) else { return nil }
		
		if !_isWide(image), let blurred = _blurred(image) {
			context.draw(blurred, in: CGRect(x: 0, y: 0, width: _width, height: _height))
		}
		
		context.draw(image, in: _frame(of: image, width: _width, height: _height, fills: _isWide(image)))
		return context.makeImage()
	}
	
	private static func _blurred(_ image: CGImage) -> CGImage? {
		// It's quicker on a small copy, and looks the same.
		let width = 100, height = 60
		guard let source = _context(width, height), let result = _context(width, height) else { return nil }
		source.draw(image, in: _frame(of: image, width: width, height: height, fills: true))
		
		var from = vImage_Buffer(data: source.data, height: 60, width: 100, rowBytes: source.bytesPerRow)
		var to = vImage_Buffer(data: result.data, height: 60, width: 100, rowBytes: result.bytesPerRow)
		let error = vImageTentConvolve_ARGB8888(&from, &to, nil, 0, 0, 25, 25, nil, vImage_Flags(kvImageEdgeExtend))
		return error == kvImageNoError ? result.makeImage() : nil
	}
	
	private static func _isWide(_ image: CGImage) -> Bool {
		abs(CGFloat(image.width) / CGFloat(image.height) - 5 / 3) < 0.05
	}
	
	private static func _frame(of image: CGImage, width: Int, height: Int, fills: Bool) -> CGRect {
		let across = CGFloat(width) / CGFloat(image.width), down = CGFloat(height) / CGFloat(image.height)
		let scale = fills ? max(across, down) : min(across, down)
		let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
		return CGRect(x: (CGFloat(width) - size.width) / 2, y: (CGFloat(height) - size.height) / 2, width: size.width, height: size.height)
	}
	
	private static func _context(_ width: Int, _ height: Int) -> CGContext? {
		guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
		let context = CGContext(
			data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
			space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
		)
		context?.interpolationQuality = .high
		return context
	}
}
