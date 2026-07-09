//
//  ARGameManager.swift
//  trialAR
//

import SwiftUI
import RealityKit
import Combine

class ARGameManager: ObservableObject {
    @Published var gameState: ARGameState = .scanning
    @Published var currentAnimalName: String = ""
    @Published var currentAnimalIndex: Int = 0
    @Published var distanceToPortal: Float = 0.0
    @Published var happiness: Int = 50
    @Published var feedbackMessage: String = "Pindai area datar untuk menaruh portal."
    @Published var showCelebration: Bool = false
    
    // List of available USDZ models in the bundle
    let animalModels = ["cat", "calf", "merak", "zebra"]
    
    // Base scales for each animal to keep them proportional and realistic
    let animalScales: [String: Float] = [
        "cat": 0.004,
        "calf": 0.007,
        "merak": 0.008,
        "zebra": 0.004
    ]
    
    // RealityKit Entities
    var cameraAnchor: AnchorEntity?
    var portalAnchor: AnchorEntity?
    var animalAnchor: AnchorEntity?
    
    var portalEntity: ModelEntity?
    var animalEntity: Entity?
    var updateSubscription: EventSubscription?
    
    // Animation properties
    private var portalPulseTime: Float = 0.0
    private var isSpawningAnimal = false
    
    // Rotation properties
    var baseRotation: simd_quatf = .init(angle: 0, axis: [0, 1, 0])
    
    // For feedback notifications
    private var feedbackTimer: Timer?
    
    // New Food logic
    enum FoodType: String, CaseIterable {
        case apple = "apple"
        case leaf = "leaf"
        case pineapple = "pineapple"
        
        var emoji: String {
            switch self {
            case .apple: return "🍏"
            case .leaf: return "🌿"
            case .pineapple: return "🍍"
            }
        }
    }
    
    let animalPreferences: [String: FoodType] = [
        "cat": .apple,
        "calf": .leaf,
        "merak": .pineapple,
        "zebra": .leaf
    ]
    
    var foodEntities: [String: Entity] = [:]
    
    struct SpawnedFood {
        let type: FoodType
        let anchor: AnchorEntity
    }
    var activeFoods: [SpawnedFood] = []

    // Particle/Flying Object state
    struct ActiveFlyingObject {
        let entity: Entity
        var progress: Float // 0.0 to 1.0
        let startPos: SIMD3<Float>
        let targetPos: SIMD3<Float>
        let type: ActionType
    }
    
    struct ActiveParticle {
        let entity: Entity
        var age: Float // in seconds
        let lifetime: Float
        var velocity: SIMD3<Float>
    }
    
    enum ActionType {
        case feed(FoodType)
        case pet
        case bathe
    }
    
    // MARK: - Infographic & Anatomy States
    @Published var isNearAnimal: Bool = false
    @Published var animalInfo: String = ""
    @Published var heldFood: FoodType? = nil
    @Published var isAnatomyEnabled: Bool = false {
        didSet {
            toggleAnatomyLabels(isEnabled: isAnatomyEnabled)
        }
    }
    
    private var anatomyLabels: [ModelEntity] = []
    
    private var flyingObjects: [ActiveFlyingObject] = []
    private var particles: [ActiveParticle] = []
    private var farDistanceLabel: ModelEntity?
    
    // Audio synthesizer for cute interaction beeps/tones
    private let soundSynth = SoundFeedbackHelper()
    
    init() {
        // Start in scanning mode
        self.gameState = .scanning
    }
    
    @MainActor
    func setupFoodEntities() {
        let apple = createEmojiEntity(emoji: "🍏")
        let leaf = createEmojiEntity(emoji: "🌿")
        let pineapple = createEmojiEntity(emoji: "🍍")
        
        self.foodEntities = [
            FoodType.apple.rawValue: apple,
            FoodType.leaf.rawValue: leaf,
            FoodType.pineapple.rawValue: pineapple
        ]
    }
    
    @MainActor
    private func createEmojiEntity(emoji: String) -> ModelEntity {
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
    
    func setFeedback(_ message: String) {
        DispatchQueue.main.async {
            self.feedbackMessage = message
        }
        
        feedbackTimer?.invalidate()
        feedbackTimer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: false) { _ in
            DispatchQueue.main.async {
                self.updateDefaultFeedback()
            }
        }
    }
    
