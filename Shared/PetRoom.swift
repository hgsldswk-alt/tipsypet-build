import SwiftUI

struct PetRoom: View {
    let theme: Int
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let width = max(size.width, size.height * 4 / 3)
            let room = Growth.rooms.indices.contains(theme) ? theme : 0
            if let photo = PetImage.load("room_\(room)", pixels: width * displayScale) {
                Image(uiImage: photo)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height, alignment: .bottom)
                    .clipped()
            }
        }
        .accessibilityHidden(true)
    }
}
