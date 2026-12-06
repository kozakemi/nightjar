import AVFoundation
import AudioToolbox
import Foundation

/// Decodes incoming Opus packets (Stereo, 5.1, or 7.1) with AudioToolbox and plays via `AVAudioEngine`.
final class OpusAudioPlayer: @unchecked Sendable {
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var converter: AudioConverterRef?
    private var pcmFormat: AVAudioFormat?
    private var samplesPerFrame: Int = 240
    private var channels: Int = 2
    private var muted = false
    private var pendingBuffers = 0

    // Per-packet scratch state accessed only under `lock`.
    private var currentPacketData: UnsafePointer<UInt8>?
    private var currentPacketSize: UInt32 = 0
    private let currentPacketDescPtr: UnsafeMutablePointer<AudioStreamPacketDescription> = {
        let ptr = UnsafeMutablePointer<AudioStreamPacketDescription>.allocate(capacity: 1)
        ptr.initialize(to: AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: 0))
        return ptr
    }()
    private var packetConsumed = false

    deinit {
        currentPacketDescPtr.deinitialize(count: 1)
        currentPacketDescPtr.deallocate()
    }

    func setup(sampleRate: Int, channels: Int, samplesPerFrame: Int) -> Bool {
        lock.lock()
        let old = takeResourcesLocked()
        lock.unlock()
        Self.disposeResources(old)

        let rate = Double(max(sampleRate, 8000))
        let ch = max(channels, 1)
        let spf = max(samplesPerFrame, 120)

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setPreferredSampleRate(rate)
        try? session.setPreferredIOBufferDuration(Double(spf) / rate)
        try? session.setActive(true)
        #endif

        var inDesc = AudioStreamBasicDescription(
            mSampleRate: rate,
            mFormatID: kAudioFormatOpus,
            mFormatFlags: 0,
            mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(spf),
            mBytesPerFrame: 0,
            mChannelsPerFrame: UInt32(ch),
            mBitsPerChannel: 0,
            mReserved: 0
        )

        let outFormat: AVAudioFormat?
        if ch == 6, let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_MPEG_5_1_A) {
            outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false, channelLayout: layout)
        } else if ch == 8, let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_MPEG_7_1_A) {
            outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false, channelLayout: layout)
        } else {
            outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: AVAudioChannelCount(ch), interleaved: false)
        }
        guard let outFormat else { return false }
        var outDesc = outFormat.streamDescription.pointee

        var conv: AudioConverterRef?
        let status = AudioConverterNew(&inDesc, &outDesc, &conv)
        guard status == noErr, let conv else {
            return false
        }

        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: outFormat)

        do {
            try engine.start()
            node.play()
        } catch {
            AudioConverterDispose(conv)
            return false
        }

        lock.lock()
        self.samplesPerFrame = spf
        self.channels = ch
        self.converter = conv
        self.pcmFormat = outFormat
        self.engine = engine
        self.playerNode = node
        self.pendingBuffers = 0
        lock.unlock()
        return true
    }

    func setMuted(_ muted: Bool) {
        lock.lock()
        self.muted = muted
        playerNode?.volume = muted ? 0 : 1
        lock.unlock()
    }

    func enqueue(data: UnsafePointer<UInt8>?, length: Int) {
        lock.lock()
        defer { lock.unlock() }

        guard let converter, let pcmFormat, let playerNode, let engine else { return }
        if !engine.isRunning {
            try? engine.start()
            playerNode.play()
        }

        if pendingBuffers >= 8 {
            return
        }

        let frameCap = AVAudioFrameCount(samplesPerFrame)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: frameCap) else {
            return
        }
        buffer.frameLength = frameCap

        if let data, length > 0 {
            currentPacketData = data
            currentPacketSize = UInt32(length)
            currentPacketDescPtr.pointee = AudioStreamPacketDescription(
                mStartOffset: 0,
                mVariableFramesInPacket: 0,
                mDataByteSize: UInt32(length)
            )
            packetConsumed = false

            var ioOutputPackets = frameCap
            let selfPtr = Unmanaged.passUnretained(self).toOpaque()
            let err = AudioConverterFillComplexBuffer(
                converter,
                opusInputProc,
                selfPtr,
                &ioOutputPackets,
                buffer.mutableAudioBufferList,
                nil
            )
            currentPacketData = nil
            currentPacketSize = 0
            guard (err == noErr || err == 1) && ioOutputPackets > 0 else { return }
            buffer.frameLength = ioOutputPackets
        } else {
            buffer.frameLength = frameCap
            if let chData = buffer.floatChannelData {
                let byteCount = Int(frameCap) * MemoryLayout<Float>.size
                for ch in 0..<channels {
                    memset(chData[ch], 0, byteCount)
                }
            }
        }

        pendingBuffers += 1
        playerNode.volume = muted ? 0 : 1
        playerNode.scheduleBuffer(buffer) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.pendingBuffers = max(0, self.pendingBuffers - 1)
            self.lock.unlock()
        }
    }

    func stop() {
        lock.lock()
        let old = takeResourcesLocked()
        lock.unlock()
        Self.disposeResources(old)
    }

    private func takeResourcesLocked() -> (AVAudioPlayerNode?, AVAudioEngine?, AudioConverterRef?) {
        let old = (playerNode, engine, converter)
        playerNode = nil
        engine = nil
        converter = nil
        pcmFormat = nil
        pendingBuffers = 0
        return old
    }

    private static func disposeResources(_ res: (AVAudioPlayerNode?, AVAudioEngine?, AudioConverterRef?)) {
        res.0?.stop()
        res.1?.stop()
        if let conv = res.2 {
            AudioConverterDispose(conv)
        }
    }

    fileprivate func provideInput(
        _ ioNumberDataPackets: UnsafeMutablePointer<UInt32>,
        _ ioData: UnsafeMutablePointer<AudioBufferList>,
        _ outDataPacketDescription: UnsafeMutablePointer<UnsafeMutablePointer<AudioStreamPacketDescription>?>?
    ) -> OSStatus {
        guard !packetConsumed, let ptr = currentPacketData, currentPacketSize > 0 else {
            ioNumberDataPackets.pointee = 0
            return 1
        }
        packetConsumed = true
        ioNumberDataPackets.pointee = 1
        ioData.pointee.mNumberBuffers = 1
        ioData.pointee.mBuffers.mNumberChannels = UInt32(channels)
        ioData.pointee.mBuffers.mDataByteSize = currentPacketSize
        ioData.pointee.mBuffers.mData = UnsafeMutableRawPointer(mutating: ptr)
        if let outDataPacketDescription {
            outDataPacketDescription.pointee = currentPacketDescPtr
        }
        return noErr
    }
}

