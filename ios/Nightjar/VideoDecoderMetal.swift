import AVFoundation
import AVKit
import CoreVideo
import Metal
import MetalKit
import SwiftUI
import UIKit
import VideoToolbox

/// Decodes Annex-B H.264 / HEVC and OBU AV1 frames via VideoToolbox and forwards `CVPixelBuffer`s to `MetalVideoRenderer`.
final class VideoToolboxDecoder: @unchecked Sendable {
    private let format: UInt32
    private let width: Int32
    private let height: Int32
    private let colorSpace: Int32
    private let colorRange: Int32
    private let renderer: MetalVideoRenderer

    private var formatDesc: CMVideoFormatDescription?
    private var session: VTDecompressionSession?
    private var vps: Data?
    private var sps: Data?
    private var pps: Data?
    private var av1SeqHeader: Data?

    private var isHevc: Bool { (format & 0x0F00) != 0 }
    private var isAv1: Bool { (format & 0xF000) != 0 }
    private var is10Bit: Bool { (format & 0x0C_AA00) != 0 }
    private var is444: Bool { (format & 0x0A_CC04) != 0 }

    init(format: UInt32, width: Int32, height: Int32, colorSpace: Int32, colorRange: Int32, renderer: MetalVideoRenderer) {
        self.format = format
        self.width = width
        self.height = height
        self.colorSpace = colorSpace
        self.colorRange = colorRange
        self.renderer = renderer
        renderer.configure(colorSpace: colorSpace == 2 ? 1 : 0, fullRange: colorRange == 1 ? 1 : 0)
    }

    func decode(data: UnsafePointer<UInt8>, length: Int, ptsUs: UInt64, isIdr: Bool) -> Bool {
        let raw = Data(bytesNoCopy: UnsafeMutablePointer(mutating: data), count: length, deallocator: .none)

        if isAv1 {
            return decodeAv1(raw: raw, ptsUs: ptsUs, isIdr: isIdr)
        }

        let nalus = Self.splitAnnexB(raw)
        guard !nalus.isEmpty else { return true }

        var vclNalus: [Data] = []
        var paramsChanged = false

        for nalu in nalus {
            guard let firstByte = nalu.first else { continue }
            if isHevc {
                let type = (firstByte >> 1) & 0x3F
                switch type {
                case 32: if vps != nalu { vps = nalu; paramsChanged = true }
                case 33: if sps != nalu { sps = nalu; paramsChanged = true }
                case 34: if pps != nalu { pps = nalu; paramsChanged = true }
                default: vclNalus.append(nalu)
                }
            } else {
                let type = firstByte & 0x1F
                switch type {
                case 7: if sps != nalu { sps = nalu; paramsChanged = true }
                case 8: if pps != nalu { pps = nalu; paramsChanged = true }
                default: vclNalus.append(nalu)
                }
            }
        }

        if paramsChanged || session == nil {
            if !rebuildSessionIfReady() {
                return !isIdr
            }
        }
        guard let session, let formatDesc, !vclNalus.isEmpty else {
            return true
        }

        let totalLen = vclNalus.reduce(0) { $0 + 4 + $1.count }
        var avcc = Data(capacity: totalLen)
        for nalu in vclNalus {
            var lenBE = UInt32(nalu.count).bigEndian
            withUnsafeBytes(of: &lenBE) { avcc.append(contentsOf: $0) }
            avcc.append(nalu)
        }
        return submitBuffer(avcc, ptsUs: ptsUs, session: session, formatDesc: formatDesc)
    }

    private func decodeAv1(raw: Data, ptsUs: UInt64, isIdr: Bool) -> Bool {
        if let seq = Self.extractAv1SequenceHeader(from: raw), seq != av1SeqHeader {
            av1SeqHeader = seq
            if !rebuildAv1SessionIfReady() {
                return !isIdr
            }
        } else if session == nil {
            if !rebuildAv1SessionIfReady() {
                return !isIdr
            }
        }
        guard let session, let formatDesc else { return !isIdr }
        return submitBuffer(raw, ptsUs: ptsUs, session: session, formatDesc: formatDesc)
    }

