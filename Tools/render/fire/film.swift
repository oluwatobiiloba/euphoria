// PHOTO=<picture> film <layers folder> <light> <width> <height> <flames.bin> <frames> <cross> <out.mov> [previews folder]
// Puts the flames into the photo of the hearth, with the bricks and the floor lit by them, as a film that repeats without a seam.
import AVFoundation; import Metal; import MetalPerformanceShaders; import VideoToolbox; import ImageIO; import UniformTypeIdentifiers
let a = CommandLine.arguments, W = Int(a[3])!, H = Int(a[4])!, N = Int(a[6])!, X = Int(a[7])!, light = a[2], env = ProcessInfo.processInfo.environment
func E(_ n: String, _ d: Float) -> Float { env[n].flatMap(Float.init) ?? d }
let src = """
#include <metal_stdlib>
using namespace metal;
static float3 agx(float3 c, float e){ const float3x3 I=float3x3(float3(.856627153315983,.137318972929847,.11189821299995),float3(.0951212405381588,.761241990602591,.0767994186031903),float3(.0482516061458583,.101439036467562,.811302368396859)),O=float3x3(float3(1.1271005818144368,-.1413297634984383,-.14132976349843826),float3(-.11060664309660323,1.157823702216272,-.11060664309660294),float3(-.016493938717834573,-.016493938717834257,1.2519364065950405)),A=float3x3(float3(1.6605,-.1246,-.0182),float3(-.5876,1.1329,-.1006),float3(-.0728,-.0083,1.1187)),B=float3x3(float3(.6274,.0691,.0164),float3(.3293,.9195,.0880),float3(.0433,.0113,.8956));
  c=I*(B*(c*e)); c=saturate((log2(max(c,1e-10))+12.47393)/16.499999); float3 x2=c*c,x4=x2*x2; c=15.5*x4*x2-40.14*x4*c+31.96*x4-6.868*x2*c+.4298*x2+.1191*c-.00232; return saturate(A*pow(max(O*c,0.),2.2)); }
static float h2(float2 p){ float3 q=fract(p.xyx*.1031); q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z); }
static float vn(float2 p){ float2 i=floor(p),f=fract(p); f=f*f*(3-2*f); return mix(mix(h2(i),h2(i+float2(1,0)),f.x),mix(h2(i+float2(0,1)),h2(i+1),f.x),f.y); }
struct U { float4 w; float fire, exposure, gain, halo; float4 sparks[24]; float heat[24]; };
kernel void mixup(texture2d<float> b [[texture(0)]], texture2d<float> l1 [[texture(1)]], texture2d<float> l2 [[texture(2)]], texture2d<float> l3 [[texture(3)]], texture2d<float> f [[texture(4)]], texture2d<float> g1 [[texture(5)]], texture2d<float> g2 [[texture(6)]], texture2d<float,access::write> o [[texture(7)]], texture2d<float> em [[texture(8)]], texture2d<float> photo [[texture(9)]], constant U& u [[buffer(0)]], uint2 p [[thread_position_in_grid]]){
  float2 s=(float2(p)+.5)/float2(o.get_width(),o.get_height()); float k=min(min(s.x,1-s.x)*float(o.get_width())/90.,s.y*float(o.get_height())/22.); k=smoothstep(0.,1.,k); float3 w=mix(float3(1),u.w.xyz,k);
  float3 c=agx(b.read(p).xyz+u.fire*(l1.read(p).xyz*w.x+l2.read(p).xyz*w.y+l3.read(p).xyz*w.z),u.exposure); float3 e=(f.read(p).xyz+u.halo*(g1.read(p).xyz*.6+g2.read(p).xyz))*k*u.gain;
  // coals breathe slowly, each in its own time
  float2 q=float2(p)/float(o.get_width()); float slow=.5+.5*sin(6.2831853*(u.w.w*2+2.5*vn(q*34))); float3 m=em.read(p).xyz; e+=m*float3(1,.62,.25)*(.5+.8*slow)*mix(1.,(u.w.x+u.w.y+u.w.z)/3,.6)*.85;
  float unit=float(o.get_width())/560; for(int i=0;i<24;i++) if(u.heat[i]>0){ float2 a=u.sparks[i].xy*unit,b=u.sparks[i].zw*unit-a,z=float2(p)+.5; float d=length(z-a-b*saturate(dot(z-a,b)/max(dot(b,b),1e-3)))/(unit*.42); e+=u.heat[i]*(float3(1,.5,.16)*2.6*exp(-d*d)+float3(1,.35,.08)*.12*exp(-d*.5)); }
  c=1-(1-c)*exp(-e);
  c=select(1.055*pow(c,1/2.4)-.055,c*12.92,c<=.0031308);
  // the edges are the photograph itself, so that no seam shows
  float edge=min(min(s.x,1-s.x)*560,s.y*228); c=mix(photo.read(p).xyz,c,smoothstep(0.,14.,edge)); o.write(float4(c,1),p); }
"""
let dev = MTLCreateSystemDefaultDevice()!, lib = try! dev.makeLibrary(source: src, options: nil), pipe = try! dev.makeComputePipelineState(function: lib.makeFunction(name: "mixup")!), queue = dev.makeCommandQueue()!
func T(_ f: MTLPixelFormat) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: W, height: H, mipmapped: false); d.usage = [.shaderRead, .shaderWrite]; return dev.makeTexture(descriptor: d)! }
let layers = try! ["\(light)-none-base", "night-none-L1", "night-none-L2", "night-none-L3", "night-none-E"].map { n -> MTLTexture in let t = T(.rgba32Float), d = try Data(contentsOf: URL(filePath: "\(a[1])/hearth-\(n)-\(W)x\(H).bin")); d.withUnsafeBytes { r in for j in 0..<H { t.replace(region: MTLRegionMake2D(0, j, W, 1), mipmapLevel: 0, withBytes: r.baseAddress! + (H - 1 - j) * W * 16, bytesPerRow: W * 16) } }; return t }
// the hearth at rest, without flames, for the photo to join up with
let flames = try! Data(contentsOf: URL(filePath: a[5]), options: .mappedIfSafe), size = W * H * 6
let sums = (try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(filePath: a[5] + ".json"))) as! [[Double]]).map { $0.map(Float.init) }
func pair(_ i: Int) -> (Int, Int, Float) { i < X ? (N + i, i, Float(i) / Float(X)) : (i, i, 1) }
// how strongly each third of the fire shines: softened, because a room answers slower than a flame
var glow = (0..<N).map { i -> [Float] in let (p, q, k) = pair(i); return (0..<3).map { sums[p][$0] * (1 - k) + sums[q][$0] * k } }
let mean = (0..<3).map { c in glow.map { $0[c] }.reduce(0, +) / Float(N) }, all = mean.reduce(0, +) / 3
glow = glow.map { g in (0..<3).map { c in pow(max(0.05, 0.6 * g[c] / max(mean[c], 1e-3) + 0.4 * (g.reduce(0, +) / 3) / all), E("LIVELY", 0.6)) } }
glow = (0..<N).map { i in (0..<3).map { c in (-2...2).map { glow[(i + $0 + N) % N][c] }.reduce(0, +) / 5 } }
// the part of the finished photograph that the film covers: 560 by 228 of its 1040 by 660 units, from (240, 432)
let whole = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(filePath: env["PHOTO"]!) as CFURL, nil)!, 0, nil)!, unit = Double(whole.width) / 1040
let piece = whole.cropping(to: CGRect(x: 240 * unit, y: 432 * unit, width: 560 * unit, height: 228 * unit))!, photo = T(.rgba8Unorm)
var under = [UInt8](repeating: 0, count: W * H * 4)
CGContext(data: &under, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(piece, in: CGRect(x: 0, y: 0, width: W, height: H))
photo.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: under, bytesPerRow: W * 4)
print("film \(W)x\(H), photograph's part \(piece.width)x\(piece.height)")
let flame = T(.rgba16Float), g1 = T(.rgba16Float), g2 = T(.rgba16Float), out = T(.rgba16Float), b1 = MPSImageGaussianBlur(device: dev, sigma: Float(W) / 110), b2 = MPSImageGaussianBlur(device: dev, sigma: Float(W) / 26)
// Now and then a spark flies up and dies: where each is now and a moment ago, in picture units from the film's corner.
func sparks(_ i: Int) -> [Float] { var at = [Float](repeating: 0, count: 96), heat = [Float](repeating: 0, count: 24), slot = 0
  func r(_ n: Int, _ k: Int) -> Float { let x = sin(Float(n) * 12.9898 + Float(k) * 78.233) * 43758.547; return x - x.rounded(.down) }
  for n in 0..<26 { let burst = Float(n % 7) * 1.13 + r(n, 1) * 0.5, life = 0.5 + 0.9 * r(n, 2), loop = Float(N) / 30; var t = Float(i) / 30 - burst; if t < 0 { t += loop }; guard t < life, slot < 24 else { continue }
    func place(_ t: Float) -> SIMD2<Float> { let x0 = 280 + (r(n, 3) - 0.5) * 150, y0: Float = 122 - 26 * r(n, 4), sway = 5 + 9 * r(n, 5); return SIMD2(x0 + (r(n, 6) - 0.5) * 46 * t + sway * t * sin(t * (5 + 5 * r(n, 7)) + 6.28 * r(n, 8)), y0 - (55 + 70 * r(n, 9)) * t - 18 * t * t) }
    let p = place(t), q = place(max(0, t - 0.02)); guard p.y > 14 else { continue }
    at[slot * 4] = p.x; at[slot * 4 + 1] = p.y; at[slot * 4 + 2] = q.x; at[slot * 4 + 3] = q.y; heat[slot] = min(1, t * 12) * pow(1 - t / life, 0.8) * (0.65 + 0.35 * sin(t * 40 + Float(n))); slot += 1 }
  return at + heat }
