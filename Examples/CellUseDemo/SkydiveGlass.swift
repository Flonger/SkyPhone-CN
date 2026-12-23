// Modified by the SkyPhone CN project for the public 113 release.
import Foundation
import MetalKit
import simd

// Public edition. A polished superellipse and six separate round-ended ribs.
// Geometry follows the unit-radius crest in Scripts/generate-brand.cjs.
private enum GlassGeometry {
    typealias Point = SIMD2<Float>
    struct Vertex {
        let position: SIMD4<Float>
        let normal: SIMD4<Float>
    }

    static func make() -> ([Vertex],[UInt32]) {
        var vertices = [Vertex]()
        var indices = [UInt32]()

        // Each section is (radial scale, depth). Walk clockwise in screen
        // coordinates, with an outward-facing normal on both sides of the rim.
        func surface(count: Int, sections: [Point], raised: Bool,
                     sample: (Int,Float) -> Point) {
            let start = vertices.count
            func position(_ row: Int, _ j: Int) -> SIMD3<Float> {
                let section = sections[row]
                let p = sample((j + count) % count, section.x)
                return SIMD3(p.x, p.y, section.y)
            }
            for row in sections.indices {
                for j in 0..<count {
                    let p = position(row,j)
                    let n: SIMD3<Float>
                    if sections[row].x == 0 {
                        n = SIMD3(0,0,row == 0 ? 1 : -1)
                    } else {
                        let tangent = position(row,j+1) - position(row,j-1)
                        let across = position(min(row+1,sections.count-1),j) - position(row-1,j)
                        n = normalize(cross(across,tangent))
                    }
                    vertices.append(Vertex(position:SIMD4(p,raised ? 1 : 0),
                                           normal:SIMD4(n,sections[row].x)))
                    guard row > 0 else { continue }
                    let base = start + (row-1)*count
                    let a = UInt32(base+j)
                    let b = UInt32(base+(j+1)%count)
                    let c = a+UInt32(count)
                    let d = b+UInt32(count)
                    if sections[row].x > 0 { indices.append(contentsOf:[a,c,d]) }
                    if sections[row-1].x > 0 { indices.append(contentsOf:[a,d,b]) }
                }
            }
        }

        let segments = 160
        let perimeter: [Point] = (0..<segments).map { j in
            let angle = Float(j) * (2 * Float.pi / Float(segments))
            let x = cos(angle), y = sin(angle)
            let power: Float = 3.2
            let scale = pow(pow(abs(x),power) + pow(abs(y),power), -1 / power)
            return Point(x * scale,y * scale)
        }
        surface(count:segments, sections:[
            Point(0,0.104), Point(0.42,0.103), Point(0.74,0.099),
            Point(0.875,0.091), Point(0.938,0.080), Point(0.966,0.066),
            Point(0.987,0.046), Point(0.997,0.024), Point(1,0),
            Point(0.997,-0.025), Point(0.98,-0.055), Point(0.944,-0.077),
            Point(0.84,-0.093), Point(0.49,-0.103), Point(0,-0.106)
        ], raised:false) { j, radius in
            perimeter[j] * radius
        }

        let strokes: [(Float,Float,Float)] = [
            (-0.600,-0.166,0.166), (-0.378,-0.395,0.315),
            (-0.145,-0.609,0.480), ( 0.145,-0.450,0.601),
            ( 0.378,-0.307,0.366), ( 0.600,-0.166,0.166)
        ]
        let halfWidth: Float = 0.077
        let arc = 24
        let caps: [Point] = (0..<(2*arc)).map { j in
            let start: Float = j < arc ? .pi : 0
            let angle = start + Float(j % arc) * Float.pi / Float(arc-1)
            return Point(cos(angle),sin(angle))
        }
        for (x,top,bottom) in strokes {
            surface(count:caps.count, sections:[
                Point(0,0.151), Point(0.50,0.150), Point(0.78,0.146),
                Point(0.93,0.139), Point(0.99,0.128), Point(1,0.119),
                Point(1,0.078)
            ], raised:true) { j, radius in
                if radius == 0 { return Point(x,(top+bottom) * 0.5) }
                let y = j < arc ? top + halfWidth : bottom - halfWidth
                return Point(x,y) + caps[j] * (radius * halfWidth)
            }
        }
        return (vertices,indices)
    }
}

final class SkydiveGlass {
    nonisolated static func load(device: MTLDevice, image: CGImage, samples:Int) async throws -> sending SkydiveGlass {
        try SkydiveGlass(device:device,image:image,samples:samples)
    }
    private let pipeline: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let mesh, indices: MTLBuffer
    private let count: Int
    private let texture: MTLTexture
    let queue: MTLCommandQueue

    init(device: MTLDevice, image: CGImage, samples:Int) throws {
        let library = try device.makeLibrary(source:Self.shader,options:nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name:"rotateGlass")
        descriptor.fragmentFunction = library.makeFunction(name:"shadeGlass")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.depthAttachmentPixelFormat = .depth32Float
        descriptor.rasterSampleCount = samples
        pipeline = try device.makeRenderPipelineState(descriptor:descriptor)
        let state = MTLDepthStencilDescriptor()
        state.isDepthWriteEnabled = true
        state.depthCompareFunction = .less
        let (v,i) = GlassGeometry.make()
        guard let q = device.makeCommandQueue(), let ds = device.makeDepthStencilState(descriptor:state),
              let vb = device.makeBuffer(bytes:v,length:v.count*MemoryLayout<GlassGeometry.Vertex>.stride),
              let ib = device.makeBuffer(bytes:i,length:i.count*MemoryLayout<UInt32>.stride)
        else { throw CocoaError(.coderInvalidValue) }
        queue = q; depth = ds; mesh = vb; indices = ib; count = i.count
        texture = try MTKTextureLoader(device:device).newTexture(cgImage:image,options:[.SRGB:false])
    }

