import UIKit

/// UIKit owns the backdrop and gesture. No snapshots or cloned DOM are used.
@available(iOS 26.0, *)
final class ForgeGlassDock: UIView, UIGestureRecognizerDelegate {
    var onSelection: ((String) -> Void)?
    private let ids = ["cibo","allenamento","home","studio","trainer"]
    private let names = ["Cibo","Palestra","Home","Studio","Trainer"]
    private let assets = ["food","workout","home","book","trainer"]
    private let glassContainer = UIVisualEffectView()
    private let glass = UIVisualEffectView()
    private let lens = UIVisualEffectView()
    private let dockRim = ForgeWaterRim(strength: 0.22)
    private let lensRim = ForgeWaterRim(strength: 0.58)
    private let controls = UIView()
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
        glass.isUserInteractionEnabled = true
        glassContainer.effect = UIGlassContainerEffect()
        glassContainer.isUserInteractionEnabled = false
        addSubview(glassContainer)
        glassContainer.contentView.addSubview(glass)
        interactiveEffect.isInteractive = true
        interactiveEffect.tintColor = nil
        lens.effect = interactiveEffect
        lens.backgroundColor = .clear
        lens.cornerConfiguration = .capsule()
        lens.isUserInteractionEnabled = false
        glassContainer.contentView.addSubview(lens)
        addSubview(dockRim)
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
    func setSelected(_ id: String) {
        guard let index = ids.firstIndex(of:id) else { return }
        webSelected = index
        publishQA()
        // A web render cannot reset an active native drag.
        if dragging { return }
        let changed = selected != index
        selected = index; preview = index
        updateColors()
        if changed { settle(animated:true) }
    }
    func setGlassAudit(painted: Int, total: Int, bubbleClean: Bool) {
        coverage = "|glass:\(painted)/\(total)|bubble:\(bubbleClean ? 1 : 0)"
        publishQA()
    }
    private func publishQA() {
        for i in ids.indices {
            buttons[i].accessibilityValue = i == webSelected ? "web-selected"+coverage+"|motion:"+motionReport : nil
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        glassContainer.frame = bounds
        glass.frame = glassContainer.bounds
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
        link.add(to:.main,forMode:.common)
        motionLink = link
    }
    private func stopClock() { motionLink?.invalidate();motionLink=nil;lastTick=0 }
    private func settle(animated:Bool, kind:String = "tap", keepMetrics:Bool = false) {
        let destination=center(for:selected)
        if !animated || UIAccessibility.isReduceMotionEnabled || bounds.width<=0 {
            stopClock();waterX=destination;waterStretch=1;waterHeight=1;waterBias=0
            drawWater();setLensActive(false);return
        }
        if !keepMetrics { beginMetrics(kind) }
        startX=waterX;startStretch=waterStretch;startHeight=waterHeight;startBias=waterBias
        targetX=destination;targetStretch=1;targetHeight=1;targetBias=0
        settleStart=CACurrentMediaTime()
        setLensActive(true)
        startClock()
    }
    @objc private func tickWater(_ link: CADisplayLink) {
        let now=link.timestamp
        let dt=lastTick == 0 ? max(1.0/120,link.duration) : min(0.04,max(0.001,now-lastTick))
        lastTick=now
        let old=waterX
        if dragging {
            // The leading side follows the finger, the trailing side stretches.
            let f=CGFloat(1-exp(-dt*28))
            waterX += (targetX-waterX)*f
            waterStretch += (targetStretch-waterStretch)*f
            waterHeight += (targetHeight-waterHeight)*f
            waterBias += (targetBias-waterBias)*f
            drawWater();recordFrame(previous:old)
            return
        }
        let distance=abs(targetX-startX)
        let duration:Double=motionKind=="drag" ? 0.48 : min(0.60,0.36+Double(distance)*0.0009)
        let t=CGFloat(min(1,max(0,(now-settleStart)/duration)))
        // Continuous position and an asymmetric expansion/contraction envelope.
        // The small overshoot gives the returning droplet a natural recoil.
        let p=1-pow(1-t,3)
        let pulse=sin(.pi*t)
        let recoil=sin(2 * .pi*t)*(1-t)*0.055
        waterX=startX+(targetX-startX)*(p+recoil)
        let expansion=min(0.90,distance/max(1,bounds.width/5)*0.34)
        waterStretch=1+(startStretch-1)*(1-p)+expansion*pulse
        waterHeight=max(0.68,1+(startHeight-1)*(1-p)-0.25*pulse)
        waterBias=startBias*(1-p)+(targetX>=startX ? -1:1)*min(9,distance*0.06)*pulse
        if t>=1 {waterX=targetX;waterStretch=1;waterHeight=1;waterBias=0}
        drawWater();recordFrame(previous:old)
        if t>=1 {stopClock();setLensActive(false);finishMetrics()}
    }
    private func choose(_ index:Int, notify:Bool) {
        let wasDragging=dragging
        let changed=selected != index
        selected=index;preview=index;dragging=false
        updateColors()
        settle(animated:true,kind:wasDragging ? "drag":"tap",keepMetrics:wasDragging)
        if changed && haptics { feedback.selectionChanged();feedback.prepare() }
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
            targetX=x;targetStretch=1.38;targetHeight=0.88;targetBias=0
            startClock()
        case .changed:
            guard dragging else { return }
            let next=index(at:x)
            if next != preview { preview=next;updateColors();if haptics{feedback.selectionChanged();feedback.prepare()} }
            let velocity=gesture.velocity(in:self).x
            let lag=abs(x-waterX)
            targetX=x
            targetStretch=UIAccessibility.isReduceMotionEnabled ? 1 : 1.18+min(0.80,abs(velocity)/1200+lag/95)
            targetHeight=UIAccessibility.isReduceMotionEnabled ? 1 : 1-min(0.32,(targetStretch-1)*0.44)
            targetBias=UIAccessibility.isReduceMotionEnabled ? 0 : max(-12,min(12,-velocity/100))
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
