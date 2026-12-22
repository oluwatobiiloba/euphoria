// clean <strength> <in.png> <out.png> …   Takes the last fine grain out of a render and leaves its texture alone: each
// pixel becomes the average of nearby pixels whose surroundings look the same (non-local means).
import AppKit; import Metal
let a = CommandLine.arguments, dev = MTLCreateSystemDefaultDevice()!, queue = dev.makeCommandQueue()!
let lib = try! dev.makeLibrary(source: """
#include <metal_stdlib>
using namespace metal;
kernel void clean(texture2d<float> p [[texture(0)]], texture2d<float,access::write> o [[texture(1)]], constant float& h [[buffer(0)]], constant uint& from [[buffer(1)]], uint2 g [[thread_position_in_grid]]){ g.y+=from;
  constexpr sampler s(coord::pixel, address::clamp_to_edge); constexpr int R=6,Q=2; float2 c=float2(g)+.5; float3 here[25]; int n=0; for(int y=-Q;y<=Q;y++)for(int x=-Q;x<=Q;x++)here[n++]=p.sample(s,c+float2(x,y)).xyz;
  float3 sum=0; float all=0,most=0; for(int j=-R;j<=R;j++)for(int i=-R;i<=R;i++){ if(!i&&!j)continue; float d=0; n=0; for(int y=-Q;y<=Q;y++)for(int x=-Q;x<=Q;x++){ float3 e=here[n++]-p.sample(s,c+float2(x+i,y+j)).xyz; d+=dot(e,e); }
    float w=exp(-max(d/75-2*h*h*.6,0.)/(h*h*.5)); most=max(most,w); all+=w; sum+=w*p.sample(s,c+float2(i,j)).xyz; }
  most=max(most,1e-4); o.write(float4((sum+most*here[12])/(all+most),1),g); }
""", options: nil), pipe = try! dev.makeComputePipelineState(function: lib.makeFunction(name: "clean")!)
var h = Float(a[1])! / 255
for k in stride(from: 2, to: a.count - 1, by: 2) {
  let im = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(filePath: a[k]) as CFURL, nil)!, 0, nil)!, W = im.width, H = im.height, sp = CGColorSpace(name: CGColorSpace.sRGB)!
  let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: sp, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; c.draw(im, in: CGRect(x: 0, y: 0, width: W, height: H))
  let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: false); d.usage = [.shaderRead, .shaderWrite]; let i = dev.makeTexture(descriptor: d)!, o = dev.makeTexture(descriptor: d)!
  i.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: W * 4)
  // in strips, so that the screen stays responsive
  for y in stride(from: 0, to: H, by: 256) { let cb = queue.makeCommandBuffer()!, e = cb.makeComputeCommandEncoder()!; e.setComputePipelineState(pipe); e.setTexture(i, index: 0); e.setTexture(o, index: 1); e.setBytes(&h, length: 4, index: 0); var from = UInt32(y); e.setBytes(&from, length: 4, index: 1); e.dispatchThreads(MTLSize(width: W, height: min(256, H - y), depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding(); cb.commit(); cb.waitUntilCompleted() }
  o.getBytes(c.data!, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
  try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: a[k + 1])) }
