import AppKit

@MainActor func checkFlight(_ app:DarlingApp) throws {
    let panel=app.panel!, pet=app.pet, bridge=app.trip
    let area=panel.screen!.visibleFrame
    let oldPanel=panel.frame, oldPosition=pet.lastPosition
    let oldEdge=pet.edge
    let initialNotes=app.planner.notes.count
    func click(_ which:OrbitChoice) {
        let surface=panel.surface
        let pos=CGPoint(x:surface.bounds.midX,y:surface.bounds.midY)
        func event(_ type:NSEvent.EventType,_ p:CGPoint)->NSEvent {
            NSEvent.mouseEvent(with:type,location:p,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                               windowNumber:panel.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        surface.rightMouseDown(with:event(.rightMouseDown,pos))
        guard let c=app.orbit.center(of:which) else {preconditionFailure("Menu missing")}
        let target=panel.convertPoint(fromScreen:c)
        surface.rightMouseDragged(with:event(.rightMouseDragged,target))
        surface.rightMouseUp(with:event(.rightMouseUp,target))
        precondition(!app.orbit.isOpen)
    }
    func tray(_ title:String) {
        guard let item=app.menu().items.first(where:{$0.title == title}) as? CommandItem else {preconditionFailure(title)}
        item.performIt()
    }
    func settle(){bridge.advance(at:ProcessInfo.processInfo.systemUptime+5)}
    let previousMood=pet.mood
    pet.focus=true
    click(.interact)
    precondition(pet.now != nil && app.speaker.window != nil)
    pet.focus=false
    click(.hide)
    precondition(app.speaker.window == nil && !pet.visible && !panel.isVisible && !pet.presenting)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        precondition(bridge.active && bridge.clickThrough)
        bridge.advance(at:ProcessInfo.processInfo.systemUptime+0.81)
        let progress=bridge.position
        tray("召回02")
        precondition(pet.visible && progress==bridge.position)
        app.nav.setVisible?(false)
        precondition(!pet.visible && progress==bridge.position)
        settle()
    }
    precondition(!bridge.active && !pet.visible && !panel.isVisible)
    tray("召回02")
    settle()
    precondition(!bridge.active && panel.isVisible && pet.visible && panel.frame==oldPanel && panel.alphaValue==0)
    app.closeOverlay()
    let edge=PeekEdge.right
    pet.edge=edge
    panel.setFrame(edge.frame(center:CGPoint(x:area.midX,y:area.midY),height:pet.height,in:area),display:false)
    let tucked=panel.frame
    pet.lastPosition=tucked.origin
    click(.interact)
    precondition(pet.now != nil && app.speaker.window != nil && panel.frame==tucked)
    tray("隐藏02")
    settle()
    app.nav.setVisible?(true)
    settle()
    precondition(pet.edge==edge && panel.frame==tucked && pet.lastPosition==tucked.origin)
    tray("隐藏02")
    pet.presenting=true
    precondition(!bridge.active && !pet.visible)
    pet.presenting=false
    app.nav.setVisible?(true)
    app.nav.reset?()
    precondition(pet.visible && !bridge.active && pet.edge==nil)
    pet.play(nil)
    app.closeOverlay()
    pet.edge=oldEdge;pet.lastPosition=oldPosition
    panel.setFrame(oldPanel,display:true)
    pet.mood=previousMood
    precondition(app.planner.notes.count==initialNotes && panel.alphaValue==0)
    print("PASS menu interaction during focus, depart, two reversals, recall, right peek position, presentation and manual rescue")
}
