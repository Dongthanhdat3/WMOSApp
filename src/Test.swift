#if TEST
  import SwiftUI
  extension Launcher {
    func capture(_ v: NSView, _ name: String) {
      v.layoutSubtreeIfNeeded()
      guard let b = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
      v.cacheDisplay(in: v.bounds, to: b)
      try? b.representation(using: .png, properties: [:])?.write(
        to: URL(fileURLWithPath: "qa22/" + name + ".png"))
    }
    func testRun() {
      Task {
        while lib.scanning { try? await Task.sleep(for: .milliseconds(50)) }
        print("apps", lib.apps.count)
        lib.layout = lib.initial()
        for _ in 0..<3 { try! await watchTest() }
        print(lib.list().map { lib.name($0) })
        print("search", lib.list("anh").map { lib.name($0) })
        let ids = lib.list().filter { lib.apps[$0] != nil }
        guard ids.count > 3 else { exit(1) }
        let saved = lib.layout
        lib.move([ids[0]], into: ids[1])
        assert(lib.layout.valid() && lib.layout.groups.values.contains([ids[1], ids[0]]))
        lib.undo()
        assert(lib.layout == saved)
        let data = try! JSONEncoder().encode(Backup(layout: saved, columns: 7, rows: 5))
        let read = try! JSONDecoder().decode(Backup.self, from: data)
        assert(read.layout == saved)
        let legacy = lib.restoreLegacy(URL(fileURLWithPath: "Fixtures/legacy.db"))
        print("legacy", legacy, lib.layout.groups.count)
        lib.layout = saved
        lib.p = Prefs()
        show()
        try? await Task.sleep(for: .milliseconds(450))
        capture(panel.contentView!, "grid")
        // Insert in the mock test harness, after show() has settled.
        let motionGroup = lib.layout.groups.keys.first!
        let homeGrid = board.grid
        assert(!lib.p.hideNames && homeGrid.tooltipBounds.isEmpty)
        let homePageForMotion = board.page
        board.activate(motionGroup)
        let folderGrid = board.grid
        assert(folderGrid.tooltipBounds.isEmpty)
        let folderScroll = board.scroller
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let openingDuration = folderScroll.layer?.animation(forKey: "folderZoom")?.duration
        if !reducedMotion {
          assert(openingDuration == 0.40)
          assert(homeGrid === folderGrid && board.reserveGrid.retainedItems != nil)
        }
        try? await Task.sleep(for: .milliseconds(265))
        board.goBack()
        assert(board.page == homePageForMotion && board.folder == nil)
        if !reducedMotion {
          assert(board.grid === homeGrid && folderScroll.documentView === board.reserveGrid)
          assert(!folderScroll.isHidden && !folderScroll.receivesInput && board.scroller.receivesInput)
          let flight = folderScroll.layer?.animation(forKey: "folderZoom") as? CABasicAnimation
          assert((flight?.toValue as? NSValue)?.caTransform3DValue.m11 ?? 1 < 0.25)
        }
        try? await Task.sleep(for: .milliseconds(50))
        board.activate(motionGroup)
        try? await Task.sleep(for: .milliseconds(490))
        assert(board.folder == motionGroup && !board.sheet.isHidden && board.reserveScroller.isHidden)
        board.goBack()
        if !reducedMotion {
          let departing = board.reserveScroller.layer!
          let flight = departing.animation(forKey: "folderZoom") as! CABasicAnimation
          let end = (flight.toValue as! NSValue).caTransform3DValue
          let parent = CALayer(), probe = CALayer()
          parent.isGeometryFlipped = true
          parent.addSublayer(probe)
          probe.bounds = departing.bounds
          probe.anchorPoint = departing.anchorPoint
          probe.position = departing.position
          probe.transform = end
          let center = CGPoint(x: probe.bounds.midX, y: probe.bounds.midY)
          let landing = probe.convert(center, to: parent)
          assert(hypot(landing.x - board.folderOrigin.x, landing.y - board.folderOrigin.y) < 1)
          assert(flight.duration == openingDuration)
        }
        try? await Task.sleep(for: .milliseconds(560))
        assert(board.sheet.isHidden && board.reserveScroller.isHidden)
        toggle()
        assert(closing)
        try? await Task.sleep(for: .milliseconds(45))
        toggle()
        try? await Task.sleep(for: .milliseconds(290))
        assert(!closing && panel.isVisible && panel.alphaValue > 0.99)
        print("PASS live folder close, immediate input, reversal, launcher reversal")
        @MainActor func glide() async {
          let snapshot=lib.layout
          for b in board.chips {
            board.filterGroup(b)
            let category=AppGroup(rawValue:b.tag)!
            assert(board.category==category)
            assert(board.list.allSatisfy {lib.apps[$0].map(AppGroup.group) == category})
            board.esc()
            assert(board.category==nil && lib.layout==snapshot)
          }
          let prior=lib.p
          lib.p.cols=3
          lib.p.rows=2
          let folder=lib.layout.groups.keys.max(by:{lib.children($0).count<lib.children($1).count})!
          for id in ["",folder] {
            if !id.isEmpty {board.activate(id)}
            guard board.pages>1 else {assertionFailure("missing multi page fixture"); return}
            let width=board.scroller.frame.width
            let m=board.motion
            for (distance,cancel,destination) in [(-0.035,false,0), (0.45,false,0), (-0.42,true,0), (-0.48,false,1),(0.50,false,0)] {
              let t=ProcessInfo.processInfo.systemUptime
              m.move(board,x:CGFloat(distance)*width,y:0,time:t,restart:true)
              assert(board.page==0 || destination==0)
              assert(abs(board.grid.layer!.transform.m41)>1)
              if distance<0 {assert(!m.neighbor.ids.isEmpty)}
              m.end(at:t+0.12,cancel:cancel)
              try? await Task.sleep(for:.milliseconds(430))
              assert(board.page==destination && board.grid.layer!.transform.m41==0)
            }
            let t=ProcessInfo.processInfo.systemUptime
            m.move(board,x:-100,y:0,time:t,restart:true)
            m.end(at:t)
            m.move(board,x:150,y:0,time:t+0.01,restart:true)
            m.end(at:t+0.02,cancel:true)
            try? await Task.sleep(for:.milliseconds(400))
            assert(board.page==0 && board.grid.layer!.transform.m41==0 && lib.layout==snapshot)
            if !id.isEmpty {board.goBack()}
          }
          lib.p=prior
          print("PASS swipe, cancel, edge, reversal, filters in window/full",lib.p.full)
        }
        await glide()
        let previousRows=lib.p.rows
        lib.p.rows=2
        assert(board.page==0 && board.pages>1)
        let now=ProcessInfo.processInfo.systemUptime
        let before=lib.layout
        let previous=board.page
        let width=board.scroller.bounds.width
        for t in 0..<120 {
          board.motion.move(board,x: -width*0.004,y:0,time:now+Double(t)/120,restart:t==0)
        }
        assert(abs(board.grid.layer!.transform.m41 + 0.48*width)<0.5)
        assert(board.page==previous && lib.layout==before)
        board.motion.end(at:now+1,cancel:true)
        try? await Task.sleep(for:.milliseconds(420))
        lib.p.rows=previousRows
        print("PASS continuous offsets and cancellation over 120 deltas")
        board.field.stringValue = "chatgpt"
        board.controlTextDidChange(.init(name: NSText.didChangeNotification))
        assert(board.list.count > 0)
        board.esc()
        board.activate(lib.layout.groups.keys.first!)
        assert(board.folder != nil)
        board.goBack()
        lib.p.cols = 3
        lib.p.rows = 2
        assert(board.pages > 1)
        board.turn(1)
        assert(board.page == 1)
        board.turn(0)
        lib.p.scroll = true
        assert(board.grid.frame.height > board.scroller.frame.height)
        lib.p = Prefs()
        let id = ids[0]
        var v = lib.layout
        v.hidden.insert(id)
        lib.commit(v)
        assert(!lib.list().contains(id) && !lib.list(lib.name(id)).contains(id))
        lib.p.showHidden = true
        assert(lib.list(lib.name(id)).contains(id))
        lib.undo()
        lib.p = Prefs()
        let g = board.grid
        @MainActor func mouse(_ t: NSEvent.EventType, _ i: Int, offsetX: CGFloat = 0) {
          let r = g.icon(i)
          let p = g.convert(NSPoint(x: r.midX + offsetX, y: r.midY), to: nil)
          let e = NSEvent.mouseEvent(
            with: t, location: p, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 12, clickCount: 1, pressure: 1)!
          panel.sendEvent(e)
        }
        @MainActor func moveWhileHolding() async {
          let prior = lib.p
          lib.p.cols = 3
          lib.p.rows = 2
          board.turn(0, animate: false)
          let original = lib.layout
          let lead = board.visible[0]
          let m = board.motion
          @MainActor func lift() {
            mouse(.leftMouseDown, 0)
            mouse(.leftMouseDragged, 0, offsetX: 12)
            assert(g.dragging && g.session != nil && board.page == 0)
          }
          @MainActor func wheel(_ phase:NSEvent.Phase,_ dx:Int32) {
            let cg = CGEvent(scrollWheelEvent2Source:nil, units:.pixel,wheelCount:2,wheel1:0,wheel2:dx,wheel3:0)!
            // CG and AppKit use different bit masks for ended/cancelled.
            cg.setIntegerValueField(.scrollWheelEventScrollPhase,value: phase == .ended ? 4 : phase == .cancelled ? 8 : 1)
            cg.timestamp = DispatchTime.now().uptimeNanoseconds
            let evt = NSEvent(cgEvent:cg)!
            print("wheel",evt.scrollingDeltaX,evt.scrollingDeltaY,evt.phase.rawValue,evt.timestamp,board.scroller.frame.width)
            assert(evt.phase == phase && evt.hasPreciseScrollingDeltas && board.wheel(evt))
          }
          let width = board.scroller.bounds.width
          for n in 0..<4 {
            let sign: CGFloat = n % 2 == 0 ? -1 : 1
            let now = ProcessInfo.processInfo.systemUptime
            m.move(board,x:0,y:1,time:now,restart:true)
            m.move(board,x:sign*width*0.42,y:1,time:now+0.02,restart:false)
            m.end(at:now+0.022)
            var previous: CGFloat = 0
            for _ in 0..<50 {
              try? await Task.sleep(for:.milliseconds(9))
              if !m.engaged { break }
              guard let live = g.layer?.presentation() else { continue }
              let value = sign * live.transform.m41
              assert(value >= previous - 2, "flash at end of swipe")
              previous = value
            }
            assert(!m.engaged && board.page == (n+1)%2 && previous > width*0.95)
          }
          let t0 = ProcessInfo.processInfo.systemUptime
          m.move(board,x:-width*0.42,y:0,time:t0,restart:true)
          m.end(at:t0)
          try? await Task.sleep(for:.milliseconds(145))
          m.move(board,x:width*0.62,y:0,time:ProcessInfo.processInfo.systemUptime,restart:true)
          m.end(at:ProcessInfo.processInfo.systemUptime)
          try? await Task.sleep(for:.milliseconds(450))
          assert(!m.engaged && board.page == 0)
          print("PASS four continuous presentation traces plus mid-flight reversal")
          lift()
          let position = g.session!.floater.frame
          wheel(.began, -Int32(board.scroller.frame.width*0.44))
          assert(m.engaged && !m.neighbor.ids.isEmpty && !m.neighbor.ids.contains(lead))
          assert(g.session?.floater.frame == position && g.session?.merge == nil)
          wheel(.ended, 0)
          try? await Task.sleep(for:.milliseconds(450))
          print("settled",board.page,m.engaged,g.dragging,lib.layout == original,m.drag.distance)
          assert(board.page == 1 && !m.engaged && g.dragging && lib.layout == original)
          g.session?.end(cancel:true)
          assert(board.page == 0 && lib.layout == original)
          lift()
          wheel(.began, -Int32(board.scroller.frame.width*0.6))
          wheel(.cancelled,0)
          try? await Task.sleep(for:.milliseconds(440))
          assert(board.page == 0 && !m.engaged && g.dragging && lib.layout == original)
          g.session?.watchEdge(1)
          try? await Task.sleep(for:.milliseconds(1100))
          assert(board.page == 1 && g.dragging && lib.layout == original)
          g.session?.end(cancel:true)
          lift()
          wheel(.began, -Int32(board.scroller.frame.width*0.50))
          wheel(.ended, 0)
          mouse(.leftMouseUp, 0, offsetX: 12)
          assert(!g.dragging && !m.engaged && lib.layout.valid() && board.page == 1)
          assert(board.visible.contains(lead))
          lib.undo()
          board.turn(0, animate:false)
          assert(lib.layout == original)
          lib.p = prior
          print("PASS real scroll event while dragging, edge dwell, cancel, drop mid-slide, undo")
        }
        await moveWhileHolding()
        @MainActor func dropIntoFolder() {
          let cp = "vn.cp.clipboard"
          let folder = lib.layout.groups.keys.first(where:{ lib.name($0) == "Bộ gõ" })!
          let initial = lib.layout
          let src = board.visible.firstIndex(of: cp)!
          let dest = board.visible.firstIndex(of: folder)!
          mouse(.leftMouseDown, src)
          let gap = -(g.cw / 2 - 2)
          mouse(.leftMouseDragged, dest, offsetX: gap)
          assert(g.session?.proposed[dest] == folder && g.session?.merge == nil)
          mouse(.leftMouseDragged, dest)
          assert(g.session?.merge == folder)
          assert(g.session?.tiles[folder]?.armed == true)
          assert(g.session?.tiles[folder]?.layer?.borderWidth == 0)
          if let layer = g.session?.tiles[folder]?.artwork.layer {
            let t = layer.transform
            let x = layer.bounds.width * (0.5 - layer.anchorPoint.x)
            let y = layer.bounds.height * (0.5 - layer.anchorPoint.y)
            assert(abs(x * t.m11 + t.m41 - x) < 0.001 && abs(y * t.m22 + t.m42 - y) < 0.001)
            assert(layer.bounds.height * (1 - t.m22 * 0.79) / 2 + 3 > 5)
          } else { assertionFailure() }
          mouse(.leftMouseUp, dest)
          if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            assert(g.arriving?.artwork.layer?.animation(forKey: "land") != nil)
            assert(g.landing[folder]?.artwork.excluding == cp)
          }
          assert(lib.layout.groups[folder]?.last == cp && !lib.layout.order.contains(cp))
          assert(lib.layout.valid() && Set(lib.layout.all) == Set(initial.all))
          assert(Library().layout == lib.layout)
          let withCP = lib.layout
          @MainActor func pullOut(_ edge: NSPoint) {
            board.activate(folder)
            let i = board.visible.firstIndex(of: cp)!
            mouse(.leftMouseDown, i)
            let e = NSEvent.mouseEvent(with: .leftMouseDragged, location: board.convert(edge, to: nil),
              modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: panel.windowNumber, context: nil, eventNumber: 13, clickCount: 1, pressure: 1)!
            panel.sendEvent(e)
            assert(board.folder == nil && g.session?.floater.id == cp && g.dragging)
            assert(lib.layout == withCP)
          }
          pullOut(NSPoint(x: board.bounds.midX, y: 32))
          let vacant = board.list.count
          mouse(.leftMouseDragged, vacant)
          mouse(.leftMouseUp, vacant)
          assert(board.list[vacant] == cp && lib.layout.valid() && !lib.layout.groups[folder]!.contains(cp))
          lib.undo()
          assert(lib.layout == withCP)
          pullOut(NSPoint(x: board.bounds.maxX - 1, y: 150))
          mouse(.leftMouseDragged, 0)
          assert(g.session?.merge == board.list[0])
          g.session?.end(cancel: true)
          assert(lib.layout == withCP)
          pullOut(NSPoint(x: 1, y: 140))
          let other = board.visible.firstIndex(where: { $0 != folder && lib.layout.groups[$0] != nil })!
          let otherID = board.visible[other]
          mouse(.leftMouseDragged, other)
          mouse(.leftMouseUp, other)
          assert(lib.layout.groups[otherID]?.last == cp && lib.layout.valid())
          lib.undo()
          assert(lib.layout == withCP)
          lib.undo()
          assert(lib.layout == initial)
          print("PASS pull out before release + continue + cancel + folder transfer")
          mouse(.leftMouseDown, src)
          mouse(.leftMouseDragged, dest)
          mouse(.leftMouseDragged, src)
          mouse(.leftMouseUp, src)
          assert(lib.layout == initial)
          mouse(.leftMouseDown, src)
          mouse(.leftMouseDragged, dest, offsetX: gap)
          mouse(.leftMouseUp, dest, offsetX: gap)
          assert(board.visible[dest] == cp && lib.layout.groups[folder] == initial.groups[folder])
          lib.undo()
          assert(lib.layout == initial)
          mouse(.leftMouseDown, 1)
          mouse(.leftMouseDragged, 0, offsetX: g.cw/2 - 3)
          assert(g.session?.proposed == board.list)
          mouse(.leftMouseDragged, 0, offsetX: g.side * 0.29)
          assert(g.session?.merge == ids[0] && g.session?.tiles[ids[0]]?.artwork.preview == true)
          mouse(.leftMouseUp, 0, offsetX: g.side * 0.29)
          assert(lib.layout.groups.values.contains([ids[0], ids[1]]) && Library().layout == lib.layout)
          lib.undo()
          assert(lib.layout == initial)
          print("PASS fast app merge, centered zoom and label clearance")
          print("PASS gap reorder and immediate Sixtwo Stash -> Bộ gõ, persistence, undo and exit",lib.p.full, lib.p.scroll)
        }
        dropIntoFolder()
        let chat = board.visible.firstIndex { lib.name($0) == "ChatGPT" }!
        let claude = board.visible.firstIndex { lib.name($0) == "Claude" }!
        let pair = [board.visible[chat], board.visible[claude]]
        mouse(.leftMouseDown, claude)
        mouse(.leftMouseDragged, chat, offsetX: g.cw/2 - 2)
        try? await Task.sleep(for: .milliseconds(320))
        assert(g.session?.proposed[chat] == pair[1])
        mouse(.leftMouseDragged, chat, offsetX: g.side * 0.18)
        assert(g.session?.merge == pair[0])
        try? await Task.sleep(for: .milliseconds(250))
        capture(panel.contentView!, "review19/merge")
        mouse(.leftMouseUp, chat, offsetX: g.side * 0.18)
        assert(lib.layout.groups.values.contains(pair))
        lib.undo()
        assert(lib.layout == saved)
        lib.p.rows = 2
        let secondPage = Array(board.list.dropFirst(board.capacity))
        mouse(.leftMouseDown, 1)
        mouse(.leftMouseDragged, 0)
        mouse(.leftMouseUp, 0)
        assert(lib.layout.valid() && Array(board.list.dropFirst(board.capacity)) == secondPage)
        lib.undo()
        let inputFolder = board.list.first { lib.name($0) == "Bộ gõ" }!
        let lastChild = lib.children(inputFolder)
        lib.place([], merge: ids[0], ids: lastChild)
        assert(lib.layout.groups[inputFolder] == nil && lib.layout.valid())
        assert(Array(board.list.dropFirst(board.capacity)) == secondPage)
        lib.undo()
        lib.p.rows = 5
        board.editing = true
        mouse(.leftMouseDown, 0)
        mouse(.leftMouseDragged, 1)
        mouse(.leftMouseUp, 1)
        let newFolder = board.visible[0]
        assert(lib.layout.groups[newFolder] == [ids[1], ids[0]])
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
          assert(g.tiles.first { $0.id == newFolder }?.isHidden == true)
          try? await Task.sleep(for: .milliseconds(360))
          assert(g.tiles.first { $0.id == newFolder }?.isHidden == false)
        }
        board.editing = false
        lib.undo()
        assert(lib.layout == saved)
        print("PASS edit mode landing and last-item folder cleanup")
        print("PASS Claude -> ChatGPT after slow perimeter approach, preserve page 2")
        lib.p.scroll = true
        dropIntoFolder()
        lib.p.scroll = false
        mouse(.leftMouseDown, 0)
        mouse(.leftMouseDragged, 1, offsetX: g.cw/2 - 2)
        mouse(.leftMouseUp, 1, offsetX: g.cw/2 - 2)
        print("reorder", lib.list()[1] == ids[0])
        assert(lib.list()[1] == ids[0])
        if lib.layout != saved { lib.layout = saved }
        @MainActor func click(_ pt: NSPoint, window: NSWindow) {
          for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let e = NSEvent.mouseEvent(
              with: type, location: pt, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
              context: nil, eventNumber: 23, clickCount: 1, pressure: 1)!
            if type == .leftMouseDown {
              print("hit test", window.isVisible, window.contentView?.hitTest(pt) as Any)
            }
            window.sendEvent(e)
          }
        }
        let office = lib.layout.groups.keys.first(where: { lib.name($0) == "Văn phòng" })!
        show()
        print("visible", panel.isVisible, NSApp.isActive)
        lib.p.closeEmpty = false
        board.activate(office)
        try? await Task.sleep(for: .milliseconds(340))
        capture(panel.contentView!, "folder11")
        print("folder", board.folder as Any, margin?.isVisible as Any)
        click(NSPoint(x: 150, y: 609), window: panel)
        print("header click", board.folder == nil, panel.isVisible)
        board.activate(office)
        click(NSPoint(x: 15, y: 180), window: panel)
        print("grid margin", board.folder == nil, panel.isVisible)
        board.activate(office)
        if let margin { click(NSPoint(x: 40, y: 90), window: margin) }
        print("outer margin", board.folder == nil, panel.isVisible)
        lib.p.cols = 3
        lib.p.rows = 3
        let offset = lib.list().firstIndex(of: office)! / 9
        board.turn(offset, animate: false)
        board.activate(office)
        board.goBack()
        print("page back", offset, board.page)
        lib.p.scroll = true
        board.scroller.contentView.scroll(to: NSPoint(x: 0, y: 90))
        board.activate(office)
        board.goBack()
        print("scroll back", board.scroller.contentView.bounds.origin)
        lib.p = Prefs()
        hide()
        lib.p.corner = 4
        let hot = NSPoint(x: NSScreen.screens[0].frame.maxX - 1, y: 1)
        sampleCorner(hot, now: 1)
        assert(!panel.isVisible)
        sampleCorner(hot, now: 1.05)
        assert(panel.isVisible)
        sampleCorner(hot, now: 1.12)
        assert(!closing)
        lib.p.corner = 0
        for _ in 0..<10 {
          try? await Task.sleep(for: .milliseconds(30))
          print(
            "hot", panel.isVisible, panel.alphaValue,
            surface?.layer?.presentation()?.transform.m11 ?? 0)
        }
        capture(panel.contentView!, "hot11")
        cornerTransition(opening: false)
        try? await Task.sleep(for: .milliseconds(290))
        print("corner hides", !panel.isVisible)
        lib.p.full = true
        show()
        try? await Task.sleep(for: .milliseconds(950))
        capture(panel.contentView!, "full11")
        await glide()
        dropIntoFolder()
        @MainActor func dragAt(
          _ x: CGFloat, _ y: CGFloat, _ t: NSEvent.EventType = .leftMouseDragged
        ) {
          let e = NSEvent.mouseEvent(
            with: t, location: NSPoint(x: x, y: y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 35, clickCount: 1, pressure: 1)!
          panel.sendEvent(e)
        }
        lib.p.sort = 1
        let alpha = board.list
        let picked = alpha[0]
        let toIndex = alpha.indices.first { $0 >= 5 && lib.apps[alpha[$0]] != nil }!
        print("autosort targets", lib.name(alpha[5]), lib.name(alpha[toIndex]))
        mouse(.leftMouseDown, 0)
        mouse(.leftMouseDragged, toIndex, offsetX: g.cw/2 - 2)
        try? await Task.sleep(for: .milliseconds(230))
        capture(panel.contentView!, "moving12")
        mouse(.leftMouseUp, toIndex, offsetX: g.cw/2 - 2)
        print("autosort -> manual", board.list[toIndex] == picked, lib.p.sort)
        assert(board.list[toIndex] == picked && lib.p.sort == 0)
        lib.undo()
        assert(lib.p.sort == 1 && board.list == alpha)
        lib.p.sort = 0
        let custom = board.list
        mouse(.leftMouseDown, 2)
        dragAt(panel.frame.width - 1, 430)
        try? await Task.sleep(for: .milliseconds(1030))
        capture(panel.contentView!, "edge12")
        print("edge switch", board.page, board.pages)
        assert(board.page == 1)
        mouse(.leftMouseDragged, 0)
        mouse(.leftMouseUp, 0)
        assert(board.list[board.capacity] == custom[2] && board.page == 1)
        let savedAgain = Library()
        assert(savedAgain.layout.order[board.capacity] == custom[2])
        print("new page + persistence", board.pages)
        try? await Task.sleep(for: .milliseconds(300))
        capture(panel.contentView!, "second12")
        mouse(.leftMouseDown, 0)
        dragAt(1, 430)
        try? await Task.sleep(for: .milliseconds(1050))
        assert(board.page == 0)
        mouse(.leftMouseDragged, 2, offsetX: g.cw/2 - 2)
        mouse(.leftMouseUp, 2, offsetX: g.cw/2 - 2)
        print("return", board.list == custom, board.pages)
        assert(board.list == custom && board.pages == 1)
        mouse(.leftMouseDown, 0)
        mouse(.leftMouseDragged, 1)
        try? await Task.sleep(for: .milliseconds(640))
        mouse(.leftMouseUp, 1)
        print("dwell merge", lib.layout.groups.values.contains([ids[1], ids[0]]))
        assert(lib.layout.groups.values.contains([ids[1], ids[0]]))
        lib.undo()
        mouse(.leftMouseDown, 0)
        mouse(.leftMouseDragged, 3)
        g.session?.end(cancel: true)
        assert(board.list == custom)
        mouse(.leftMouseDown, 0)
        mouse(.leftMouseDragged, 29)
        mouse(.leftMouseUp, 29)
        assert(board.list[29] == custom[0])
        lib.undo()
        print("cancel + empty slot ok")
        let batch = Array(custom.prefix(2))
        board.selection = Set(batch)
        mouse(.leftMouseDown, 0)
        mouse(.leftMouseDragged, 7, offsetX: g.cw/2 - 2)
        mouse(.leftMouseUp, 7, offsetX: g.cw/2 - 2)
        assert(Array(board.list[7...8]) == batch)
        lib.undo()
        board.activate(office)
        let groupFirst = board.list[0]
        mouse(.leftMouseDown, 0)
        mouse(.leftMouseDragged, 2)
        mouse(.leftMouseUp, 2)
        assert(board.list[2] == groupFirst)
        board.goBack()
        lib.undo()
        print("group + batch reorder ok")
        lib.layout = saved

        print(
          "wallpaper", panel.contentView!.subviews.first?.layer?.sublayers?.first?.contents != nil)
        board.activate(office)
        try? await Task.sleep(for: .milliseconds(300))
        click(NSPoint(x: 12, y: 130), window: panel)
        print("full margin", board.folder == nil, panel.isVisible)
        lib.p.blur = false
        show()
        try? await Task.sleep(for: .milliseconds(120))
        print(
          "preview", panel.contentView!.subviews.first?.layer?.sublayers?.first?.contents != nil)
        try? await Task.sleep(for: .milliseconds(1750))
        print(
          "sharp",
          panel.contentView!.subviews.first?.layer?.sublayers?.first?.contents.map {
            ($0 as! CGImage).width
          }
            ?? 0)
        capture(panel.contentView!, "sharp11")
        lib.p.blur = true
        lib.p.full = false
        show()
        lib.p.roots = [fm.currentDirectoryPath + "/Fixtures"]
        lib.scan()
        while lib.scanning { try? await Task.sleep(for: .milliseconds(50)) }
        let fixture = lib.apps["vn.wmos.sampletest"]!
        let home = URL(fileURLWithPath: fm.currentDirectoryPath + "/MockHome")
        let scan = CleanupScan.run(fixture, fixture: home)
        for part in scan.items {
          print("piece", part.section, part.url.lastPathComponent, part.automatic, part.bytes)
        }
        print(
          "cleanup test", scan.items.count, scan.items.filter { $0.automatic }.count, scan.blocked)
        assert(scan.items.count == 15)
        assert(scan.items.filter { $0.automatic }.count == 10)
        assert(
          !scan.items.contains {
            $0.id.contains("sampletest2") || $0.id.contains("Group Containers")
              || $0.id.contains("Sample Suite") || $0.id.contains("SampleOther")
              || $0.id.contains("Logs/vn.wmos")
          })
        assert(scan.items.allSatisfy { $0.unchanged })
        assert(
          !scan.items.contains {
            $0.automatic
              && ($0.id.contains("LaunchAgents") || $0.id.contains("addon")
                || $0.id.contains("Application Support/Sample"))
          })
        lib.p.sort = 0
        var sampleLayout = saved
        sampleLayout.order.insert(fixture.id, at: 0)
        lib.layout = sampleLayout
        board.page = 0
        board.refresh()
        assert(board.visible.first == fixture.id)
        assert(board.actions(fixture.id).items.contains { $0.title.contains("Gỡ cài đặt") })
        assert(!lib.apps.values.contains { $0.system && removable($0.id) })
        let empty = g.convert(NSPoint(x: 10, y: 40), to: nil)
        dragAt(empty.x, empty.y, .leftMouseDown)
        try? await Task.sleep(for: .milliseconds(650))
        dragAt(empty.x, empty.y, .leftMouseUp)
        assert(board.editing && panel.isVisible)
        click(empty, window: panel)
        assert(!board.editing && panel.isVisible)
        mouse(.leftMouseDown, 0)
        try? await Task.sleep(for: .milliseconds(650))
        mouse(.leftMouseUp, 0)
        print("edit test",board.editing,board.visible.first ?? "",g.tiles.first?.badge as Any,panel.isKeyWindow)
        assert(board.editing && cover == nil && g.tiles.first?.badge == true)
        capture(panel.contentView!, "edit13")
        let r = g.cross(0)
        let target = g.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
        dragAt(target.x, target.y, .leftMouseDown)
        mouse(.leftMouseUp, 0)
        assert(!busy && board.editing)
        click(target, window: panel)
        assert(busy && cover != nil)
        print("hold icon + blank, cancel, context menu, system guard, cross to cleanup passed")
        try? await Task.sleep(for: .milliseconds(480))
        capture(cover!.contentView!, "remove12")
        finishRemoval()
        lib.p = Prefs()
        settings()
        for i in 0..<5 {
          let view = NSHostingView(
            rootView: Preferences(lib: lib, tab: i).environment(\.locale, Locale(identifier: "vi"))
              .ignoresSafeArea())
          preferences!.contentView = view
          try? await Task.sleep(for: .milliseconds(250))
          capture(view, "tab\(i)")
        }
        print("finished")
        exit(0)
      }
    }
  }
#endif
