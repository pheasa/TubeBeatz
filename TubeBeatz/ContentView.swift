//
//  ContentView.swift
//  TubeBeatz
//
//  Created by Pheak Pheasa on 7/3/25.
//
import SwiftUI
import UniformTypeIdentifiers
import AVFoundation
import MediaPlayer
import UIKit

// MARK: - Models
struct YouTubeResponse: Codable {
	let link: String
	let title: String
	let filesize: Int
	let progress: Int
	let duration: Double
	let status: String
	let msg: String
}

struct DownloadedTrack: Identifiable, Codable {
	let id = UUID()
	let title: String
	let filename: String
	let fileURL: URL
	let duration: Double
	let downloadDate: Date
	
	enum CodingKeys: String, CodingKey {
		case title, filename, duration, downloadDate
	}
	
	init(title: String, filename: String, fileURL: URL, duration: Double) {
		self.title = title
		self.filename = filename
		self.fileURL = fileURL
		self.duration = duration
		self.downloadDate = Date()
	}
	
	init(from decoder: Decoder) throws {
		let container = try decoder.container(keyedBy: CodingKeys.self)
		title = try container.decode(String.self, forKey: .title)
		filename = try container.decode(String.self, forKey: .filename)
		duration = try container.decode(Double.self, forKey: .duration)
		downloadDate = try container.decode(Date.self, forKey: .downloadDate)
		
		let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
		fileURL = documentsPath.appendingPathComponent(filename)
	}
	
	func encode(to encoder: Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(title, forKey: .title)
		try container.encode(filename, forKey: .filename)
		try container.encode(duration, forKey: .duration)
		try container.encode(downloadDate, forKey: .downloadDate)
	}
}

// MARK: - Audio Player Manager
class AudioPlayerManager: NSObject, ObservableObject, AVAudioPlayerDelegate {
	@Published var isPlaying = false
	@Published var currentTrack: DownloadedTrack?
	@Published var currentTime: Double = 0
	@Published var duration: Double = 0
	@Published var tracks: [DownloadedTrack] = []
	@Published var currentTrackIndex = 0
	
	private var audioPlayer: AVAudioPlayer?
	private var timer: Timer?
	
	override init() {
		super.init()
		setupAudioSession()
		setupRemoteTransportControls()
		loadTracks()
	}
	
	private func setupAudioSession() {
		do {
			try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
			try AVAudioSession.sharedInstance().setActive(true)
		} catch {
			print("Failed to set up audio session: \(error)")
		}
	}
	
