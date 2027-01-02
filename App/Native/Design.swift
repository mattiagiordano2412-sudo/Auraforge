import SwiftUI
import UIKit
import ImageIO
import AVFoundation

let acid=Color(red:0.74,green:1,blue:0.28)
let obsidian=Color(red:0.032,green:0.032,blue:0.04)
let panel=Color(red:0.09,green:0.09,blue:0.105)
let subtle=Color(white:0.65)
let rule=Color(white:0.22)

struct ForgeButtonStyle:ButtonStyle {
    var primary=false;var danger=false
    @Environment(\.forgeRuntime) private var runtime
    @Environment(\.accessibilityReduceMotion) var reduce
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:17,weight:.semibold)).foregroundColor(primary ? .black:danger ? subtle:.white).frame(maxWidth:.infinity,minHeight:CGFloat(runtime.buttonHeight)).background(primary ? acid:panel,in:RoundedRectangle(cornerRadius:17)).scaleEffect(configuration.isPressed && !reduce ? 0.975:1).opacity(configuration.isPressed ? 0.84:1).animation(reduce ? nil:.easeOut(duration:0.16),value:configuration.isPressed)
    }
}
struct ForgeRow:View {
    let symbol,title:String;var subtitle:String="";var trailing:String="";var tint:Color = .white;var action:()->Void
    var body:some View {
        Button(action:action){HStack(spacing:13){Image(systemName:symbol).font(.system(size:22,weight:.regular)).frame(width:30);VStack(alignment:.leading,spacing:4){Text(title).font(.body.weight(.semibold)).fixedSize(horizontal:false,vertical:true);if !subtitle.isEmpty{Text(subtitle).font(.footnote).foregroundColor(subtle).fixedSize(horizontal:false,vertical:true)}};Spacer(minLength:5);if !trailing.isEmpty{Text(trailing).font(.subheadline.weight(.semibold)).foregroundColor(tint).multilineTextAlignment(.trailing)};Image(systemName:"chevron.right").font(.system(size:12,weight:.semibold)).foregroundColor(subtle)}.padding(.vertical,12).frame(minHeight:60).contentShape(Rectangle())}.buttonStyle(.plain);Divider().overlay(rule)
    }
}
struct RingView:View {
    var actual:Double;var target:Double
    @Environment(\.forgeRuntime) private var runtime
    @State private var visible=false
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        let remaining=max(0,target-actual)
        let progress=max(0,min(1,remaining/max(1,target)))
        ZStack{
            Circle().stroke(Color(white:0.20),lineWidth:10)
            Circle().trim(from:0,to:visible ? progress:0).stroke(acid,style:StrokeStyle(lineWidth:10,lineCap:.round)).rotationEffect(.degrees(-90)).animation(reduce ? nil:.easeOut(duration:0.5),value:progress)
            VStack(spacing:3){
                HStack(alignment:.firstTextBaseline,spacing:3){
                    Text(pretty(remaining,digits:0)).font(.system(size:CGFloat(max(42,runtime.ringSize)),weight:.bold)).monospacedDigit().foregroundColor(acid).minimumScaleFactor(0.55).lineLimit(1)
                    Text("kcal").font(.caption2.weight(.medium)).foregroundColor(subtle)
                }
                Text("su "+pretty(target,digits:0)).font(.system(size:11)).foregroundColor(subtle).lineLimit(1)
            }.padding(.horizontal,14)
        }.padding(9).aspectRatio(1,contentMode:.fit).onAppear {withAnimation(reduce ? nil:.easeOut(duration:0.6)){visible=true}}
        .accessibilityElement(children:.ignore).accessibilityLabel("Calorie rimanenti")
        .accessibilityValue(pretty(remaining,digits:0)+" kcal")
        .accessibilityIdentifier("energy.remaining")
    }
}
struct EnergyConsumedCaption:View {
    let actual,target:Double
    var body:some View {
        VStack(alignment:.leading,spacing:3){
            HStack(spacing:4){
                Text("Consumate").font(.caption2).foregroundColor(subtle)
                Spacer(minLength:2)
                Text(pretty(actual,digits:0)+" kcal").font(.caption.weight(.semibold)).foregroundColor(subtle).lineLimit(1).minimumScaleFactor(0.7)
            }
            if actual>target{Text(pretty(actual-target,digits:0)+" kcal oltre").font(.caption2).foregroundColor(subtle)}
        }.accessibilityElement(children:.combine).accessibilityIdentifier("energy.consumed")
    }
}
struct ProgressBar:View {
    let value,total:Double;@State private var visible=false
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {GeometryReader{g in ZStack(alignment:.leading){Capsule().fill(Color(white:0.2));Capsule().fill(acid).frame(width:visible ? g.size.width*max(0,min(1,value/max(1,total))):0)}}.frame(height:7).onAppear{withAnimation(reduce ? nil:.easeOut(duration:0.5)){visible=true}}.animation(reduce ? nil:.easeOut(duration:0.3),value:value).accessibilityLabel("\(pretty(value)) su \(pretty(total))")}
}
struct TrendGraph:View {
    let values:[Double];var zoom=false
    @State private var reveal:CGFloat=0
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        GeometryReader{geo in
            if !values.isEmpty {
                let a=values.min() ?? 0,b=values.max() ?? 0,pad=max(0.15,(b-a)*0.15)
                let minV=zoom ? a-pad:min(0,a),maxV=zoom ? b+pad:max(0,b)
                let range=max(0.0001,maxV-minV)
                let points=graphSample(values).map{point in CGPoint(x:3+(geo.size.width-6)*CGFloat(point.index)/CGFloat(max(1,values.count-1)),y:5+(geo.size.height-10)*CGFloat(1-(point.value-minV)/range))}
                let line=Path{p in if let first=points.first{p.move(to:first);for pt in points.dropFirst(){p.addLine(to:pt)}}}
                let area=Path{p in p.addPath(line);if let last=points.last,let first=points.first{p.addLine(to:CGPoint(x:last.x,y:geo.size.height));p.addLine(to:CGPoint(x:first.x,y:geo.size.height));p.closeSubpath()}}
                ZStack(alignment:.topLeading){area.fill(LinearGradient(colors:[acid.opacity(0.38),acid.opacity(0.01)],startPoint:.top,endPoint:.bottom));line.stroke(acid,style:StrokeStyle(lineWidth:2.5,lineCap:.round,lineJoin:.round));if let last=points.last{Circle().fill(acid).frame(width:7,height:7).position(last)}}.mask(alignment:.leading){Rectangle().frame(width:geo.size.width*reveal)}
            }
        }.frame(height:115).onAppear{withAnimation(reduce ? nil:.easeOut(duration:0.45)){reveal=1}}.accessibilityLabel("Grafico: minimo \(pretty(values.min() ?? 0)), massimo \(pretty(values.max() ?? 0))")
    }
}
struct ForgeField:View {
    let title:String;@Binding var value:String;var numeric=false
    var body:some View {VStack(alignment:.leading,spacing:5){Text(title).font(.footnote).foregroundColor(subtle);TextField(title,text:$value).keyboardType(numeric ? .decimalPad:.default).padding(13).background(panel,in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(rule,lineWidth:0.7)).font(.system(size:17))}}
}
struct NativeGIF:UIViewRepresentable {
    let asset:String
    @Environment(\.forgeMedia) private var media
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeUIView(context:Context)->UIImageView{let v=UIImageView();v.contentMode = .scaleAspectFit;v.clipsToBounds=true;v.setContentCompressionResistancePriority(.defaultLow,for:.horizontal);return v}
    func updateUIView(_ uiView:UIImageView,context:Context){
        let coordinator=context.coordinator;let staticOnly=reduce || UIAccessibility.isReduceMotionEnabled
        let replacement=media[asset]
        guard coordinator.asset != asset || coordinator.staticOnly != staticOnly || coordinator.replacement != replacement else{return}
        coordinator.asset=asset;coordinator.staticOnly=staticOnly;coordinator.replacement=replacement;coordinator.generation=UUID();let generation=coordinator.generation
        uiView.stopAnimating();uiView.animationImages=nil;uiView.image=nil
        let url=Bundle.main.url(forResource:asset,withExtension:"gif",subdirectory:"Exercise")
        DispatchQueue.global(qos:.userInitiated).async {
            let source:CGImageSource?
            if let replacement=replacement {source=CGImageSourceCreateWithData(replacement as CFData,nil)}
            else if let url=url {source=CGImageSourceCreateWithURL(url as CFURL,nil)}
            else {source=nil}
            guard let src=source else{return}
            var frames:[UIImage]=[],duration:Double=0
            let count=CGImageSourceGetCount(src),step=max(1,Int(ceil(Double(count)/120.0)))
            for i in stride(from:0,to:staticOnly ? min(count,1):count,by:step){
                if let image=CGImageSourceCreateImageAtIndex(src,i,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary){frames.append(UIImage(cgImage:image));for j in i..<min(i+step,count){let props=CGImageSourceCopyPropertiesAtIndex(src,j,nil) as? [CFString:Any],gif=props?[kCGImagePropertyGIFDictionary] as? [CFString:Any];duration += max(0.03,gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1)}}
            }
            let decoded=frames,interval=duration
            DispatchQueue.main.async { [weak uiView,weak coordinator] in guard let view=uiView,let c=coordinator,c.generation==generation else{return};view.image=decoded.first;if !staticOnly && decoded.count>1{view.animationImages=decoded;view.animationDuration=interval;view.animationRepeatCount=0;view.startAnimating()}}
        }
    }
    class Coordinator{var asset:String?;var replacement:Data?;var generation=UUID();var staticOnly=false}
    func makeCoordinator()->Coordinator{.init()};static func dismantleUIView(_ uiView:UIImageView,coordinator:Coordinator){coordinator.generation=UUID();uiView.stopAnimating();uiView.animationImages=nil;uiView.image=nil}
}


