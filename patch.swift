    // MARK: - Proximity Infographic
    func checkAnimalProximity(camPos: SIMD3<Float>) {
        guard gameState == .animalActive, let animal = currentAnimalEntity else {
            if isNearAnimal {
                DispatchQueue.main.async { self.isNearAnimal = false }
            }
            return
        }
        
        let dist = distance(camPos, animal.position(relativeTo: nil))
        let threshold: Float = 1.0 // 1 meter
        
        if dist < threshold && !isNearAnimal {
            DispatchQueue.main.async { self.isNearAnimal = true }
        } else if dist >= threshold && isNearAnimal {
            DispatchQueue.main.async { self.isNearAnimal = false }
        }
    }
    
    // MARK: - Anatomy Labels
    @MainActor
    func toggleAnatomyLabels(isEnabled: Bool) {
        guard let animal = currentAnimalEntity else { return }
        
        if isEnabled {
            let parts = [
                ("Kepala", SIMD3<Float>(0, 0.4, 0.3)),
                ("Badan", SIMD3<Float>(0, 0.2, 0.0)),
                ("Kaki", SIMD3<Float>(0, -0.2, 0.1)),
                ("Ekor", SIMD3<Float>(0, 0.3, -0.4))
            ]
            
            for part in parts {
                let entity = createTextEntity(text: part.0)
                entity.position = part.1
                animal.addChild(entity)
                anatomyLabels.append(entity)
            }
        } else {
            for label in anatomyLabels {
                label.removeFromParent()
            }
            anatomyLabels.removeAll()
        }
    }
    
    @MainActor
    private func createTextEntity(text: String) -> ModelEntity {
        let view = Text(text)
            .font(.system(size: 60, weight: .bold))
            .foregroundColor(.white)
            .padding(10)
            .background(Color.black.opacity(0.6))
            .cornerRadius(10)
            
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3.0
        renderer.isOpaque = false
        
        let mesh = MeshResource.generatePlane(width: 0.2, height: 0.08)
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
}
