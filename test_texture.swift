import SwiftUI
import RealityKit

@MainActor
func createEmojiTexture(emoji: String) -> Material? {
    let view = Text(emoji).font(.system(size: 100))
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2.0
    guard let cgImage = renderer.cgImage else { return nil }
    
    do {
        let texture = try TextureResource.generate(from: cgImage, options: .init(semantic: .color))
        var material = UnlitMaterial()
        material.color = .init(texture: .init(texture))
        return material
    } catch {
        return nil
    }
}
