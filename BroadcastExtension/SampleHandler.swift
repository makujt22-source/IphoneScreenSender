import ReplayKit
import VideoToolbox
import Network
import AVFoundation

class SampleHandler: RPBroadcastSampleHandler {
    private var videoConnection: NWConnection?
    private var audioConnection: NWConnection?
    private var compressionSession: VTCompressionSession?

    override func broadcastStarted(withSetupInfo setupInfo: [String : NSObject]?) {
        let ip = UserDefaults(suiteName: "group.com.tuusuario.sender")?.string(forKey: "pcIP") ?? "192.168.100.4"
        let host = NWEndpoint.Host(ip)

        videoConnection = NWConnection(host: host, port: 5000, using: .tcp)
        videoConnection?.start(queue: .global())

        audioConnection = NWConnection(host: host, port: 5001, using: .tcp)
        audioConnection?.start(queue: .global())

        setupEncoder(width: 1280, height: 720)
    }

    private func setupEncoder(width: Int32, height: Int32) {
        let callback: VTCompressionOutputCallback = { outputCallbackRefCon, _, status, _, sampleBuffer in
            guard status == noErr, let sampleBuffer = sampleBuffer, let refCon = outputCallbackRefCon else { return }
            let handler = Unmanaged<SampleHandler>.fromOpaque(refCon).takeUnretainedValue()
            handler.sendEncodedFrame(sampleBuffer)
        }

        VTCompressionSessionCreate(
            allocator: nil,
            width: width,
            height: height,
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: callback,
            refcon: Unmanaged.passUnretained(self).toOpaque(),
            compressionSessionOut: &compressionSession
        )

        if let session = compressionSession {
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Baseline_AutoLevel)
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: 30 as CFNumber)
            VTCompressionSessionPrepareToEncodeFrames(session)
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        switch sampleBufferType {
        case .video:
            guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer), let session = compressionSession else { return }
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            VTCompressionSessionEncodeFrame(session, imageBuffer: imageBuffer, presentationTimeStamp: pts, duration: .invalid, frameProperties: nil, sourceFrameRefcon: nil, infoFlagsOut: nil)

        case .audioApp:
            sendAudioSample(sampleBuffer)

        default:
            break
        }
    }

    private func sendEncodedFrame(_ sampleBuffer: CMSampleBuffer) {
        let startCode: [UInt8] = [0x00, 0x00, 0x00, 0x01]
        var packet = Data()

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]],
           let first = attachments.first, !(first[kCMSampleAttachmentKey_NotSync] as? Bool ?? false) {
            if let format = CMSampleBufferGetFormatDescription(sampleBuffer) {
                var spsSize = 0, spsCount = 0
                var spsPointer: UnsafePointer<UInt8>?
                CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: 0, parameterSetPointerOut: &spsPointer, parameterSetSizeOut: &spsSize, parameterSetCountOut: &spsCount, nalUnitHeaderLengthOut: nil)

                var ppsSize = 0, ppsCount = 0
                var ppsPointer: UnsafePointer<UInt8>?
                CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: 1, parameterSetPointerOut: &ppsPointer, parameterSetSizeOut: &ppsSize, parameterSetCountOut: &ppsCount, nalUnitHeaderLengthOut: nil)

                if let sps = spsPointer, let pps = ppsPointer {
                    packet.append(contentsOf: startCode)
                    packet.append(sps, count: spsSize)
                    packet.append(contentsOf: startCode)
                    packet.append(pps, count: ppsSize)
                }
            }
        }

        guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        var totalLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        CMBlockBufferGetDataPointer(dataBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &totalLength, dataPointerOut: &dataPointer)

        if let pointer = dataPointer {
            var offset = 0
            while offset < totalLength {
                var naluLength: UInt32 = 0
                memcpy(&naluLength, pointer + offset, 4)
                naluLength = CFSwapInt32BigToHost(naluLength)

                packet.append(contentsOf: startCode)
                packet.append(UnsafeBufferPointer(start: UnsafeRawPointer(pointer + offset + 4).assumingMemoryBound(to: UInt8.self), count: Int(naluLength)))
                offset += 4 + Int(naluLength)
            }
        }

        if !packet.isEmpty {
            videoConnection?.send(content: packet, completion: .idempotent)
        }
    }

    private func sendAudioSample(_ sampleBuffer: CMSampleBuffer) {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        var length = 0
        var pointer: UnsafeMutablePointer<Int8>?
        CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &pointer)

        if let pointer = pointer, length > 0 {
            let data = Data(bytes: pointer, count: length)
            audioConnection?.send(content: data, completion: .idempotent)
        }
    }

    override func broadcastFinished() {
        videoConnection?.cancel()
        audioConnection?.cancel()
        if let session = compressionSession {
            VTCompressionSessionInvalidate(session)
        }
    }
}