    private func updateDefaultFeedback() {
        switch self.gameState {
        case .scanning:
            self.feedbackMessage = "Arahkan kamera ke lantai dan gerakkan HP perlahan..."
        case .searchingDot:
            self.feedbackMessage = String(format: "Dekati portal energi! Jarak Anda: %.1fm", self.distanceToPortal)
        case .portalActive:
            self.feedbackMessage = "Portal siap! Sentuh portal untuk membukanya!"
        case .animalActive:
            self.feedbackMessage = "Hewan \(self.currentAnimalName.capitalized) sedang bermain di depan Anda."
        }
    }
    

    
    // Main frame update loop (subscribed from RealityView)
    func updateFrame(deltaTime: Float) {
        if gameState == .scanning {
            if let portal = portalAnchor, portal.isAnchored {
                DispatchQueue.main.async {
                    self.gameState = .searchingDot
                    self.portalEntity?.isEnabled = true
                    self.updateDefaultFeedback()
                }
            }
        }
        
        // 1. Update distance calculations
        updateProximity()
        
        // 2. Portal pulsing animation
        if gameState == .searchingDot || gameState == .portalActive {
            portalPulseTime += deltaTime
            let pulseScale = 1.0 + 0.15 * sin(portalPulseTime * 5.0)
            portalEntity?.scale = [pulseScale, pulseScale, pulseScale]
            
            // Rotate the core for a swirling energy effect
            if let core = portalEntity?.children.first {
                core.orientation *= simd_quatf(angle: deltaTime * 2.0, axis: [0, 1, 0])
            }
        }
        
        // 3. Flying objects animation (feeding, petting)
        updateFlyingObjects(deltaTime: deltaTime)
        
        // 4. Custom particle systems update
        updateParticles(deltaTime: deltaTime)
        
        // 5. Check proximity to animal for infographic
        if let cam = cameraAnchor {
            checkAnimalProximity(camPos: cam.position(relativeTo: nil))
        }
        
        // 6. Check food proximity
        checkFoodProximity()
    }
    
    private func updateProximity() {
        guard let cam = cameraAnchor, let portal = portalAnchor else { return }
        
        // Get absolute positions in world space
        let camPos = cam.position(relativeTo: nil)
        let portalPos = portal.position(relativeTo: nil)
        
        // Calculate Euclidean distance
        let dist = distance(camPos, portalPos)
        
        // Update Far Distance Label if animal is spawned
        if gameState == .animalActive {
            Task { @MainActor in
                self.updateFarDistanceLabel(distance: dist)
            }
        }
        
        DispatchQueue.main.async {
            self.distanceToPortal = dist
            
            // Auto transition states based on proximity
            if self.gameState == .searchingDot && dist < 0.5 {
                self.gameState = .portalActive
                self.updateDefaultFeedback()
                self.soundSynth.playTone(frequency: 523.25, duration: 0.1) // C5 beep
            } else if self.gameState == .portalActive && dist >= 0.5 {
                self.gameState = .searchingDot
                self.updateDefaultFeedback()
            }
        }
    }
    

    
    // User triggered interactions from HUD
    func feedAnimal() {
        guard gameState == .animalActive, let cam = cameraAnchor else { return }
        
        // Clean up previous
        for food in activeFoods {
            food.anchor.removeFromParent()
        }
        activeFoods.removeAll()
        
        for (_, entity) in foodEntities {
            entity.removeFromParent()
        }
        
        let types: [FoodType] = [.apple, .leaf, .pineapple]
        let camPos = cam.position(relativeTo: nil)
        
        for type in types {
            guard let foodEntity = foodEntities[type.rawValue] else { continue }
            
            let angle = Float.random(in: 0...(2 * .pi))
            let distance = Float.random(in: 1.0...2.0) // 1 to 2 meters away
            
            let xOffset = cos(angle) * distance
            let zOffset = sin(angle) * distance
            let yOffset: Float = -1.2 // Force to floor level
            
            let spawnPos = camPos + SIMD3<Float>(xOffset, yOffset, zOffset)
            
            let anchor = AnchorEntity(world: spawnPos)
            anchor.addChild(foodEntity)
            
            portalAnchor?.parent?.addChild(anchor)
            
            activeFoods.append(SpawnedFood(type: type, anchor: anchor))
        }
        
        setFeedback("Kumpulkan makanan! Cari 🍏, 🌿, atau 🍍 di sekitarmu.")
        soundSynth.playTone(frequency: 523.25, duration: 0.2) // Notification beep
    }
    