private let opusInputProc: AudioConverterComplexInputDataProc = {
    _, ioNumberDataPackets, ioData, outDataPacketDescription, inUserData in
    guard let inUserData else {
        ioNumberDataPackets.pointee = 0
        return -50
    }
    let player = Unmanaged<OpusAudioPlayer>.fromOpaque(inUserData).takeUnretainedValue()
    return player.provideInput(ioNumberDataPackets, ioData, outDataPacketDescription)
}

/// Captures device microphone audio, encodes 48 kHz mono Opus frames, and forwards them to the stream.
final class MicCapturer: @unchecked Sendable {
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var converter: AudioConverterRef?
    private var onPacket: ((Data) -> Void)?
    private var pcmScratch: Data = Data()
    private var consumedChunk = false
    private var chunkPtr: UnsafePointer<UInt8>?
    private var chunkBytes: UInt32 = 0
    /// Linear gain applied before encoding; set from settings at stream start.
    var gain: Float = 1.0
    /// Voice-chat mode (echo cancellation and noise suppression) versus raw capture.
    var voiceProcessing = true

    func start(onPacket: @escaping (Data) -> Void) -> Bool {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: voiceProcessing ? .voiceChat : .default, options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers])
        try? session.setActive(true)

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else { return false }

        guard let targetPcm = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48000,
            channels: 1,
            interleaved: true
        ) else { return false }

        var inDesc = targetPcm.streamDescription.pointee
        var outDesc = AudioStreamBasicDescription(
            mSampleRate: 48000,
            mFormatID: kAudioFormatOpus,
            mFormatFlags: 0,
            mBytesPerPacket: 0,
            mFramesPerPacket: 960,
            mBytesPerFrame: 0,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 0,
            mReserved: 0
        )

        var conv: AudioConverterRef?
        guard AudioConverterNew(&inDesc, &outDesc, &conv) == noErr, let conv else { return false }

        lock.lock()
        self.engine = engine
        self.converter = conv
        self.onPacket = onPacket
        self.pcmScratch.removeAll(keepingCapacity: true)
        lock.unlock()

        let resampler = AVAudioConverter(from: hwFormat, to: targetPcm)
        inputNode.installTap(onBus: 0, bufferSize: 960, format: hwFormat) { [weak self] buffer, _ in
            guard let self, let resampler else { return }
            let cap = AVAudioFrameCount(Double(buffer.frameLength) * (48000.0 / hwFormat.sampleRate)) + 16
            guard let converted = AVAudioPCMBuffer(pcmFormat: targetPcm, frameCapacity: cap) else { return }
            var err: NSError?
            var provided = false
            resampler.convert(to: converted, error: &err) { _, outStatus in
                if provided {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                provided = true
                outStatus.pointee = .haveData
                return buffer
            }
            guard err == nil, converted.frameLength > 0, let ch = converted.floatChannelData?[0] else { return }
            let g = self.gain
            if g != 1.0 {
                for i in 0..<Int(converted.frameLength) {
                    ch[i] = max(-1.0, min(1.0, ch[i] * g))
                }
            }
            self.encodePcm(ptr: ch, frameCount: Int(converted.frameLength))
        }

        do {
            try engine.start()
            return true
        } catch {
            stop()
            return false
        }
    }

    func stop() {
        lock.lock()
        let oldEngine = engine
        let oldConverter = converter
        engine = nil
        converter = nil
        onPacket = nil
        pcmScratch.removeAll(keepingCapacity: false)
        lock.unlock()

        oldEngine?.inputNode.removeTap(onBus: 0)
        oldEngine?.stop()
        if let oldConverter {
            AudioConverterDispose(oldConverter)
        }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
    }

    private func encodePcm(ptr: UnsafePointer<Float>, frameCount: Int) {
        lock.lock()
        defer { lock.unlock() }
        guard let converter, let onPacket else { return }

        let byteCount = frameCount * MemoryLayout<Float>.size
        ptr.withMemoryRebound(to: UInt8.self, capacity: byteCount) { u8 in
            pcmScratch.append(u8, count: byteCount)
        }

        let frameBytes = 960 * MemoryLayout<Float>.size
        var outBuf = [UInt8](repeating: 0, count: 1500)
        while pcmScratch.count >= frameBytes {
            let chunk = pcmScratch.prefix(frameBytes)
            var outDesc = AudioStreamPacketDescription()
            var ioPackets: UInt32 = 1
            let status: OSStatus = chunk.withUnsafeBytes { raw in
                chunkPtr = raw.bindMemory(to: UInt8.self).baseAddress
                chunkBytes = UInt32(frameBytes)
                consumedChunk = false
                return outBuf.withUnsafeMutableBytes { dst in
                    var abl = AudioBufferList(
                        mNumberBuffers: 1,
                        mBuffers: AudioBuffer(
                            mNumberChannels: 1,
                            mDataByteSize: UInt32(dst.count),
                            mData: dst.baseAddress
                        )
                    )
                    let selfPtr = Unmanaged.passUnretained(self).toOpaque()
                    return AudioConverterFillComplexBuffer(
                        converter,
                        micEncodeInputProc,
                        selfPtr,
                        &ioPackets,
                        &abl,
                        &outDesc
                    )
                }
            }
            chunkPtr = nil
            chunkBytes = 0
            pcmScratch.removeFirst(frameBytes)

            if status == noErr, ioPackets > 0, outDesc.mDataByteSize > 0 {
                onPacket(Data(outBuf.prefix(Int(outDesc.mDataByteSize))))
            }
        }
    }

    fileprivate func provideEncodeInput(
        _ ioNumberDataPackets: UnsafeMutablePointer<UInt32>,
        _ ioData: UnsafeMutablePointer<AudioBufferList>
    ) -> OSStatus {
        guard !consumedChunk, let chunkPtr, chunkBytes > 0 else {
            ioNumberDataPackets.pointee = 0
            return 1
        }
        consumedChunk = true
        ioNumberDataPackets.pointee = 960
        ioData.pointee.mNumberBuffers = 1
        ioData.pointee.mBuffers.mNumberChannels = 1
        ioData.pointee.mBuffers.mDataByteSize = chunkBytes
        ioData.pointee.mBuffers.mData = UnsafeMutableRawPointer(mutating: chunkPtr)
        return noErr
    }
}

private let micEncodeInputProc: AudioConverterComplexInputDataProc = {
    _, ioNumberDataPackets, ioData, _, inUserData in
    guard let inUserData else {
        ioNumberDataPackets.pointee = 0
        return -50
    }
    let cap = Unmanaged<MicCapturer>.fromOpaque(inUserData).takeUnretainedValue()
    return cap.provideEncodeInput(ioNumberDataPackets, ioData)
}
