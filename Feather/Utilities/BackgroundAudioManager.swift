//
//  BackgroundAudioManager.swift
//  Feather
//
//  Created by Nagata Asami on 12/10/25.
//

#if !targetEnvironment(macCatalyst)

import AVFoundation

class BackgroundAudioManager {
	static let shared = BackgroundAudioManager()
	private let _engine = AVAudioEngine()
	private var _hasSource = false
	
	private init() {}
	
	func start() {
		// Every download asks for this.
		guard !_engine.isRunning else { return }
		do {
			let session = AVAudioSession.sharedInstance()
			
			try session.setCategory(.playback, options: [.mixWithOthers])
			try session.setActive(true)
			if !_hasSource {
				let silence = AVAudioSourceNode { _, _, _, audioBufferList -> OSStatus in
					for buffer in UnsafeMutableAudioBufferListPointer(audioBufferList) {
						memset(buffer.mData, 0, Int(buffer.mDataByteSize))
					}
					return noErr
				}
				_engine.attach(silence)
				_engine.connect(silence, to: _engine.mainMixerNode, format: nil)
				_hasSource = true
			}
			try _engine.start()
		} catch {
			print("failed to start engine:", error)
		}
	}
	
	func stop() {
		_engine.stop()
		try? AVAudioSession.sharedInstance().setActive(false)
	}
}

#endif