    private func checkFoodProximity() {
        guard !activeFoods.isEmpty, let cam = cameraAnchor else { return }
        
        let camPos = cam.position(relativeTo: nil)
        
        for (index, food) in activeFoods.enumerated() {
            let foodPos = food.anchor.position(relativeTo: nil)
            let dist = distance(camPos, foodPos)
            
            if dist < 0.8 { // Within 80cm
                // Picked up!
                let pickedType = food.type
                let pickedAnchor = food.anchor
                
                // Remove other foods
                for otherFood in activeFoods where otherFood.anchor != pickedAnchor {
                    otherFood.anchor.removeFromParent()
                }
                activeFoods.removeAll()
                
                // Keep it in hand instead of throwing it!
                DispatchQueue.main.async {
                    self.heldFood = pickedType
                }
                
                pickedAnchor.removeFromParent()
                
                soundSynth.playTone(frequency: 523.25, duration: 0.1) // Pickup sound
                setFeedback("Kamu mengambil \(pickedType.emoji)! Dekati hewan untuk memberinya makan.")
                break
            }
        }
    }
    
    private func feedHeldFoodToAnimal() {
        guard let held = heldFood, let animal = animalEntity, let cam = cameraAnchor else { return }
        self.heldFood = nil
        
        let startPos = cam.position(relativeTo: nil) + [0, -0.2, -0.5] // Spawn slightly in front of camera
        let targetPos = animal.position(relativeTo: nil) + [0, 0.15, 0]
        
        // Spawn the emoji mesh to throw it
        guard let foodMeshEntity = foodEntities[held.rawValue]?.clone(recursive: true) else { return }
        
        let throwAnchor = AnchorEntity(world: startPos)
        throwAnchor.addChild(foodMeshEntity)
        portalAnchor?.parent?.addChild(throwAnchor)
        
        let flyingObj = ActiveFlyingObject(entity: throwAnchor, progress: 0.0, startPos: startPos, targetPos: targetPos, type: .feed(held))
        flyingObjects.append(flyingObj)
        
        soundSynth.playTone(frequency: 587.33, duration: 0.15) // D5 throw sound
        setFeedback("Memberikan \(held.emoji) ke \(currentAnimalName.capitalized)...")
    }
    
    private func throwFoodToAnimal(foodAnchor: AnchorEntity, type: FoodType) {
        guard let animal = animalEntity else { return }
        
        let startPos = foodAnchor.position(relativeTo: nil)
        let targetPos = animal.position(relativeTo: nil) + [0, 0.15, 0]
        
        // Extract the UI attachment entity from the anchor to throw it
        guard let foodEntity = foodAnchor.children.first else { return }
        
        // Add to main portal anchor so it stays relative to world
        let throwAnchor = AnchorEntity(world: startPos)
        throwAnchor.addChild(foodEntity)
        portalAnchor?.parent?.addChild(throwAnchor)
        foodAnchor.removeFromParent() // Cleanup old anchor
        
        let flyingObj = ActiveFlyingObject(entity: throwAnchor, progress: 0.0, startPos: startPos, targetPos: targetPos, type: .feed(type))
        flyingObjects.append(flyingObj)
        
        soundSynth.playTone(frequency: 587.33, duration: 0.15) // D5 throw sound
        setFeedback("Memberikan \(type.emoji) ke \(currentAnimalName.capitalized)...")
    }
    
    func petAnimal() {
        guard gameState == .animalActive, let cam = cameraAnchor, let animal = animalEntity else { return }
        
        let startPos = cam.position(relativeTo: nil)
        let targetPos = animal.position(relativeTo: nil) + [0, 0.2, 0]
        
        // Create star entity
        let starMesh = MeshResource.generateBox(size: 0.04)
        let starMaterial = SimpleMaterial(color: .yellow, roughness: 0.1, isMetallic: true)
        let starEntity = ModelEntity(mesh: starMesh, materials: [starMaterial])
        
        let starAnchor = AnchorEntity(world: startPos)
        starAnchor.addChild(starEntity)
        animal.parent?.parent?.addChild(starAnchor)
        
        let flyingObj = ActiveFlyingObject(entity: starAnchor, progress: 0.0, startPos: startPos, targetPos: targetPos, type: .pet)
        flyingObjects.append(flyingObj)
        
        soundSynth.playTone(frequency: 659.25, duration: 0.1) // E5 tap sound
        setFeedback("Mengelus \(currentAnimalName.capitalized)...")
    }
    
