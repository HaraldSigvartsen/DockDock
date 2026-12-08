// Renders the DockDock app icon: two extruded 3D "D" letters standing on a glass dock shelf,
// rendered offscreen with SceneKit and composited onto a macOS-style rounded square.
// Usage: swift Tools/make_icon.swift out.png
import AppKit
import Metal
import SceneKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon1024.png"
let S: CGFloat = 1024
let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)   // Apple's icon grid: 824 pt body
let tileRadius: CGFloat = 185

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

// MARK: - 3D scene

let scene = SCNScene()
scene.background.contents = NSColor.clear

// Soft studio environment for reflections: bright top, cool horizon, dark floor.
let envSize = NSSize(width: 512, height: 256)
let env = NSImage(size: envSize)
env.lockFocus()
NSGradient(colorsAndLocations:
    (rgb(255, 255, 255), 0.0), (rgb(190, 205, 255), 0.35), (rgb(90, 80, 170), 0.55), (rgb(20, 16, 50), 1.0))!
    .draw(in: NSRect(origin: .zero, size: envSize), angle: -90)
env.unlockFocus()
scene.lightingEnvironment.contents = env
scene.lightingEnvironment.intensity = 1.15

func pbr(_ color: NSColor, metal: CGFloat, rough: CGFloat, clearcoat: CGFloat = 0) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = color
    m.metalness.contents = metal
    m.roughness.contents = rough
    m.clearCoat.contents = clearcoat
    m.clearCoatRoughness.contents = 0.05
    return m
}

// Glass dock shelf
let shelf = SCNBox(width: 4.2, height: 0.3, length: 2.0, chamferRadius: 0.15)
let glass = pbr(rgb(34, 28, 96), metal: 0.35, rough: 0.1, clearcoat: 0.6)
shelf.materials = [glass]
let shelfNode = SCNNode(geometry: shelf)
shelfNode.position = SCNVector3(0, -0.15, 0)
scene.rootNode.addChildNode(shelfNode)

// Thin glowing edge strip on the shelf's front
let strip = SCNBox(width: 3.9, height: 0.045, length: 0.045, chamferRadius: 0.02)
let stripMat = SCNMaterial()
stripMat.lightingModel = .constant
stripMat.diffuse.contents = rgb(255, 255, 255, 0.9)
stripMat.emission.contents = rgb(200, 220, 255)
strip.materials = [stripMat]
let stripNode = SCNNode(geometry: strip)
stripNode.position = SCNVector3(0, -0.01, 1.01)
scene.rootNode.addChildNode(stripNode)

// The two D's: a custom chunky "D" (rounded stem corners, half-round bowl, small counter)
// extruded with a rounded bevel, so it reads as a solid toy-like letter even at 16 px.
func dPath(height H: CGFloat) -> NSBezierPath {
    let W = H * 0.9, R = H / 2, rc = H * 0.14, t = H * 0.33
    let cx = W - R
    let p = NSBezierPath()
    // Outer outline (counter-clockwise)
    p.move(to: NSPoint(x: rc, y: 0))
    p.line(to: NSPoint(x: cx, y: 0))
    p.appendArc(withCenter: NSPoint(x: cx, y: R), radius: R, startAngle: -90, endAngle: 90, clockwise: false)
    p.line(to: NSPoint(x: rc, y: H))
    p.curve(to: NSPoint(x: 0, y: H - rc), controlPoint1: NSPoint(x: rc * 0.45, y: H), controlPoint2: NSPoint(x: 0, y: H - rc * 0.45))
    p.line(to: NSPoint(x: 0, y: rc))
    p.curve(to: NSPoint(x: rc, y: 0), controlPoint1: NSPoint(x: 0, y: rc * 0.45), controlPoint2: NSPoint(x: rc * 0.45, y: 0))
    p.close()
    // Counter (clockwise, so it becomes a hole)
    let ri = R - t
    p.move(to: NSPoint(x: t, y: t))
    p.line(to: NSPoint(x: t, y: H - t))
    p.line(to: NSPoint(x: cx, y: H - t))
    p.appendArc(withCenter: NSPoint(x: cx, y: R), radius: ri, startAngle: 90, endAngle: -90, clockwise: true)
    p.close()
    p.flatness = 0.005
    return p
}

func letterD(_ face: NSColor, _ side: NSColor) -> SCNNode {
    let H: CGFloat = 1.95
    let shape = SCNShape(path: dPath(height: H), extrusionDepth: 0.55)
    shape.chamferRadius = 0.1
    shape.chamferMode = .both
    let profile = NSBezierPath()
    profile.move(to: NSPoint(x: 0, y: 1))
    profile.curve(to: NSPoint(x: 1, y: 0), controlPoint1: NSPoint(x: 0.55, y: 1), controlPoint2: NSPoint(x: 1, y: 0.55))
    shape.chamferProfile = profile
    let front = pbr(face, metal: 0.05, rough: 0.2, clearcoat: 1)
    let sides = pbr(side, metal: 0.05, rough: 0.28, clearcoat: 0.7)
    shape.materials = [front, front, sides, front, front]   // front, back, sides, chamfer front, chamfer back
    let node = SCNNode(geometry: shape)
    let (minB, maxB) = node.boundingBox
    node.pivot = SCNMatrix4MakeTranslation((minB.x + maxB.x) / 2, minB.y, (minB.z + maxB.z) / 2)
    return node
}

