import UIKit
import ImageIO

/// Persistent dock backed by the system compositor throughout gestures and scrolling.
@available(iOS 26.0, *)
final class ForgeGlassDock: UIView, UIGestureRecognizerDelegate {
    var onSelection: ((String) -> Void)?
    private let ids = ["cibo","allenamento","home","studio","trainer"]
    private let names = ["Cibo","Palestra","Home","Studio","Trainer"]
    private let assets = ["food","workout","home","book","trainer"]
    private let glass = UIVisualEffectView()
    private let lens = UIVisualEffectView()
    private let dockRim = ForgeWaterRim(strength: 0.32)
    private let lensRim = ForgeWaterRim(strength: 0.92)
    private let controls = UIView()
    private var glassEnabled = true
    private let neutral = UIColor(red:0.115,green:0.115,blue:0.145,alpha:1)
    private let interactiveEffect = UIGlassEffect(style: .clear)
    private var buttons: [UIButton] = []
    private var icons: [UIImageView] = []
    private var labels: [UILabel] = []
    private var selected = 2
    private var preview = 2
    private var dragging = false
    private var haptics = true
    private var lastSize = CGSize.zero
    // Explicit presentation geometry, independent of UIKit layout/DOM refreshes.
    private var waterX: CGFloat = 0
    private var waterStretch: CGFloat = 1
    private var waterHeight: CGFloat = 1
    private var waterBias: CGFloat = 0
    private var targetX: CGFloat = 0
    private var targetStretch: CGFloat = 1
    private var targetHeight: CGFloat = 1
    private var targetBias: CGFloat = 0
    private var motionLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var velocityX: CGFloat = 0
    private var velocityStretch: CGFloat = 0
    private var velocityHeight: CGFloat = 0
    private var velocityBias: CGFloat = 0
    private var gestureVelocity: CGFloat = 0
    private var gestureTime: CFTimeInterval = 0
    private var motionKind = "idle"
    private var motionFrames = 0
    private var motionTravel: CGFloat = 0
    private var motionPeak: CGFloat = 1
    private var motionTrough: CGFloat = 1
    private var motionReport = "idle,0,0,100"
    private var webSelected = 2
    private var selectionPending: (index: Int, sent: CFTimeInterval)?
    private let feedback = UISelectionFeedbackGenerator()
    private let accent = UIColor(red:1,green:64/255,blue:84/255,alpha:1)
    private let white = UIColor(red:1,green:250/255,blue:247/255,alpha:1)
    private lazy var pan = UIPanGestureRecognizer(target:self, action:#selector(panned(_:)))

    init(iconDirectory: URL) {
        super.init(frame:.zero)
        backgroundColor = .clear
        overrideUserInterfaceStyle = .dark
        let base = UIGlassEffect(style: .clear)
        base.tintColor = nil
        glass.effect = base
        glass.cornerConfiguration = .capsule()
        // Distinct optical surfaces; a container would merge overlapping
        // glass regions. Both stay mounted for the lifetime of the dock.
        glass.isUserInteractionEnabled = false
        addSubview(glass)
        addSubview(dockRim)
        interactiveEffect.isInteractive = true
        interactiveEffect.tintColor = nil
        lens.effect = interactiveEffect
        lens.backgroundColor = .clear
        lens.cornerConfiguration = .capsule()
        lens.isUserInteractionEnabled = false
        addSubview(lens)
        addSubview(lensRim)
        // Foreground controls are never themselves blurred or refracted.
        controls.backgroundColor = .clear
        addSubview(controls)
        for i in ids.indices {
            let button = UIButton(type:.custom)
            button.tag = i
            button.accessibilityLabel = names[i]
            button.accessibilityIdentifier = "dock." + ids[i]
            button.addTarget(self,action:#selector(tapped(_:)),for:.touchUpInside)
            button.addTarget(self,action:#selector(pressed(_:)),for:.touchDown)
            button.addTarget(self,action:#selector(released(_:)),for:[.touchUpOutside,.touchCancel,.touchUpInside])
            button.backgroundColor = .clear
            let image = UIImageView()
            image.contentMode = .scaleAspectFit
            let file = iconDirectory.appendingPathComponent(assets[i]+".png").path
            image.image = (UIImage(contentsOfFile:file) ?? UIImage(systemName: i == 3 ? "book" : ["fork.knife","dumbbell","house","book","person.crop.circle"][i]))?.withRenderingMode(.alwaysTemplate)
            image.isUserInteractionEnabled = false
            let label = UILabel()
            label.text = names[i]
            label.font = .systemFont(ofSize:11,weight:.bold)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.75
            label.isUserInteractionEnabled = false
            button.addSubview(image); button.addSubview(label)
            controls.addSubview(button)
            buttons.append(button); icons.append(image); labels.append(label)
        }
        pan.delegate = self
        pan.cancelsTouchesInView = true
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        updateColors()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func setHaptics(_ enabled: Bool) { haptics = enabled }
    func setIntensity(_ value: Double) {
        let intensity = CGFloat(max(0,min(1,value/100)))
        dockRim.alpha = 0.15 + intensity * 0.25
        lensRim.alpha = 0.18 + intensity * 0.60
    }

    func setGlass(_ enabled: Bool) {
        guard glassEnabled != enabled else { return }
        glassEnabled = enabled
        glass.effect = enabled ? UIGlassEffect(style: .clear) : nil
        lens.effect = enabled ? interactiveEffect : nil
        glass.backgroundColor = enabled ? .clear : neutral
        lens.backgroundColor = enabled ? .clear : UIColor(red:0.25,green:0.12,blue:0.16,alpha:1)
        dockRim.isHidden = !enabled
        lensRim.isHidden = !enabled
        publishQA()
    }

    func setVisible(_ visible: Bool) {
        guard isHidden == visible else { return }
        isHidden = !visible
        dragging = false
        preview = selected
        updateColors()
        settle(animated:false)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopClock() }
    }
    func setSelected(_ id: String) {
        guard let index = ids.firstIndex(of:id) else { return }
        webSelected = index
        publishQA()
        // Ignore older WebKit acknowledgements while a newer selection is in flight.
        if let pending = selectionPending {
            if pending.index != index && CACurrentMediaTime() - pending.sent < 0.45 { return }
            selectionPending = nil
        }
        if dragging { return }
        let changed = selected != index
        selected = index; preview = index
        updateColors()
        if changed { settle(animated:true) }
    }
    private func publishQA() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("--forge-ui-qa") else { return }
        for i in ids.indices {
            buttons[i].accessibilityValue = i == webSelected
                ? "selected|motion:" + motionReport + "|material:" + (glassEnabled ? "clear" : "solid") : nil
        }
        #endif
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        controls.frame = bounds
        dockRim.frame = bounds
        let slot = bounds.width / CGFloat(ids.count)
        for i in ids.indices {
            let b = buttons[i]
            b.frame = CGRect(x:CGFloat(i)*slot,y:3,width:slot,height:bounds.height-6)
            let size: CGFloat = i == 2 ? 29 : 24
            icons[i].frame = CGRect(x:(slot-size)/2,y:12,width:size,height:size)
            labels[i].frame = CGRect(x:1,y:45,width:slot-2,height:15)
        }
        if bounds.size != lastSize {
            lastSize = bounds.size
            if !dragging { settle(animated:false) }
        }
    }
    private func updateColors() {
        for i in ids.indices {
            let active = i == preview
            icons[i].tintColor = active ? accent : white
            labels[i].textColor = active ? accent : white
            buttons[i].accessibilityTraits = active ? [.button,.selected] : .button
        }
    }
    private func center(for index:Int) -> CGFloat {
        (CGFloat(index)+0.5)*bounds.width/CGFloat(ids.count)
    }
    private func index(at x:CGFloat) -> Int {
        guard bounds.width>0 else { return selected }
        return min(ids.count-1,max(0,Int(floor(x/(bounds.width/CGFloat(ids.count))))))
    }
    private func drawWater() {
        guard bounds.width > 0 else { return }
        let slot = bounds.width / CGFloat(ids.count)
        let width = min(bounds.width-8, (slot-6)*waterStretch)
        let height = max(30, min(bounds.height-6, (bounds.height-10)*waterHeight))
        let x = max(width/2+3,min(bounds.width-width/2-3,waterX+waterBias))
        let frame = CGRect(x:x-width/2,y:(bounds.height-height)/2,width:width,height:height)
        // Frames are applied directly on every refresh; no model/presentation jumps.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        UIView.performWithoutAnimation {
            self.lens.frame = frame
            self.lens.layer.cornerRadius = frame.height / 2
            self.glass.layer.cornerRadius = self.bounds.height / 2
            self.lensRim.frame = frame
            self.lensRim.layoutIfNeeded()
        }
        CATransaction.commit()
    }
    private func beginMetrics(_ kind: String) {
        motionKind = kind;motionFrames=0;motionTravel=0;motionPeak=waterStretch;motionTrough=waterHeight
        motionReport = "pending,0,0,100"
        publishQA()
    }
    private func recordFrame(previous: CGFloat) {
        motionFrames += 1
        motionTravel += abs(waterX-previous)
        motionPeak = max(motionPeak,waterStretch)
        motionTrough = min(motionTrough,waterHeight)
    }
    private func finishMetrics() {
        motionReport = "\(motionKind),\(motionFrames),\(Int(motionTravel.rounded())),\(Int((motionPeak*100).rounded())),\(Int((motionTrough*100).rounded()))"
        publishQA()
    }
    private func startClock() {
        guard motionLink == nil else { return }
        lastTick = 0
        let link = CADisplayLink(target:self,selector:#selector(tickWater(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum:30, maximum:120, preferred:120)
        link.add(to:.main,forMode:.common)
        motionLink = link
    }
    private func stopClock() { motionLink?.invalidate();motionLink=nil;lastTick=0 }
    private func settle(animated:Bool, kind:String = "tap", keepMetrics:Bool = false) {
        let destination=center(for:selected)
        if !animated || UIAccessibility.isReduceMotionEnabled || bounds.width<=0 {
            stopClock();waterX=destination;waterStretch=1;waterHeight=1;waterBias=0
            velocityX=0;velocityStretch=0;velocityHeight=0;velocityBias=0
            drawWater();finishMetrics();return
        }
        if !keepMetrics { beginMetrics(kind) }
        targetX=destination;targetStretch=1;targetHeight=1;targetBias=0
        startClock()
    }
    // Integrate velocity, not a discrete start/end style. Fast re-targeting
    // inherits the current position and momentum instead of restarting.
    private static func spring(_ p: inout CGFloat,_ v: inout CGFloat,target:CGFloat,k:CGFloat,c:CGFloat,dt:CGFloat) {
        let n=max(1,Int(ceil(dt/0.008)))
        let h=dt/CGFloat(n)
        for _ in 0..<n {
            v += (k*(target-p)-c*v)*h
            p += v*h
        }
    }
    @objc private func tickWater(_ link: CADisplayLink) {
        guard !isHidden,window != nil else {stopClock();return}
        let now=link.timestamp
        let dt=CGFloat(lastTick == 0 ? max(1.0/120,link.duration) : min(0.034,max(0.001,now-lastTick)))
        lastTick=now
        let old=waterX
        let v=dragging ? gestureVelocity*CGFloat(exp(-max(0,now-gestureTime)/0.10)) : velocityX
        let lag=abs(targetX-waterX)
        let stretch=min(2.05,1+min(0.95,abs(v)/1050+lag/180)+(dragging ? 0.10 : 0))
        let height=max(0.62,min(1,1/pow(stretch,0.72)))
        let bias=max(-10,min(10,-v/160))
        Self.spring(&waterX,&velocityX,target:targetX,k:dragging ? 420:165,c:dragging ? 34:19,dt:dt)
        Self.spring(&waterStretch,&velocityStretch,target:stretch,k:250,c:25,dt:dt)
        Self.spring(&waterHeight,&velocityHeight,target:height,k:290,c:27,dt:dt)
        Self.spring(&waterBias,&velocityBias,target:bias,k:230,c:25,dt:dt)
        drawWater();recordFrame(previous:old)
        if !dragging && abs(targetX-waterX)<0.20 && abs(velocityX)<2 && abs(waterStretch-1)<0.006 && abs(waterHeight-1)<0.006 && abs(waterBias)<0.12 && abs(velocityStretch)<0.02 && abs(velocityHeight)<0.02 {
            waterX=targetX;waterStretch=1;waterHeight=1;waterBias=0
            velocityX=0;velocityStretch=0;velocityHeight=0;velocityBias=0
            drawWater();stopClock();finishMetrics()
        }
    }
    private func choose(_ index:Int, notify:Bool) {
        let wasDragging=dragging
        let changed=selected != index
        selected=index;preview=index;dragging=false
        updateColors()
        settle(animated:true,kind:wasDragging ? "drag":"tap",keepMetrics:wasDragging)
        if changed && haptics { feedback.selectionChanged();feedback.prepare() }
        if notify {
            if changed { selectionPending = (index, CACurrentMediaTime()) }
            onSelection?(ids[index])
        }
    }
    @objc private func tapped(_ sender:UIButton) { if !dragging { choose(sender.tag,notify:true) } }
    @objc private func pressed(_ sender:UIButton) {
        guard !UIAccessibility.isReduceMotionEnabled else {return}
        UIView.animate(withDuration:0.12,animations:{sender.transform=CGAffineTransform(scaleX:0.92,y:0.92)})
    }
    @objc private func released(_ sender:UIButton) {
        UIView.animate(withDuration:0.25,delay:0,usingSpringWithDamping:0.72,initialSpringVelocity:0,options:[.beginFromCurrentState,.allowUserInteraction],animations:{sender.transform = .identity})
    }
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === pan {
            let v=pan.velocity(in:self)
            return abs(v.x)>=abs(v.y)
        }
        return true
    }
    @objc private func panned(_ gesture:UIPanGestureRecognizer) {
        let x=gesture.location(in:self).x
        switch gesture.state {
        case .began:
            dragging=true;feedback.prepare();beginMetrics("drag")
            targetX=x;gestureVelocity=gesture.velocity(in:self).x;gestureTime=CACurrentMediaTime()
            if !UIAccessibility.isReduceMotionEnabled {startClock()}
        case .changed:
            guard dragging else { return }
            let next=index(at:x)
            if next != preview { preview=next;updateColors();if haptics{feedback.selectionChanged();feedback.prepare()} }
            targetX=x
            gestureVelocity=gesture.velocity(in:self).x
            gestureTime=CACurrentMediaTime()
            if UIAccessibility.isReduceMotionEnabled {
                waterX=x;waterStretch=1;waterHeight=1;waterBias=0
                drawWater()
            }
        case .ended:
            if dragging { choose(index(at:x),notify:true) }
        case .cancelled,.failed:
            let wasDragging=dragging
            dragging=false;preview=selected;updateColors()
            settle(animated:true,kind:"drag",keepMetrics:wasDragging)
        default:break
        }
    }
}


/// Two very narrow, directional dielectric rims. No tinted fill, image,
/// snapshot, or decorative background. Core Animation draws the edges live.
private final class ForgeWaterRim: UIView {
    private let edge = CAGradientLayer()
    private let bevel = CAGradientLayer()
    private let edgeMask = CAShapeLayer()
    private let bevelMask = CAShapeLayer()
    private let strength: CGFloat
    private let innerEdge = CAGradientLayer()
    private let innerMask = CAShapeLayer()

    init(strength: CGFloat) {
        self.strength = strength
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isOpaque = false
        for (gradient, mask) in [(bevel, bevelMask),(innerEdge, innerMask),(edge, edgeMask)] {
            gradient.startPoint = CGPoint(x: 0.10,y: 0.0)
            gradient.endPoint = CGPoint(x: 0.88,y: 1.0)
            mask.fillRule = .evenOdd
            mask.fillColor = UIColor.white.cgColor
            gradient.mask = mask
            layer.addSublayer(gradient)
        }
        func color(_ alpha: CGFloat) -> CGColor { UIColor(white:1,alpha:alpha*strength).cgColor }
        edge.colors = [color(0.56),color(0.19),color(0.025),color(0.045),color(0.27),color(0.48)]
        edge.locations = [0,0.18,0.39,0.64,0.87,1]
        bevel.colors = [color(0.09),color(0.025),color(0.0),color(0.02),color(0.07)]
        bevel.locations = [0,0.20,0.50,0.73,1]
        innerEdge.colors = [UIColor.clear.cgColor,color(0.02),color(0.04),color(0.01),color(0.04)]
        innerEdge.locations = [0,0.30,0.68,0.80,1]
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 10, bounds.height > 10 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (gradient,mask,inset,width) in [(bevel,bevelMask,CGFloat(0.8),CGFloat(1.5)),(innerEdge,innerMask,CGFloat(2.4),CGFloat(0.5)),(edge,edgeMask,CGFloat(0.25),CGFloat(0.7))] {
            gradient.frame = bounds
            mask.frame = gradient.bounds
            let outer = gradient.bounds.insetBy(dx:inset,dy:inset)
            let inner = outer.insetBy(dx:width,dy:width)
            let path = UIBezierPath(roundedRect:outer,cornerRadius:outer.height/2)
            path.append(UIBezierPath(roundedRect:inner,cornerRadius:inner.height/2))
            mask.path = path.cgPath
        }
        CATransaction.commit()
    }
}


/// Renders a cropped, real WKWebView backdrop with two convex capsule lenses.
/// The shader is local original code; no duplicated DOM or private iOS APIs.
/// GIF frames are decoded with ImageIO and advanced by a native main-run-loop
/// display link. Safari image animation preferences cannot freeze this player.
final class ForgeCoachActor: UIView {
    private struct Clip { let frames:[UIImage];let times:[Double];let duration:Double;let name:String }
    private var behavior = "idle"
    private let poses=["curl","squat","shoulder","trazioni","stacco","affondi","corsa","jumping_jack","piegamenti","burpees","crunch","mountain_climber","squat_jump"]
    private let directory:URL
    private let imageView=UIImageView()
    private let decodeQueue=DispatchQueue(label:"it.auraforge.coach.decode",qos:.userInitiated)
    private var generation=0
    private var poseIndex = -1
    private var route=""
    private var preference="always"
    private var desired=false
    private var active:Clip?
    private var pending:Clip?
    private var loading=false
    private var nextLoading=false
    private var link:CADisplayLink?
    private var started:CFTimeInterval=0
    private var pausedAt: CFTimeInterval?
    private var pausedDuration: CFTimeInterval = 0
    private var lastFrame = -1
    private var shown=0
    private var renderedFrames=0
    var onReady:((String,Bool)->Void)?
    init(directory:URL) {
        self.directory=directory
        super.init(frame:.zero)
        backgroundColor = .clear;isOpaque=false;clipsToBounds=true
        isUserInteractionEnabled=false
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled=false
        addSubview(imageView)
        isHidden=true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--forge-ui-qa") {
            isAccessibilityElement=true;accessibilityIdentifier="forge.native.coach";accessibilityLabel="Coach nativo"
        }
        #endif
        NotificationCenter.default.addObserver(self,selector:#selector(pause),name:UIApplication.willResignActiveNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(resume),name:UIApplication.didBecomeActiveNotification,object:nil)
        NotificationCenter.default.addObserver(self, selector: #selector(motionPreferenceChanged), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(motionPreferenceChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
    }
    required init?(coder:NSCoder){fatalError("init(coder:) has not been implemented")}
    deinit {link?.invalidate();NotificationCenter.default.removeObserver(self)}
    private var animated: Bool {
        preference != "off" && !UIAccessibility.isReduceMotionEnabled &&
        (preference == "always" || !ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
    @objc private func motionPreferenceChanged() {
        if animated { resume() } else { pause() }
    }
    func updateBehavior(_ next: String) {
        guard behavior != next else { return }
        behavior = next
        if pending != nil { pending = nil }
    }
    private var nativeSuspended = false
    func suspendNative() {
        nativeSuspended = true
        pause()
    }
    func updateNative(preference: String, behavior: String) {
        nativeSuspended = false
        updateBehavior(behavior)
        self.preference = preference
        if !desired {
            route = "homeGif"; desired = true
            poseIndex = nextPose()
            requestCurrent()
        } else if animated {
            resume()
        } else {
            pause()
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if superview is ForgeCoachContainer { imageView.frame = bounds }
    }
    func configure(route newRoute:String,rect:CGRect,clip:CGRect,preference pref:String) {
        let visible=rect.intersection(clip)
        guard !visible.isNull,visible.width>1,visible.height>1,["homeGif","trainerGif"].contains(newRoute) else {hide();return}
        let changed=route != newRoute || !desired
        route=newRoute;preference=pref;desired=true
        frame=visible
        imageView.frame=rect.offsetBy(dx:-visible.minX,dy:-visible.minY)
        if changed {
            generation+=1;active=nil;pending=nil;loading=false;nextLoading=false;started=0;lastFrame = -1
            isHidden=true;onReady?(route,false)
            poseIndex=(poseIndex+1)%poses.count
            requestCurrent()
        } else if active != nil {
            isHidden=false
            if animated {startClock()} else {pause()}
        } else if !loading {requestCurrent()}
    }
    func hide() {
        guard desired || !isHidden else {return}
        desired=false;generation+=1;loading=false;nextLoading=false
        active=nil;pending=nil;lastFrame = -1
        isHidden=true;pause()
        if !route.isEmpty {onReady?(route,false)}
    }
    @objc func pause(){
        if link != nil { pausedAt = CACurrentMediaTime() }
        link?.invalidate();link=nil
    }
    @objc func resume(){
        guard !nativeSuspended else { return }
        if desired && active != nil && animated { startClock() }
        else if desired && active == nil && !loading { requestCurrent() }
    }
    private func startClock(){
        guard link==nil,animated,desired,!nativeSuspended,UIApplication.shared.applicationState == .active else{return}
        if let pausedAt { pausedDuration += CACurrentMediaTime() - pausedAt; self.pausedAt = nil }
        let l=CADisplayLink(target:self,selector:#selector(tick(_:)))
        l.preferredFramesPerSecond=30;l.add(to:.main,forMode:.common);link=l
    }
    private static func decode(_ url:URL,name:String,maxSize:Int)->Clip? {
        guard let src=CGImageSourceCreateWithURL(url as CFURL,nil) else{return nil}
        let count=CGImageSourceGetCount(src)
        guard count>0,count<=120 else{return nil}
        var frames=[UIImage](),times=[Double](),elapsed=0.0
        let homeCrops:[String:[Int]]=[
            "affondi":[65,9,318,375],"burpees":[9,49,375,335],"corsa":[46,6,338,377],
            "crunch":[9,52,375,332],"curl":[46,9,338,375],"jumping_jack":[24,9,360,375],
            "mountain_climber":[9,72,375,311],"piegamenti":[9,39,375,345],"shoulder":[26,9,358,375],
            "squat":[9,36,375,347],"squat_jump":[9,12,375,372],"stacco":[9,43,375,341],
            "trazioni":[32,9,352,375]
        ]
        let opts=[kCGImageSourceShouldCache:true,kCGImageSourceShouldCacheImmediately:true] as CFDictionary
        for i in 0..<count {
            guard let original=CGImageSourceCreateImageAtIndex(src,i,opts) else{continue}
            // Constant union crop for all frames, avoiding jitter while making
            // the home actor fill its slot instead of the transparent margins.
            var cg=original
            if maxSize==320,original.width==384,original.height==384,let b=homeCrops[name] {
                let r=CGRect(x:b[0],y:b[1],width:b[2]-b[0],height:b[3]-b[1])
                cg=original.cropping(to:r) ?? original
            }
            let properties=CGImageSourceCopyPropertiesAtIndex(src,i,nil) as? [CFString:Any]
            let gif=properties?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
            let raw=(gif?[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber)?.doubleValue ?? (gif?[kCGImagePropertyGIFDelayTime] as? NSNumber)?.doubleValue ?? 0.10
            let delay=raw<0.025 ? 0.10 : min(0.30,raw)
            frames.append(UIImage(cgImage:cg));elapsed+=delay;times.append(elapsed)
        }
        guard frames.count>1,elapsed>0 else{return nil}
        return Clip(frames:frames,times:times,duration:elapsed,name:name)
    }
    private func fetch(_ index:Int,route:String,completion:@escaping(Clip?)->Void){
        let name=poses[index]
        let url=directory.appendingPathComponent(name+".gif")
        let size=route=="homeGif" ? 320:420
        decodeQueue.async {
            let clip=Self.decode(url,name:name,maxSize:size)
            DispatchQueue.main.async {completion(clip)}
        }
    }
    private func requestCurrent(){
        guard desired,!loading else{return}
        loading=true;let token=generation,index=poseIndex
        fetch(index,route:route){[weak self] clip in
            guard let self=self,token==self.generation,self.desired else{return}
            self.loading=false
            guard let clip=clip else{self.isHidden=true;self.onReady?(self.route,false);return}
            self.activate(clip)
        }
    }
    private func nextPose() -> Int {
        let contextual: [String:[String]] = [
            "working": ["crunch","piegamenti","curl"], "done":["squat_jump","jumping_jack","shoulder"],
            "studying":["shoulder","curl"], "tapped":["piegamenti","squat_jump"],
            "rest":["shoulder","curl","affondi"]
        ]
        let eligible = (contextual[behavior] ?? poses).compactMap { poses.firstIndex(of:$0) }
        return eligible.first(where: { $0 > poseIndex }) ?? eligible.first(where: { $0 != poseIndex }) ?? (poseIndex+1)%poses.count
    }
    private func preload(){
        guard !nextLoading,pending==nil,desired,animated else{return}
        nextLoading=true
        let token=generation,next=nextPose(), requestedBehavior=behavior
        fetch(next,route:route){[weak self] clip in
            guard let self=self,token==self.generation,self.desired else{return}
            self.nextLoading=false
            if self.behavior == requestedBehavior { self.pending=clip }
        }
    }
    private func activate(_ clip:Clip){
        active=clip;started=0;pausedDuration=0;pausedAt=nil;lastFrame = -1;shown+=1
        imageView.image=clip.frames.first
        isHidden=false;onReady?(route,true)
        if animated{startClock();preload()}else{pause()}
    }
    @objc private func tick(_ display:CADisplayLink){
        guard desired,animated,!isHidden,let clip=active else{pause();return}
        if started==0 {started=display.timestamp}
        let elapsed=max(0,display.timestamp-started-pausedDuration)
        let period = clip.duration * Double(max(1, Int(ceil(1.6 / clip.duration))))
        if elapsed>=period,let next=pending {
            pending=nil;poseIndex=poses.firstIndex(of:next.name) ?? poseIndex;activate(next);started=display.timestamp;return
        }
        if elapsed>=period && !nextLoading {preload()}
        let time=elapsed.truncatingRemainder(dividingBy:clip.duration)
        let i=clip.times.firstIndex(where:{$0>time}) ?? clip.frames.count-1
        if i != lastFrame {imageView.image=clip.frames[i];lastFrame=i;renderedFrames+=1
            #if DEBUG
            if isAccessibilityElement {accessibilityValue="\(clip.name)|\(shown)|\(renderedFrames)"}
            #endif
        }
    }
}