    func batheAnimal() {
        guard gameState == .animalActive, let cam = cameraAnchor, let animal = animalEntity else { return }
        
        let startPos = cam.position(relativeTo: nil)
        let targetPos = animal.position(relativeTo: nil) + [0, 0.1, 0]
        
        // Create water bubble
        let bubbleMesh = MeshResource.generateSphere(radius: 0.04)
        let bubbleMaterial = SimpleMaterial(color: .init(red: 0.5, green: 0.8, blue: 1.0, alpha: 0.5), roughness: 0.05, isMetallic: false)
        let bubbleEntity = ModelEntity(mesh: bubbleMesh, materials: [bubbleMaterial])
        
        let bubbleAnchor = AnchorEntity(world: startPos)
        bubbleAnchor.addChild(bubbleEntity)
        animal.parent?.parent?.addChild(bubbleAnchor)
        
        let flyingObj = ActiveFlyingObject(entity: bubbleAnchor, progress: 0.0, startPos: startPos, targetPos: targetPos, type: .bathe)
        flyingObjects.append(flyingObj)
        
        soundSynth.playTone(frequency: 783.99, duration: 0.2) // G5 bubble sound
        setFeedback("Memandikan \(currentAnimalName.capitalized)...")
    }
    
    // Updates trajectories of flying objects thrown from camera to the animal
    private func updateFlyingObjects(deltaTime: Float) {
        var remainingObjects: [ActiveFlyingObject] = []
        
        for var obj in flyingObjects {
            obj.progress += deltaTime * 1.5 // Flying takes ~0.66s
            
            if obj.progress >= 1.0 {
                // Object has reached the animal! Play splash effects
                let remove = handleImpact(type: obj.type, at: obj.targetPos, entity: obj.entity)
                if remove {
                    obj.entity.removeFromParent()
                }
            } else {
                // Parabole trajectory arching up slightly in the middle
                let heightArc = Float(sin(obj.progress * .pi)) * 0.15
                let nextPos = mix(obj.startPos, obj.targetPos, t: obj.progress) + [0, heightArc, 0]
                obj.entity.position = nextPos
                
                remainingObjects.append(obj)
            }
        }
        
        self.flyingObjects = remainingObjects
    }
    
    private func handleImpact(type: ActionType, at position: SIMD3<Float>, entity: Entity) -> Bool {
        soundSynth.playTone(frequency: 880, duration: 0.1) // High ping on impact
        
        switch type {
        case .feed(let foodType):
            let pref = animalPreferences[currentAnimalName]
            if foodType == pref {
                spawnBurstParticles(at: position, color: .green, count: 12)
                triggerAnimalBounce()
                
                DispatchQueue.main.async {
                    self.happiness = min(self.happiness + 15, 100)
                    self.setFeedback("Hewan Anda menyukai \(foodType.emoji)! (+15 Kebahagiaan)")
                }
                return true
            } else {
                spawnBurstParticles(at: position, color: .gray, count: 5)
                triggerAnimalReject(foodEntity: entity)
                
                DispatchQueue.main.async {
                    self.happiness = max(self.happiness - 5, 0)
                    self.setFeedback("Hewan menolak \(foodType.emoji). (-5 Kebahagiaan)")
                }
                return false
            }
            
        case .pet:
            spawnBurstParticles(at: position, color: .yellow, count: 12)
            triggerAnimalHop()
            
            DispatchQueue.main.async {
                self.happiness = min(self.happiness + 10, 100)
                self.setFeedback("Hewan merasa nyaman dielus! (+10 Kebahagiaan)")
            }
            return true
            
        case .bathe:
            spawnBurstParticles(at: position, color: .cyan, count: 15)
            triggerAnimalSpin()
            
            DispatchQueue.main.async {
                self.happiness = min(self.happiness + 5, 100)
                self.setFeedback("Hewan Anda segar kembali! (+5 Kebahagiaan)")
            }
            return true
        }
    }
    
    private func triggerAnimalReject(foodEntity: Entity) {
        guard let animal = animalEntity else { return }
        
        // 1. Shake head animation
        var elapsed: Float = 0.0
        let duration: Float = 0.5
        let startOrientation = animal.orientation
        
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            elapsed += 0.02
            if elapsed >= duration {
                timer.invalidate()
                animal.orientation = startOrientation
            } else {
                let progress = elapsed / duration
                let angle = Float(sin(progress * .pi * 6)) * 0.3 // Shake
                animal.orientation = startOrientation * simd_quatf(angle: angle, axis: [0, 1, 0])
            }
        }
        
