// The fire in the fireplace. A gas simulation on the graphics chip: hot gas leaves the logs, rises, curls and burns out.
// burn <depth.bin> <width> <height> <frames> <out.bin> [preview folder]
import Foundation; import Metal; import simd; import ImageIO; import UniformTypeIdentifiers
let a = CommandLine.arguments, W = Int(a[2])!, H = Int(a[3])!, frames = Int(a[4])!, folder = a.count > 6 ? a[6] : nil
let src = """
#include <metal_stdlib>
using namespace metal;
struct U { float4 lo; float4 size; float dt, t, cell, buoy; float swirl, burn, seed, expand; float much, pad0, pad1, pad2; float4 logs[10]; float4 crop; };
constexpr sampler S(coord::normalized, filter::linear, address::clamp_to_edge);
static float h(float3 p){ p=fract(p*float3(.1031,.1030,.0973)); p+=dot(p,p.yxz+33.33); return fract((p.x+p.y)*p.z); }
static float vn(float3 p){ float3 i=floor(p),f=fract(p); f=f*f*(3-2*f); return mix(mix(mix(h(i),h(i+float3(1,0,0)),f.x),mix(h(i+float3(0,1,0)),h(i+float3(1,1,0)),f.x),f.y),mix(mix(h(i+float3(0,0,1)),h(i+float3(1,0,1)),f.x),mix(h(i+float3(0,1,1)),h(i+float3(1,1,1)),f.x),f.y),f.z); }
static float fb(float3 p){ return vn(p)*.55+vn(p*2.1+7)*.3+vn(p*4.3+3)*.15; }
static float logs(float3 p, constant U& u){ float d=1e3; for(int i=0;i<5;i++){ float3 a=u.logs[i*2].xyz,b=u.logs[i*2+1].xyz-a; float k=clamp(dot(p-a,b)/dot(b,b),0.,1.); d=min(d,length(p-a-b*k)-u.logs[i*2].w); } return d; }
static float3 at(uint3 g, texture3d<float> v){ return (float3(g)+.5)/float3(v.get_width(),v.get_height(),v.get_depth()); }
kernel void solid(texture3d<float,access::write> o[[texture(0)]], constant U& u[[buffer(0)]], uint3 g[[thread_position_in_grid]]){ float3 p=u.lo.xyz+(float3(g)+.5)*u.cell; o.write(float4(logs(p,u)),g); }
kernel void advect(texture3d<float> v[[texture(0)]], texture3d<float> q[[texture(1)]], texture3d<float,access::write> o[[texture(2)]], constant U& u[[buffer(0)]], constant float& s[[buffer(1)]], uint3 g[[thread_position_in_grid]]){
  float3 n=float3(v.get_width(),v.get_height(),v.get_depth()),c=(float3(g)+.5)/n,k=s*u.dt/(u.cell*n); float3 m=c-v.read(g).xyz*k*.5; o.write(q.sample(S,c-v.sample(S,m).xyz*k),g); }
kernel void sharpen(texture3d<float> v[[texture(0)]], texture3d<float> q[[texture(1)]], texture3d<float> f[[texture(2)]], texture3d<float> b[[texture(3)]], texture3d<float,access::write> o[[texture(4)]], constant U& u[[buffer(0)]], uint3 g[[thread_position_in_grid]]){
  float3 n=float3(v.get_width(),v.get_height(),v.get_depth()),c=(float3(g)+.5)/n,k=u.dt/(u.cell*n); float3 m=c-v.sample(S,c-v.read(g).xyz*k*.5).xyz*k; float r=f.read(g).x+.5*(q.read(g).x-b.read(g).x);
  float3 z=m*n-.5; int3 i=int3(floor(z)); float lo=1e9,hi=-1e9; for(int e=0;e<8;e++){ int3 w=clamp(i+int3(e&1,(e>>1)&1,e>>2),int3(0),int3(n)-1); float x=q.read(uint3(w)).x; lo=min(lo,x); hi=max(hi,x);} o.write(float4(clamp(r,lo,hi)),g); }
kernel void curl(texture3d<float> v[[texture(0)]], texture3d<float,access::write> o[[texture(1)]], uint3 g[[thread_position_in_grid]]){ int3 n=int3(v.get_width(),v.get_height(),v.get_depth())-1,i=int3(g);
  #define R(x,y,z) v.read(uint3(clamp(i+int3(x,y,z),int3(0),n))).xyz
  float3 dx=R(1,0,0)-R(-1,0,0),dy=R(0,1,0)-R(0,-1,0),dz=R(0,0,1)-R(0,0,-1); float3 w=.5*float3(dy.z-dz.y,dz.x-dx.z,dx.y-dy.x); o.write(float4(w,length(w)),g); }
kernel void force(texture3d<float> v[[texture(0)]], texture3d<float> y[[texture(1)]], texture3d<float> w[[texture(2)]], texture3d<float> sd[[texture(3)]], texture3d<float,access::write> o[[texture(4)]], texture3d<float,access::write> yo[[texture(5)]], constant U& u[[buffer(0)]], uint3 g[[thread_position_in_grid]]){
  int3 n=int3(v.get_width(),v.get_height(),v.get_depth())-1,i=int3(g); float3 p=u.lo.xyz+(float3(g)+.5)*u.cell; float d=sd.read(g).x, Y=y.read(g).x; float3 V=v.read(g).xyz;
  #define M(x,y,z) w.read(uint3(clamp(i+int3(x,y,z),int3(0),n))).w
  float3 e=float3(M(1,0,0)-M(-1,0,0),M(0,1,0)-M(0,-1,0),M(0,0,1)-M(0,0,-1)); e/=length(e)+1e-4; V+=cross(e,w.read(g).xyz)*u.swirl*u.dt*60;
  // burn: quickly at the thin cool edge, slowly in the thick middle
  Y=max(0.,Y-u.dt*u.burn*(.55+1.1*(1-Y)));
  float3 q=p-float3(u.logs[0].x*.5+u.logs[1].x*.5,0,u.lo.z+u.size.z*.5); float edge=smoothstep(1.28,.75,abs(q.x))*smoothstep(.5,.2,abs(q.z));
  float breath=.75+.5*vn(float3(u.t*.9,3,u.seed)), n1=fb(float3(p.x*2.6,p.z*3.2+p.y*2,u.t*.55+u.seed)), on=smoothstep(u.much,u.much+.1,n1*breath+.1*(1-abs(q.x)));
  float up=(sd.read(uint3(clamp(i+int3(0,1,0),int3(0),n))).x-sd.read(uint3(clamp(i-int3(0,1,0),int3(0),n))).x)/(2*u.cell); float skin=smoothstep(.045,.012,abs(d-.01))*smoothstep(-.1,.75,up-.5*smoothstep(0.,.3,q.z)), src=on*edge*skin*smoothstep(-.35,.1,u.lo.w-p.y+.55);
  float bed=.8*on*edge*smoothstep(.06,.02,abs(p.y-u.lo.w))*step(.0,d);
  src=max(src,bed); Y=max(Y,src);
  V.y+=u.buoy*Y*(1-.25*Y)*u.dt; V.xz+=(float2(vn(float3(p.xy*2.2,u.t*1.3+u.seed)),vn(float3(p.zy*2.2,u.t*1.3+9+u.seed)))-.5)*u.dt*9; V.z-=u.dt*1.2*Y;
  V*=exp(-u.dt*(Y>.02?.25:1.6)); if(d<0){V=0;Y=0;} V=clamp(V,-14.,14.); o.write(float4(V,src),g); yo.write(float4(Y),g); }
kernel void diverge(texture3d<float> v[[texture(0)]], texture3d<float,access::write> o[[texture(1)]], constant U& u[[buffer(0)]], uint3 g[[thread_position_in_grid]]){ int3 n=int3(v.get_width(),v.get_height(),v.get_depth())-1,i=int3(g);
  float d=.5*(R(1,0,0).x-R(-1,0,0).x+R(0,1,0).y-R(0,-1,0).y+R(0,0,1).z-R(0,0,-1).z); o.write(float4(d-v.read(g).w*u.expand*u.cell),g); }
kernel void jacobi(texture3d<float> p[[texture(0)]], texture3d<float> d[[texture(1)]], texture3d<float,access::write> o[[texture(2)]], uint3 g[[thread_position_in_grid]]){ int3 n=int3(p.get_width(),p.get_height(),p.get_depth())-1,i=int3(g);
  #define P(x,y,z) p.read(uint3(clamp(i+int3(x,y,z),int3(0),n)))[0]
  float s=P(1,0,0)+P(-1,0,0)+P(0,-1,0)+(i.y==n.y?0:P(0,1,0))+P(0,0,1)+P(0,0,-1); o.write(float4((s-d.read(g).x)/6),g); }
kernel void project(texture3d<float> v[[texture(0)]], texture3d<float> p[[texture(1)]], texture3d<float> sd[[texture(2)]], texture3d<float,access::write> o[[texture(3)]], uint3 g[[thread_position_in_grid]]){ int3 n=int3(v.get_width(),v.get_height(),v.get_depth())-1,i=int3(g);
  float3 V=v.read(g).xyz-.5*float3(P(1,0,0)-P(-1,0,0),P(0,1,0)-P(0,-1,0),P(0,0,1)-P(0,0,-1)); if(sd.read(g).x<0)V=0; if(i.y==0)V.y=max(V.y,0.); o.write(float4(V,0),g); }
// the light each bit of gas gives: bluish and faint where it leaves the wood, then yellow, then orange, then red as it dies
static float3 glow(float Y){ float a=smoothstep(.03,.22,Y),b=smoothstep(1.,.86,Y); float3 c=mix(float3(1.,.13,.012),float3(1.,.36,.055),smoothstep(.05,.45,Y)); c=mix(c,float3(1.,.5,.13),smoothstep(.45,.85,Y)); return c*a*(.12+.88*b)*(.35+1.25*smoothstep(.1,.6,Y))+float3(.03,.07,.25)*(1-b)*a*.35; }
kernel void look(texture3d<float> y[[texture(0)]], texture2d<float> depth[[texture(1)]], texture2d<float,access::read_write> o[[texture(2)]], constant U& u[[buffer(0)]], constant float2& k[[buffer(1)]], uint2 g[[thread_position_in_grid]]){
  float2 s=(float2(g)+.5)/float2(o.get_width(),o.get_height()); float px=mix(u.crop.x,u.crop.y,s.x),py=mix(u.crop.z,u.crop.w,s.y); float3 c=float3(0,6.4,14),r=normalize(float3((px-520)/100,(490-py)/100,0)-c);
  float3 q=depth.read(g).xyz; float far=length(q)>0?length(q-c):1e3; float3 A=(u.lo.xyz-c)/r,B=(u.lo.xyz+u.size.xyz-c)/r,lo=min(A,B),hi=max(A,B); float t0=max(max(lo.x,lo.y),lo.z),t1=min(min(min(hi.x,hi.y),hi.z),far); float3 e=0; float st=u.cell*.8;
  for(float t=t0+st*h(float3(g.x,g.y,3));t<t1;t+=st){ float3 z=(c+r*t-u.lo.xyz)/u.size.xyz; float Y=y.sample(S,z).x; if(Y>.02) e+=glow(Y)*st; }
  float4 was=k.x>0?o.read(g):float4(0); o.write(was+float4(e*k.y,1),g); }
"""
let dev = MTLCreateSystemDefaultDevice()!, lib = try! dev.makeLibrary(source: src, options: nil), queue = dev.makeCommandQueue()!
func K(_ n: String) -> MTLComputePipelineState { try! dev.makeComputePipelineState(function: lib.makeFunction(name: n)!) }
struct U { var lo = SIMD4<Float>(), size = SIMD4<Float>(), dt: Float = 0, t: Float = 0, cell: Float = 0, buoy: Float = 0, swirl: Float = 0, burn: Float = 0, seed: Float = 0, expand: Float = 0, much: Float = 0, pad0: Float = 0, pad1: Float = 0, pad2: Float = 0
  var l: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>), crop = SIMD4<Float>() }