    private func submitBuffer(
        _ payload: Data,
        ptsUs: UInt64,
        session: VTDecompressionSession,
        formatDesc: CMVideoFormatDescription
    ) -> Bool {
        let totalLen = payload.count
        var blockBuffer: CMBlockBuffer?
        let blockStatus = payload.withUnsafeBytes { (buf: UnsafeRawBufferPointer) -> OSStatus in
            guard let base = buf.baseAddress else { return -1 }
            var bb: CMBlockBuffer?
            let s1 = CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault,
                memoryBlock: nil,
                blockLength: totalLen,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil,
                offsetToData: 0,
                dataLength: totalLen,
                flags: 0,
                blockBufferOut: &bb
            )
            guard s1 == noErr, let bb else { return s1 }
            let s2 = CMBlockBufferReplaceDataBytes(with: base, blockBuffer: bb, offsetIntoDestination: 0, dataLength: totalLen)
            blockBuffer = bb
            return s2
        }
        guard blockStatus == noErr, let blockBuffer else { return false }

        var sampleBuffer: CMSampleBuffer?
        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(value: Int64(ptsUs), timescale: 1_000_000),
            decodeTimeStamp: .invalid
        )
        var sampleSize = totalLen
        let sampleStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDesc,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard sampleStatus == noErr, let sampleBuffer else { return false }

        var flagsOut = VTDecodeInfoFlags()
        let ref = Unmanaged.passUnretained(renderer).toOpaque()
        let decodeStatus = VTDecompressionSessionDecodeFrame(
            session,
            sampleBuffer: sampleBuffer,
            flags: [._1xRealTimePlayback],
            frameRefcon: ref,
            infoFlagsOut: &flagsOut
        )
        return decodeStatus == noErr
    }

    func stop() {
        if let session {
            VTDecompressionSessionWaitForAsynchronousFrames(session)
            VTDecompressionSessionInvalidate(session)
        }
        session = nil
        formatDesc = nil
    }

    private func rebuildAv1SessionIfReady() -> Bool {
        guard let seq = av1SeqHeader else { return false }
        let profileLevel: UInt8 = is444 ? 0x2C : 0x0C
        let flags: UInt8 = (is10Bit ? 0x40 : 0x00) | (is444 ? 0x00 : 0x0C)
        var av1C = Data([0x81, profileLevel, flags, 0x00])
        av1C.append(seq)
        let atoms: [CFString: Any] = ["av1C" as CFString: av1C as CFData]
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms: atoms as CFDictionary
        ]
        var newDesc: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            codecType: kCMVideoCodecType_AV1,
            width: width,
            height: height,
            extensions: extensions as CFDictionary,
            formatDescriptionOut: &newDesc
        )
        guard status == noErr, let newDesc else { return false }
        return createOrReuseSession(newDesc: newDesc)
    }

    private func rebuildSessionIfReady() -> Bool {
        var newDesc: CMVideoFormatDescription?
        let status: OSStatus
        if isHevc {
            guard let vps, let sps, let pps else { return false }
            status = vps.withUnsafeBytes { vBuf in
                sps.withUnsafeBytes { sBuf in
                    pps.withUnsafeBytes { pBuf in
                        let ptrs: [UnsafePointer<UInt8>] = [
                            vBuf.bindMemory(to: UInt8.self).baseAddress!,
                            sBuf.bindMemory(to: UInt8.self).baseAddress!,
                            pBuf.bindMemory(to: UInt8.self).baseAddress!,
                        ]
                        let sizes: [Int] = [vps.count, sps.count, pps.count]
                        return CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: 3,
                            parameterSetPointers: ptrs,
                            parameterSetSizes: sizes,
                            nalUnitHeaderLength: 4,
                            extensions: nil,
                            formatDescriptionOut: &newDesc
                        )
                    }
                }
            }
        } else {
            guard let sps, let pps else { return false }
            status = sps.withUnsafeBytes { sBuf in
                pps.withUnsafeBytes { pBuf in
                    let ptrs: [UnsafePointer<UInt8>] = [
                        sBuf.bindMemory(to: UInt8.self).baseAddress!,
                        pBuf.bindMemory(to: UInt8.self).baseAddress!,
                    ]
                    let sizes: [Int] = [sps.count, pps.count]
                    return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                        allocator: kCFAllocatorDefault,
                        parameterSetCount: 2,
                        parameterSetPointers: ptrs,
                        parameterSetSizes: sizes,
                        nalUnitHeaderLength: 4,
                        formatDescriptionOut: &newDesc
                    )
                }
            }
        }
        guard status == noErr, let newDesc else { return false }
        return createOrReuseSession(newDesc: newDesc)
    }

    private func createOrReuseSession(newDesc: CMVideoFormatDescription) -> Bool {
        if let existing = session, VTDecompressionSessionCanAcceptFormatDescription(existing, formatDescription: newDesc) {
            formatDesc = newDesc
            return true
        }
        stop()
        formatDesc = newDesc

        let pixelFormat: OSType
        if is444 {
            pixelFormat = is10Bit
                ? kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange
                : kCVPixelFormatType_444YpCbCr8BiPlanarVideoRange
        } else {
            pixelFormat = is10Bit
                ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
                : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }

        let attrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: pixelFormat,
            kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var callback = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: { _, sourceFrameRefCon, status, _, imageBuffer, _, _ in
                guard status == noErr, let imageBuffer, let sourceFrameRefCon else { return }
                let renderer = Unmanaged<MetalVideoRenderer>.fromOpaque(sourceFrameRefCon).takeUnretainedValue()
                renderer.enqueue(pixelBuffer: imageBuffer)
            },
            decompressionOutputRefCon: nil
        )
        var newSession: VTDecompressionSession?
        let createStatus = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: newDesc,
            decoderSpecification: nil,
            imageBufferAttributes: attrs as CFDictionary,
            outputCallback: &callback,
            decompressionSessionOut: &newSession
        )
        guard createStatus == noErr, let newSession else { return false }
        VTSessionSetProperty(newSession, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        session = newSession
        return true
    }

    private static func extractAv1SequenceHeader(from data: Data) -> Data? {
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            var i = 0
            while i < bytes.count {
                let header = bytes[i]
                let obuType = (header >> 3) & 0x0F
                let hasExt = (header & 0x04) != 0
                let hasSize = (header & 0x02) != 0
                let start = i
                i += 1
                if hasExt {
                    guard i < bytes.count else { break }
                    i += 1
                }
                guard hasSize else { break }
                var size = 0
                var shift = 0
                var validLeb = false
                while i < bytes.count && shift < 56 {
                    let b = bytes[i]
                    i += 1
                    size |= Int(b & 0x7F) << shift
                    if (b & 0x80) == 0 {
                        validLeb = true
                        break
                    }
                    shift += 7
                }
                guard validLeb, size >= 0, size <= bytes.count - i else { break }
                let end = i + size
                if obuType == 1 { // OBU_SEQUENCE_HEADER
                    return data.subdata(in: start..<end)
                }
                i = end
            }
            return nil
        }
    }

    private static func splitAnnexB(_ data: Data) -> [Data] {
        var result: [Data] = []
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let count = bytes.count
            var i = 0
            var nalStart: Int?

            while i < count {
                let is4 = i + 3 < count && bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 0 && bytes[i + 3] == 1
                let is3 = !is4 && i + 2 < count && bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 1
                if is4 || is3 {
                    if let start = nalStart, start < i {
                        result.append(data.subdata(in: start..<i))
                    }
                    i += is4 ? 4 : 3
                    nalStart = i
                } else {
                    i += 1
                }
            }
            if let start = nalStart, start < count {
                result.append(data.subdata(in: start..<count))
            }
        }
        return result
    }
}