	private func setupRemoteTransportControls() {
		let commandCenter = MPRemoteCommandCenter.shared()
		
		commandCenter.playCommand.addTarget { [weak self] _ in
			self?.resumePlayback()
			return .success
		}
		
		commandCenter.pauseCommand.addTarget { [weak self] _ in
			self?.pausePlayback()
			return .success
		}
		
		commandCenter.nextTrackCommand.addTarget { [weak self] _ in
			self?.nextTrack()
			return .success
		}
		
		commandCenter.previousTrackCommand.addTarget { [weak self] _ in
			self?.previousTrack()
			return .success
		}
		
		// Add support for scrubbing/seek bar on lock screen
		MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = true
		MPRemoteCommandCenter.shared().changePlaybackPositionCommand.addTarget { [weak self] event in
			guard let self,
				  let player = self.audioPlayer,
				  let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
				return .commandFailed
			}
			
			player.currentTime = positionEvent.positionTime
			self.currentTime = positionEvent.positionTime
			self.updateNowPlayingInfo()
			return .success
		}
	}
	
	func playTrack(_ track: DownloadedTrack) {
		do {
			audioPlayer = try AVAudioPlayer(contentsOf: track.fileURL)
			audioPlayer?.delegate = self
			audioPlayer?.prepareToPlay()
			audioPlayer?.play()
			
			currentTrack = track
			duration = audioPlayer?.duration ?? 0
			isPlaying = true
			
			if let index = tracks.firstIndex(where: { $0.id == track.id }) {
				currentTrackIndex = index
			}
			
			updateNowPlayingInfo()
			startTimer()
		} catch {
			print("Error playing track: \(error)")
		}
	}
	
	func pausePlayback() {
		audioPlayer?.pause()
		isPlaying = false
		stopTimer()
	}
	
	func resumePlayback() {
		audioPlayer?.play()
		isPlaying = true
		startTimer()
	}
	
	func stopPlayback() {
		audioPlayer?.stop()
		isPlaying = false
		currentTime = 0
		stopTimer()
	}
	
	func nextTrack() {
		guard !tracks.isEmpty else { return }
		currentTrackIndex = (currentTrackIndex + 1) % tracks.count
		playTrack(tracks[currentTrackIndex])
	}
	
	func previousTrack() {
		guard !tracks.isEmpty else { return }
		currentTrackIndex = (currentTrackIndex - 1 + tracks.count) % tracks.count
		playTrack(tracks[currentTrackIndex])
	}
	
	func seek(to time: Double) {
		audioPlayer?.currentTime = time
		currentTime = time
		updateNowPlayingInfo()
	}
	
	private func startTimer() {
		timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
			self?.updateCurrentTime()
		}
	}
	
	private func stopTimer() {
		timer?.invalidate()
		timer = nil
	}
	
	private func updateCurrentTime() {
		currentTime = audioPlayer?.currentTime ?? 0
		updateNowPlayingInfo()
	}
	
	private func updateNowPlayingInfo() {
		guard let track = currentTrack else { return }
		
		var nowPlayingInfo = [String: Any]()
		nowPlayingInfo[MPMediaItemPropertyTitle] = track.title
		nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = duration
		nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
		
		MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
	}
	
	// MARK: - AVAudioPlayerDelegate
	func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
		if flag {
			nextTrack() // Auto-play next track
		}
	}
	
	// MARK: - Track Management
	func addTrack(_ track: DownloadedTrack) {
		tracks.append(track)
		saveTracks()
	}
	
	func deleteTrack(_ track: DownloadedTrack) {
		// Stop playback if this track is currently playing
		if currentTrack?.id == track.id {
			stopPlayback()
		}
		
		// Delete file
		try? FileManager.default.removeItem(at: track.fileURL)
		
		// Remove from tracks array
		tracks.removeAll { $0.id == track.id }
		
		// Update current track index
		if currentTrackIndex >= tracks.count {
			currentTrackIndex = max(0, tracks.count - 1)
		}
		
		saveTracks()
	}
	
	private func saveTracks() {
		if let encoded = try? JSONEncoder().encode(tracks) {
			UserDefaults.standard.set(encoded, forKey: "savedTracks")
		}
	}
	
	private func loadTracks() {
		if let data = UserDefaults.standard.data(forKey: "savedTracks"),
		   let decoded = try? JSONDecoder().decode([DownloadedTrack].self, from: data) {
			tracks = decoded.filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
		}
	}
}

// MARK: - Download Manager
class DownloadManager: ObservableObject {
	@Published var isDownloading = false
	@Published var downloadProgress: Double = 0
	@Published var downloadError: String?
	
	private let apiKey = "b7a70ce718msh19d46a93b6985e2p1beb09jsn6e39ae08f138"
	private let apiHost = "youtube-mp36.p.rapidapi.com"
	
	func extractVideoID(from url: String) -> String? {
		// Handle various YouTube URL formats
		let patterns = [
			"(?:youtube\\.com/watch\\?v=|youtu\\.be/|youtube\\.com/embed/)([a-zA-Z0-9_-]{11})",
			"(?:youtube\\.com/watch\\?.*v=)([a-zA-Z0-9_-]{11})"
		]
		
		for pattern in patterns {
			if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
				let range = NSRange(location: 0, length: url.utf16.count)
				if let match = regex.firstMatch(in: url, options: [], range: range) {
					if let idRange = Range(match.range(at: 1), in: url) {
						return String(url[idRange])
					}
				}
			}
		}
		
