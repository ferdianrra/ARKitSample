import SwiftUI
import RealityKit

@MainActor
func createEmojiEntity(emoji: String) -> ModelEntity {
    let text = Text(emoji).font(.system(size: 150))
    let renderer = ImageRenderer(content: text)
    renderer.scale = 3.0
    renderer.isOpaque = false
    
    let mesh = MeshResource.generatePlane(width: 0.15, height: 0.15)
    var material = UnlitMaterial()
    
    if let cgImage = renderer.cgImage,
       let texture = try? TextureResource.generate(from: cgImage, options: .init(semantic: .color)) {
        material.color = .init(tint: .white, texture: .init(texture))
        material.blending = .transparent(opacity: .init(floatLiteral: 1.0))
    }
    
    let entity = ModelEntity(mesh: mesh, materials: [material])
    entity.components.set(BillboardComponent())
    return entity
}