/// Zero-copy `CVPixelBuffer` -> `MTLTexture` presenter backed by `CAMetalLayer` on a dedicated render queue.
final class MetalVideoRenderer: NSObject, @unchecked Sendable {
    private struct Uniforms {
        var scale: SIMD2<Float>
        var texelSize: SIMD2<Float>
        var sharpness: Float
        var colorSpace: Int32
        var fullRange: Int32
    }

    private let device: MTLDevice?
    private let queue: MTLCommandQueue?
    private let renderQueue = DispatchQueue(label: "nightjar.metal.render", qos: .userInteractive)
    private var pipeline: MTLRenderPipelineState?
    private var textureCache: CVMetalTextureCache?

    private let lock = NSLock()
    private var latestBuffer: CVPixelBuffer?
    private var colorSpace: Int32 = 0
    private var fullRange: Int32 = 0
    private var scaleMode: StreamScaleMode = .fit
    private var sharpness: Float = 0.0
    private var hasRenderedFirstFrame = false
    private var drawPending = false
    private weak var primaryLayer: CAMetalLayer?
    private weak var secondaryLayer: CAMetalLayer?

    var onPixelBuffer: (@Sendable (CVPixelBuffer) -> Void)?
    var onFirstFrame: (@Sendable () -> Void)?

