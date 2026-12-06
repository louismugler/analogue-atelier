import CoreImage

struct FXMotionSettings: Codable, Equatable {
    var mode = 0 // Off, directional, handheld drift, zoom drag, drawn path.
    var amount = 0.0
    var length = 0.06 // Travel as a fraction of the short side; not seconds.
    var angle = 0.0
    var curve = 0.5
    var balance = 0.0 // Position of the sharp exposure along the path.
    var fade = 0.0
    var protection = 0.0

    var path = FXShutterPath.line
    init() {}
    private enum CodingKeys:String,CodingKey {case mode,amount,length,angle,curve,balance,fade,protection,path}
    init(from decoder:Decoder)throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        mode=try c.decode(Int.self,forKey:.mode)
        amount=try c.decode(Double.self,forKey:.amount);length=try c.decode(Double.self,forKey:.length)
        angle=try c.decode(Double.self,forKey:.angle);curve=try c.decode(Double.self,forKey:.curve)
        balance=try c.decode(Double.self,forKey:.balance);fade=try c.decode(Double.self,forKey:.fade)
        protection=try c.decode(Double.self,forKey:.protection)
        path=try c.decodeIfPresent([FXPathPoint].self,forKey:.path) ?? FXShutterPath.line
    }
    func validate() throws {
        guard (0...4).contains(mode), (0...1).contains(amount), (0...0.25).contains(length),
              (-180...180).contains(angle), (0...1).contains(curve), (-1...1).contains(balance),
              (0...1).contains(fade), (0...1).contains(protection),
              (2...256).contains(path.count), path.allSatisfy({(0...1).contains($0.x) && (0...1).contains($0.y)}),
              FXShutterPath.length(path)>0.001 else {
            throw FXError.message("The slow-shutter settings are invalid.")
        }
    }

    static func preset(_ look:Int) -> FXMotionSettings {
        var s=FXMotionSettings();s.amount=0.85
        switch look {
        case 1: s.mode=2;s.length=0.08;s.angle = -18;s.curve=0.65;s.balance=0.6;s.fade=0.35
        case 2: s.mode=1;s.amount=1;s.length=0.11;s.protection=1
        case 3: s.mode=3;s.length=0.09;s.protection=0.85;s.balance=0.3
        default: s.mode=1;s.length=0.06;s.angle=12
        }
        return s
    }
}

struct FXLensCharacterSettings: Codable, Equatable {
    var catEye = 0.65
    var edgeBlur = 0.5
    var focusAspect = 1.0 // Height / width of the protected ellipse.
    func validate() throws {
        guard (0...1).contains(catEye), (0...1).contains(edgeBlur), (0.4...2.5).contains(focusAspect) else {
            throw FXError.message("The vintage lens settings are invalid.")
        }
    }

    static func apply(_ look:Int,to settings:FXSettings) -> FXSettings {
        var s=settings;s.version=12
        // Preserve the user's focus position, colour fringe and unrelated effects.
        s.optics.mode=5;s.optics.amount=1;s.optics.radius=0.024
        s.optics.swirl=0.85;s.optics.highlights=0.45;s.optics.focus=0.2;s.optics.feather=0.4
        s.lensCharacter.catEye=0.75;s.lensCharacter.edgeBlur=0.55;s.lensCharacter.focusAspect=1.4
        if look==1 {
            s.optics.amount=1;s.optics.radius=0.034;s.optics.swirl=1;s.optics.focus=0.14
            s.lensCharacter.catEye=0.9;s.lensCharacter.edgeBlur=0.8
        } else if look==2 {
            s.optics.amount=0.75;s.optics.radius=0.018;s.optics.swirl=0.3;s.optics.highlights=0.2
            s.optics.focus=0.25;s.optics.feather=0.55;s.lensCharacter.catEye=0.4;s.lensCharacter.edgeBlur=0.35
        }
        return s
    }
}

final class FXLensMotionEngine {
    private let motionKernel: CIKernel
    private let pathKernel: CIKernel
    private let characterKernel: CIKernel

