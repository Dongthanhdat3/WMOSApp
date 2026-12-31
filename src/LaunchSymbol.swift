import AppKit

@MainActor func launchSymbol() -> NSImage {
    let icon = NSImage(size:NSSize(width:18,height:18),flipped:true) { _ in
        let c = NSGraphicsContext.current!.cgContext
        c.scaleBy(x:0.041,y:0.041)
        c.translateBy(x:-148,y:-148)
        let p=NSBezierPath()
        func m(_ x:Int,_ y:Int){p.move(to:NSPoint(x:x,y:y))}
        func l(_ x:Int,_ y:Int){p.line(to:NSPoint(x:x,y:y))}
        func b(_ x:Int,_ y:Int,_ u:Int,_ v:Int,_ a:Int,_ z:Int) {
            p.curve(to:NSPoint(x:a,y:z),controlPoint1:NSPoint(x:x,y:y),controlPoint2:NSPoint(x:u,y:v))
        }
        m(280,242);l(280,218);b(280,172,321,146,363,162);l(500,215)
        b(544,232,564,269,564,308);l(564,450);b(564,493,524,521,478,503)
        l(348,452);b(314,439,283,440,255,459);b(240,469,242,486,258,493)
        l(384,543);b(406,552,425,539,424,512);l(456,524);b(452,565,413,589,373,574)
        l(235,520);b(195,504,172,471,172,432);l(172,288);b(172,245,211,215,252,232);p.close()
        m(313,255);l(394,286);b(424,298,459,293,483,276);b(499,265,493,247,477,241)
        l(351,192);b(329,183,313,198,313,218);p.close()
        m(204,423);b(204,439,220,446,234,437);b(264,418,280,391,280,353);l(280,307)
        l(313,320);l(313,346);b(313,386,332,412,370,427);l(424,448);l(424,399)
        b(424,351,404,324,359,306);l(242,261);b(222,254,204,266,204,288);p.close()
        m(456,460);l(492,474);b(513,482,532,470,532,448);l(532,313)
        b(532,297,517,290,503,300);b(471,321,456,354,456,388);p.close()
        p.windingRule = .evenOdd
        NSColor.black.setFill()
        p.fill()
        return true
    }
    icon.isTemplate = true
    icon.accessibilityDescription = "Sixtwo Launch"
    return icon
}