        // 2. Bounce food away
        let startPos = foodEntity.position(relativeTo: nil)
        let camPos = cameraAnchor?.position(relativeTo: nil) ?? [0,0,0]
        let directionAway = simd_normalize(camPos - startPos)
        let endPos = startPos + directionAway * 0.5 + [0, -0.3, 0]
        
        var bounceElapsed: Float = 0.0
        let bounceDuration: Float = 0.6
        
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            bounceElapsed += 0.02
            if bounceElapsed >= bounceDuration {
                timer.invalidate()
                foodEntity.removeFromParent()
            } else {
                let p = bounceElapsed / bounceDuration
                let height = Float(sin(p * .pi)) * 0.3
                foodEntity.position = self.mix(startPos, endPos, t: p) + [0, height, 0]
            }
        }
    }
    
    // CUSTOM 3D ANIMATION EFFECTS ON ANIMAL ENTITY
    
    private func triggerAnimalBounce() {
        guard let animal = animalEntity else { return }
        let targetScale = animalScales[currentAnimalName] ?? 0.3
        
        var elapsed: Float = 0.0
        let duration: Float = 0.4
        
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            elapsed += 0.02
            if elapsed >= duration {
                timer.invalidate()
                animal.scale = [targetScale, targetScale, targetScale]
            } else {
                let progress = elapsed / duration
                // bounce equation relative to targetScale
                let scaleVal = (1.0 + Float(sin(progress * .pi * 2)) * 0.15) * targetScale
                animal.scale = [scaleVal, targetScale / (scaleVal / targetScale * 0.95), scaleVal] // Maintain volume look
            }
        }
    }
    
    private func triggerAnimalHop() {
        guard let animal = animalEntity else { return }
        
        var elapsed: Float = 0.0
        let duration: Float = 0.5
        let startY = animal.position.y
        
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            elapsed += 0.02
            if elapsed >= duration {
                timer.invalidate()
                var finalPos = animal.position
                finalPos.y = startY
                animal.position = finalPos
            } else {
                let progress = elapsed / duration
                let height = Float(sin(progress * .pi)) * 0.15 // Hop 15cm high
                var newPos = animal.position
                newPos.y = startY + height
                animal.position = newPos
            }
        }
    }
    
    private func triggerAnimalSpin() {
        guard let animal = animalEntity else { return }
        
        var elapsed: Float = 0.0
        let duration: Float = 0.6
        let startOrientation = animal.orientation
        
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            elapsed += 0.02
            if elapsed >= duration {
                timer.invalidate()
                animal.orientation = startOrientation
            } else {
                let progress = elapsed / duration
                let angle = progress * .pi * 2.0 // Full 360 spin
                animal.orientation = startOrientation * simd_quatf(angle: angle, axis: [0, 1, 0])
            }
        }
    }
    
    // CUSTOM 3D PARTICLE SYSTEMS
    
    private func spawnBurstParticles(at position: SIMD3<Float>, color: UIColor, count: Int) {
        guard let anchor = animalAnchor else { return }
        
        for _ in 0..<count {
            // Generate tiny sphere/box as a particle
            let size = Float.random(in: 0.008...0.02)
            let isBox = Bool.random()
            
            let mesh = isBox ? MeshResource.generateBox(size: size) : MeshResource.generateSphere(radius: size / 2)
            let material = SimpleMaterial(color: color, roughness: 0.5, isMetallic: false)
            let particleEntity = ModelEntity(mesh: mesh, materials: [material])
            
            // Random local offsets
            let pAnchor = AnchorEntity(world: position)
            pAnchor.addChild(particleEntity)
            anchor.parent?.addChild(pAnchor) // Add to main scene
            
            // Random direction velocity
            let vx = Float.random(in: -0.4...0.4)
            let vy = Float.random(in: 0.2...0.8) // Shoot upwards
            let vz = Float.random(in: -0.4...0.4)
            
            let activeParticle = ActiveParticle(
                entity: pAnchor,
                age: 0.0,
                lifetime: Float.random(in: 0.6...1.2),
                velocity: [vx, vy, vz]
            )
            particles.append(activeParticle)
        }
    }
    
    private func updateParticles(deltaTime: Float) {
        var remainingParticles: [ActiveParticle] = []
        
        for var p in particles {
            p.age += deltaTime
            
            if p.age >= p.lifetime {
                p.entity.removeFromParent()
            } else {
                // Apply velocity and gravity
                p.velocity.y -= deltaTime * 0.5 // Gravity effect
                p.entity.position += p.velocity * deltaTime
                
                // Spin particles
                if let child = p.entity.children.first {
                    child.orientation *= simd_quatf(angle: deltaTime * 8.0, axis: [1, 1, 1])
                    
                    // Fade/Scale out
                    let lifePercent = p.age / p.lifetime
                    let curScale = 1.0 - lifePercent
                    child.scale = [curScale, curScale, curScale]
                }
                
                remainingParticles.append(p)
            }
        }
        
        self.particles = remainingParticles
    }
    
    // Linear Interpolation Helper
    private func mix(_ start: SIMD3<Float>, _ end: SIMD3<Float>, t: Float) -> SIMD3<Float> {
        return start + (end - start) * t
    }
    
    // MARK: - PORTAL & ANIMAL MANAGEMENT WITHOUT EXPLICIT CONTENT REFERENCE
    
    func activatePortalWithoutContent() {
        guard let pAnchor = portalAnchor, let parentScene = pAnchor.parent else { return }
        
        isSpawningAnimal = true
        soundSynth.playCelebration()
        
        // Spawn 3D particles at the portal's position
        spawnBurstParticles(at: pAnchor.position(relativeTo: nil), color: .cyan, count: 20)
        
        // Animate the portal scaling up rapidly then disappearing
        var scaleTimer: Float = 0.0
        let scaleDuration: Float = 0.5
        
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            scaleTimer += 0.02
            if scaleTimer >= scaleDuration {
                timer.invalidate()
                self.portalEntity?.isEnabled = false
                
                // Freeze the dynamic plane anchor into a static world anchor to prevent drifting!
                let staticTransform = pAnchor.transformMatrix(relativeTo: nil)
                let staticAnchor = AnchorEntity(world: staticTransform)
                parentScene.addChild(staticAnchor)
                
                // Move portal visual to the new anchor (just in case)
                if let portalModel = self.portalEntity {
                    staticAnchor.addChild(portalModel)
                }
                
                // Remove the dynamic plane anchor
                pAnchor.removeFromParent()
                self.portalAnchor = staticAnchor
                
                // Spawn random animal by adding it directly to a new anchor in the parent scene
                self.spawnRandomAnimalWithoutContent(parentScene: parentScene)
            } else {
                let progress = scaleTimer / scaleDuration
                let curScale = (1.0 - progress) * 1.5 + progress * 4.0
                self.portalEntity?.scale = [curScale, curScale, curScale]
            }
        }
    }
    
    private func spawnRandomAnimalWithoutContent(parentScene: Entity) {
        let randomIndex = Int.random(in: 0..<animalModels.count)
        self.currentAnimalIndex = randomIndex
        let animalName = animalModels[randomIndex]
        
        guard let pAnchor = portalAnchor else {
            setFeedback("Portal tidak ditemukan.")
            isSpawningAnimal = false
            return
        }
        
        spawnAnimal(name: animalName, on: pAnchor)
    }
    
    func changeAnimal(to index: Int) {
        guard gameState == .animalActive else { return }
        guard index >= 0 && index < animalModels.count else { return }
        
        let newAnimalName = animalModels[index]
        if newAnimalName == currentAnimalName { return } // Same animal
        
        // Remove current animal
        animalEntity?.removeFromParent()
        animalEntity = nil
        
        self.currentAnimalName = newAnimalName
        self.currentAnimalIndex = index
        
        // Spawn the new one
        if let pAnchor = portalAnchor {
            spawnAnimal(name: newAnimalName, on: pAnchor)
        }
    }
    
    func toggleAnimalSize() {
        guard let animal = animalEntity else { return }
        guard let baseScale = animalScales[currentAnimalName] else { return }
        
        let currentScale = animal.scale.x
        let targetScale: Float
        
        // Cycle through 100%, 60%, 30%
        if currentScale >= baseScale * 0.9 {
            targetScale = baseScale * 0.6
        } else if currentScale >= baseScale * 0.5 {
            targetScale = baseScale * 0.3
        } else {
            targetScale = baseScale
        }
        
        let percentage = Int((targetScale / baseScale) * 100)
        
        setFeedback("Ukuran menjadi \(percentage)% dari aslinya")
        soundSynth.playTone(frequency: targetScale > currentScale ? 550 : 440, duration: 0.1) // Feedback sound
        
        var elapsed: Float = 0.0
        let duration: Float = 0.3
        
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            elapsed += 0.02
            if elapsed >= duration {
                timer.invalidate()
                animal.scale = [targetScale, targetScale, targetScale]
                // Refresh labels if they exist to match new scale
                DispatchQueue.main.async {
                    if self.isAnatomyEnabled {
                        self.toggleAnatomyLabels(isEnabled: false)
                        self.toggleAnatomyLabels(isEnabled: true)
                    }
                }
            } else {
                let progress = elapsed / duration
                let scaleVal = currentScale + (targetScale - currentScale) * progress
                animal.scale = [scaleVal, scaleVal, scaleVal]
            }
        }
    }
    
    func updateAnimalRotation(angle: Float) {
        guard let animal = animalEntity else { return }
        // Rotate around Y axis relative to the initial rotation
        let additionalRotation = simd_quatf(angle: angle, axis: [0, 1, 0])
        animal.orientation = additionalRotation * baseRotation
    }
    
    func commitAnimalRotation() {
        if let animal = animalEntity {
            baseRotation = animal.orientation
        }
    }
    
    private func spawnAnimal(name animalName: String, on pAnchor: AnchorEntity) {
        guard let loadedAnimal = try? Entity.load(named: animalName) else {
            setFeedback("Gagal memuat model 3D: \(animalName)")
            isSpawningAnimal = false
            return
        }
        
        let targetScale = animalScales[animalName] ?? 0.05
        
        // Add animal directly to the existing portal anchor
        loadedAnimal.scale = [0, 0, 0]
        
        // Generate collision shapes so it can be tapped
        loadedAnimal.generateCollisionShapes(recursive: true)
        loadedAnimal.components.set(InputTargetComponent())
        
        pAnchor.addChild(loadedAnimal)
        self.animalEntity = loadedAnimal
        
        // Play animations if available
        if let animation = loadedAnimal.availableAnimations.first {
            loadedAnimal.playAnimation(animation.repeat())
        }
        
        // Look at camera in local anchor space, but ONLY rotate horizontally!
        if let cam = cameraAnchor {
            var camPosInAnchorSpace = cam.position(relativeTo: pAnchor)
            // Force Y to be 0 so the animal does not pitch up or down!
            camPosInAnchorSpace.y = 0
            loadedAnimal.look(at: camPosInAnchorSpace, from: [0, 0, 0], relativeTo: pAnchor)
        }
        
        // Save as base rotation for manual gesture rotations later
        self.baseRotation = loadedAnimal.orientation
        
        isSpawningAnimal = false
        self.gameState = .animalActive
        
        // Scale up transition
        var animTimer: Float = 0.0
        let animDuration: Float = 0.8
        
        Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            animTimer += 0.02
            if animTimer >= animDuration {
                timer.invalidate()
                loadedAnimal.scale = [targetScale, targetScale, targetScale]
                
                DispatchQueue.main.async {
                    self.currentAnimalName = animalName
                    self.gameState = .animalActive
                    self.happiness = 50
                    self.updateDefaultFeedback()
                    self.isSpawningAnimal = false
                    self.showCelebration = true
                }
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    self.showCelebration = false
                }
            } else {
                let progress = animTimer / animDuration
                let bounceScale = Float(sin(progress * .pi / 2)) * targetScale
                loadedAnimal.scale = [bounceScale, bounceScale, bounceScale]
            }
        }
    }
    
    func resetGameWithoutContent() {
        soundSynth.playTone(frequency: 349.23, duration: 0.2) // F4 reset tone
        
        // Clean up all children of portalAnchor except the portal visual core
        if let pAnchor = portalAnchor {
            for child in pAnchor.children {
                if child != portalEntity {
                    child.removeFromParent()
                }
            }
        }
        
        animalEntity = nil
        
        // Disable portalEntity visual
        portalEntity?.isEnabled = false
        // Reset portal scale to original
        portalEntity?.scale = [1.0, 1.0, 1.0]
        
        // Clear items
        for obj in flyingObjects {
            obj.entity.removeFromParent()
        }
        flyingObjects.removeAll()
        
        for food in activeFoods {
            food.anchor.removeFromParent()
        }
        activeFoods.removeAll()
        
        for (_, entity) in foodEntities {
            entity.removeFromParent()
        }
        
        for p in particles {
            p.entity.removeFromParent()
        }
        particles.removeAll()
        
        DispatchQueue.main.async {
            self.gameState = .scanning
            self.currentAnimalName = ""
            self.distanceToPortal = 0.0
            self.happiness = 50
            self.updateDefaultFeedback()
        }
    }
    // MARK: - Proximity Infographic
    func checkAnimalProximity(camPos: SIMD3<Float>) {
        guard gameState == .animalActive, let animal = animalEntity else {
            if isNearAnimal {
                DispatchQueue.main.async { self.isNearAnimal = false }
            }
            return
        }
        
        let dist = distance(camPos, animal.position(relativeTo: nil))
        let threshold: Float = 1.0 // 1 meter
        
        if dist < threshold && !isNearAnimal {
            DispatchQueue.main.async { 
                self.isNearAnimal = true 
                if self.heldFood != nil {
                    self.feedHeldFoodToAnimal()
                }
            }
        } else if dist >= threshold && isNearAnimal {
            DispatchQueue.main.async { self.isNearAnimal = false }
        }
    }
    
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
            
            let invScale = 1.0 / animal.scale.x
            
            let name = currentAnimalName.capitalized
            farDistanceLabel?.removeFromParent()
            
            let label = createTextEntity(text: "\(name) - \(String(format: "%.1f", distance))m")
            // Scale text down relative to animal's huge inverse scale to look normal
            let worldScale: Float = 2.0
            label.scale = [worldScale * invScale, worldScale * invScale, worldScale * invScale]
            label.position = [0, 1.2 * invScale, 0]
            animal.addChild(label)
            farDistanceLabel = label
        } else {
            if let label = farDistanceLabel {
                label.removeFromParent()
                farDistanceLabel = nil
            }
        }
    }
    
    // MARK: - Anatomy Labels
    @MainActor
    func toggleAnatomyLabels(isEnabled: Bool) {
        guard let animal = animalEntity else { return }
        
        if isEnabled {
            let parts = [
                ("Kepala", SIMD3<Float>(0, 0.4, 0.3)),
                ("Badan", SIMD3<Float>(0, 0.2, 0.0)),
                ("Kaki", SIMD3<Float>(0, -0.2, 0.1)),
                ("Ekor", SIMD3<Float>(0, 0.3, -0.4))
            ]
            
            // Calculate inverse scale to compensate for the animal's tiny scale (e.g. 0.03)
            let invScale = 1.0 / animal.scale.x
            
            for part in parts {
                let entity = createTextEntity(text: part.0)
                // Multiply position by invScale so it appears at the correct absolute distance
                entity.position = part.1 * invScale
                // Restore actual size by scaling up
                let worldScale: Float = 1.0
                entity.scale = [worldScale * invScale, worldScale * invScale, worldScale * invScale]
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
}

// MARK: - SOUND HELPER
// A lightweight AudioSynthesizer using standard AVFoundation AVSystem tones
// to ensure no resource dependencies are needed and compiles anywhere!
import AVFoundation

class SoundFeedbackHelper {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var isAudioSetupSuccessful = false
    private var audioFormat: AVAudioFormat?
    
    init() {
        // Safe AVAudioSession setup
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, options: .mixWithOthers)
            try session.setActive(true)
            
            // Create a standard format (44.1kHz, 1 channel / mono)
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100.0, channels: 1) else {
                return
            }
            self.audioFormat = format
            
            engine.attach(playerNode)
            
            // Connect player node using the explicit mono format
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
            
            try engine.start()
            isAudioSetupSuccessful = true
        } catch {
            print("Audio Engine setup failed: \(error)")
        }
    }
    
    func playTone(frequency: Double, duration: Double) {
        guard isAudioSetupSuccessful, let format = audioFormat else { return }
        
        let sampleRate = 44100.0
        let totalSamples = Int(sampleRate * duration)
        
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalSamples)) else {
            return
        }
        buffer.frameLength = AVAudioFrameCount(totalSamples)
        
        if let channels = buffer.floatChannelData?[0] {
            for i in 0..<totalSamples {
                let t = Double(i) / sampleRate
                // Simple sine wave tone with safe volume level
                channels[i] = Float(sin(2.0 * .pi * frequency * t) * 0.12)
            }
        }
        
        playerNode.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        playerNode.play()
    }
    
    func playCelebration() {
        guard isAudioSetupSuccessful else { return }
        
        // Play an arpeggio chord
        let notes = [523.25, 659.25, 783.99, 1046.50] // C5, E5, G5, C6
        for (index, note) in notes.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.12) {
                self.playTone(frequency: note, duration: 0.15)
            }
        }
    }
}
