import CryptoKit
import Foundation
import VLCKit

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Plays video files through VLCKit, which decodes formats AVPlayer
/// can't and deinterlaces interlaced video.
///
/// A new `VLCMediaPlayer` is created for every file so that late events from the previous file
/// (VLC reports both a file ending and an explicit stop as "stopped") can't be mistaken for the new one.
/// All callbacks are delivered on the main queue.
final class ExtendedVideoPlayer: NSObject {

    /// The view VLC draws video into. It is reused across files so it can stay in the view hierarchy.
    /// The player is created on the main thread along with the rest of the app's playback managers.
    let videoView: ExtendedVideoView = MainActor.assumeIsolated {
        let view = ExtendedVideoView()
        #if canImport(UIKit)
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        #else
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        #endif
        return view
    }

    /// An embedded text/subtitle track reported by VLCKit.
    struct TextTrack: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        let language: String?
    }

    /// Called when the file plays to the end.
    var onFinished: (() -> Void)?
    /// Called when VLC can't open or decode the file.
    var onFailed: (() -> Void)?
    /// Called with whether playback is now paused, when VLC starts, pauses or resumes.
    var onPausedChanged: ((Bool) -> Void)?
    /// Called with the video's size in pixels once it is known.
    var onVideoSizeChanged: ((CGSize) -> Void)?
    /// Called when VLC discovers, updates, or removes embedded subtitle tracks.
    var onTextTracksChanged: (([TextTrack]) -> Void)?

    /// The VLC instance every player and the parser run on.
    nonisolated(unsafe) static let library: VLCLibrary = {
        #if canImport(UIKit)
        return VLCLibrary.shared()
        #else
        // VLCKit draws video with OpenGL on the Mac by default, which is deprecated and unavailable
        // in some environments such as virtual machines, so draw it with AVSampleBufferDisplayLayer as on iOS
        return VLCLibrary(options: ["--vout=samplebufferdisplay"])
        #endif
    }()

    /// Reads each file's codecs before playback, to choose between hardware and software decoding.
    private lazy var parser: VLCMediaParser = {
        // VLCKit documents milliseconds but passes on microseconds, so use VLC's default
        let parser = VLCMediaParser(library: Self.library, timeout: -1)
        parser.delegate = self
        return parser
    }()

    private var player: VLCMediaPlayer?
    #if canImport(UIKit)
    /// Lets Picture in Picture control playback, and is told when its state changes.
    private lazy var pictureInPictureMediaController = ExtendedVideoPictureInPictureMediaController(player: self)
    #endif
    /// The file being parsed before playback starts.
    private var pendingMedia: VLCMedia?
    /// Whether playback should start once parsing finishes, which a pause in the meantime turns off.
    private var playsWhenReady = true
    private var hasReportedVideoSize = false
    private var hasStartedPlaying = false
    private var isStopRequested = false
    private var hasEnded = false

    /// The text VLC should be drawing over the video.
    private enum TextSelection: Equatable {
        case none
        case track(id: String)
        case file(URL)
    }
    private var textSelection: TextSelection = .none
    private var addedTextFiles: Set<URL> = []

    var hasMedia: Bool { player != nil }

    var isPlaying: Bool { player?.isPlaying ?? false }

    var isSeekable: Bool { player?.isSeekable ?? false }

    /// The playback position and the file's length in seconds, once the length is known.
    var playbackTime: (currentTime: TimeInterval, totalTime: TimeInterval)? {
        guard let player else { return nil }
        if hasFinished {
            return knownLength.map { ($0, $0) }
        }
        guard let lengthMs = player.media?.length.value?.doubleValue, lengthMs > 0 else {
            return nil
        }
        knownLength = lengthMs / 1000
        let currentTime = pendingStartTime ?? (player.time.value?.doubleValue ?? 0) / 1000
        return (min(max(0, currentTime), lengthMs / 1000), lengthMs / 1000)
    }

    /// Whether playback reached the end of the file and stopped.
    private(set) var hasFinished = false
    /// The file's length in seconds, kept once known because VLC resets its clock when playback ends.
    private var knownLength: TimeInterval?
    /// Where to start once VLC can seek, as its `start-time` option makes its clock count from that point.
    private var pendingStartTime: TimeInterval?

    /// Loads a file and starts playing it, optionally from a time in seconds.
    func play(url: URL, from startTime: TimeInterval?) {
        tearDownPlayer()
        guard let media = VLCMedia(url: url) else {
            onFailed?()
            return
        }
        let player = VLCMediaPlayer(library: Self.library)
        player.delegate = self
        #if canImport(UIKit)
        let view = videoView
        nonisolated(unsafe) let mediaController = pictureInPictureMediaController
        MainActor.assumeIsolated {
            view.pictureInPictureMediaController = mediaController
        }
        #endif
        player.drawable = videoView
        // Deinterlace the streams VLC detects as interlaced, as desktop VLC does
        player.setDeinterlace(.auto, withFilter: "yadif2x")
        self.player = player
        applyEqualizer()
        hasReportedVideoSize = false
        hasStartedPlaying = false
        isStopRequested = false
        hasEnded = false
        addedTextFiles = []
        hasFinished = false
        knownLength = nil
        pendingStartTime = startTime.flatMap { $0 > 0 ? $0 : nil }
        playsWhenReady = true
        pendingMedia = media
        if parser.queue(media, options: .parse) != 0 {
            start(media, decodesInSoftware: true)
        }
    }

    /// Resumes playback, restarting from the beginning if the file previously played to the end.
    func resume() {
        guard let player else { return }
        if hasFinished, let url = player.media?.url {
            let selection = textSelection
            play(url: url, from: nil)
            textSelection = selection
            return
        }
        playsWhenReady = true
        if pendingMedia == nil {
            player.play()
        }
    }

    func pause() {
        playsWhenReady = false
        guard let player, player.canPause else { return }
        player.pause()
    }

    /// The speed files play at, where 1 is normal speed, kept for each file loaded.
    var defaultRate: Float = 1.0 {
        didSet {
            player?.rate = defaultRate
        }
    }

    /// How loud the video plays, from 0 to 1.
    var volume: Float = 1.0 {
        didSet {
            applyVolume()
        }
    }

    /// The equalizer's bands, or `nil` while it's off.
    var equalizerBands: [EQBand]? {
        didSet {
            guard equalizerBands != oldValue else { return }
            equalizerGains = equalizerBands.map(EQGraphicFit.gains(for:))
            applyEqualizer()
        }
    }
    private var equalizerGains: [Double]?

    /// The gain Level Volume adds, in decibels.
    var levelGain: Float = 0.0 {
        didSet {
            guard levelGain != oldValue else { return }
            applyEqualizer()
        }
    }

    /// The preamp that leaves the volume unchanged, as VLC's equalizer plays at a quarter of full scale.
    private static let unityPreamp: Float = 12.04
    /// The most `levelGain` can raise the volume, as VLC's preamp stops at 20 dB.
    static let maximumLevelGain: Float = 20.0 - unityPreamp

    private func applyEqualizer() {
        guard let player, player.equalizer != nil || equalizerGains != nil || levelGain != 0.0 else { return }
        let equalizer = player.equalizer ?? VLCAudioEqualizer()
        equalizer.preAmplification = Self.unityPreamp + min(levelGain, Self.maximumLevelGain)
        for (index, band) in equalizer.bands.enumerated() {
            let gain = Float(equalizerGains?[index] ?? 0.0)
            if band.amplification != gain {
                band.amplification = gain
            }
        }
        if player.equalizer == nil {
            player.equalizer = equalizer
        }
    }

    private func applyVolume() {
        player?.audio?.volume = Int32((volume * 100.0).rounded())
    }

    /// Sets the playback speed for now, where 1 is normal speed, such as while seeking.
    func setRate(_ rate: Float) {
        player?.rate = rate
    }

    func seek(to time: TimeInterval) {
        guard let player, player.isSeekable else { return }
        pendingStartTime = nil
        player.time = VLCTime(number: NSNumber(value: Int64(time * 1000)))
        invalidatePictureInPicturePlaybackState()
    }

    private func seekToPendingStartTime() {
        if let pendingStartTime {
            seek(to: pendingStartTime)
        }
    }

    /// Tells Picture in Picture to refresh its play state and progress.
    private func invalidatePictureInPicturePlaybackState() {
        #if canImport(UIKit)
        let view = videoView
        MainActor.assumeIsolated {
            view.pictureInPictureWindowController?.invalidatePlaybackState()
        }
        #endif
    }

    /// Stops playback and unloads the file.
    func stop() {
        tearDownPlayer()
    }

    /// Embedded subtitle tracks currently reported by VLC for the playing video, without those from separate files.
    var textTracks: [TextTrack] {
        guard let player else { return [] }
        return player.textTracks.filter { !Self.isFromAddedFile($0.trackId) }.map { track in
            let title = track.trackName.trimmingCharacters(in: .whitespacesAndNewlines)
            let desc = track.trackDescription?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = !title.isEmpty ? title : (desc?.isEmpty == false ? desc! : track.trackId)
            return TextTrack(id: track.trackId, name: name, language: track.language)
        }
    }

    /// Selects one of VLC's embedded subtitle tracks by ID, or disables all embedded subtitles when `nil`.
    func selectTextTrack(id: String?) {
        textSelection = id.map { .track(id: $0) } ?? .none
        applyTextSelection()
    }

    /// Draws the subtitles in a file into the video, so they also show in Picture in Picture.
    /// The file must stay in place until another one is shown or playback stops.
    func showTextFile(_ url: URL) {
        textSelection = .file(url)
        applyTextSelection()
    }

    /// Whether VLC has loaded and is drawing the file passed to `showTextFile`.
    var isShowingTextFile: Bool {
        guard case .file(let url) = textSelection, let player else { return false }
        return player.textTracks.contains { $0.isSelected && Self.isTrack($0.trackId, from: url) }
    }

    /// Brings VLC in line with `textSelection`. Files load in the background, so this runs again as tracks appear.
    private func applyTextSelection() {
        guard let player else { return }
        let wanted: VLCMediaPlayer.Track?
        switch textSelection {
        case .none:
            wanted = nil
        case .track(let id):
            wanted = player.textTracks.first { $0.trackId == id }
        case .file(let url):
            if hasStartedPlaying, addedTextFiles.insert(url).inserted {
                player.addPlaybackSlave(url, type: .subtitle, enforce: true)
            }
            wanted = player.textTracks.first { Self.isTrack($0.trackId, from: url) }
        }
        if let wanted {
            if !wanted.isSelected {
                player.selectTextTracks([wanted])
            }
        } else if player.textTracks.contains(where: \.isSelected) {
            player.deselectAllTextTracks()
        }
    }

    // VLC names tracks from separate files "<MD5 of the file's URL>/spu/0", and the video's own "spu/0"

    private static func isFromAddedFile(_ trackID: String) -> Bool {
        let prefix = trackID.prefix { $0 != "/" }
        return prefix.count == 32 && prefix.allSatisfy(\.isHexDigit)
    }

    private static func isTrack(_ trackID: String, from url: URL) -> Bool {
        let digest = Insecure.MD5.hash(data: Data(url.absoluteString.utf8))
        return trackID.lowercased().hasPrefix(digest.map { String(format: "%02x", $0) }.joined() + "/")
    }

    private func tearDownPlayer() {
        #if canImport(UIKit)
        if player != nil {
            let view = videoView
            MainActor.assumeIsolated {
                view.pictureInPictureWindowController?.stopPictureInPicture()
                view.pictureInPictureWindowController = nil
            }
        }
        #endif
        if let pendingMedia {
            parser.cancelParsing(for: pendingMedia)
            self.pendingMedia = nil
        }
        guard let player else { return }
        isStopRequested = true
        player.delegate = nil
        player.stop()
        player.drawable = nil
        self.player = nil
        textSelection = .none
    }

    /// Hands the parsed file to the player and starts it, unless it was paused while parsing.
    private func start(_ media: VLCMedia, decodesInSoftware: Bool) {
        guard let player, media === pendingMedia else { return }
        debugPrint("VLCKit decoding in \(decodesInSoftware ? "software" : "hardware").")
        pendingMedia = nil
        if decodesInSoftware {
            // VLC's deinterlacer can't process frames the hardware decoder keeps on the GPU,
            // so decode in software, as VLC for iOS does when hardware decoding is turned off
            media.addOption(":codec=avcodec,all")
            media.addOption(":avcodec-hw=none")
        }
        player.media = media
        player.rate = defaultRate
        applyVolume()
        if playsWhenReady {
            player.play()
        }
    }

    /// Whether to decode in software so interlaced video can be deinterlaced. VP9 and AV1 can't be
    /// interlaced and interlaced HEVC is very rare, so those keep hardware decoding, which matters
    /// for the high resolution video they're mostly used for. Everything else (MPEG-2, VC-1, DV and so on)
    /// is regularly interlaced, as is H.264 unless `InterlacingDetector` rules it out.
    private static func decodesInSoftware(_ media: VLCMedia) -> Bool {
        let hardwareCodecs: Set<UInt32> = [fourCC("hevc"), fourCC("VP90"), fourCC("av01")]
        guard let videoTrack = media.tracksInformation.first(where: { $0.type == .video }) else {
            return true
        }
        return !hardwareCodecs.contains(videoTrack.codec)
    }

    private static func isH264(_ media: VLCMedia) -> Bool {
        media.tracksInformation.first { $0.type == .video }?.codec == fourCC("h264")
    }

    /// VLC's codec identifiers, which store the first character in the lowest byte.
    private static func fourCC(_ code: String) -> UInt32 {
        code.utf8.reversed().reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private func reportVideoSizeIfNeeded(for player: VLCMediaPlayer) {
        guard !hasReportedVideoSize else { return }
        let size = player.videoSize
        guard size.width > 0, size.height > 0 else { return }
        hasReportedVideoSize = true
        onVideoSizeChanged?(size)
    }
}

