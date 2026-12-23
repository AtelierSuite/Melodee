import AVFoundation
import CoreMedia

/// Finds out whether an H.264 video can be interlaced, which VLCKit doesn't report.
enum InterlacingDetector {

    /// Whether every H.264 video track in the file is certain to be progressive.
    /// Files AVFoundation can't open, such as MKV, are never certain.
    static func isProgressiveH264(at url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty else { return false }
        for track in tracks {
            guard let descriptions = try? await track.load(.formatDescriptions), !descriptions.isEmpty,
                  descriptions.allSatisfy(isProgressive) else { return false }
        }
        return true
    }

    private static func isProgressive(_ description: CMFormatDescription) -> Bool {
        guard description.mediaSubType == .h264 else { return false }
        var count = 0
        var pointer: UnsafePointer<UInt8>?
        var size = 0
        guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            description, parameterSetIndex: 0, parameterSetPointerOut: &pointer, parameterSetSizeOut: &size,
            parameterSetCountOut: &count, nalUnitHeaderLengthOut: nil
        ) == noErr, let pointer else { return false }
        return isFrameOnly(sequenceParameterSet: Array(UnsafeBufferPointer(start: pointer, count: size)))
    }

    /// Reads `frame_mbs_only_flag`, which is set when a stream can't contain interlaced pictures.
    static func isFrameOnly(sequenceParameterSet bytes: [UInt8]) -> Bool {
        guard bytes.count > 4, bytes[0] & 0x1F == 7 else { return false }
        var reader = BitReader(bytes: bytes)
        reader.skip(8)
        let profile = reader.bits(8)
        reader.skip(16)
        _ = reader.unsignedGolomb() // seq_parameter_set_id
        if [100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135].contains(profile) {
            let chromaFormat = reader.unsignedGolomb()
            if chromaFormat == 3 {
                reader.skip(1)
            }
            _ = reader.unsignedGolomb() // bit_depth_luma_minus8
            _ = reader.unsignedGolomb() // bit_depth_chroma_minus8
            reader.skip(1)
            if reader.bits(1) == 1 {
                for index in 0..<(chromaFormat == 3 ? 12 : 8) where reader.bits(1) == 1 {
                    reader.skipScalingList(count: index < 6 ? 16 : 64)
                }
            }
        }
        _ = reader.unsignedGolomb() // log2_max_frame_num_minus4
        switch reader.unsignedGolomb() { // pic_order_cnt_type
        case 0:
            _ = reader.unsignedGolomb()
        case 1:
            reader.skip(1)
            _ = reader.signedGolomb()
            _ = reader.signedGolomb()
            let count = reader.unsignedGolomb()
            guard count <= 255 else { return false }
            for _ in 0..<count {
                _ = reader.signedGolomb()
            }
        default:
            break
        }
        _ = reader.unsignedGolomb() // max_num_ref_frames
        reader.skip(1)
        _ = reader.unsignedGolomb() // pic_width_in_mbs_minus1
        _ = reader.unsignedGolomb() // pic_height_in_map_units_minus1
        let isFrameOnly = reader.bits(1) == 1
        return isFrameOnly && !reader.isOverrun
    }
}

/// Reads bits from an H.264 NAL unit, without its emulation prevention bytes.
private struct BitReader {

    private let bytes: [UInt8]
    private var position = 0
    private(set) var isOverrun = false

    init(bytes: [UInt8]) {
        var payload: [UInt8] = []
        var zeroCount = 0
        for byte in bytes {
            if zeroCount >= 2, byte == 3 {
                zeroCount = 0
                continue
            }
            payload.append(byte)
            zeroCount = byte == 0 ? zeroCount + 1 : 0
        }
        self.bytes = payload
    }

    mutating func bits(_ count: Int) -> Int {
        var value = 0
        for _ in 0..<count {
            guard position < bytes.count * 8 else {
                isOverrun = true
                return 0
            }
            value = value << 1 | Int(bytes[position / 8] >> (7 - position % 8) & 1)
            position += 1
        }
        return value
    }

    mutating func skip(_ count: Int) {
        position += count
    }

    mutating func unsignedGolomb() -> Int {
        var zeroCount = 0
        while bits(1) == 0 {
            zeroCount += 1
            guard zeroCount <= 32, !isOverrun else {
                isOverrun = true
                return 0
            }
        }
        return (1 << zeroCount) - 1 + bits(zeroCount)
    }

    mutating func signedGolomb() -> Int {
        let value = unsignedGolomb()
        return value % 2 == 0 ? -(value / 2) : (value + 1) / 2
    }

    mutating func skipScalingList(count: Int) {
        var lastScale = 8
        var nextScale = 8
        for _ in 0..<count {
            if nextScale != 0 {
                nextScale = (lastScale + signedGolomb() + 256) % 256
            }
            lastScale = nextScale == 0 ? lastScale : nextScale
        }
    }
}
