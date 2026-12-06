import AppKit
import CoreImage

struct FXFlareStyle: Identifiable {
    let id: Int
    let name: String
    let detail: String
}

enum FXFlareCatalog {
    // IDs 0...4 are permanent: existing recipes keep their original renderer.
    static let styles: [FXFlareStyle] = [
        .init(id:0,name:"Golden Hour",detail:"Warm sun core with a soft halo and small optical reflections."),
        .init(id:1,name:"Anamorphic",detail:"A long, narrow cinematic streak with a cool starting colour."),
        .init(id:2,name:"Soft Sun",detail:"Broad, gentle sunlight with a soft centre."),
        .init(id:3,name:"Sun Ring",detail:"An offset optical ring with a broken, coloured rim."),
        .init(id:4,name:"Prism Streak",detail:"Curved red, green and blue bands from prism-like glass."),
        .init(id:5,name:"Starburst",detail:"Eight fine diffraction rays around a bright sun core."),
        .init(id:6,name:"Cross Screen",detail:"Four long filter rays with subtle spectral edges."),
        .init(id:7,name:"Vintage Hex",detail:"A chain of softly edged six-sided optical reflections."),
        .init(id:8,name:"Rainbow Arc",detail:"A broken spectral arc sweeping away from the light source."),
        .init(id:9,name:"Amber Streak",detail:"Warm double streaks with a broad amber glow."),
        .init(id:10,name:"Edge Veil",detail:"A broad wash of light and a soft directional beam."),
        .init(id:11,name:"Split Prism",detail:"A fan of separated spectral rays and coloured reflections."),
        .init(id:12,name:"Blue Comet",detail:"An asymmetric cool streak with a tapered luminous tail.")
    ]
    static func style(_ id:Int) -> FXFlareStyle { styles.first { $0.id == id } ?? styles[0] }
    static func hasRays(_ id:Int) -> Bool { [3,5,6].contains(id) }
    static func hasRing(_ id:Int) -> Bool { [3,8].contains(id) }

    // Isolate the flare from every photographic effect. This also makes a compact
    // cache key: adjusting grain or colour never re-renders the sample window.
    static func isolated(_ s:FXSettings) -> FXSettings {
        var p=FXSettings()
        p.style=s.style;p.x=s.x;p.y=s.y;p.intensity=s.intensity;p.size=s.size
        p.warmth=s.warmth;p.rotation=s.rotation;p.ghosts=s.ghosts
        p.ringWidth=s.ringWidth;p.rayAmount=s.rayAmount;p.linkedLight=s.linkedLight
        p.primaryFlareEnabled=s.primaryFlareEnabled;p.flareMask=s.flareMask
        return p
    }
    static func reference(_ s:FXSettings) -> FXSettings {
        var p=isolated(s)
        p.x=0.24;p.y=0.38;p.intensity=0.8;p.linkedLight.enabled=false
        p.primaryFlareEnabled=true;p.flareMask=FXMask()
        return p
    }
}

