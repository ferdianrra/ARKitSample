//
//  ContentView.swift
//  trialAR
//

import SwiftUI
import RealityKit
import Combine

struct ContentView: View {
    @StateObject private var manager = ARGameManager()
    @State private var scanPulse = false
    
    var body: some View {
        ZStack {
            // MARK: - AR RealityKit View
            RealityView { content in
                // 1. Camera Anchor for distance tracking
                let camAnchor = AnchorEntity(.camera)
                content.add(camAnchor)
                manager.cameraAnchor = camAnchor
                
                // 2. Portal Anchor (automatically detects a horizontal plane/floor in the real world)
                let pAnchor = AnchorEntity(.plane(.horizontal, classification: .any, minimumBounds: SIMD2<Float>(0.4, 0.4)))
                content.add(pAnchor)
                manager.portalAnchor = pAnchor
                
                // Create Portal visual (disabled initially during scanning)
                let sphereMesh = MeshResource.generateSphere(radius: 0.12)
                let portalMaterial = SimpleMaterial(color: .init(red: 0.0, green: 0.8, blue: 1.0, alpha: 0.8), roughness: 0.1, isMetallic: false)
                let portalModel = ModelEntity(mesh: sphereMesh, materials: [portalMaterial])
                portalModel.isEnabled = false // Hidden at first
                
                // Portal Core
                let coreMesh = MeshResource.generateSphere(radius: 0.06)
                let coreMaterial = SimpleMaterial(color: .white, roughness: 0.0, isMetallic: false)
                let coreModel = ModelEntity(mesh: coreMesh, materials: [coreMaterial])
                portalModel.addChild(coreModel)
                
                pAnchor.addChild(portalModel)
                manager.portalEntity = portalModel
                
                // Setup 2D Emoji Foods via Code (Since attachments aren't fully supported on iOS)
                Task { @MainActor in
                    manager.setupFoodEntities()
                }
                
                // 3. Subscribe to Scene Updates (frame loop)
                manager.updateSubscription = content.subscribe(to: SceneEvents.Update.self) { event in
                    manager.updateFrame(deltaTime: Float(event.deltaTime))
                }
                
                // 4. Enable camera passthrough and tracking
                content.camera = .spatialTracking
                
            } update: { content in
                // React to state changes if needed
            }
            .edgesIgnoringSafeArea(.all)
            .onAppear {
                // Plane detection is handled in ARGameManager updateFrame
            }
            .onTapGesture {
                if manager.gameState == .portalActive {
                    manager.activatePortalWithoutContent()
                } else if manager.gameState == .animalActive {
                    manager.toggleAnimalSize()
                }
            }
            .gesture(
                RotationGesture()
                    .onChanged { value in
                        if manager.gameState == .animalActive {
                            manager.updateAnimalRotation(angle: Float(-value.radians))
                        }
                    }
                    .onEnded { _ in
                        if manager.gameState == .animalActive {
                            manager.commitAnimalRotation()
                        }
                    }
            )
            
            // MARK: - HUD UI Overlay
            VStack {
                // Header HUD
                headerHUD
                
                Spacer()
                
                // Center Guide (Distance / Compass)
                if manager.gameState == .searchingDot || manager.gameState == .portalActive {
                    centerPortalGuide
                }
                
                Spacer()
                
                // Bottom HUD Panel
                bottomHUDPanel
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 15)
            
            // MARK: - Infographic Overlay
            if manager.isNearAnimal && manager.gameState == .animalActive {
                VStack {
                    Spacer()
                    
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "info.circle.fill")
                                .foregroundColor(.blue)
                            Text("Fakta Menarik")
                                .font(.headline)
                                .foregroundColor(.white)
                        }
                        
                        Text(manager.animalInfo)
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding()
                    .background(Color.black.opacity(0.75))
                    .cornerRadius(16)
                    .padding(.horizontal, 30)
                    .padding(.bottom, 220) // Give space for bottom HUD
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.spring(), value: manager.isNearAnimal)
                }
            }
            
            // Sparkle / Celebration Banner Overlay
            if manager.showCelebration {
                celebrationOverlay
            }
        }
    }
    
    // MARK: - Subviews
    
    private var headerHUD: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("AR PORTAL GAME")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.3), radius: 2, x: 0, y: 1)
                
                HStack(spacing: 6) {
                    Circle()
                        .fill(manager.gameState == .animalActive ? Color.green : Color.blue)
                        .frame(width: 8, height: 8)
                        .opacity(scanPulse ? 1.0 : 0.3)
                        .onAppear {
                            withAnimation(Animation.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                                scanPulse = true
                            }
                        }
                    
                    Text(manager.gameState.rawValue)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(.white.opacity(0.9))
                }
            }
            
            Spacer()
            
            // Status/Feedback Box
            Text(manager.feedbackMessage)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Material.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                        )
                )
                .frame(maxWidth: 200)
                .multilineTextAlignment(.trailing)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.black.opacity(0.3))
                .blur(radius: 0.5)
        )
        .padding(.top, 40)
    }
    
    private var centerPortalGuide: some View {
        VStack(spacing: 12) {
            ZStack {
                // Outer tracking circle
                Circle()
                    .stroke(manager.gameState == .portalActive ? Color.green.opacity(0.6) : Color.cyan.opacity(0.4), lineWidth: 3)
                    .frame(width: 140, height: 140)
                    .scaleEffect(manager.gameState == .portalActive ? 1.1 : 1.0)
                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: manager.gameState)
                
                // Target dot
                Circle()
                    .fill(manager.gameState == .portalActive ? Color.green : Color.cyan)
                    .frame(width: 20, height: 20)
                    .shadow(color: manager.gameState == .portalActive ? .green : .cyan, radius: 10)
                
                // Pulse waves
                Circle()
                    .stroke(manager.gameState == .portalActive ? Color.green : Color.cyan, lineWidth: 1)
                    .frame(width: 80, height: 80)
                    .scaleEffect(scanPulse ? 1.6 : 1.0)
                    .opacity(scanPulse ? 0.0 : 0.8)
                
                VStack {
                    Text(String(format: "%.2fm", manager.distanceToPortal))
                        .font(.system(size: 22, weight: .black, design: .monospaced))
                        .foregroundColor(.white)
                        .shadow(color: .black, radius: 2)
                    
                    Text("JARAK")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundColor(.white.opacity(0.7))
                }
            }
            
            Text(manager.gameState == .portalActive ? "SENTUH LAYAR / TEKAN BUTTON AKTIFKAN" : "MENDEKAT KE ARAH PORTAL")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(manager.gameState == .portalActive ? .green : .white.opacity(0.8))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.4).cornerRadius(8))
        }
    }
    
    private var bottomHUDPanel: some View {
        VStack(spacing: 15) {
            if manager.gameState == .scanning {
                // START GAME PORTAL PLACE BUTTON
                Button(action: {
                    // Turn on portal entity
                    manager.portalEntity?.isEnabled = true
                    manager.gameState = .searchingDot
                    manager.setFeedback("Portal energi terdeteksi! Cari dan dekati portal tersebut.")
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                        Text("TEMUKAN PORTAL ENERGI")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(LinearGradient(gradient: Gradient(colors: [Color.yellow, Color.orange]), startPoint: .topLeading, endPoint: .bottomTrailing))
                            .shadow(color: .orange.opacity(0.4), radius: 8, y: 4)
                    )
                }
                .padding(.bottom, 20)
                
            } else if manager.gameState == .searchingDot || manager.gameState == .portalActive {
                // ACTIVATE PORTAL BUTTON
                Button(action: {
                    manager.activatePortalWithoutContent()
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                        Text("AKTIFKAN PORTAL HEWAN")
                            .font(.system(size: 16, weight: .black, design: .rounded))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(manager.gameState == .portalActive ? Color.green : Color.gray)
                            .shadow(color: manager.gameState == .portalActive ? .green.opacity(0.4) : .clear, radius: 10, y: 4)
                    )
                }
                .disabled(manager.gameState != .portalActive)
                .padding(.bottom, 20)
                
            } else if manager.gameState == .animalActive {
                // ANIMAL INTERACTIVE HUD PANEL
                VStack(spacing: 15) {
                    // Animal Card details
                    VStack(spacing: 12) {
                        HStack {
                            Image(systemName: "pawprint.fill")
                                .font(.title2)
                                .foregroundColor(.yellow)
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text(manager.currentAnimalName.uppercased())
                                    .font(.system(size: 18, weight: .black, design: .rounded))
                                    .foregroundColor(.white)
                                
                                Text("Hewan AR Interaktif")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.7))
                            }
                            
                            Spacer()
                            
                            // Happiness Progress
                            VStack(alignment: .trailing, spacing: 4) {
                                HStack(spacing: 4) {
                                    Image(systemName: "heart.fill")
                                        .foregroundColor(.red)
                                        .scaleEffect(scanPulse ? 1.2 : 1.0)
                                    Text("\(manager.happiness)%")
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                }
                                
                                ProgressView(value: Double(manager.happiness), total: 100.0)
                                    .progressViewStyle(LinearProgressViewStyle(tint: .red))
                                    .frame(width: 80)
                            }
                        }
                        
                        // Animal Slider
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("Ganti Hewan:")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundColor(.white.opacity(0.8))
                                Spacer()
                                Text(manager.animalModels[manager.currentAnimalIndex].capitalized)
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundColor(.yellow)
                            }
                            
                            Slider(value: Binding(
                                get: { Double(manager.currentAnimalIndex) },
                                set: { newValue in
                                    let rounded = Int(round(newValue))
                                    if rounded != manager.currentAnimalIndex {
                                        manager.currentAnimalIndex = rounded
                                        manager.changeAnimal(to: rounded)
                                    }
                                }
                            ), in: 0...Double(max(0, manager.animalModels.count - 1)), step: 1)
                            .accentColor(.yellow)
                        }
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.08).cornerRadius(12))
                    
                    // Buttons bar
                    HStack(spacing: 12) {
                        // FEED BUTTON
                        Button(action: {
                            manager.feedAnimal()
                        }) {
                            VStack(spacing: 6) {
                                Image(systemName: "apple.gourmet")
                                    .font(.system(size: 20))
                                Text("Kasih Makan")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.red.opacity(0.7))
                            .cornerRadius(12)
                        }
                        
                        // PET BUTTON
                        Button(action: {
                            manager.petAnimal()
                        }) {
                            VStack(spacing: 6) {
                                Image(systemName: "hand.wave.fill")
                                    .font(.system(size: 20))
                                Text("Elus Hewan")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.yellow.opacity(0.7))
                            .cornerRadius(12)
                        }
                        
                        // BATHE BUTTON
                        Button(action: {
                            manager.batheAnimal()
                        }) {
                            VStack(spacing: 6) {
                                Image(systemName: "bubbles.and.sparkles.fill")
                                    .font(.system(size: 20))
                                Text("Mandikan")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.blue.opacity(0.7))
                            .cornerRadius(12)
                        }
                        
                        // ANATOMY BUTTON
                        Button(action: {
                            manager.isAnatomyEnabled.toggle()
                        }) {
                            VStack(spacing: 6) {
                                Image(systemName: manager.isAnatomyEnabled ? "eye.slash.fill" : "eye.fill")
                                    .font(.system(size: 20))
                                Text("Anatomi")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(manager.isAnatomyEnabled ? Color.green.opacity(0.7) : Color.purple.opacity(0.7))
                            .cornerRadius(12)
                        }
                        
                        // RESET/NEXT BUTTON
                        Button(action: {
                            if let portalAnchor = manager.portalAnchor, let scene = portalAnchor.parent {
                                // Clear existing scene content using custom manager reset
                                if let customScene = manager.cameraAnchor?.parent {
                                    // Set up scene cleanup via manager helper
                                }
                            }
                            // We can trigger reset
                            // Let's implement clean reset helper on the manager that doesn't need content
                            manager.resetGameWithoutContent()
                        }) {
                            VStack(spacing: 6) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 20))
                                Text("Hewan Lain")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.15))
                            .cornerRadius(12)
                        }
                    }
                }
                .padding(15)
                .background(
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Material.thinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 20)
                                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                        )
                )
                .padding(.bottom, 20)
            }
        }
    }
    
    private var celebrationOverlay: some View {
        VStack {
            Image(systemName: "sparkles")
                .font(.system(size: 50))
                .foregroundColor(.yellow)
                .scaleEffect(scanPulse ? 1.2 : 0.9)
            
            Text("HEWAN BARU MUNCUL!")
                .font(.system(size: 24, weight: .black, design: .rounded))
                .foregroundColor(.white)
                .shadow(color: .orange, radius: 4)
            
            Text("Selamat bermain dengan \(manager.currentAnimalName.capitalized) Anda!")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.9))
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color.black.opacity(0.75))
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(LinearGradient(gradient: Gradient(colors: [.yellow, .orange]), startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2)
                )
        )
        .transition(.scale.combined(with: .opacity))
        .animation(.spring(), value: manager.showCelebration)
    }
}



#Preview {
    ContentView()
}
