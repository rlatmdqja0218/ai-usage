import AppKit
let s = 1024, c = CGContext(data:nil,width:s,height:s,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
c.addPath(CGPath(roundedRect: CGRect(x:100,y:100,width:824,height:824), cornerWidth:185, cornerHeight:185, transform:nil)); c.setFillColor(.black); c.fillPath()
let r: CGFloat = 290, g: CGFloat = 0.22, span = CGFloat.pi - 2*g
c.setLineWidth(64); c.setLineCap(.round)
for (top, f, gray) in [(true, 0.8, 1.0), (false, 0.55, 0.66)] as [(Bool, CGFloat, CGFloat)] {
  let s = top ? CGFloat.pi - g : CGFloat.pi + g   // y가 위로 증가하는 좌표계
  c.setStrokeColor(CGColor(gray:0.18,alpha:1)); c.addArc(center: CGPoint(x:512,y:512), radius:r, startAngle:s, endAngle: top ? s - span : s + span, clockwise: top); c.strokePath()
  c.setStrokeColor(CGColor(gray:gray,alpha:1)); c.addArc(center: CGPoint(x:512,y:512), radius:r, startAngle:s, endAngle: top ? s - span*f : s + span*f, clockwise: top); c.strokePath()
}
let rep = NSBitmapImageRep(cgImage: c.makeImage()!); try! rep.representation(using:.png, properties:[:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