let FX: Float = -1.307, FL: Float = -1.45, gz: Float = -2.35, y0 = FL + 0.27
func P(_ x: Float, _ y: Float, _ z: Float, _ r: Float = 0) -> SIMD4<Float> { SIMD4(FX + x, y0 + y, gz + z, r) }
let env = ProcessInfo.processInfo.environment
func E(_ n: String, _ d: Float) -> Float { env[n].flatMap(Float.init) ?? d }
let cell = E("CELL", 0.0165), size = SIMD3<Float>(3.4, 2.75, 1.4), nx = Int(size.x / cell), ny = Int(size.y / cell), nz = Int(size.z / cell)
var u = U(l: (P(-1.3, 0.16, -0.3, 0.18), P(1.34, 0.19, -0.25), P(-1.12, 0.1, 0.27, 0.135), P(1.16, 0.13, 0.22), P(-0.98, 0.27, 0.24, 0.125), P(0.62, 0.42, -0.28), P(1.06, 0.28, 0.3, 0.11), P(-0.36, 0.5, -0.16), P(-0.5, 0.46, 0.14, 0.08), P(0.52, 0.6, -0.14)))
u.lo = SIMD4(FX - size.x / 2, FL + 0.18, gz - size.z / 2, FL + 0.32); u.size = SIMD4(Float(nx) * cell, Float(ny) * cell, Float(nz) * cell, 0); u.cell = cell
let sub = Int(E("SUB", 2)); u.dt = 1 / 30 / Float(sub); u.buoy = E("BUOY", 34); u.swirl = E("SWIRL", 0.16); u.burn = E("BURN", 1.5); u.expand = E("EXPAND", 6); u.seed = E("SEED", 11); u.much = E("MUCH", 0.55)
let cp = (env["CROP"] ?? "120,680,372,600").split(separator: ",").map { Float($0)! }; u.crop = SIMD4(cp[0], cp[1], cp[2], cp[3])
func T3(_ f: MTLPixelFormat) -> MTLTexture { let d = MTLTextureDescriptor(); d.textureType = .type3D; d.pixelFormat = f; d.width = nx; d.height = ny; d.depth = nz; d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private; return dev.makeTexture(descriptor: d)! }
func T2(_ f: MTLPixelFormat) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: W, height: H, mipmapped: false); d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .shared; return dev.makeTexture(descriptor: d)! }
var v = T3(.rgba16Float), v2 = T3(.rgba16Float), y = T3(.r16Float), y2 = T3(.r16Float), f = T3(.r16Float), b = T3(.r16Float), w = T3(.rgba16Float), dv = T3(.r16Float), p = T3(.r16Float), p2 = T3(.r16Float), sd = T3(.r16Float)
let depth = T2(.rgba32Float), pic = T2(.rgba32Float), raw = try! Data(contentsOf: URL(filePath: a[1]))
raw.withUnsafeBytes { r in for j in 0..<H { depth.replace(region: MTLRegionMake2D(0, j, W, 1), mipmapLevel: 0, withBytes: r.baseAddress! + (H - 1 - j) * W * 16, bytesPerRow: W * 16) } }   // it was read from the bottom up
let k = Dictionary(uniqueKeysWithValues: ["solid", "advect", "sharpen", "curl", "force", "diverge", "jacobi", "project", "look"].map { ($0, K($0)) })
var enc: MTLComputeCommandEncoder!, cb: MTLCommandBuffer!
func go(_ n: String, _ t: [MTLTexture], _ x: [Float] = [], flat: Bool = false) { enc.setComputePipelineState(k[n]!); for (i, q) in t.enumerated() { enc.setTexture(q, index: i) }; enc.setBytes(&u, length: MemoryLayout<U>.stride, index: 0); if !x.isEmpty { enc.setBytes(x, length: 4 * x.count, index: 1) }
  enc.dispatchThreads(flat ? MTLSize(width: W, height: H, depth: 1) : MTLSize(width: nx, height: ny, depth: nz), threadsPerThreadgroup: flat ? MTLSize(width: 16, height: 16, depth: 1) : MTLSize(width: 8, height: 8, depth: 4)) }