let d1 = letterD(rgb(255, 138, 40), rgb(230, 70, 50))      // warm orange
d1.position = SCNVector3(-0.86, 0, 0.28)
d1.eulerAngles.y = 0.16
scene.rootNode.addChildNode(d1)

let d2 = letterD(rgb(228, 232, 255), rgb(120, 130, 240))   // pearl white with lilac sides
d2.position = SCNVector3(0.86, 0, -0.22)
d2.eulerAngles.y = -0.16
scene.rootNode.addChildNode(d2)

// Lights
let key = SCNNode()
key.light = SCNLight()
key.light!.type = .directional
key.light!.intensity = 1900
key.light!.castsShadow = true
key.light!.shadowRadius = 14
key.light!.shadowSampleCount = 16
key.light!.shadowColor = NSColor(white: 0, alpha: 0.45)
key.light!.shadowMapSize = CGSize(width: 4096, height: 4096)
key.light!.orthographicScale = 6
key.eulerAngles = SCNVector3(-1.05, -0.55, 0)
scene.rootNode.addChildNode(key)

let rim = SCNNode()
rim.light = SCNLight()
rim.light!.type = .directional
rim.light!.intensity = 700
rim.light!.color = rgb(170, 190, 255)
rim.eulerAngles = SCNVector3(-0.3, 2.6, 0)
scene.rootNode.addChildNode(rim)

let ambient = SCNNode()
ambient.light = SCNLight()
ambient.light!.type = .ambient
ambient.light!.intensity = 110
scene.rootNode.addChildNode(ambient)

// Camera
let cam = SCNNode()
cam.camera = SCNCamera()
cam.camera!.fieldOfView = 26
cam.camera!.wantsHDR = false
cam.position = SCNVector3(0, 4.6, 11.4)
cam.look(at: SCNVector3(0, 0.72, 0))
scene.rootNode.addChildNode(cam)

let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
renderer.scene = scene
renderer.pointOfView = cam
renderer.autoenablesDefaultLighting = false
let render = renderer.snapshot(atTime: 0, with: CGSize(width: S, height: S), antialiasingMode: .multisampling4X)

// MARK: - Composite

let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
let body = NSBezierPath(roundedRect: tileRect, xRadius: tileRadius, yRadius: tileRadius)

// Drop shadow under the tile
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: NSColor(white: 0, alpha: 0.35).cgColor)
rgb(40, 30, 90).setFill()
body.fill()
ctx.restoreGState()

ctx.saveGState()
body.addClip()
// Background: deep indigo to electric violet, with a soft glow behind the letters.
NSGradient(colorsAndLocations:
    (rgb(18, 14, 52), 0.0), (rgb(52, 36, 140), 0.55), (rgb(110, 70, 230), 1.0))!
    .draw(in: body, angle: 90)
NSGradient(colors: [rgb(140, 170, 255, 0.55), rgb(140, 170, 255, 0)])!
    .draw(fromCenter: NSPoint(x: 512, y: 560), radius: 0, toCenter: NSPoint(x: 512, y: 560), radius: 430, options: [])
// Faint reflection band at the bottom (the "water" under the dock)
NSGradient(colors: [rgb(255, 255, 255, 0), rgb(255, 255, 255, 0.07)])!
    .draw(in: NSRect(x: 100, y: 100, width: 824, height: 260), angle: -90)
render.draw(in: NSRect(x: 0, y: 0, width: S, height: S))
// Glass sheen across the top
let sheen = NSBezierPath()
sheen.move(to: NSPoint(x: 100, y: 924))
sheen.line(to: NSPoint(x: 924, y: 924))
sheen.line(to: NSPoint(x: 924, y: 760))
sheen.curve(to: NSPoint(x: 100, y: 700), controlPoint1: NSPoint(x: 640, y: 800), controlPoint2: NSPoint(x: 380, y: 690))
sheen.close()
NSGradient(colors: [rgb(255, 255, 255, 0.16), rgb(255, 255, 255, 0.0)])!.draw(in: sheen, angle: -90)
ctx.restoreGState()

// Hairline edge
let edge = NSBezierPath(roundedRect: tileRect.insetBy(dx: 1.5, dy: 1.5), xRadius: tileRadius - 1.5, yRadius: tileRadius - 1.5)
edge.lineWidth = 3
rgb(255, 255, 255, 0.18).setStroke()
edge.stroke()
img.unlockFocus()

let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
