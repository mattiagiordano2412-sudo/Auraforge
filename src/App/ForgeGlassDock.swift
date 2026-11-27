import UIKit

/// UIKit owns the backdrop and gesture. No snapshots or cloned DOM are used.
@available(iOS 26.0, *)
final class ForgeGlassDock: UIView, UIGestureRecognizerDelegate {
    var onSelection: ((String) -> Void)?
    private let ids = ["cibo","allenamento","home","studio","trainer"]
    private let names = ["Cibo","Palestra","Home","Studio","Trainer"]
    private let assets = ["food","workout","home","book","trainer"]
    private let glass = UIVisualEffectView()
    private let lens = UIVisualEffectView()
    private var buttons: [UIButton] = []
    private var icons: [UIImageView] = []
    private var labels: [UILabel] = []
    private var selected = 2
    private var preview = 2
    private var dragging = false
    private var haptics = true
    private var lastSize = CGSize.zero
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
        addSubview(glass)
        let selection = UIGlassEffect(style: .clear)
        selection.isInteractive = true
        selection.tintColor = nil
        lens.effect = selection
        lens.cornerConfiguration = .capsule()
        lens.isUserInteractionEnabled = false
        glass.contentView.addSubview(lens)
        for i in ids.indices {
            let button = UIButton(type:.custom)
            button.tag = i
            button.accessibilityLabel = names[i]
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
            glass.contentView.addSubview(button)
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
        // A web render cannot reset an active native drag.
        if dragging { return }
        let changed = selected != index
        selected = index; preview = index
        updateColors()
        if changed { settle(animated:true) }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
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
    private func place(_ x:CGFloat, stretch:CGFloat = 1) {
        guard bounds.width>0 else { return }
        let slot = bounds.width/CGFloat(ids.count)
        let width = min(bounds.width-8,(slot-6)*stretch)
        let height: CGFloat = bounds.height-10
        let clamped = max(width/2+3,min(bounds.width-width/2-3,x))
        lens.frame = CGRect(x:clamped-width/2,y:(bounds.height-height)/2,width:width,height:height)
    }
    private func settle(animated:Bool) {
        let changes = { self.place(self.center(for:self.selected)) }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration:0.38,delay:0,usingSpringWithDamping:0.75,initialSpringVelocity:0,options:[.beginFromCurrentState,.allowUserInteraction],animations:changes)
        } else { changes() }
    }
    private func choose(_ index:Int, notify:Bool) {
        let changed = selected != index
        selected=index;preview=index;dragging=false
        updateColors();settle(animated:true)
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
            let v=pan.velocity(in:glass.contentView)
            return abs(v.x)>=abs(v.y)
        }
        return true
    }
    @objc private func panned(_ gesture:UIPanGestureRecognizer) {
        let x=gesture.location(in:glass.contentView).x
        switch gesture.state {
        case .began:
            dragging=true;feedback.prepare()
            if let live = lens.layer.presentation() { let frame = live.frame; lens.layer.removeAllAnimations(); lens.frame = frame } else { lens.layer.removeAllAnimations() }
            place(x,stretch:1.08)
        case .changed:
            guard dragging else { return }
            let next=index(at:x)
            if next != preview { preview=next;updateColors();if haptics{feedback.selectionChanged();feedback.prepare()} }
            let stretch = UIAccessibility.isReduceMotionEnabled ? 1 : 1.08+min(0.22,abs(gesture.velocity(in:glass.contentView).x)/3200)
            place(x,stretch:stretch)
        case .ended:
            if dragging { choose(index(at:x),notify:true) }
        case .cancelled,.failed:
            dragging=false;preview=selected;updateColors();settle(animated:true)
        default:break
        }
    }
}