// Prefer native silent H.264 playback: 50 fps at a fraction of GIF size,
// using AVFoundation's hardware video decoder instead of hundreds of UIImages.
struct ForgeExerciseAnimation:View {
    let asset:String
    @Environment(\.forgeMedia) private var gifs
    @Environment(\.forgeVideos) private var videos
    var body:some View {
        if let data=videos[asset] {NativeExerciseVideo(asset:asset,data:data,url:nil).accessibilityIdentifier("workout.animation.video")}
        else if gifs[asset] != nil {NativeGIF(asset:asset)}
        else if let url=Bundle.main.url(forResource:asset,withExtension:"mp4",subdirectory:"Exercise") {NativeExerciseVideo(asset:asset,data:nil,url:url).accessibilityIdentifier("workout.animation.video")}
        else {NativeGIF(asset:asset)}
    }
}
private final class ForgePlayerView:UIView {
    override class var layerClass:AnyClass {AVPlayerLayer.self}
    var playerLayer:AVPlayerLayer {layer as! AVPlayerLayer}
}
private struct NativeExerciseVideo:UIViewRepresentable {
    let asset:String
    let data:Data?
    let url:URL?
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeUIView(context:Context)->ForgePlayerView{
        let view=ForgePlayerView();view.playerLayer.videoGravity = .resizeAspect;view.backgroundColor = .clear
        view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal);return view
    }
    func updateUIView(_ uiView:ForgePlayerView,context:Context){
        let c=context.coordinator
        if c.asset != asset || c.data != data || c.url != url {
            c.clear();c.asset=asset;c.data=data;c.url=url
            var source=url
            if let data=data {
                let fresh=FileManager.default.temporaryDirectory.appendingPathComponent("ForgePlayback-"+UUID().uuidString+".mp4")
                do{try data.write(to:fresh,options:.atomic);source=fresh;c.temp=fresh}catch{source=nil}
            }
            guard let source=source else{return}
            let queue=AVQueuePlayer();queue.isMuted=true;queue.preventsDisplaySleepDuringVideoPlayback=false
            c.player=queue;c.looper=AVPlayerLooper(player:queue,templateItem:AVPlayerItem(url:source))
            uiView.playerLayer.player=queue
        }
        if reduce || UIAccessibility.isReduceMotionEnabled {c.player?.pause();c.player?.seek(to:.zero)}
        else {c.player?.play()}
    }
    func makeCoordinator()->Coordinator{.init()}
    static func dismantleUIView(_ uiView:ForgePlayerView,coordinator:Coordinator){uiView.playerLayer.player=nil;coordinator.clear()}
    final class Coordinator {
        var asset:String?;var data:Data?;var url:URL?;var temp:URL?;var player:AVQueuePlayer?;var looper:AVPlayerLooper?
        func clear(){player?.pause();looper?.disableLooping();player?.removeAllItems();looper=nil;player=nil;if let temp=temp{try? FileManager.default.removeItem(at:temp)};temp=nil}
    }
}