try? FileManager.default.removeItem(atPath: a[8])
let writer = try! AVAssetWriter(outputURL: URL(filePath: a[8]), fileType: .mov)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: W, AVVideoHeightKey: H,
  AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
  AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(E("MBPS", 5) * 1e6), AVVideoExpectedSourceFrameRateKey: 30, AVVideoMaxKeyFrameIntervalKey: 60, AVVideoAllowFrameReorderingKey: false, AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel as String]])
let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_64RGBAHalf, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
input.expectsMediaDataInRealTime = false; writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
var mixed = [Float16](repeating: 0, count: W * H * 4), px = [Float16](repeating: 0, count: W * H * 4)
let base: Float = (light == "night" ? 1.25 : 1.15), gain = E("GAIN", 5), fire = E("FIRE", 0.36), halo = E("HALO", 0.09)
for i in 0..<N { let (p, q, k) = pair(i)
  flames.withUnsafeBytes { r in let A = (r.baseAddress! + p * size).assumingMemoryBound(to: Float16.self), B = (r.baseAddress! + q * size).assumingMemoryBound(to: Float16.self), kk = Float16(k)
    mixed.withUnsafeMutableBufferPointer { m in for j in 0..<(W * H) { for c in 0..<3 { m[j * 4 + c] = k == 1 ? B[j * 3 + c] : A[j * 3 + c] * (1 - kk) + B[j * 3 + c] * kk } } } }
  flame.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: mixed, bytesPerRow: W * 8)
  let cb = queue.makeCommandBuffer()!; b1.encode(commandBuffer: cb, sourceTexture: flame, destinationTexture: g1); b2.encode(commandBuffer: cb, sourceTexture: flame, destinationTexture: g2)
  let enc = cb.makeComputeCommandEncoder()!; enc.setComputePipelineState(pipe); for (n, t) in (layers[0..<4] + [flame, g1, g2, out, layers[4], photo]).enumerated() { enc.setTexture(t, index: n) }
  var u: [Float] = [glow[i][0], glow[i][1], glow[i][2], Float(i) / Float(N), fire, base, gain, halo] + sparks(i) + [0, 0]; enc.setBytes(&u, length: 4 * u.count, index: 0); enc.dispatchThreads(MTLSize(width: W, height: H, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
  out.getBytes(&px, bytesPerRow: W * 8, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
  var pb: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, feed.pixelBufferPool!, &pb); CVPixelBufferLockBaseAddress(pb!, []); let row = CVPixelBufferGetBytesPerRow(pb!), to = CVPixelBufferGetBaseAddress(pb!)!; px.withUnsafeBytes { r in for j in 0..<H { memcpy(to + j * row, r.baseAddress! + j * W * 8, W * 8) } }; CVPixelBufferUnlockBaseAddress(pb!, [])
  while !input.isReadyForMoreMediaData { usleep(2000) }; feed.append(pb!, withPresentationTime: CMTime(value: Int64(i), timescale: 30))
  if a.count > 9, i % max(1, N / 6) == 0 { var o = [UInt8](repeating: 255, count: W * H * 4); for j in 0..<(W * H * 4) where j % 4 != 3 { o[j] = UInt8(max(0, min(255, Float(px[j]) * 255 + 0.5))) }
    let im = CGContext(data: &o, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    let d = CGImageDestinationCreateWithURL(URL(filePath: "\(a[9])/\(light)-\(String(format: "%03d", i)).png") as CFURL, UTType.png.identifier as CFString, 1, nil)!; CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) } }
input.markAsFinished(); let done = DispatchSemaphore(value: 0); writer.finishWriting { done.signal() }; done.wait()
print(light, writer.status == .completed ? "made" : "FAILED \(String(describing: writer.error))", (try! FileManager.default.attributesOfItem(atPath: a[8])[.size] as! Int) / 1024, "KB; glow", glow.map { $0[1] }.min()!, glow.map { $0[1] }.max()!)