    init() throws {
        let focusFunction="""
        float outsideFocus(vec2 p, vec4 geometry, vec4 focus) {
            if (focus.x < 0.0001) { return 1.0; }
            vec2 d=(p-geometry.xy)/geometry.z;
            d*=vec2(sqrt(focus.z),1.0/sqrt(focus.z));
            return smoothstep(focus.x,focus.x+focus.y*0.65,length(d));
        }
        """
        guard let motion=CIKernel(source:focusFunction+"""
        kernel vec4 shutter(sampler image, sampler soft, vec4 geometry, vec4 focus,
                            vec4 travel, vec4 style) {
            vec2 p=destCoord();
            vec4 original=sample(image,samplerTransform(image,p));
            float outside=outsideFocus(p,geometry,focus);
            float blend=travel.w*(1.0-style.w*(1.0-outside));
            if (blend<0.00001) { return original; }
            float anchor=0.5+travel.z*0.5;
            vec2 axis=vec2(cos(travel.y),sin(travel.y)),normal=vec2(-axis.y,axis.x);
            vec3 sum=vec3(0.0);float total=0.0;
            for (int i=0;i<384;i++) {
                float t=(float(i)+0.5)/384.0;
                vec2 pos=p+axis*travel.x*(t-anchor);
                if (style.x>1.5 && style.x<2.5) {
                    pos+=normal*travel.x*style.y*(sin(t*3.14159265)-sin(anchor*3.14159265))*0.65;
                } else if (style.x>2.5) {
                    pos=geometry.xy+(p-geometry.xy)*(1.0+(t-anchor)*travel.x/geometry.z*2.5);
                }
                float w=mix(1.0,0.04+pow(1.0-t,2.0)*3.0,style.z);
                // Exclude the protected region from background trails. This
                // is a geometric approximation, not background reconstruction.
                w*=mix(1.0,outsideFocus(pos,geometry,focus),style.w);
                sum+=sample(soft,samplerTransform(soft,pos)).rgb*w;total+=w;
            }
            vec3 blurred=total>0.0001 ? sum/total:original.rgb;
            return vec4(mix(original.rgb,blurred,blend),original.a);
        }
        """),let character=CIKernel(source:focusFunction+"""
        kernel vec4 vintageLens(sampler image, sampler soft, vec4 geometry,
                                vec4 focus, vec4 lens, vec4 character) {
            vec2 p=destCoord(),d=(p-geometry.xy)/geometry.z;
            float field=clamp(length(d)/0.75,0.0,1.0);
            float outside=outsideFocus(p,geometry,focus);
            vec4 original=sample(image,samplerTransform(image,p));
            if (outside<0.00001 || lens.y<=0.0) { return original; }
            float theta=atan(d.y,d.x);
            vec2 radial=vec2(cos(theta),sin(theta)),tangent=vec2(-radial.y,radial.x);
            float stretch=1.0+lens.z*field*3.4;
            float cut=character.x*field*0.65;
            float radius=lens.x*mix(1.0,0.55+field*1.8,character.y);
            vec3 sum=vec3(0.0);float total=0.0;
            for (int i=0;i<512;i++) {
                float t=(float(i)+0.5)/512.0,a=float(i)*2.39996323;
                vec2 disk=vec2(cos(a),sin(a))*sqrt(t);
                // Two offset pupils form a symmetric cat-eye aperture. Its
                // long axis follows the field tangent, rather than spinning
                // the photograph or painting synthetic lights over it.
                float pupil=max(length(disk+vec2(cut,0.0)),length(disk-vec2(cut,0.0)));
                float w=1.0-smoothstep(0.96,1.02,pupil);
                vec2 offset=radial*disk.x/sqrt(stretch)+tangent*disk.y*sqrt(stretch);
                vec2 pos=p+offset*radius;
                w*=outsideFocus(pos,geometry,focus);
                vec3 c=sample(soft,samplerTransform(soft,pos)).rgb;
                float luminance=max(0.0,dot(c,vec3(0.2126,0.7152,0.0722)));
                w*=1.0+lens.w*smoothstep(0.15,1.0,luminance)*5.0;
                sum+=c*w;total+=w;
            }
            vec3 blurred=total>0.0001 ? sum/total:original.rgb;
            return vec4(mix(original.rgb,blurred,outside*lens.y),original.a);
        }
        """) else { throw FXError.message("Could not prepare shutter and vintage lens effects.") }
        motionKernel=motion;characterKernel=character
        guard let path=CIKernel(source:focusFunction+"""
        kernel vec4 drawnShutter(sampler image, sampler soft, sampler path, vec4 geometry,
                                 vec4 focus, vec4 travel, vec4 style) {
            vec2 p=destCoord();vec4 original=sample(image,samplerTransform(image,p));
            float outside=outsideFocus(p,geometry,focus);
            float blend=travel.w*(1.0-style.w*(1.0-outside));
            if (blend<0.00001) {return original;}
            vec3 sum=vec3(0.0);float total=0.0;
            for (int i=0;i<384;i++) {
                float t=(float(i)+0.5)/384.0;
                vec2 offset=(sample(path,samplerTransform(path,vec2(float(i)+0.5,0.5))).rg-vec2(0.5))*2.0;
                offset.y = -offset.y;
                vec2 rotated=vec2(offset.x*cos(travel.y)-offset.y*sin(travel.y),offset.x*sin(travel.y)+offset.y*cos(travel.y));
                vec2 pos=p-rotated*travel.x;
                float w=mix(1.0,0.04+pow(1.0-t,2.0)*3.0,style.z);
                w*=mix(1.0,outsideFocus(pos,geometry,focus),style.w);
                sum+=sample(soft,samplerTransform(soft,pos)).rgb*w;total+=w;
            }
            return vec4(mix(original.rgb,total>0.0001 ? sum/total:original.rgb,blend),original.a);
        }
        """) else {throw FXError.message("Could not prepare the drawn shutter renderer.")}
        pathKernel=path
    }

