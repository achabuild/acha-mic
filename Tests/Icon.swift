import AppKit
let folder = URL(fileURLWithPath:"build/Mic.iconset")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let size = points*scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        NSGraphicsContext.current!.cgContext.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
        let path = NSBezierPath(roundedRect:NSRect(x:92,y:92,width:840,height:840),xRadius:192,yRadius:192)
        NSGradient(starting:NSColor(white:0.075,alpha:1),ending:NSColor(white:0.24,alpha:1))!.draw(in:path,angle:75)
        NSColor(white:0.32,alpha:1).setStroke()
        path.lineWidth = 8
        path.stroke()
        let circle = NSBezierPath(ovalIn:NSRect(x:190,y:190,width:644,height:644))
        NSGradient(starting:NSColor(white:0.2,alpha:1),ending:NSColor(white:0.05,alpha:1))!.draw(in:circle,angle:55)
        circle.lineWidth = 22
        circle.stroke()
        let amber = NSColor(red:1,green:0.73,blue:0.24,alpha:1)
        amber.setFill()
        for (i,h) in [110,225,340,165,250,98].enumerated(){
            NSBezierPath(roundedRect:NSRect(x:283+i*82,y:512-h/2,width:48,height:h),xRadius:24,yRadius:24).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