final class FXAdditionalFlares {
    private let kernel: CIColorKernel
    init() throws {
        guard let kernel=CIColorKernel(source:"""
        float hexDistance(vec2 p, float angle) {
            float a=atan(p.y,p.x)+angle;
            float sector=1.0471975512;
            return length(p)*cos(mod(a+sector*0.5,sector)-sector*0.5);
        }
        float hexGhost(vec2 p, float radius, float angle) {
            float r=hexDistance(p,angle);
            return (1.0-smoothstep(radius*0.88,radius*1.07,r))*0.09
                + exp(-pow((r-radius)/(radius*0.055),2.0))*0.14;
        }
        kernel vec4 expandedFlare(vec2 origin, vec2 dimensions, float scale, float gain,
                                  vec3 tint, float rotation, float style, float ghosts,
                                  float ringWidth, float rayAmount) {
            float unit=min(dimensions.x,dimensions.y)*scale;
            vec2 p=destCoord();vec2 d=(p-origin)/unit;
            vec2 q=vec2(d.x*cos(rotation)-d.y*sin(rotation),d.x*sin(rotation)+d.y*cos(rotation));
            float r=length(d),a=atan(q.y,q.x);
            float core=exp(-r*r/0.00012)*2.4;
            float halo=exp(-r*r/0.007)*0.18+exp(-r*r/0.045)*0.045;
            vec2 axis=dimensions*0.5-origin;
            vec3 light=tint*(core+halo);
            if (style < 5.5) {
                float rays=pow(abs(cos(a*4.0)),110.0)*exp(-r/0.25);
                float fine=pow(abs(cos(a*12.0+0.12)),180.0)*exp(-r/0.095)*0.14;
                light+=tint*(rays+fine)*rayAmount*1.8;
            } else if (style < 6.5) {
                float horizontal=exp(-q.y*q.y/0.000035)*exp(-abs(q.x)/0.42);
                float vertical=exp(-q.x*q.x/0.000035)*exp(-abs(q.y)/0.42);
                float fringe=exp(-pow((abs(q.y)-0.005)/0.003,2.0))*exp(-abs(q.x)/0.36)
                    +exp(-pow((abs(q.x)-0.005)/0.003,2.0))*exp(-abs(q.y)/0.36);
                light+=(tint*(horizontal+vertical)*1.15+vec3(0.12,0.2,0.45)*fringe*0.22)*rayAmount*2.0;
            } else if (style < 7.5) {
                light=tint*(core*0.65+halo*1.5);
                float h1=hexGhost((p-origin-axis*0.62)/unit,0.038,rotation);
                float h2=hexGhost((p-origin-axis*1.15)/unit,0.082,rotation);
                float h3=hexGhost((p-origin-axis*1.65)/unit,0.12,rotation);
                float h4=hexGhost((p-origin-axis*2.16)/unit,0.052,rotation);
                float h5=hexGhost((p-origin-axis*2.58)/unit,0.025,rotation);
                light+=ghosts*(vec3(0.48,0.75,0.23)*h1+vec3(0.92,0.39,0.13)*h2
                    +vec3(0.32,0.5,0.8)*h3+vec3(0.56,0.22,0.65)*h4+tint*h5);
            } else if (style < 8.5) {
                vec2 arc=(p-origin-axis*0.62)/unit;
                float rr=length(arc),theta=atan(arc.y,arc.x)+rotation;
                float opening=smoothstep(-0.55,0.55,cos(theta-0.5));
                float w=max(0.004,ringWidth*0.48);
                vec3 spectrum=vec3(exp(-pow((rr-0.32)/w,2.0)),exp(-pow((rr-0.296)/w,2.0)),exp(-pow((rr-0.272)/w,2.0)));
                light=tint*(core*0.55+halo)+spectrum*opening*0.26;
            } else if (style < 9.5) {
                float envelope=exp(-abs(q.x)/0.44);
                float line=exp(-q.y*q.y/0.00004)*1.2;
                float echo=exp(-pow((q.y-0.024)/0.004,2.0))*0.36;
                float haze=exp(-q.y*q.y/0.003)*exp(-q.x*q.x/0.28)*0.12;
                light=tint*(core+halo+(line+echo)*envelope+haze);
            } else if (style < 10.5) {
                float veil=exp(-r*r/0.24)*0.26;
                float beam=exp(-q.y*q.y/(0.002+0.055*q.x*q.x))*exp(-abs(q.x)/0.65)*0.13;
                light=tint*(core*0.32+halo*0.4+veil+beam);
            } else if (style < 11.5) {
                float envelope=exp(-q.x*q.x/0.22);
                vec3 fan=vec3(exp(-pow((q.y-q.x*0.22)/0.007,2.0)),
                              exp(-pow(q.y/0.005,2.0)),exp(-pow((q.y+q.x*0.22)/0.007,2.0)));
                light=tint*(core*0.5+halo)+fan*envelope*0.23;
                vec2 g=(p-origin-axis*1.65)/unit;
                light+=ghosts*vec3(exp(-dot(g-vec2(0.035,0.025),g-vec2(0.035,0.025))/0.002),
                                  exp(-dot(g,g)/0.002),exp(-dot(g+vec2(0.035,0.025),g+vec2(0.035,0.025))/0.002))*0.15;
            } else {
                float tail=max(0.0,-q.x);
                float taper=exp(-q.y*q.y/(0.00009+tail*tail*0.0008));
                float trail=taper*exp(-tail/0.46)*(1.0-smoothstep(-0.008,0.025,q.x));
                float echo=exp(-pow((q.y+0.015)/0.003,2.0))*exp(-q.x*q.x/0.28)*0.13;
                light=tint*(core+halo*0.8+trail*0.9+echo);
            }
            if (style < 6.5 || style > 7.5) {
                vec2 g1=(p-origin-axis*1.45)/unit,g2=(p-origin-axis*2.1)/unit;
                float disc=exp(-pow((length(g1)-0.055)/0.008,2.0))*0.045;
                float orb=exp(-dot(g2,g2)/0.0012)*0.07;
                float separation=smoothstep(0.02,0.18,length(axis)/min(dimensions.x,dimensions.y));
                light+=ghosts*separation*(vec3(0.2,0.7,0.5)*disc+tint*orb);
            }
            return vec4(max(light,vec3(0.0))*gain,1.0);
        }
        """) else { throw FXError.message("The additional lens flares could not be initialized.") }
        self.kernel=kernel
    }
    func render(bounds:CGRect, arguments:[Any]) throws -> CIImage {
        guard let image=kernel.apply(extent:bounds,arguments:arguments) else { throw FXError.message("The additional flare could not be rendered.") }
        return image
    }
}

extension FXEngine {
    func flareSample(bounds:CGRect,settings:FXSettings) throws -> CIImage {
        var isolated=FXFlareCatalog.isolated(settings)
        isolated.linkedLight.enabled=false // Caller has already resolved the photograph.
        // Include the normal linear-light compositor and its colour management.
        return try render(CIImage(color:.black).cropped(to:bounds),settings:isolated)
    }
    // Both photograph compositing and the isolated preview call this same renderer.
    // Settings must already contain the resolved light-source position/brightness.
    func flareLayer(bounds:CGRect, settings s:FXSettings) throws -> CIImage {
        if s.intensity == 0 { return CIImage(color:.black).cropped(to:bounds) }
        let t=s.warmth
        let tint=CIVector(x:0.32+0.68*t,y:0.66-0.17*t,z:1.0-0.83*t)
        let args:[Any]=[CIVector(x:bounds.width*s.x,y:bounds.height*(1-s.y)),
                       CIVector(x:bounds.width,y:bounds.height),s.size,s.intensity,tint,
                       s.rotation * .pi/180,Double(s.style),s.ghosts,s.ringWidth,s.rayAmount]
        if s.style>=5 { return try additionalFlares.render(bounds:bounds,arguments:args) }
        guard let image=flareKernel.apply(extent:bounds,arguments:args) else { throw FXError.message("The lens flare renderer failed.") }
        return image
    }
}