    private func geometry(_ b:CGRect,_ s:FXSettings)->CIVector {
        CIVector(x:b.minX+b.width*s.optics.x,y:b.minY+b.height*(1-s.optics.y),z:min(b.width,b.height),w:0)
    }
    private func focus(_ s:FXSettings)->CIVector {
        CIVector(x:s.optics.focus,y:s.optics.feather,z:s.lensCharacter.focusAspect,w:0)
    }

    func character(_ image:CIImage,settings s:FXSettings) throws -> CIImage {
        guard s.optics.mode==5,s.optics.amount>0 else { return image }
        let b=image.extent,unit=min(b.width,b.height),radius=unit*s.optics.radius
        // Cover the sampling gaps of the largest tangential pupil, including
        // tiny point lights. The prefilter scales with output resolution.
        let sigma=max(0.25,radius/10*(1+s.lensCharacter.edgeBlur*0.7)*(1+s.optics.swirl*0.45))
        let soft=image.clampedToExtent().applyingGaussianBlur(sigma:sigma).cropped(to:b).clampedToExtent()
        guard let result=characterKernel.apply(extent:b,roiCallback:{_,_ in b},arguments:[image,soft,geometry(b,s),focus(s),
            CIVector(x:radius,y:s.optics.amount,z:s.optics.swirl,w:s.optics.highlights),
            CIVector(x:s.lensCharacter.catEye,y:s.lensCharacter.edgeBlur,z:0,w:0)]) else {
            throw FXError.message("Vintage lens rendering failed.")
        }
        return result.cropped(to:b)
    }

    func motion(_ image:CIImage,settings s:FXSettings) throws -> CIImage {
        let m=s.motion
        guard m.mode != 0,m.amount>0,m.length>0 else { return image }
        let b=image.extent,unit=min(b.width,b.height),travel=unit*m.length
        let soft=image.clampedToExtent().applyingGaussianBlur(sigma:max(0.25,travel/384)).cropped(to:b).clampedToExtent()
        if m.mode==4 {
            let path=FXShutterPath.texture(m.path,balance:m.balance)
            guard let result=pathKernel.apply(extent:b,roiCallback:{index,_ in index==2 ? path.extent:b},arguments:[image,soft,path,geometry(b,s),focus(s),
                CIVector(x:travel,y:m.angle * .pi/180,z:0,w:m.amount),CIVector(x:0,y:0,z:m.fade,w:m.protection)]) else {throw FXError.message("Drawn shutter rendering failed.")}
            return result.cropped(to:b)
        }
        guard let result=motionKernel.apply(extent:b,roiCallback:{_,_ in b},arguments:[image,soft,geometry(b,s),focus(s),
            CIVector(x:travel,y:m.angle * .pi/180,z:m.balance,w:m.amount),
            CIVector(x:Double(m.mode),y:m.curve,z:m.fade,w:m.protection)]) else {
            throw FXError.message("Slow-shutter rendering failed.")
        }
        return result.cropped(to:b)
    }
}
