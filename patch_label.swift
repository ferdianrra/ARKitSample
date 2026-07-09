    // MARK: - Far Distance Label
    @MainActor
    private func updateFarDistanceLabel(distance: Float) {
        guard let animal = animalEntity else { return }
        let threshold: Float = 2.5
        
        if distance > threshold {
            if farDistanceLabel == nil {
                let name = currentAnimalName.capitalized
                let label = createTextEntity(text: "\(name) - \(String(format: "%.1f", distance))m")
                // Make it larger for distance visibility
                label.scale = [2.0, 2.0, 2.0]
                // Put it high above the animal (e.g. +1.2m)
                label.position = [0, 1.2, 0]
                
                // Disable depth testing so it shows through walls (using a custom material if we could, but here we just place it high)
                // Note: RealityKit standard materials respect depth. Placing it high is the best workaround.
                animal.addChild(label)
                farDistanceLabel = label
            } else {
                // Update text with new distance if possible
                let name = currentAnimalName.capitalized
                farDistanceLabel?.removeFromParent()
                
                let label = createTextEntity(text: "\(name) - \(String(format: "%.1f", distance))m")
                label.scale = [2.0, 2.0, 2.0]
                label.position = [0, 1.2, 0]
                animal.addChild(label)
                farDistanceLabel = label
            }
        } else {
            if let label = farDistanceLabel {
                label.removeFromParent()
                farDistanceLabel = nil
            }
        }
    }