    override init() {
        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        self.queue = dev?.makeCommandQueue()
        super.init()

        if let dev {
            var cache: CVMetalTextureCache?
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, dev, nil, &cache)
            self.textureCache = cache

            if let lib = dev.makeDefaultLibrary(),
               let vfn = lib.makeFunction(name: "videoVertex"),
               let ffn = lib.makeFunction(name: "videoFragment") {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vfn
                desc.fragmentFunction = ffn
                desc.colorAttachments[0].pixelFormat = .bgra8Unorm
                self.pipeline = try? dev.makeRenderPipelineState(descriptor: desc)
            }
        }
    }

    @MainActor
    func attach(to view: MetalLayerView) {
        configureLayer(view.metalLayer)
        lock.lock()
        primaryLayer = view.metalLayer
        lock.unlock()
    }

    @MainActor
    func attachSecondary(to view: MetalLayerView?) {
        if let view {
            configureLayer(view.metalLayer)
        }
        lock.lock()
        secondaryLayer = view?.metalLayer
        lock.unlock()
    }

    @MainActor
    private func configureLayer(_ layer: CAMetalLayer) {
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.presentsWithTransaction = false
        layer.maximumDrawableCount = 3
        layer.backgroundColor = CGColor(red: 0.035, green: 0.039, blue: 0.051, alpha: 1.0)
    }

    func configure(colorSpace: Int32, fullRange: Int32) {
        lock.lock()
        self.colorSpace = colorSpace
        self.fullRange = fullRange
        lock.unlock()
    }

    func setPresentationOptions(scaleMode: StreamScaleMode, sharpness: Float) {
        lock.lock()
        self.scaleMode = scaleMode
        self.sharpness = sharpness
        lock.unlock()
        requestRender()
    }

    func requestRender() {
        lock.lock()
        let shouldDispatch = !drawPending
        if shouldDispatch { drawPending = true }
        lock.unlock()
        guard shouldDispatch else { return }
        renderQueue.async { [weak self] in
            self?.renderLatest()
        }
    }

    func enqueue(pixelBuffer: CVPixelBuffer) {
        lock.lock()
        latestBuffer = pixelBuffer
        let first = !hasRenderedFirstFrame
        if first { hasRenderedFirstFrame = true }
        let shouldDispatch = !drawPending
        if shouldDispatch { drawPending = true }
        let pipHook = onPixelBuffer
        lock.unlock()

        pipHook?(pixelBuffer)

        if first {
            DispatchQueue.main.async { [weak self] in
                self?.onFirstFrame?()
            }
        }

        guard shouldDispatch else { return }
        renderQueue.async { [weak self] in
            self?.renderLatest()
        }
    }

    private func renderLatest() {
        lock.lock()
        drawPending = false
        let pb = latestBuffer
        let cs = colorSpace
        let fr = fullRange
        let sm = scaleMode
        let sh = sharpness
        let primary = primaryLayer
        let secondary = secondaryLayer
        lock.unlock()

        guard let pb,
              let cache = textureCache,
              let pipeline,
              let queue else {
            return
        }

        let w = CVPixelBufferGetWidthOfPlane(pb, 0)
        let h = CVPixelBufferGetHeightOfPlane(pb, 0)
        let cw = max(CVPixelBufferGetWidthOfPlane(pb, 1), 1)
        let ch = max(CVPixelBufferGetHeightOfPlane(pb, 1), 1)
        let fmt = CVPixelBufferGetPixelFormatType(pb)
        let is10 = fmt == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            || fmt == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
            || fmt == kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange
            || fmt == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange

        var yCvTex: CVMetalTexture?
        var cbcrCvTex: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pb, nil,
            is10 ? .r16Unorm : .r8Unorm, w, h, 0, &yCvTex
        )
        CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pb, nil,
            is10 ? .rg16Unorm : .rg8Unorm, cw, ch, 1, &cbcrCvTex
        )
        guard let yCvTex, let cbcrCvTex,
              let yTex = CVMetalTextureGetTexture(yCvTex),
              let cbcrTex = CVMetalTextureGetTexture(cbcrCvTex) else {
            return
        }

        if let primary {
            draw(layer: primary, yTex: yTex, cbcrTex: cbcrTex, w: w, h: h, cs: cs, fr: fr, sm: sm, sh: sh, pipeline: pipeline, queue: queue)
        }
        if let secondary {
            draw(layer: secondary, yTex: yTex, cbcrTex: cbcrTex, w: w, h: h, cs: cs, fr: fr, sm: sm, sh: sh, pipeline: pipeline, queue: queue)
        }
    }

    private func draw(
        layer: CAMetalLayer,
        yTex: MTLTexture,
        cbcrTex: MTLTexture,
        w: Int,
        h: Int,
        cs: Int32,
        fr: Int32,
        sm: StreamScaleMode,
        sh: Float,
        pipeline: MTLRenderPipelineState,
        queue: MTLCommandQueue
    ) {
        let size = layer.drawableSize
        guard size.width >= 1, size.height >= 1,
              let drawable = layer.nextDrawable() else {
            return
        }

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = drawable.texture
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].storeAction = .store
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0.035, green: 0.039, blue: 0.051, alpha: 1.0)

        let dw = Float(max(size.width, 1))
        let dh = Float(max(size.height, 1))
        let videoAspect = Float(w) / Float(max(h, 1))
        let viewAspect = dw / dh
        let scale: SIMD2<Float>
        switch sm {
        case .fit:
            scale = videoAspect > viewAspect
                ? SIMD2<Float>(1.0, viewAspect / videoAspect)
                : SIMD2<Float>(videoAspect / viewAspect, 1.0)
        case .fill:
            scale = videoAspect > viewAspect
                ? SIMD2<Float>(videoAspect / viewAspect, 1.0)
                : SIMD2<Float>(1.0, viewAspect / videoAspect)
        case .stretch:
            scale = SIMD2<Float>(1.0, 1.0)
        }

        var uniforms = Uniforms(
            scale: scale,
            texelSize: SIMD2<Float>(1.0 / Float(max(w, 1)), 1.0 / Float(max(h, 1))),
            sharpness: sh,
            colorSpace: cs,
            fullRange: fr
        )

        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else {
            return
        }
        enc.setRenderPipelineState(pipeline)
        enc.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.size, index: 0)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.size, index: 0)
        enc.setFragmentTexture(yTex, index: 0)
        enc.setFragmentTexture(cbcrTex, index: 1)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

