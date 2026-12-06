import CoreImage

struct FXPrismSettings: Codable, Equatable {
    var mode = 0 // Off, glass facets, reflections, spectral halo, light band.
    var amount = 0.0
    var spacing = 0.22 // Fraction of the short image side.
    var copies = 3
    var angle = -12.0
    var softness = 0.12
    var dispersion = 0.08
    var glow = 0.35
    var warmth = 0.8
    var x = 0.5
    var y = 0.5 // Editor coordinates, measured from the top.
    var bandWidth = 0.12

    func validate() throws {
        guard (0...4).contains(mode), (0...1).contains(amount), (0.02...0.6).contains(spacing),
              (2...5).contains(copies), (-180...180).contains(angle), (0...1).contains(softness),
              (0...1).contains(dispersion), (0...1).contains(glow), (0...1).contains(warmth),
              (0...1).contains(x), (0...1).contains(y), (0.02...0.6).contains(bandWidth) else {
            throw FXError.message("The prism settings are invalid.")
        }
    }

    static func preset(_ mode:Int) -> FXPrismSettings {
        var s=FXPrismSettings();s.mode=mode
        switch mode {
        case 1: s.amount=0.9;s.spacing=0.28;s.copies=3;s.angle = -14;s.glow=0;s.dispersion=0.04
        case 2: s.amount=0.75;s.spacing=0.13;s.copies=3;s.angle=18;s.softness=0.2;s.glow=0
        case 3: s.amount=0.8;s.spacing=0.12;s.angle=0;s.softness=0.5;s.dispersion=0.25;s.glow=0.9;s.warmth=1
        case 4: s.amount=0.7;s.spacing=0.22;s.angle=0;s.softness=0.32;s.dispersion=0.3;s.glow=0.7;s.y=0.36
        default: s.mode=0
        }
        return s
    }
}