extension ExtendedVideoPlayer: VLCMediaParserDelegate {

    func mediaFinishedParsing(_ media: VLCMedia, with status: VLCMediaParsedStatus) {
        nonisolated(unsafe) weak let playerRef = self
        nonisolated(unsafe) let parsedMedia = media
        DispatchQueue.main.async {
            guard let self = playerRef else { return }
            // If parsing failed VLC can still try to play the file, so decode in software to be safe
            guard status == .done, let url = parsedMedia.url, Self.isH264(parsedMedia) else {
                self.start(parsedMedia, decodesInSoftware: status != .done || Self.decodesInSoftware(parsedMedia))
                return
            }
            Task { @MainActor in
                let isProgressive = await InterlacingDetector.isProgressiveH264(at: url)
                playerRef?.start(parsedMedia, decodesInSoftware: !isProgressive)
            }
        }
    }
}

extension ExtendedVideoPlayer: VLCMediaPlayerDelegate {

    // VLCKit calls the delegate on its own threads, so every event hops to the main queue and
    // is dropped if the player it came from has since been replaced.

    func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        nonisolated(unsafe) weak let playerRef = self
        DispatchQueue.main.async {
            guard let self = playerRef, let player = self.player, !self.isStopRequested, !self.hasEnded else { return }
            switch newState {
            case .playing:
                self.hasStartedPlaying = true
                self.seekToPendingStartTime()
                self.applyVolume()
                self.invalidatePictureInPicturePlaybackState()
                self.onPausedChanged?(false)
                self.reportVideoSizeIfNeeded(for: player)
                self.applyTextSelection()
                self.onTextTracksChanged?(self.textTracks)
            case .paused:
                self.invalidatePictureInPicturePlaybackState()
                self.onPausedChanged?(true)
            case .stopped:
                // An explicit stop tears the player down first, so a stop here means the file ended
                self.hasEnded = true
                if self.hasStartedPlaying {
                    if let lengthMs = player.media?.length.value?.doubleValue, lengthMs > 0 {
                        self.knownLength = lengthMs / 1000
                    }
                    self.hasFinished = true
                    self.onFinished?()
                } else {
                    self.onFailed?()
                }
            case .error:
                self.hasEnded = true
                self.onFailed?()
            default:
                break
            }
        }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        nonisolated(unsafe) weak let playerRef = self
        DispatchQueue.main.async {
            guard let self = playerRef, let player = self.player, !self.isStopRequested else { return }
            self.seekToPendingStartTime()
            self.reportVideoSizeIfNeeded(for: player)
        }
    }

    func mediaPlayerTrackAdded(_ trackId: String, with trackType: VLCMedia.TrackType) {
        notifyTextTracksIfNeeded(trackType)
    }

    func mediaPlayerTrackRemoved(_ trackId: String, with trackType: VLCMedia.TrackType) {
        notifyTextTracksIfNeeded(trackType)
    }

    func mediaPlayerTrackUpdated(_ trackId: String, with trackType: VLCMedia.TrackType) {
        notifyTextTracksIfNeeded(trackType)
    }

    func mediaPlayerTrackSelected(_ trackType: VLCMedia.TrackType, selectedId: String, unselectedId: String) {
        notifyTextTracksIfNeeded(trackType)
    }

    private func notifyTextTracksIfNeeded(_ trackType: VLCMedia.TrackType) {
        guard trackType == .text else { return }
        nonisolated(unsafe) weak let playerRef = self
        DispatchQueue.main.async {
            guard let self = playerRef, self.player != nil, !self.isStopRequested else { return }
            self.applyTextSelection()
            self.onTextTracksChanged?(self.textTracks)
        }
    }
}

