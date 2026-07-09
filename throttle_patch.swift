    private var lastLabelDistance: Float = 0.0
    private var lastLabelUpdateTime: TimeInterval = 0.0
    
    // MARK: - Far Distance Label
    @MainActor
    private func updateFarDistanceLabel(distance: Float) {
        guard let animal = animalEntity else { return }
        let threshold: Float = 2.5 // 2.5 meters
        
        if distance > threshold {
            let currentTime = Date().timeIntervalSince1970
            // Throttle text generation to 2 times a second
            guard currentTime - lastLabelUpdateTime > 0.5 else { return }
            lastLabelUpdateTime = currentTime
            
            // Only recreate if distance changed significantly to avoid jitter
            if abs(lastLabelDistance - distance) < 0.1 && farDistanceLabel != nil { return }
            lastLabelDistance = distance
            
            let name = currentAnimalName.capitalized
            farDistanceLabel?.removeFromParent()
            
            let label = createTextEntity(text: "\(name) - \(String(format: "%.1f", distance))m")
            label.scale = [2.0, 2.0, 2.0]
            label.position = [0, 1.2, 0]
            animal.addChild(label)
            farDistanceLabel = label
        } else {
            if let label = farDistanceLabel {
                label.removeFromParent()
                farDistanceLabel = nil
            }
        }
    }