    func draw(_ encoder: MTLRenderCommandEncoder, time:Float, listening:Float,
              orientation:simd_quatf, offset:SIMD2<Float>) {
        var settings = SIMD4(time,listening,offset.x,offset.y)
        var rotation = simd_float3x3(orientation)
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setVertexBuffer(mesh,offset:0,index:0)
        encoder.setVertexBytes(&settings,length:MemoryLayout.size(ofValue:settings),index:1)
        encoder.setVertexBytes(&rotation,length:MemoryLayout.size(ofValue:rotation),index:2)
        encoder.setFragmentTexture(texture,index:0)
        encoder.setFragmentBytes(&settings,length:8,index:0)
        encoder.drawIndexedPrimitives(type:.triangle,indexCount:count,indexType:.uint32,indexBuffer:indices,indexBufferOffset:0)
        encoder.endEncoding()
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { float4 point, normal; };
    struct Surface { float4 pos [[position]]; float3 n; float3 p; float2 uv; float raised; float radius; };
    vertex Surface rotateGlass(uint id [[vertex_id]], device const Vertex *mesh [[buffer(0)]],
                               constant float4 &params [[buffer(1)]],
                               constant float3x3 &gesture [[buffer(2)]]) {
        Vertex v = mesh[id];
        float t = params.x;
        float pitch = 0.20*sin(t*0.83+0.3);
        float yaw = 0.30*sin(t*0.67-0.28);
        float3x3 rx(float3(1,0,0),float3(0,cos(pitch),sin(pitch)),float3(0,-sin(pitch),cos(pitch)));
        float3x3 ry(float3(cos(yaw),0,-sin(yaw)),float3(0,1,0),float3(sin(yaw),0,cos(yaw)));
        float3x3 rotation = gesture*ry*rx;
        float3 p = rotation*v.point.xyz;
        float zoom = 0.899 + 0.014*sin(t*1.2) + params.y*(0.019+0.014*sin(t*3.1));
        float w = 1.0 - p.z*0.135;
        Surface s;
        s.pos = float4(p.x*zoom,-p.y*zoom+0.034*sin(t*1.2),0.5-0.4*p.z,w);
        // Keep the moving crest inside the view during a fling.
        s.pos.xy *= 1.13 / 1.2;
        s.pos.xy += float2(params.z,-params.w)*w;
        s.uv = v.point.xy*0.407 + 0.5;
        float3 normal = v.normal.xyz;
        if (v.point.w < 0.5) {
            float3 dome = normalize(float3(v.point.xy*0.11,v.point.z < 0 ? -1.0 : 1.0));
            normal = normalize(mix(dome,normal,smoothstep(0.64,0.985,v.normal.w)));
        }
        s.n = rotation*normal;
        s.p = p;
        s.raised = v.point.w;
        s.radius = v.normal.w;
        return s;
    }
    float softbox(float3 r,float3 dir,float2 size) {
        float3 u = normalize(cross(float3(0,1,0),dir));
        float3 v = cross(dir,u);
        float2 d = abs(float2(dot(r,u),dot(r,v))) / size;
        return smoothstep(0.25,0.7,dot(r,dir))*(1.0-smoothstep(0.54,1.18,length(d)));
    }
    fragment float4 shadeGlass(Surface s [[stage_in]],texture2d<float> art [[texture(0)]],
                               constant float2 &params [[buffer(0)]]) {
        constexpr sampler sampleArt(filter::linear,address::clamp_to_edge);
        float3 n = normalize(s.n);
        float3 eye = normalize(float3(0,0,7.4)-s.p);
        float3 r = reflect(-eye,n);
        float t = params.x;
        float edge = pow(1.0-saturate(dot(n,eye)),2.1);
        float3 key = normalize(float3(-0.62+0.35*sin(t*0.68),-0.86,0.72));
        float3 fill = normalize(float3(0.97,0.30*cos(t*0.69),0.39));
        float glint = softbox(r,key,float2(0.49,0.115));
        float ribbon = softbox(r,fill,float2(0.105,0.68));
        float diffuse = dot(n,key);
        float3 col = art.sample(sampleArt,s.uv).rgb;
        if (s.raised > 0.5) {
            // Porcelain inlays, with a cool bevel pale enough to remain clear
            // as the emblem rotates through its full gesture range.
            float bevel = smoothstep(0.68,1.0,s.radius);
            col = mix(float3(0.992,0.999,1.0),float3(0.65,0.79,0.99),bevel*0.81);
            col += float3(0.12,0.10,0.06)*(diffuse*bevel+glint+ribbon);
        } else {
            // Restrict hard studio reflections to the curved outer shoulder.
            float shoulder = smoothstep(0.50,0.95,s.radius);
            col *= 0.925+0.075*diffuse;
            col += shoulder*(float3(0.22,0.42,0.82)*ribbon+float3(0.84,0.92,1.0)*glint*0.70);
            col = mix(col,float3(0.24,0.61,0.98),edge*0.59);
            col += float3(0.28,0.67,0.98)*edge*0.26;
        }
        return float4(saturate(col),1);
    }
    """
}