#if canImport(UIKit)
/// The view VLC draws video into on iOS. It has no controls or gestures, and lets VLC move the video
/// into Picture in Picture, which starts automatically when the app is backgrounded during playback.
final class ExtendedVideoView: UIView, @preconcurrency VLCPictureInPictureDrawable {

    /// Handles playback requests from the Picture in Picture window.
    var pictureInPictureMediaController: ExtendedVideoPictureInPictureMediaController?
    /// Controls the Picture in Picture window of the current video, once VLC has set it up.
    var pictureInPictureWindowController: (any VLCPictureInPictureWindowControlling)?

    // VLC sizes its view before adding it, so it's the wrong size if this view was resized in between
    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        subview.frame = bounds
    }

    func mediaController() -> any VLCPictureInPictureMediaControlling {
        pictureInPictureMediaController ?? ExtendedVideoPictureInPictureMediaController(player: nil)
    }

    func pictureInPictureReady() -> (((any VLCPictureInPictureWindowControlling)?) -> Void)? {
        return { [weak self] windowController in
            guard let readyWindowController = windowController else { return }
            nonisolated(unsafe) let windowController = readyWindowController
            let update: @Sendable () -> Void = {
                MainActor.assumeIsolated {
                    self?.pictureInPictureWindowController = windowController
                }
            }
            if Thread.isMainThread {
                update()
            } else {
                DispatchQueue.main.async(execute: update)
            }
        }
    }
}

