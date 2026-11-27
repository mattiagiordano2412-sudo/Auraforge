import UIKit
import WebKit
import MetalKit
import ImageIO

/// Native dock, with a cropped GPU optical pass at rest and system glass during updates.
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
    private let crystal = ForgeCrystalSurface(optical: true)
    private weak var sourceWeb: WKWebView?
    private var intensity: CGFloat = 1
    private var captureEpoch = 0
    private var captureBusy = false
    private var captureWork: DispatchWorkItem?
    private var needsCapture = false
    private var captureRetry = 0
    private var opticsRendered = false
    private var lensGeometry = CGRect.zero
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
    private var settleStart: CFTimeInterval = 0
    private var startX: CGFloat = 0
    private var startStretch: CGFloat = 1
    private var startHeight: CGFloat = 1
    private var startBias: CGFloat = 0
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
    private var motionReport = "idle,0,0,100"
    private var webSelected = 2
    private var coverage = ""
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
        if let crystal = crystal { addSubview(crystal); crystal.isHidden = true; crystal.onRendered = { [weak self] in guard let self=self else{return};self.opticsRendered=true;self.publishQA() } }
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
        let v = CGFloat(max(0,min(1,value/100)))
        intensity = v
        dockRim.alpha = 0.62 + 0.38*v
        lensRim.alpha = 0.58 + 0.42*v
        crystal?.strength = Float(v)
        crystal?.setNeedsDisplay()
    }
    func setVisible(_ visible: Bool) {
        let changed = isHidden == visible
        isHidden = !visible
        if !visible || changed {
            dragging = false
            preview = selected
            updateColors()
            settle(animated:false)
            invalidateBackdrop()
        }
    }
    func bindBackdrop(_ web: WKWebView) {
        sourceWeb=web
        invalidateBackdrop()
    }
    // Never display a stale crop during scroll or route changes. The genuine
    // system clear glass remains behind the optical pass throughout.
    func invalidateBackdrop() {
        captureEpoch += 1
        opticsRendered=false
        publishQA()
        captureRetry=0
        crystal?.isHidden=true
        crystal?.clearTexture()
        captureWork?.cancel()
        needsCapture=true
        guard !isHidden, window != nil, crystal != nil, !UIAccessibility.isReduceTransparencyEnabled else { return }
        scheduleCapture()
    }
    private func scheduleCapture(_ delay: Double = 0.16) {
        captureWork?.cancel()
        let work=DispatchWorkItem { [weak self] in self?.captureBackdrop() }
        captureWork=work
        DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:work)
    }
    private func captureBackdrop() {
        guard !captureBusy,needsCapture,!isHidden,window != nil,
              let web=sourceWeb,let crystal=crystal,!UIAccessibility.isReduceTransparencyEnabled else { return }
        let local=convert(bounds,to:web)
        let crop=local.insetBy(dx:-38,dy:-38).intersection(web.bounds).integral
        guard !crop.isNull,crop.width>8,crop.height>8,crop.contains(local) else { return }
        let epoch=captureEpoch
        captureBusy=true;needsCapture=false
        let configuration=WKSnapshotConfiguration()
        configuration.rect=crop
        configuration.snapshotWidth=NSNumber(value:Double(crop.width)*1.6)
        configuration.afterScreenUpdates=true
        web.takeSnapshot(with:configuration) { [weak self, weak web] image,error in
            guard let self=self else { return }
            self.captureBusy=false
            guard !self.isHidden,self.window != nil,web != nil else { return }
            if epoch != self.captureEpoch {
                if self.needsCapture { self.scheduleCapture() }
                return
            }
            guard error == nil,let pixels=image?.cgImage,
                  crystal.install(pixels,origin:CGPoint(x:local.minX-crop.minX,y:local.minY-crop.minY),size:crop.size) else {
                if self.captureRetry<2 {self.captureRetry+=1;self.needsCapture=true;self.scheduleCapture(0.30)}
                return
            }
            crystal.lens=self.lensGeometry
            crystal.strength=Float(self.intensity)
            crystal.isHidden=false
            crystal.setNeedsDisplay()
        }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopClock();captureWork?.cancel();crystal?.isHidden=true } else { invalidateBackdrop() }
    }
    func setSelected(_ id: String) {
        guard let index = ids.firstIndex(of:id) else { return }
        webSelected = index
        publishQA()
        // A web render cannot reset an active native drag.
        if dragging { return }
        let changed = selected != index
        selected = index; preview = index
        updateColors()
        if changed { settle(animated:true);invalidateBackdrop() }
    }
    func setGlassAudit(painted: Int, total: Int, bubbleClean: Bool) {
        coverage = "|glass:\(painted)/\(total)|bubble:\(bubbleClean ? 1 : 0)"
        publishQA()
    }
    private func publishQA() {
        for i in ids.indices {
            buttons[i].accessibilityValue = i == webSelected ? "web-selected"+coverage+"|motion:"+motionReport+"|optics:"+(opticsRendered ? "rendered":(crystal == nil ? "unavailable":"pending")) : nil
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        controls.frame = bounds
        dockRim.frame = bounds
        crystal?.frame = bounds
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
            invalidateBackdrop()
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
        lensGeometry=frame
        crystal?.lens=frame
        crystal?.setNeedsDisplay()
        // Frames are applied directly on every refresh; no model/presentation jumps.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        UIView.performWithoutAnimation {
            self.lens.frame = frame
            self.lensRim.frame = frame
            self.lensRim.layoutIfNeeded()
        }
        CATransaction.commit()
    }
    private func setLensActive(_ active: Bool) {
        // Keep the same interactive optical surface mounted at rest and in motion.
        if lens.effect == nil { lens.effect = interactiveEffect }
    }
    private func beginMetrics(_ kind: String) {
        motionKind = kind;motionFrames=0;motionTravel=0;motionPeak=waterStretch
        motionReport = "pending,0,0,100"
        publishQA()
    }
    private func recordFrame(previous: CGFloat) {
        motionFrames += 1
        motionTravel += abs(waterX-previous)
        motionPeak = max(motionPeak,waterStretch)
    }
    private func finishMetrics() {
        motionReport = "\(motionKind),\(motionFrames),\(Int(motionTravel.rounded())),\(Int((motionPeak*100).rounded()))"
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
            drawWater();setLensActive(false);return
        }
        if !keepMetrics { beginMetrics(kind) }
        startX=waterX;startStretch=waterStretch;startHeight=waterHeight;startBias=waterBias
        targetX=destination;targetStretch=1;targetHeight=1;targetBias=0
        settleStart=CACurrentMediaTime()
        setLensActive(true)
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
            drawWater();stopClock();setLensActive(false);finishMetrics()
        }
    }
    private func choose(_ index:Int, notify:Bool) {
        let wasDragging=dragging
        let changed=selected != index
        selected=index;preview=index;dragging=false
        updateColors()
        settle(animated:true,kind:wasDragging ? "drag":"tap",keepMetrics:wasDragging)
        if changed && haptics { feedback.selectionChanged();feedback.prepare() }
        if changed { invalidateBackdrop() }
        if notify { onSelection?(ids[index]) }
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
            setLensActive(true)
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
private final class ForgeCrystalSurface: MTKView, MTKViewDelegate {
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let loader: MTKTextureLoader
    private var texture: MTLTexture?
    private var cropOrigin=CGPoint.zero
    private var cropSize=CGSize.zero
    var lens=CGRect.zero
    var strength: Float=1
    var onRendered:(()->Void)?
    private var rendered=false

    init?(optical: Bool) {
        guard let device=MTLCreateSystemDefaultDevice(),
              let queue=device.makeCommandQueue(),
              let library=try? device.makeLibrary(source:Self.shader,options:nil),
              let vertex=library.makeFunction(name:"forgeVertex"),
              let fragment=library.makeFunction(name:"forgeFragment") else { return nil }
        let desc=MTLRenderPipelineDescriptor()
        desc.vertexFunction=vertex
        desc.fragmentFunction=fragment
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let state=try? device.makeRenderPipelineState(descriptor:desc) else { return nil }
        commandQueue=queue;pipeline=state;loader=MTKTextureLoader(device:device)
        super.init(frame:.zero,device:device)
        colorPixelFormat = .bgra8Unorm
        clearColor=MTLClearColorMake(0,0,0,0)
        isOpaque=false
        backgroundColor = .clear
        isUserInteractionEnabled=false
        (layer as? CAMetalLayer)?.isOpaque=false
        framebufferOnly=true
        isPaused=true
        enableSetNeedsDisplay=true
        preferredFramesPerSecond=120
        delegate=self
    }
    required init(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
    func install(_ image:CGImage,origin:CGPoint,size:CGSize)->Bool {
        guard let t=try? loader.newTexture(cgImage:image,options:[.SRGB:false,.origin:MTKTextureLoader.Origin.topLeft]) else { return false }
        texture=t;cropOrigin=origin;cropSize=size;rendered=false;return true
    }
    func clearTexture(){texture=nil}
    func mtkView(_ view:MTKView,drawableSizeWillChange size:CGSize) { setNeedsDisplay() }
    func draw(in view:MTKView) {
        guard let texture=texture,bounds.width>0,bounds.height>0,cropSize.width>0,
              let pass=currentRenderPassDescriptor,let drawable=currentDrawable,
              let buffer=commandQueue.makeCommandBuffer(),
              let encoder=buffer.makeRenderCommandEncoder(descriptor:pass) else { return }
        let uniforms=[
            SIMD4<Float>(Float(bounds.width),Float(bounds.height),Float(cropOrigin.x),Float(cropOrigin.y)),
            SIMD4<Float>(Float(cropSize.width),Float(cropSize.height),strength,0),
            SIMD4<Float>(Float(lens.midX),Float(lens.midY),Float(lens.width/2),Float(lens.height/2))
        ]
        encoder.setRenderPipelineState(pipeline)
        uniforms.withUnsafeBytes { if let address=$0.baseAddress { encoder.setFragmentBytes(address,length:$0.count,index:0) } }
        encoder.setFragmentTexture(texture,index:0)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        encoder.endEncoding()
        if !rendered {rendered=true;buffer.addCompletedHandler{[weak self] b in if b.status == .completed { DispatchQueue.main.async {self?.onRendered?()} } }}
        buffer.present(drawable);buffer.commit()
    }
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float4 p [[position]]; float2 uv; };
    struct U { float4 sizeOrigin; float4 cropStrength; float4 lens; };
    vertex V forgeVertex(uint i [[vertex_id]]) {
        float2 q = float2(float((i<<1)&2),float(i&2));
        V v; v.p=float4(q*float2(2,-2)+float2(-1,1),0,1);v.uv=q;return v;
    }
    float sd(float2 p,float2 halfSize) {
        float r=min(halfSize.x,halfSize.y);
        float2 q=abs(p)-halfSize+r;
        return length(max(q,float2(0)))+min(max(q.x,q.y),0.0)-r;
    }
    float2 normalAt(float2 p,float2 halfSize) {
        const float e=.35;
        float2 g=float2(sd(p+float2(e,0),halfSize)-sd(p-float2(e,0),halfSize),
                         sd(p+float2(0,e),halfSize)-sd(p-float2(0,e),halfSize));
        return g/max(length(g),0.001);
    }
    // Convex profile: narrow edge, steep refraction near the rim, zero
    // displacement in the central optical field.
    float bevel(float d,float width,float power) {
        float t=clamp(-d/width,0.0,1.0);
        return power * pow(1.0-t,2.15) * smoothstep(0.0,0.065,t);
    }
    float3 sampleRGB(texture2d<float> tex,sampler sm,float2 p,float2 n,float chroma,float2 size) {
        float2 uv=clamp(p/size,float2(.001),float2(.999));
        float2 delta=n*chroma/size;
        return float3(tex.sample(sm,clamp(uv+delta,float2(.001),float2(.999))).r,
                      tex.sample(sm,uv).g,
                      tex.sample(sm,clamp(uv-delta,float2(.001),float2(.999))).b);
    }
    fragment float4 forgeFragment(V v [[stage_in]], constant U &u [[buffer(0)]], texture2d<float> tex [[texture(0)]]) {
        constexpr sampler sm(coord::normalized,address::clamp_to_edge,filter::linear);
        float2 size=u.sizeOrigin.xy;
        float2 p=v.uv*size;
        float2 q=p-size*.5;
        float2 halfSize=size*.5-float2(.6);
        float d=sd(q,halfSize);
        float coverage=1.0-smoothstep(-.55,.65,d);
        if(coverage<=0.0) return float4(0);
        float s=clamp(u.cropStrength.z,0.0,1.0);
        float2 n=normalAt(q,halfSize);
        float shift=bevel(d,clamp(size.y*.34,16.0,30.0),8.0+33.0*s);
        float2 crop=u.cropStrength.xy;
        float2 source=p+u.sizeOrigin.zw-n*shift;
        float3 base=sampleRGB(tex,sm,source,n,shift*.035,crop);
        float rim=exp(-pow((d+1.25)/1.1,2.0));
        float dark=exp(-pow((d+3.5)/1.9,2.0));
        float light=pow(clamp(dot(n,normalize(float2(-.55,-.83)))*.5+.5,0.0,1.0),1.6);
        base*=1.0-dark*(.06+.14*s)*(1.0-light);
        base=mix(base,float3(1),rim*(.16+.34*light)*(.55+.45*s));
        base=mix(base,float3(.09,.08,.10),.045*(1.0-s));
        float2 h=u.lens.zw;
        if(h.x>1.0 && h.y>1.0) {
            float2 l=p-u.lens.xy;
            float ld=sd(l,h);
            float lc=1.0-smoothstep(-.65,.65,ld);
            if(lc>0) {
                float2 ln=normalAt(l,h);
                float ls=bevel(ld,clamp(h.y*.72,10.0,27.0),9.0+36.0*s);
                float3 col=sampleRGB(tex,sm,source-ln*ls+(u.lens.xy-p)*(.045+.06*s),ln,ls*.045,crop);
                float ll=pow(clamp(dot(ln,normalize(float2(-.45,-.89)))*.5+.5,0.0,1.0),1.4);
                float lr=exp(-pow((ld+1.0)/1.05,2.0));
                float inner=exp(-pow((ld+4.2)/2.1,2.0));
                col*=1.0-inner*.19*(1.0-ll);
                col=mix(col,float3(1),lr*(.28+.48*ll));
                col=mix(col,float3(1),.026+.018*ll);
                base=mix(base,col,lc);
            }
        }
        return float4(clamp(base,0.0,1.0)*coverage,coverage);
    }
    """
}

/// GIF frames are decoded with ImageIO and advanced by a native main-run-loop
/// display link. Safari image animation preferences cannot freeze this player.
final class ForgeCoachActor: UIView {
    private struct Clip { let frames:[UIImage];let times:[Double];let duration:Double;let name:String }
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
    }
    required init?(coder:NSCoder){fatalError("init(coder:) has not been implemented")}
    deinit {link?.invalidate();NotificationCenter.default.removeObserver(self)}
    private var animated:Bool {preference != "off" && (preference == "always" || !UIAccessibility.isReduceMotionEnabled)}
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
    @objc func pause(){link?.invalidate();link=nil}
    @objc func resume(){if desired && active != nil && animated {started=0;lastFrame = -1;startClock()}else if desired && active == nil && !loading {requestCurrent()}}
    private func startClock(){
        guard link==nil,animated,desired,UIApplication.shared.applicationState == .active else{return}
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
    private func preload(){
        guard !nextLoading,pending==nil,desired,animated else{return}
        nextLoading=true
        let token=generation,next=(poseIndex+1)%poses.count
        fetch(next,route:route){[weak self] clip in
            guard let self=self,token==self.generation,self.desired else{return}
            self.nextLoading=false;self.pending=clip
        }
    }
    private func activate(_ clip:Clip){
        active=clip;started=0;lastFrame = -1;shown+=1
        imageView.image=clip.frames.first
        isHidden=false;onReady?(route,true)
        if animated{startClock();preload()}else{pause()}
    }
    @objc private func tick(_ display:CADisplayLink){
        guard desired,animated,!isHidden,let clip=active else{pause();return}
        if started==0 {started=display.timestamp}
        let elapsed=max(0,display.timestamp-started)
        let period=max(1.6,min(3.0,clip.duration))
        if elapsed>=period,let next=pending {
            pending=nil;poseIndex=(poseIndex+1)%poses.count;activate(next);started=display.timestamp;return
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