final class MetalLayerView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    var metalLayer: CAMetalLayer { layer as! CAMetalLayer }
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        let s = scale > 0 ? scale : 1.0
        metalLayer.contentsScale = s
        metalLayer.drawableSize = CGSize(
            width: max(1, (bounds.width * s).rounded()),
            height: max(1, (bounds.height * s).rounded())
        )
        onLayout?()
    }
}

struct MetalVideoView: UIViewRepresentable {
    let renderer: MetalVideoRenderer

    func makeUIView(context: Context) -> MetalLayerView {
        let view = MetalLayerView()
        view.onLayout = { [weak renderer] in
            renderer?.requestRender()
        }
        renderer.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: MetalLayerView, context: Context) {}
}

/// Manages iOS Picture-in-Picture via `AVSampleBufferDisplayLayer` and `AVPictureInPictureController`.
@MainActor
final class StreamPipController: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    @Published private(set) var isSupported = AVPictureInPictureController.isPictureInPictureSupported()
    @Published private(set) var isActive = false

    let displayLayer = AVSampleBufferDisplayLayer()
    private var pipController: AVPictureInPictureController?

    override init() {
        super.init()
        displayLayer.videoGravity = .resizeAspect
        if isSupported {
            let source = AVPictureInPictureController.ContentSource(
                sampleBufferDisplayLayer: displayLayer,
                playbackDelegate: self
            )
            let pip = AVPictureInPictureController(contentSource: source)
            pip.delegate = self
            pip.canStartPictureInPictureAutomaticallyFromInline = true
            self.pipController = pip
        }
    }

    func toggle() {
        guard let pipController else { return }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else {
            pipController.startPictureInPicture()
        }
    }

    nonisolated func enqueue(pixelBuffer: CVPixelBuffer) {
        var formatDesc: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDesc
        )
        guard let formatDesc else { return }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 60),
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDesc,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard let sampleBuffer else { return }
        struct SendableSampleBuffer: @unchecked Sendable { let buffer: CMSampleBuffer }
        let box = SendableSampleBuffer(buffer: sampleBuffer)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.displayLayer.status == .failed {
                self.displayLayer.flush()
            }
            self.displayLayer.enqueue(box.buffer)
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isActive = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isActive = false }
    }
}

