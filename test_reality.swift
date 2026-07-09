import SwiftUI
import RealityKit

struct TestView: View {
    var body: some View {
        RealityView { content, attachments in
            if let a = attachments.entity(for: "id") {
                content.add(a)
            }
        } update: { content, attachments in
            
        } attachments: {
            Attachment(id: "id") {
                Text("Hi")
            }
        }
    }
}
