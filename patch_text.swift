    @MainActor
    private func createTextEntity(text: String) -> ModelEntity {
        let textMesh = MeshResource.generateText(
            text,
            extrusionDepth: 0.005,
            font: .systemFont(ofSize: 0.08, weight: .bold),
            containerFrame: .zero,
            alignment: .center,
            lineBreakMode: .byWordWrapping
        )
        
        let material = UnlitMaterial(color: .white)
        let entity = ModelEntity(mesh: textMesh, materials: [material])
        
        // Center the text
        let bounds = entity.visualBounds(relativeTo: nil)
        let centerOffset = -bounds.center
        entity.transform.translation = centerOffset
        
        let wrapper = ModelEntity()
        wrapper.addChild(entity)
        wrapper.components.set(BillboardComponent())
        
        return wrapper
    }