/// Answers the Picture in Picture window's playback requests.
/// Times are in milliseconds.
final class ExtendedVideoPictureInPictureMediaController: NSObject, VLCPictureInPictureMediaControlling {

    private weak var player: ExtendedVideoPlayer?

    init(player: ExtendedVideoPlayer?) {
        self.player = player
    }

    func play() {
        player?.resume()
    }

    func pause() {
        player?.pause()
    }

    func seek(by offset: Int64, completion: @escaping () -> Void) {
        if let player, let playbackTime = player.playbackTime {
            let target = playbackTime.currentTime + TimeInterval(offset) / 1000
            player.seek(to: min(max(0, target), playbackTime.totalTime))
        }
        completion()
    }

    func mediaLength() -> Int64 {
        Int64((player?.playbackTime?.totalTime ?? 0) * 1000)
    }

    func mediaTime() -> Int64 {
        Int64((player?.playbackTime?.currentTime ?? 0) * 1000)
    }

    func isMediaSeekable() -> Bool {
        player?.isSeekable ?? false
    }

    func isMediaPlaying() -> Bool {
        player?.isPlaying ?? false
    }
}
#else
final class ExtendedVideoView: NSView {

    // VLC sizes its view before adding it, so it's the wrong size if this view was resized in between
    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        subview.frame = bounds
    }
}
#endif
