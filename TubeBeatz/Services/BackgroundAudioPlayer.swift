//
//  BackgroundAudioPlayer.swift
//  TubeBeatz
//
//  Created by Pheak Pheasa on 7/3/25.
//

import SwiftUI
import AVFoundation

class BackgroundAudioPlayer {
	static let shared = BackgroundAudioPlayer()
	private var player: AVPlayer?
	
	func play(from urlString: String) {
		guard let url = URL(string: urlString) else { return }
		
		do {
			try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
			try AVAudioSession.sharedInstance().setActive(true)
			
			player = AVPlayer(url: url)
			player?.play()
		} catch {
			print("Audio session error: \(error)")
		}
	}
	
	func stop() {
		player?.pause()
	}
}
