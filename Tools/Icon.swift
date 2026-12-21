import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
func color(_ rgb: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16 & 255)/255, green: CGFloat(rgb >> 8 & 255)/255, blue: CGFloat(rgb & 255)/255, alpha: a)
}
func round(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}
func paint(_ p: NSBezierPath, _ colors: [Int], _ angle: CGFloat = -72) {
    NSGradient(colors: colors.map { color($0) })!.draw(in:p,angle:angle)
}
func stroke(_ p: NSBezierPath, _ c: NSColor, _ w: CGFloat) {
    c.setStroke(); p.lineWidth = w; p.stroke()
}
func shadow(_ p: NSBezierPath, _ offset: CGFloat, _ blur: CGFloat, _ rgb: Int, _ alpha: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    s.shadowOffset = NSSize(width: 0,height: offset);s.shadowColor = color(rgb,alpha)
    s.shadowBlurRadius = blur; s.set(); color(rgb).setFill(); p.fill()
    NSGraphicsContext.restoreGraphicsState()
}
func render(_ size:Int) -> Data {
    let img = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let gc = NSGraphicsContext(bitmapImageRep:img)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = gc
    let scale = CGFloat(size)/1024
    gc.cgContext.scaleBy(x:scale, y:scale)
    let plate = round(100,100,824,824,188)
    shadow(plate,-9*scale,18*scale,0x00102b,0.32)
    paint(plate,[0x59ddff,0x1386f7,0x1054e1,0x0e2d9c],-68)
    stroke(plate,color(0xffffff,0.5),3)
    let back = round(260,360,548,402,59)
    shadow(back,-6*scale,19*scale,0x022592,0.4)
    paint(back,[0xeaffff,0x87e7ff,0x77bcff],-68)
    paint(round(285,386,498,350,36),[0x66eafb,0x4485ee],-68)
    stroke(back,color(0xffffff,0.6),3)
    let pad = round(204,267,560,414,62)
    shadow(pad,-19*scale,27*scale,0x06195b,0.6)
    paint(pad,[0xffffff,0xf0fbff,0xceecff],-66)
    stroke(pad,color(0xffffff,0.94),3)
    let screen = round(231,294,506,360,39)
    NSGraphicsContext.saveGraphicsState();screen.addClip()
    paint(screen,[0x13267f,0x264bea,0x228afd],-62)
    let wave = NSBezierPath()
    wave.move(to: NSPoint(x:210,y:510))
    wave.curve(to:NSPoint(x:754,y:703), controlPoint1:NSPoint(x:415,y:400),controlPoint2:NSPoint(x:516,y:720))
    wave.line(to:NSPoint(x:754,y:250)); wave.line(to:NSPoint(x:210,y:250));wave.close()
    paint(wave,[0x6ffff2,0x16c6ff,0x1762eb],-72)
    let curl = NSBezierPath()
    curl.move(to:NSPoint(x:208,y:294))
    curl.curve(to:NSPoint(x:757,y:548),controlPoint1:NSPoint(x:478,y:698),controlPoint2:NSPoint(x:493,y:335))
    curl.line(to:NSPoint(x:757,y:240));curl.line(to:NSPoint(x:208,y:240));curl.close()
    paint(curl,[0x76eaff,0x3b77ff,0x2331c8],-50)
    NSGraphicsContext.restoreGraphicsState()
    stroke(screen,color(0x001e8d,0.28),2)
    color(0xffffff,0.95).setFill();round(408,308,152,9,5).fill()
    NSGraphicsContext.restoreGraphicsState()
    return img.representation(using:.png, properties:[:])!
}
for pt in [16,32,128,256,512] {
    for scale in [1,2] {
        let name = "icon_\(pt)x\(pt)"+(scale == 2 ? "@2x" : "")+".png"
        try render(pt*scale).write(to:out.appendingPathComponent(name))
    }
}