extension StreamPipController: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {}
    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }
    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool { false }
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

/// Renders the stream onto an external AirPlay / HDMI / USB-C display when connected.
@MainActor
final class ExternalDisplayManager {
    private var window: UIWindow?
    private var observers: [NSObjectProtocol] = []
    private weak var renderer: MetalVideoRenderer?

    func start(renderer: MetalVideoRenderer, enabled: Bool) {
        self.renderer = renderer
        guard enabled else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIScreen.didConnectNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.sync() }
        })
        observers.append(center.addObserver(forName: UIScreen.didDisconnectNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.sync() }
        })
        sync()
    }

    func stop() {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
        renderer?.attachSecondary(to: nil)
        window?.isHidden = true
        window = nil
    }

    private func sync() {
        guard let renderer else { return }
        let externalScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.session.role == .windowExternalDisplayNonInteractive }

        guard let externalScene else {
            renderer.attachSecondary(to: nil)
            window?.isHidden = true
            window = nil
            return
        }

        let view = MetalLayerView(frame: externalScene.screen.bounds)
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let vc = UIViewController()
        vc.view = view
        let win = UIWindow(windowScene: externalScene)
        win.rootViewController = vc
        win.isHidden = false
        self.window = win
        renderer.attachSecondary(to: view)
    }
}
