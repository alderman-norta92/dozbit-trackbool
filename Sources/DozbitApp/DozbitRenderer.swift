import Foundation
import Metal
import QuartzCore
import simd

/// What one frame of Dozbit looks like.
struct DozbitPose {
    var orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) // ball local -> world
    var lift: Float = 0                                       // body y offset
    var scale = SIMD3<Float>(1, 1, 1)                         // squish
    var face = DozbitFace()
    var glow = SIMD3<Float>(1, 0.16, 0.27)                    // roller tips
}

/// Fixed camera, shared by the shader and by hit-testing.
enum DozbitCamera {
    static let position = SIMD3<Float>(0, 1.5, 6.1)
    static let target = SIMD3<Float>(0, -0.12, 0)
    static let fovY: Float = 30 * .pi / 180

    static var forward: SIMD3<Float> { simd_normalize(target - position) }
    static var right: SIMD3<Float> { simd_normalize(simd_cross(forward, [0, 1, 0])) }
    static var up: SIMD3<Float> { simd_cross(right, forward) }

    /// Ball centre and radius in view points, for a view of `size`.
    static func ballOnScreen(size: CGSize) -> (CGPoint, Double) {
        let f = Double(size.height) / 2 / Double(tan(fovY / 2))
        func project(_ p: SIMD3<Float>) -> CGPoint {
            let v = p - position
            let z = Double(simd_dot(v, forward))
            return CGPoint(x: Double(size.width) / 2 + f * Double(simd_dot(v, right)) / z,
                           y: Double(size.height) / 2 + f * Double(simd_dot(v, up)) / z)
        }
        let c = project([0, 0, 0]), e = project(right)
        return (c, max(10, Double(hypot(e.x - c.x, e.y - c.y))))
    }
}

private struct Uniforms {
    var camPos, camRight, camUp, camFwd: SIMD4<Float>
    var ballCenter, ballScale, ballRotInv, glow, eyes, gaze, params, viewport: SIMD4<Float>
}

final class DozbitRenderer {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let texture: MTLTexture
    private let sampler: MTLSamplerState

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let lib = try device.makeLibrary(source: DozbitShader.source, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: "vmain")
            desc.fragmentFunction = lib.makeFunction(name: "fmain")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
            pipeline = try device.makeRenderPipelineState(descriptor: desc)
            texture = try Self.bakeSkin(device: device, queue: queue, library: lib)
        } catch {
            NSLog("Dozbit renderer: \(error)")
            return nil
        }
        let sd = MTLSamplerDescriptor()
        sd.minFilter = .linear
        sd.magFilter = .linear
        sd.mipFilter = .linear
        sd.sAddressMode = .repeat
        sd.tAddressMode = .clampToEdge
        sampler = device.makeSamplerState(descriptor: sd)!
    }

    /// Draw the procedural skin into a texture once, with mipmaps.
    private static func bakeSkin(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) throws -> MTLTexture {
        struct SkinError: Error {}
        let w = 2048, h = 1024
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "vmain")
        desc.fragmentFunction = library.makeFunction(name: "fskin")
        desc.colorAttachments[0].pixelFormat = .rgba8Unorm_srgb
        let bake = try device.makeRenderPipelineState(descriptor: desc)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: w, height: h, mipmapped: true)
        td.usage = [.renderTarget, .shaderRead]
        td.storageMode = .private
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].loadAction = .dontCare
        rp.colorAttachments[0].storeAction = .store
        guard let tex = device.makeTexture(descriptor: td), let cb = queue.makeCommandBuffer() else { throw SkinError() }
        rp.colorAttachments[0].texture = tex
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { throw SkinError() }
        var size = SIMD2<Float>(Float(w), Float(h))
        enc.setRenderPipelineState(bake)
        enc.setFragmentBytes(&size, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        guard let blit = cb.makeBlitCommandEncoder() else { throw SkinError() }
        blit.generateMipmaps(for: tex)
        blit.endEncoding()
        cb.commit()
        return tex
    }

    private func encode(_ pose: DozbitPose, size: CGSize, target: MTLTexture, into cb: MTLCommandBuffer) {
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = target
        rp.colorAttachments[0].loadAction = .dontCare
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        let inv = pose.orientation.inverse, f = pose.face
        var u = Uniforms(
            camPos: SIMD4(DozbitCamera.position, 0),
            camRight: SIMD4(DozbitCamera.right, 0),
            camUp: SIMD4(DozbitCamera.up, 0),
            camFwd: SIMD4(DozbitCamera.forward, 0),
            ballCenter: [0, pose.lift, 0, 0],
            ballScale: SIMD4(pose.scale, 0),
            ballRotInv: inv.vector,
            glow: SIMD4(pose.glow, 0),
            eyes: SIMD4<Float>(SIMD4(f.eyes.x, f.eyes.y, f.happy, f.grin)),
            gaze: SIMD4<Float>(SIMD4(f.gaze.x, f.gaze.y, f.tips.x, f.tips.y)),
            params: [tan(DozbitCamera.fovY / 2), Float(size.width / size.height), 0, 0],
            viewport: [Float(size.width), Float(size.height), 0, 0]
        )
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        enc.setFragmentTexture(texture, index: 0)
        enc.setFragmentSamplerState(sampler, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    /// Draw a frame into the layer now. `presented` reports when it reached the screen.
    func render(_ pose: DozbitPose, to layer: CAMetalLayer, presented: ((CFTimeInterval) -> Void)? = nil) {
        guard layer.drawableSize.width > 0,
              let drawable = layer.nextDrawable(),
              let cb = queue.makeCommandBuffer() else { return }
        encode(pose, size: layer.drawableSize, target: drawable.texture, into: cb)
        if let presented {
            drawable.addPresentedHandler { d in
                if d.presentedTime > 0 { presented(d.presentedTime) }
            }
        }
        cb.present(drawable)
        cb.commit()
    }

    /// Offscreen render for design review (`--snapshot`).
    func snapshot(_ pose: DozbitPose, size: Int) -> CGImage? {
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: size, height: size, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]
        td.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: td), let cb = queue.makeCommandBuffer() else { return nil }
        encode(pose, size: CGSize(width: size, height: size), target: tex, into: cb)
        cb.commit()
        cb.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        tex.getBytes(&bytes, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let ctx = CGContext(data: &bytes, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info.rawValue) else { return nil }
        return ctx.makeImage()
    }
}
