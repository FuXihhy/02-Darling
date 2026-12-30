import AppKit
import SwiftUI

@MainActor func checkOrbit(_ app:DarlingApp) throws {
    let choices=OrbitChoice.allCases
    precondition(choices.map(\.label) == ["互动","工作台","隐藏02"])
    let scales = [0.55,0.70,1.00,1.20]
    precondition(OrbitMetrics(0).scale == 0.55 && OrbitMetrics(5).scale == 1.20)
    precondition(OrbitMetrics(.nan).scale == 0.70)
    precondition(OrbitMetrics(0.70).buttonRadius == 25)
    let suite="local.darling.orbit."+UUID().uuidString
    let prefs=UserDefaults(suiteName:suite)!
    defer {prefs.removePersistentDomain(forName:suite)}
    let model=PetControls(prefs)
    precondition(model.orbitScale == OrbitMetrics.normal)
    model.orbitScale=0.85
    model.resize(520)
    let reloaded=PetControls(prefs)
    precondition(reloaded.orbitScale == 0.85 && reloaded.height==520)
    reloaded.orbitScale=0.05
    precondition(reloaded.height == 520 && reloaded.orbitScale == OrbitMetrics.range.lowerBound)
    prefs.set(99.0,forKey:"orbitScale")
    precondition(PetControls(prefs).orbitScale == OrbitMetrics.range.upperBound)
    print("PASS independent orbit and pet sizes, persistence and bounds")
    var cases=0
    for scale in scales {
        let m=OrbitMetrics(scale)
        precondition(m.hitRadius>=24 && m.hitRadius>=m.buttonRadius+4)
        for area in [CGRect(x:0,y:0,width:1280,height:720),CGRect(x:-1112,y:-90,width:928,height:570)] {
            for height:CGFloat in [120,242,520] {
                let h=min(height,area.height*0.8)
                let size=CGSize(width:h*1220/1435,height:h*1710/1435)
                for x:CGFloat in [0,0.5,1] {
                    for y:CGFloat in [0,0.5,1] {
                        let p=CGPoint(x:area.minX+x*(area.width-size.width),y:area.minY+y*(area.height-size.height))
                        let center=CGPoint(x:area.minX+x*area.width,y:area.minY+y*area.height)
                        for edge:PeekEdge? in [nil,.left,.right,.top,.bottom] {
                            let pet=edge?.frame(center:center,height:h,in:area) ?? CGRect(origin:p,size:size)
                            let bubble=JobBubblePlacement(pet:pet,panel:.null,workArea:area).frame
                            let arc=OrbitLayout.fit(pet:pet,edge:edge,area:area,avoiding:[bubble],scale:scale)
                            for item in choices {
                                let q=arc.center(of:item)
                                precondition(area.insetBy(dx:m.halfPanel-1,dy:m.halfPanel-1).contains(q))
                                let dx=max(0,bubble.minX-q.x,q.x-bubble.maxX)
                                let dy=max(0,bubble.minY-q.y,q.y-bubble.maxY)
                                precondition(hypot(dx,dy)>=m.hitRadius+1)
                                precondition(arc.choice(at:q)==item)
                                let hit=CGPoint(x:q.x+m.hitRadius-0.01,y:q.y)
                                precondition(arc.choice(at:hit)==item)
                                let miss=CGPoint(x:q.x+m.hitRadius+0.01,y:q.y)
                                precondition(arc.choice(at:miss)==nil)
                                for other in choices where other != item {
                                    let r=arc.center(of:other)
                                    precondition(hypot(q.x-r.x,q.y-r.y)>m.halfPanel+m.hitRadius+1)
                                }
                            }
                            cases+=1
                        }
                    }
                }
            }
        }
        let area=CGRect(x:0,y:0,width:1000,height:800)
        let pet=CGRect(x:400,y:220,width:205,height:287)
        let clean=OrbitLayout.fit(pet:pet,edge:nil,area:area,avoiding:[],scale:scale)
        precondition(clean.point(0).x<clean.point(1).x && clean.point(1).x<clean.point(2).x)
        for item in choices {
            let q=clean.center(of:item)
            let block=CGRect(x:q.x-36,y:q.y-29,width:72,height:58)
            let arc=OrbitLayout.fit(pet:pet,edge:nil,area:area,avoiding:[block],scale:scale)
            for target in choices {
                precondition(!block.insetBy(dx:-m.buttonRadius,dy:-m.buttonRadius).contains(arc.center(of:target)))
            }
        }
    }
    print("PASS \(cases) orbit layouts with a work bubble, four peeks, corners, two display origins, three pet sizes and four menu sizes")

    guard let panel=app.panel,app.isolated,panel.isVisible,panel.alphaValue==0 else {
        preconditionFailure("Run orbit checks only in the isolated desktop overlay")
    }
    let menu=OrbitMenu()
    var calls=[OrbitChoice](),hovered:OrbitChoice?
    menu.onSelect={calls.append($0)}
    menu.onHover={hovered=$0}
    let point=CGPoint(x:panel.frame.midX,y:panel.frame.midY)
    func toggle(){menu.toggle(panel:panel,at:point,avoiding:[],isolated:true)}
    func wait(_ t:Double=0.31){RunLoop.current.run(until:Date(timeIntervalSinceNow:t))}
    let old=panel.pet.orbitScale
    defer {panel.pet.orbitScale=old}
    for scale in scales {
        panel.pet.orbitScale=scale
        let metrics=OrbitMetrics(scale)
        toggle()
        wait()
        for item in choices {
            let w=menu.testBadges[item.rawValue]
            let q=menu.center(of:item)!
            precondition(w.frame.width == metrics.halfPanel*2)
            precondition(w.alphaValue==0 && w.ignoresMouseEvents && !w.canBecomeKey && w.isVisible)
            precondition(hypot(w.frame.midX-q.x,w.frame.midY-q.y)<2)
            precondition(w.contentView!.accessibilityLabel()==item.label)
        }
        let button=menu.testBadges[OrbitChoice.hide.rawValue].contentView!
        precondition(button.accessibilityPerformPress() && !menu.isOpen && calls == [.hide])
        precondition(!button.accessibilityPerformPress())
        toggle()
        wait()
        let w=menu.testBadges[OrbitChoice.interact.rawValue]
        let p=CGPoint(x:w.frame.width/2 + metrics.hitRadius-1,y:w.frame.height/2)
        for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            w.sendEvent(localClickEvent(type,in:w,at:p,time:ProcessInfo.processInfo.systemUptime,queued:false))
        }
        precondition(!menu.isOpen && calls == [.hide,.interact])
        calls.removeAll()
    }
    panel.pet.orbitScale=old
    print("PASS 55/70/100/120% window sizes, edge clicks, accessibility labels and actions")
    toggle()
    menu.release(at:point)
    precondition(menu.isOpen && menu.testBadges.count==3 && menu.testRail?.ignoresMouseEvents==true)
    wait()
    toggle()
    precondition(!menu.isOpen && calls.isEmpty)
    toggle()
    menu.release(at:menu.center(of:.hide)!)
    precondition(!menu.isOpen && calls.isEmpty)
    print("PASS a displaced right-button release alone cannot hide the pet")
    for item in choices {
        toggle()
        let q=menu.center(of:item)!
        menu.drag(to:q)
        precondition(hovered==item)
        menu.release(at:q);menu.release(at:q)
        precondition(hovered==nil && !menu.isOpen)
    }
    precondition(calls==choices)
    toggle()
    menu.drag(to:menu.center(of:.hide)!)
    menu.release(at:point)
    precondition(calls==choices && !menu.isOpen)
    toggle()
    wait()
    let w=menu.testBadges[0]
    for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
        let event=localClickEvent(type,in:w,at:CGPoint(x:w.frame.width/2,y:w.frame.height/2),time:ProcessInfo.processInfo.systemUptime,queued:false)
        w.sendEvent(event)
    }
    precondition(calls==choices+[.interact] && !menu.isOpen)
    toggle()
    func key(_ code:UInt16) {
        let rail=menu.testRail!
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:1,windowNumber:rail.windowNumber,
                                   context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
        rail.contentView!.keyDown(with:event)
    }
    key(48);key(124)
    precondition(hovered == .home)
    key(36)
    precondition(calls==choices+[.interact,.home] && !menu.isOpen)
    toggle()
    key(53)
    wait(0.20)
    precondition(!menu.isOpen && calls.count==5 && menu.testRail==nil && menu.testBadges.isEmpty)
    print("PASS right-click toggle, point selection, slide/release, drag-back cancellation, Tab, arrows, Return, Escape")
    try orbitExamples()
}