/// Image refraction operates on the developed, floating-point photograph.
/// Normalised geometry keeps the preview and full-resolution render aligned.
final class FXPrismEngine {
    private let kernel: CIKernel
    private let edgeKernel: CIColorKernel
    init() throws {
        guard let e=CIColorKernel(source:"""
        kernel vec4 prismEdges(__sample sharp, __sample broad) {
            // Ignore the small numerical floor of Core Image's blur kernels.
            vec3 difference=max(abs(unpremultiply(sharp).rgb-unpremultiply(broad).rgb)-vec3(0.0005),vec3(0.0));
            float edge=dot(difference,vec3(0.2126,0.7152,0.0722))*4.0;
            return vec4(vec3(edge),1.0);
        }
        """) else { throw FXError.message("The prism halo could not be prepared.") }
        edgeKernel=e
        guard let k=CIKernel(source:"""
        vec2 prismCoord(vec2 p, vec4 bounds) {
            // Mirror outside the photograph; avoid empty edges or long clamped
            // streaks when a large reflection samples beyond the original.
            vec2 t=(p-bounds.xy)/bounds.zw;
            vec2 folded=1.0-abs(fract(t*0.5)*2.0-1.0);
            return bounds.xy+clamp(folded*bounds.zw,vec2(0.5),bounds.zw-vec2(0.5));
        }
        vec3 prismSample(sampler image, vec2 p, vec2 split, vec4 bounds) {
            vec4 r=unpremultiply(sample(image,samplerTransform(image,prismCoord(p+split,bounds))));
            vec4 g=unpremultiply(sample(image,samplerTransform(image,prismCoord(p,bounds))));
            vec4 b=unpremultiply(sample(image,samplerTransform(image,prismCoord(p-split,bounds))));
            return vec3(r.r,g.g,b.b);
        }
        kernel vec4 prism(sampler original, sampler soft, sampler edges, vec4 bounds,
                          vec4 geometry, vec4 shape, vec4 colour, float bandWidth) {
            vec2 p=destCoord(), center=geometry.xy;
            float unit=geometry.z, angle=geometry.w;
            vec2 direction=vec2(cos(angle),sin(angle));
            vec2 normal=vec2(-direction.y,direction.x);
            vec4 source=sample(original,samplerTransform(original,p));
            vec3 base=unpremultiply(source).rgb;
            vec2 split=direction*colour.x*unit*0.028;
            float mode=colour.w, spacing=shape.y*unit, copies=shape.z;
            vec3 refracted=base;
            if (mode < 1.5) {
                // Each glass face projects the same subject into a different
                // region. Soft overlapping boundaries preserve its readability.
                float position=dot(p-center,direction), total=0.0;
                vec3 sum=vec3(0.0);
                for (int i=0;i<5;i++) {
                    if (float(i)<copies) {
                        float face=float(i)-(copies-1.0)*0.5;
                        float offset=face*spacing;
                        float left=offset-spacing*0.5, right=offset+spacing*0.5;
                        float transition=spacing*(0.02+shape.w*0.45);
                        float weight=smoothstep(left-transition,left+transition,position)
                            *(1.0-smoothstep(right-transition,right+transition,position));
                        if (i==0) { weight=1.0-smoothstep(right-transition,right+transition,position); }
                        if (float(i)==copies-1.0) { weight=smoothstep(left-transition,left+transition,position); }
                        vec2 displacement=direction*offset+normal*offset*0.18;
                        sum+=prismSample(soft,p-displacement,split*(1.0+abs(face)*0.25),bounds)*weight;
                        total+=weight;
                    }
                }
                refracted=sum/max(total,0.0001);
            } else if (mode < 2.5) {
                vec3 sum=base;
                float total=1.0;
                for (int i=1;i<5;i++) {
                    if (float(i)<copies) {
                        float weight=0.8/pow(float(i),0.6);
                        vec2 offset=direction*spacing*float(i);
                        sum+=prismSample(soft,p-offset,split*float(i),bounds)*weight;
                        total+=weight;
                    }
                }
                refracted=sum/total;
            } else if (mode < 3.5) {
                refracted=prismSample(original,p,split,bounds);
            } else {
                // A streak of displaced scene detail plus a controllable band
                // of stray light. Angle 0 is horizontal, with top-origin Y.
                float distance=abs(dot(p-center,normal))/unit;
                float halfWidth=bandWidth*0.5;
                float feather=bandWidth*(0.08+shape.w*0.7);
                float mask=1.0-smoothstep(halfWidth,halfWidth+feather,distance);
                vec3 smear=vec3(0.0);
                for (int i=0;i<12;i++) {
                    float t=(float(i)/11.0-0.5)*2.0;
                    smear+=prismSample(soft,p+direction*t*spacing,split,bounds)/12.0;
                }
                vec3 warm=vec3(1.0,0.25,0.025), cool=vec3(0.035,0.36,1.0);
                vec3 tint=mix(cool,warm,colour.y);
                refracted=mix(base,smear,mask*0.8)+tint*colour.z*mask*0.55;
            }
            if (mode < 3.5 && colour.z>0.0) {
                vec2 haloShift=direction*unit*(0.002+shape.y*0.08);
                vec3 ea=sample(edges,samplerTransform(edges,p+haloShift)).rgb;
                vec3 eb=sample(edges,samplerTransform(edges,p-haloShift)).rgb;
                float a=dot(ea,vec3(0.2126,0.7152,0.0722));
                float b=dot(eb,vec3(0.2126,0.7152,0.0722));
                vec3 warm=vec3(1.0,0.25,0.025), cool=vec3(0.035,0.36,1.0);
                refracted+=colour.z*(a*mix(cool,warm,colour.y)
                    +b*mix(cool,warm,clamp(colour.y-0.12,0.0,1.0)))*1.6;
            }
            return vec4(mix(base,refracted,shape.x)*source.a,source.a);
        }
        """) else { throw FXError.message("The prism renderer could not be prepared.") }
        kernel=k
    }

    func render(_ image:CIImage, settings s:FXPrismSettings) throws -> CIImage {
        try s.validate()
        guard s.mode != 0, s.amount > 0 else { return image }
        let b=image.extent, unit=min(b.width,b.height)
        let softened=s.softness>0 ? image.clampedToExtent()
            .applyingGaussianBlur(sigma:unit*s.softness*0.014).cropped(to:b) : image
        var edges=image
        if s.glow>0 && s.mode != 4 {
            // A scale-relative difference of blurs produces a broad optical
            // rim. A one-pixel edge detector would fade as resolution grows.
            let broad=image.clampedToExtent().applyingGaussianBlur(sigma:unit*(0.006+s.softness*0.025))
            guard let rim=edgeKernel.apply(extent:b,arguments:[image,broad]) else {
                throw FXError.message("Prism halo rendering failed.")
            }
            edges=rim.clampedToExtent().applyingGaussianBlur(sigma:unit*(0.001+s.softness*0.009)).cropped(to:b)
        }
        guard let result=kernel.apply(extent:b,roiCallback:{ _,_ in b },arguments:[
            image,softened,edges.clampedToExtent(),CIVector(x:b.minX,y:b.minY,z:b.width,w:b.height),
            CIVector(x:b.minX+s.x*b.width,y:b.minY+(1-s.y)*b.height,z:unit,w:s.angle * .pi/180),
            CIVector(x:s.amount,y:s.spacing,z:Double(s.copies),w:s.softness),
            CIVector(x:s.dispersion,y:s.warmth,z:s.glow,w:Double(s.mode)),s.bandWidth
        ]) else { throw FXError.message("Prism rendering failed.") }
        return result.cropped(to:b)
    }
}
