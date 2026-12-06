import AppKit
import CoreImage

struct FXPathPoint: Codable, Equatable {
    var x: Double
    var y: Double // From the top of a square drawing pad.
}

enum FXShutterPath {
    static let line = [FXPathPoint(x:0.15,y:0.5),FXPathPoint(x:0.85,y:0.5)]
    static func length(_ points:[FXPathPoint]) -> Double {
        zip(points,points.dropFirst()).reduce(0) { $0+hypot($1.1.x-$1.0.x,$1.1.y-$1.0.y) }
    }
    static func resample(_ points:[FXPathPoint], count:Int) -> [FXPathPoint] {
        guard points.count>1,count>1 else {return points}
        var distances=[0.0]
        for (a,b) in zip(points,points.dropFirst()) {distances.append(distances.last!+hypot(b.x-a.x,b.y-a.y))}
        let total=distances.last!
        guard total>0.00001 else {return [points[0],points[0]]}
        var segment=1
        return (0..<count).map { i in
            let d=total*Double(i)/Double(count-1)
            while segment<distances.count-1 && distances[segment]<d {segment+=1}
            let t=(d-distances[segment-1])/max(0.0000001,distances[segment]-distances[segment-1])
            let a=points[segment-1],b=points[segment]
            return FXPathPoint(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t)
        }
    }
    static func smooth(_ points:[FXPathPoint]) -> [FXPathPoint] {
        var p=resample(points,count:96)
        guard p.count>2 else {return p}
        for _ in 0..<3 {
            let previous=p
            for i in 1..<p.count-1 {
                p[i]=FXPathPoint(x:(previous[i-1].x+2*previous[i].x+previous[i+1].x)/4,
                                y:(previous[i-1].y+2*previous[i].y+previous[i+1].y)/4)
            }
        }
        return p
    }
    static func preset(_ kind:Int)->[FXPathPoint] {
        (0..<96).map {i in
            let t=Double(i)/95
            switch kind {
            case 1:return FXPathPoint(x:0.15+t*0.7,y:0.5+sin(t*2 * .pi)*0.28)
            case 2:return FXPathPoint(x:0.5+cos(t*2 * .pi)*0.34,y:0.5+sin(t*2 * .pi)*0.34)
            default:return FXPathPoint(x:0.15+t*0.7,y:0.7-sin(t * .pi)*0.4)
            }
        }
    }
    // Uniform arc-length sampling makes the drawn shape independent of mouse
    // event frequency. Trail Length describes total travel, including loops.
    static func texture(_ points:[FXPathPoint],balance:Double)->CIImage {
        let p=resample(points,count:769),distance=max(0.00001,length(p))
        let anchorIndex=(balance+1)*0.5*Double(p.count-1)
        let i=min(p.count-2,Int(anchorIndex)),f=anchorIndex-Double(i)
        let anchor=FXPathPoint(x:p[i].x+(p[i+1].x-p[i].x)*f,y:p[i].y+(p[i+1].y-p[i].y)*f)
        var values=[Float]();values.reserveCapacity(384*4)
        for sample in 0..<384 {
            let q=p[sample*2+1]
            values += [Float(0.5+(q.x-anchor.x)/distance*0.5),Float(0.5+(q.y-anchor.y)/distance*0.5),0,1]
        }
        let data=values.withUnsafeBytes {Data($0)}
        return CIImage(bitmapData:data,bytesPerRow:384*16,size:CGSize(width:384,height:1),format:.RGBAf,colorSpace:nil)
    }
}

struct FXFlareControls: Codable, Equatable {
    var style:Int
    var x:Double;var y:Double;var intensity:Double;var size:Double
    var warmth:Double;var rotation:Double;var ghosts:Double
    var ringWidth:Double;var rayAmount:Double
    var linkedLight:FXLinkedLightSettings
    var mask:FXMask
    init(_ s:FXSettings) {
        style=s.style;x=s.x;y=s.y;intensity=s.intensity;size=s.size
        warmth=s.warmth;rotation=s.rotation;ghosts=s.ghosts
        ringWidth=s.ringWidth;rayAmount=s.rayAmount;linkedLight=s.linkedLight;mask=s.flareMask
    }
    func write(to s:inout FXSettings) {
        s.style=style;s.x=x;s.y=y;s.intensity=intensity;s.size=size
        s.warmth=warmth;s.rotation=rotation;s.ghosts=ghosts
        s.ringWidth=ringWidth;s.rayAmount=rayAmount;s.linkedLight=linkedLight;s.flareMask=mask
    }
    var settings:FXSettings {var s=FXSettings();write(to:&s);return s}
    func validate() throws { _=try settings.validated() }
}

struct FXFlareLayer: Codable, Equatable, Identifiable {
    var id=UUID().uuidString
    var name:String
    var enabled=true
    var controls:FXFlareControls
}

struct FXLookSnapshot: Codable, Equatable, Identifiable {
    var id=UUID().uuidString
    var name:String
    var settings:FXSettings
    init(name:String,settings:FXSettings) {
        self.name=name;self.settings=settings.withoutSnapshots
    }
}

extension FXSettings {
    var withoutSnapshots:FXSettings {var s=self;s.snapshots=[];return s}
    func restoring(_ snapshot:FXLookSnapshot)->FXSettings {
        var next=snapshot.settings.withoutSnapshots
        next.version=12;next.snapshots=snapshots
        return next
    }
    func loadingPreset(_ look:FXSettings)throws->FXSettings {
        var next=try look.validated();next.version=12
        let existing=Set(snapshots.map(\.id))
        next.snapshots=snapshots+look.snapshots.filter{!existing.contains($0.id)}
        guard next.snapshots.count<=8 else {throw FXError.message("This preset would exceed eight snapshots. Save your current preset, then remove a snapshot before loading it.")}
        return try next.validated()
    }
    func replacingEffects(with look:FXSettings)->FXSettings {
        var next=look;next.version=12;next.snapshots=snapshots
        return next
    }
}