func begin() { cb = queue.makeCommandBuffer()!; enc = cb.makeComputeCommandEncoder()! }
begin(); go("solid", [sd]); enc.endEncoding(); cb.commit()
FileManager.default.createFile(atPath: a[5], contents: nil); let out = try! FileHandle(forWritingTo: URL(filePath: a[5]))
let toPx = Float(W) / (u.crop.y - u.crop.x), u0 = (289 - u.crop.x) * toPx, u1 = (511 - u.crop.x) * toPx   // how wide the logs are in the picture
let warm = Int(E("WARM", 60)), t0 = Date(); var line = [Float](repeating: 0, count: W * H * 4), sums: [[Float]] = []
for n in 0..<(warm + frames) { begin()
  for s in 0..<sub { u.t += u.dt
    go("advect", [v, v, v2], [1]); go("advect", [v, y, f], [1]); go("advect", [v, f, b], [-1]); go("sharpen", [v, y, f, b, y2]); swap(&v, &v2); swap(&y, &y2)
    go("curl", [v, w]); go("force", [v, y, w, sd, v2, y2]); swap(&v, &v2); swap(&y, &y2)
    go("diverge", [v, dv]); for _ in 0..<Int(E("ITER", 36)) { go("jacobi", [p, dv, p2]); swap(&p, &p2) }; go("project", [v, p, sd, v2]); swap(&v, &v2)
    if n >= warm { go("look", [y, depth, pic], [s == 0 ? 0 : 1, 1 / Float(sub)], flat: true) } }
  enc.endEncoding(); cb.commit(); guard n >= warm else { continue }; cb.waitUntilCompleted(); if let e = cb.error { print("GPU", e); exit(1) }
  pic.getBytes(&line, bytesPerRow: W * 16, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
  var h = [Float16](repeating: 0, count: W * H * 3), sum: [Float] = [0, 0, 0]
  for i in 0..<(W * H) { for c in 0..<3 { h[i * 3 + c] = Float16(line[i * 4 + c]) }; sum[min(2, max(0, Int((Float(i % W) - u0) / (u1 - u0) * 3)))] += line[i * 4] + line[i * 4 + 1] }
  sums.append(sum); h.withUnsafeBytes { out.write(Data($0)) }
  if let folder, (n - warm) % max(1, frames / 6) == 0 { var px = [UInt8](repeating: 255, count: W * H * 4); let g = E("GAIN", 6); for i in 0..<(W * H) { for c in 0..<3 { px[i * 4 + c] = UInt8(255 * pow(1 - exp(-line[i * 4 + c] * g), 1 / 2.2)) } }
    let im = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    let d = CGImageDestinationCreateWithURL(URL(filePath: "\(folder)/f\(String(format: "%03d", n - warm)).png") as CFURL, UTType.png.identifier as CFString, 1, nil)!; CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) } }
try! JSONSerialization.data(withJSONObject: sums.map { $0.map(Double.init) }).write(to: URL(filePath: a[5] + ".json"))
print("grid \(nx)x\(ny)x\(nz), \(frames) frames, \(String(format: "%.1f", -t0.timeIntervalSinceNow)) s")
