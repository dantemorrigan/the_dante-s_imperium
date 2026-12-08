#!/usr/bin/env swift
// Rebuild the original Imperium Zero Hour artwork from geometric paths.
// Run on macOS: swift scripts/tooling/generate-imperium-zh-icon.swift <repo-root>
import AppKit
import CoreGraphics
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
let fm = FileManager.default
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func ink(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func poly(_ points: [(CGFloat, CGFloat)]) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: points[0].0, y: points[0].1))
    for (x,y) in points.dropFirst() { p.addLine(to: CGPoint(x:x,y:y)) }
    p.closeSubpath()
    return p
}

let shield = poly([(216,39),(360,95),(360,232),(346,285),(316,330),(273,365),(216,398),
                   (159,365),(116,330),(86,285),(72,232),(72,95)])
let z = poly([(110,148),(210,148),(210,174),(153,244),(210,244),(210,276),(109,276),(109,249),(167,180),(110,180)])
let h = poly([(229,148),(262,148),(262,196),(289,196),(289,148),(323,148),(323,276),(289,276),(289,228),(262,228),(262,276),(229,276)])
let slash = poly([(172,308),(190,308),(179,329),(161,329)])

func fill(_ ctx: CGContext, _ path: CGPath, _ color: CGColor) {
    ctx.addPath(path); ctx.setFillColor(color); ctx.fillPath()
}

func stroke(_ ctx: CGContext, _ path: CGPath, _ color: CGColor, _ width: CGFloat) {
    ctx.addPath(path); ctx.setStrokeColor(color); ctx.setLineWidth(width); ctx.setLineJoin(.round); ctx.strokePath()
}

func shade(_ ctx: CGContext, _ path: CGPath, _ tones: [CGColor], _ stops: [CGFloat],
           from: CGPoint = CGPoint(x:0,y:0), to: CGPoint = CGPoint(x:0,y:432)) {
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    let gradient = CGGradient(colorsSpace: srgb, colors: tones as CFArray, locations: stops)!
    ctx.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

enum Layer { case mac, androidBackground, androidForeground }

func render(_ pixels: Int, _ layer: Layer, _ url: URL) throws {
    let ctx = CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:0,space:srgb,
                        bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels)/432
    ctx.translateBy(x:0,y:CGFloat(pixels))
    ctx.scaleBy(x:scale,y:-scale)
    if layer != .androidForeground {
        let inset: CGFloat = layer == .mac ? 21 : 0
        let box = CGRect(x: inset, y: inset, width: 432 - inset * 2, height: 432 - inset * 2)
        let radius: CGFloat = layer == .mac ? 93 : 0
        let plate = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform:nil)
        if layer == .mac {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width:0,height:-6*scale),blur:13*scale,color:ink(0x000000,0.65))
            fill(ctx, plate, ink(0x11151c))
            ctx.restoreGState()
        }
        shade(ctx, plate, [ink(0x3e4c59),ink(0x1b2531),ink(0x080c13)], [0,0.58,1],
              from: CGPoint(x:65,y:30),to:CGPoint(x:365,y:420))
        ctx.saveGState(); ctx.addPath(plate); ctx.clip()
        for i in stride(from: -380, through: 432, by: 18) {
            let x = CGFloat(i)
            fill(ctx, poly([(x,0),(x+1,0),(x+433,432),(x+432,432)]), ink(0xb1c3d6,0.065))
        }
        ctx.restoreGState()
        if layer == .mac { stroke(ctx, plate, ink(0x8292a3,0.39), 2) }
    }
    if layer != .androidBackground {
        // Android's 108dp adaptive layers share a centered 66dp safe circle.
        let s: CGFloat = layer == .mac ? 0.88 : 0.68
        ctx.translateBy(x:216*(1-s),y:216*(1-s))
        ctx.scaleBy(x:s,y:s)
        fill(ctx, shield, ink(0x060b12))
        shade(ctx, shield, [ink(0x31404c),ink(0x18202b),ink(0x0d1520)], [0,0.55,1])
        stroke(ctx, shield, ink(0x0b111a), 11)
        stroke(ctx, shield, ink(0x8497a7),3)
        let inner = poly([(216,53),(346,103),(346,230),(332,280),(305,319),(265,354),(216,381),
                          (167,354),(127,319),(100,280),(86,230),(86,103)])
        stroke(ctx, inner, ink(0x8397aa,0.32), 2)
        fill(ctx, poly([(167,113),(216,94),(265,113),(216,103)]), ink(0xff9f47))
        for letter in [z,h] {
            ctx.saveGState()
            ctx.translateBy(x:0,y:6)
            fill(ctx, letter, ink(0x04070c))
            ctx.restoreGState()
            shade(ctx, letter, [ink(0xf8fdff),ink(0xbccfdd),ink(0x7d99af)], [0,0.42,1],
                  from:CGPoint(x:0,y:148),to:CGPoint(x:0,y:276))
            stroke(ctx, letter, ink(0xe4f0f8,0.60),1.35)
        }
        for i in 0..<4 {
            ctx.saveGState(); ctx.translateBy(x:CGFloat(i)*27,y:0)
            fill(ctx, slash, i == 3 ? ink(0xffc079) : ink(0xec8736))
            ctx.restoreGState()
        }
    }
    let png = NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!
    try png.write(to:url,options:.atomic)
}

let tmp = fm.temporaryDirectory.appendingPathComponent("imperium-zh-icon-\(UUID().uuidString)")
let iconset = tmp.appendingPathComponent("ZH.iconset")
try fm.createDirectory(at:iconset,withIntermediateDirectories:true)
defer { try? fm.removeItem(at:tmp) }
for size in [16,32,128,256,512] {
    for points in [1,2] {
        let suffix = points == 1 ? "" : "@2x"
        try render(size*points,.mac,iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath:"/usr/bin/iconutil")
tool.arguments = ["-c","icns",iconset.path,"-o",root.appendingPathComponent("assets/imperium-zh.icns").path]
try tool.run()
tool.waitUntilExit()
guard tool.terminationStatus == 0 else { fatalError("iconutil could not generate the macOS icon") }
let android = root.appendingPathComponent("scripts/build/android/apk/res/drawable-xxxhdpi")
try fm.createDirectory(at:android,withIntermediateDirectories:true)
try render(432,.androidBackground,android.appendingPathComponent("imperium_zh_background.png"))
try render(432,.androidForeground,android.appendingPathComponent("imperium_zh_foreground.png"))