		return nil
	}
	
	func downloadAudio(from youtubeURL: String, completion: @escaping (DownloadedTrack?) -> Void) {
		guard let videoID = extractVideoID(from: youtubeURL) else {
			DispatchQueue.main.async {
				self.downloadError = "Invalid YouTube URL"
			}
			completion(nil)
			return
		}
		
		DispatchQueue.main.async {
			self.isDownloading = true
			self.downloadProgress = 0
			self.downloadError = nil
		}
		
		// First API call to get download link
		let apiURL = "https://youtube-mp36.p.rapidapi.com/dl?id=\(videoID)"
		
		guard let url = URL(string: apiURL) else {
			DispatchQueue.main.async {
				self.downloadError = "Invalid API URL"
				self.isDownloading = false
			}
			completion(nil)
			return
		}
		
		var request = URLRequest(url: url)
		request.setValue(apiHost, forHTTPHeaderField: "x-rapidapi-host")
		request.setValue(apiKey, forHTTPHeaderField: "x-rapidapi-key")
		
		URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
			if let error = error {
				DispatchQueue.main.async {
					self?.downloadError = "Network error: \(error.localizedDescription)"
					self?.isDownloading = false
				}
				completion(nil)
				return
			}
			
			guard let data = data else {
				DispatchQueue.main.async {
					self?.downloadError = "No data received"
					self?.isDownloading = false
				}
				completion(nil)
				return
			}
			
			do {
				let response = try JSONDecoder().decode(YouTubeResponse.self, from: data)
				
				if response.status == "ok" {
					self?.downloadMP3(from: response.link, title: response.title, duration: response.duration, completion: completion)
				} else {
					DispatchQueue.main.async {
						self?.downloadError = "API Error: \(response.msg)"
						self?.isDownloading = false
					}
					completion(nil)
				}
			} catch {
				DispatchQueue.main.async {
					self?.downloadError = "Failed to parse response: \(error.localizedDescription)"
					self?.isDownloading = false
				}
				completion(nil)
			}
		}.resume()
	}
	
	private func downloadMP3(from downloadURL: String, title: String, duration: Double, completion: @escaping (DownloadedTrack?) -> Void) {
		guard let url = URL(string: downloadURL) else {
			DispatchQueue.main.async {
				self.downloadError = "Invalid download URL"
				self.isDownloading = false
			}
			completion(nil)
			return
		}
		
		let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
		// Create filename with transliteration fallback:
		// Only replace file system forbidden characters:
		let cleanTitle = title.replacingOccurrences(of: "[/\\\\:*?\"<>|]", with: "", options: .regularExpression)
		let filename = "\(cleanTitle).mp3"
		let destinationURL = documentsPath.appendingPathComponent(filename)
		let downloadTask = URLSession.shared.downloadTask(with: url) { [weak self] localURL, response, error in
			if let error = error {
				DispatchQueue.main.async {
					self?.downloadError = "Download failed: \(error.localizedDescription)"
					self?.isDownloading = false
				}
				completion(nil)
				return
			}
			
			guard let localURL = localURL else {
				DispatchQueue.main.async {
					self?.downloadError = "Download failed: No local file"
					self?.isDownloading = false
				}
				completion(nil)
				return
			}
			
			do {
				try FileManager.default.moveItem(at: localURL, to: destinationURL)
				
				let track = DownloadedTrack(
					title: title,
					filename: filename,
					fileURL: destinationURL,
					duration: duration
				)
				
				DispatchQueue.main.async {
					self?.isDownloading = false
					self?.downloadProgress = 1.0
				}
				
				completion(track)
			} catch {
				DispatchQueue.main.async {
					self?.downloadError = "Failed to save file: \(error.localizedDescription)"
					self?.isDownloading = false
				}
				completion(nil)
			}
		}
		
		downloadTask.resume()
	}
}

// MARK: - Main App
struct ContentView: View {
	@StateObject private var audioPlayer = AudioPlayerManager()
	@StateObject private var downloadManager = DownloadManager()
	
	@State private var youtubeURL = ""
	@State private var showingAlert = false
	@State private var alertMessage = ""
	@State private var showFolderPicker = false
	@State private var showFullControls = false
	@State private var autoHideTimer: Timer?
	
	@State private var titleOffset: CGFloat = 0
	@State private var animationDuration: Double = 0
	