@MainActor private func orbitExamples() throws {
    let output=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("build/v29/orbit")
    try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
    let area=CGRect(x:0,y:0,width:500,height:424)
    let examples:[(String,PeekEdge?,Double)]=[("regular",nil,0.70),("peek",.right,0.70),
        ("corner",.left,0.70),("small",nil,0.55),("original",nil,1),("large",nil,1.2)]
    for (name,edge,scale) in examples {
        let dark=edge == .right
        let anchor=CGPoint(x:250,y:dark ? 212:0)
        let pet=edge?.frame(center:anchor,height:242,in:area) ?? CGRect(x:147,y:7,width:206,height:289)
        let bubble=JobBubblePlacement(pet:pet,panel:.null,workArea:area)
        let arc=OrbitLayout.fit(pet:pet,edge:edge,area:area,avoiding:dark ? [bubble.frame]:[],scale:scale)
        let g=CGContext(data:nil,width:1000,height:848,bitsPerComponent:8,bytesPerRow:0,
                        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x:0,y:848)
        g.scaleBy(x:2,y:-2)
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        NSGraphicsContext.current=NSGraphicsContext(cgContext:g,flipped:true)
        NSGradient(starting:dark ? NSColor(red:0.12,green:0.15,blue:0.28,alpha:1):NSColor(red:0.67,green:0.73,blue:0.88,alpha:1),
                   ending:dark ? NSColor(red:0.52,green:0.39,blue:0.56,alpha:1):NSColor(red:1,green:0.88,blue:0.82,alpha:1))?.draw(in:area,angle:90)
        let box=CGRect(x:pet.minX,y:area.maxY-pet.maxY,width:pet.width,height:pet.height)
        g.saveGState()
        g.translateBy(x:box.minX,y:box.minY)
        Illustration.shared.draw(g,pose:PetPose(edge:edge),in:CGRect(origin:.zero,size:box.size))
        g.restoreGState()
        OrbitArt.rail(arc,frame:area,progress:1,dark:dark)
        if dark {
            let jobs=(0...2).map { i in
                DarlingJob(id:"sample\(i)",turn:"",project:"",status:i==0 ? .ended:.running,
                           updated:Date(),start:nil,end:nil,duration:nil)
            }
            let renderer=ImageRenderer(content:WorkThought(signals:WorkSignals(jobs),tail:bubble.tail,hover:false))
            renderer.scale=2
            let f=bubble.frame
            renderer.nsImage?.draw(in:CGRect(x:f.minX,y:area.maxY-f.maxY,width:f.width,height:f.height),
                                   from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        }
        for item in OrbitChoice.allCases {
            let p=arc.center(of:item)
            let hot=edge==nil && item == .interact
            OrbitArt.badge(item,center:CGPoint(x:p.x,y:area.maxY-p.y),metrics:arc.metrics,dark:dark,progress:1,highlight:hot ? 1:0)
        }
        let bitmap=NSBitmapImageRep(cgImage:g.makeImage()!)
        try bitmap.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name+".png"))
    }
    print("PASS offscreen orbit artwork for full, peek and corner")
}
