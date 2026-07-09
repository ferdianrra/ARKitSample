import SwiftUI
import RealityKit

struct TestView: View {
    var body: some View {
        RealityView { content in
            if let a = content.attachments.entity(for: "id") {
                content.add(a)
            }
        } update: { content in
            
        } attachments: {
            RealityViewAttachment(id: "id") {
                Text("Hi")
            }
        }
    }
}