	var body: some View {
		NavigationView {
			VStack() {
				// URL Input Section
				VStack(alignment: .leading, spacing: 5) {
					Text("YouTube URL")
						.font(.headline)
					
					TextField("Enter YouTube URL", text: $youtubeURL)
						.textFieldStyle(RoundedBorderTextFieldStyle())
						.autocapitalization(.none)
						.disableAutocorrection(true)
						.padding(.top, 10)
						.padding(.bottom, 10)
					
					Button(action: downloadAudio) {
						HStack {
							if downloadManager.isDownloading {
								ProgressView()
									.scaleEffect(0.8)
								Text("Downloading...")
							} else {
								Image(systemName: "arrow.down.circle.fill")
								Text("Download")
							}
						}
						.frame(maxWidth: .infinity)
						.padding()
						.background(Color.blue)
						.foregroundColor(.white)
						.cornerRadius(10)
					}
					.disabled(youtubeURL.isEmpty || downloadManager.isDownloading)
					
					// Save all button (smaller, below download)
					Button(action: {
						showFolderPicker = true
					}) {
						HStack(spacing: 6) {
							Image(systemName: "folder.badge.plus")
							Text("Save all")
						}
						.font(.subheadline)
						.padding(.horizontal, 16)
						.padding(.vertical, 8)
						.background(Color.green)
						.foregroundColor(.white)
						.cornerRadius(8)
					}
					.disabled(audioPlayer.tracks.isEmpty)
					.sheet(isPresented: $showFolderPicker) {
						FolderPicker(tracks: audioPlayer.tracks)
					}
				}
				.padding()
				.background(Color.gray.opacity(0.1))
				.cornerRadius(10)
				
				// Downloaded Tracks List
				List {
					ForEach(audioPlayer.tracks) { track in
						TrackRow(track: track, audioPlayer: audioPlayer)
					}
					.onDelete(perform: deleteTracks)
				}
				
				// copyright label
				Text("© 2025 TubeBeatz by Pheak Pheasa")
					.font(.footnote)
					.foregroundColor(.gray)
			}
			.padding()
			.navigationTitle("YouTube MP3 Downloader")
			.alert("Download Status", isPresented: $showingAlert) {
				Button("OK") { }
			} message: {
				Text(alertMessage)
			}
			.onChange(of: downloadManager.downloadError) {
				if let error = downloadManager.downloadError {
					alertMessage = error
					showingAlert = true
				}
			}
			.overlay(
				// Current Playing Section as overlay (appears in front)
				VStack {
					Spacer()
					if let currentTrack = audioPlayer.currentTrack {
						VStack(spacing: 10) {
							// Always visible: Track title and progress bar
							VStack(spacing: 10) {
								ScrollView(.horizontal, showsIndicators: false) {
									Text(currentTrack.title)
										.font(.headline)
										.multilineTextAlignment(.center)
										.fixedSize(horizontal: true, vertical: false)
										.offset(x: titleOffset)
										.animation(.linear(duration: animationDuration).repeatForever(autoreverses: false), value: titleOffset)
								}
								.frame(height: 25)
								.clipped()
								.onAppear {
									startTitleAnimation()
								}
								if showFullControls {
									// Progress Bar (always visible, not tappable for toggle)
									Slider(value: Binding(
										get: { audioPlayer.currentTime },
										set: {
											audioPlayer.seek(to: $0)
											showFullControls = true
											resetAutoHideTimer()
										}
									), in: 0...audioPlayer.duration)
								}
							}
							.contentShape(Rectangle()) // Make entire area tappable
							.onTapGesture {
								withAnimation(.easeInOut(duration: 0.3)) {
									showFullControls.toggle()
								}
								if showFullControls {
									resetAutoHideTimer()
								}
							}
							
							// Show time labels and controls only when showFullControls is true
							if showFullControls {
								HStack {
									Text(timeString(from: audioPlayer.currentTime))
									Spacer()
									Text(timeString(from: audioPlayer.duration))
								}
								.font(.caption)
								.transition(.opacity)
								
								HStack(spacing: 30) {
									Button(action: { audioPlayer.previousTrack() }) {
										Image(systemName: "backward.fill").font(.title2)
									}
									.foregroundColor(.white)
									Button(action: {
										if audioPlayer.isPlaying {
											audioPlayer.pausePlayback()
										} else {
											audioPlayer.resumePlayback()
										}
									}) {
										Image(systemName: audioPlayer.isPlaying ? "pause.fill" : "play.fill").font(.title)
									}
									.foregroundColor(.white)
									Button(action: { audioPlayer.nextTrack() }) {
										Image(systemName: "forward.fill").font(.title2)
									}
									.foregroundColor(.white)
								}
								.transition(.opacity.combined(with: .scale))
							}
						}
						.padding()
						.background(Color.gray.opacity(0.75))
						.cornerRadius(10)
						.shadow(radius: 10)
						.padding()
					}
				})
		}
	}
	
	private func downloadAudio() {
		downloadManager.downloadAudio(from: youtubeURL) { track in
			DispatchQueue.main.async {
				if let track = track {
					audioPlayer.addTrack(track)
					alertMessage = "Successfully downloaded: \(track.title)"
					youtubeURL = ""
				} else {
					alertMessage = "Download failed"
				}
				showingAlert = true
			}
		}
	}
	
	private func togglePlayback() {
		if audioPlayer.isPlaying {
			audioPlayer.pausePlayback()
		} else {
			audioPlayer.resumePlayback()
		}
	}
	
	private func deleteTracks(at offsets: IndexSet) {
		for index in offsets {
			audioPlayer.deleteTrack(audioPlayer.tracks[index])
		}
	}
	
	private func timeString(from timeInterval: Double) -> String {
		let minutes = Int(timeInterval) / 60
		let seconds = Int(timeInterval) % 60
		return String(format: "%02d:%02d", minutes, seconds)
	}
	
	// Update resetAutoHideTimer function:
	private func resetAutoHideTimer() {
		autoHideTimer?.invalidate()
		autoHideTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in
			withAnimation(.easeInOut(duration: 0.3)) {
				showFullControls = false
			}
		}
	}
	
	// Add this function to ContentView:
	private func startTitleAnimation() {
		guard let title = audioPlayer.currentTrack?.title else { return }
		
		let textWidth = title.widthOfString(usingFont: UIFont.preferredFont(forTextStyle: .headline))
		let screenWidth = UIScreen.main.bounds.width - 40 // Account for padding
		
		if textWidth > screenWidth {
			let distance = textWidth + screenWidth
			animationDuration = Double(distance / 50) // Adjust speed here
			
			titleOffset = screenWidth
			withAnimation(.linear(duration: animationDuration).repeatForever(autoreverses: false)) {
				titleOffset = -textWidth
			}
		}
	}
	
}

// Add this extension outside ContentView:
extension String {
	func widthOfString(usingFont font: UIFont) -> CGFloat {
		let fontAttributes = [NSAttributedString.Key.font: font]
		let size = self.size(withAttributes: fontAttributes)
		return size.width
	}
}

// MARK: - Track Row View
struct TrackRow: View {
	let track: DownloadedTrack
	let audioPlayer: AudioPlayerManager
	
	var body: some View {
		HStack {
			VStack(alignment: .leading) {
				Text(track.title)
					.font(.headline)
					.lineLimit(2)
				Text(timeString(from: track.duration))
					.font(.caption)
					.foregroundColor(.secondary)
			}
			Spacer()
			Button(action: {
				shareTrack(track)
			}) {
				Image(systemName: "square.and.arrow.up")
					.foregroundColor(.green)
			}
		}
		.padding(.vertical, 4)
		.buttonStyle(.plain)
		.contentShape(Rectangle())
		.onTapGesture {
			audioPlayer.playTrack(track)
		}
	}
	
	private func shareTrack(_ track: DownloadedTrack) {
		let activityViewController = UIActivityViewController(
			activityItems: [track.fileURL],
			applicationActivities: nil
		)
		
		if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
		   let window = windowScene.windows.first {
			window.rootViewController?.present(activityViewController, animated: true)
		}
	}
	
	private func timeString(from timeInterval: Double) -> String {
		let minutes = Int(timeInterval) / 60
		let seconds = Int(timeInterval) % 60
		return String(format: "%02d:%02d", minutes, seconds)
	}
}


// Update FolderPicker to rename files with titles
struct FolderPicker: UIViewControllerRepresentable {
	var tracks: [DownloadedTrack] // Change from fileURLs to tracks
	
	func makeCoordinator() -> Coordinator {
		Coordinator(tracks: tracks)
	}
	
	func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
		let tempURLs = context.coordinator.createTempFilesWithTitles()
		let picker = UIDocumentPickerViewController(forExporting: tempURLs, asCopy: true)
		picker.delegate = context.coordinator
		picker.allowsMultipleSelection = true
		return picker
	}
	
	func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
	
	class Coordinator: NSObject, UIDocumentPickerDelegate {
		var tracks: [DownloadedTrack]
		private var tempURLs: [URL] = []
		
		init(tracks: [DownloadedTrack]) {
			self.tracks = tracks
		}
		
		func createTempFilesWithTitles() -> [URL] {
			let tempDir = FileManager.default.temporaryDirectory
			tempURLs = []
			
			for track in tracks {
				let cleanTitle = track.title.replacingOccurrences(of: "[/\\\\:*?\"<>|]", with: "", options: .regularExpression)
				let tempURL = tempDir.appendingPathComponent("\(cleanTitle).mp3")
				
				do {
					try FileManager.default.copyItem(at: track.fileURL, to: tempURL)
					tempURLs.append(tempURL)
				} catch {
					print("Failed to copy file: \(error)")
				}
			}
			
			return tempURLs
		}
		
		func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
			// Clean up temp files
			for tempURL in tempURLs {
				try? FileManager.default.removeItem(at: tempURL)
			}
		}
		
		func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
			// Clean up temp files on cancel
			for tempURL in tempURLs {
				try? FileManager.default.removeItem(at: tempURL)
			}
		}
	}
}
