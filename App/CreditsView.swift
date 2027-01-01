import SwiftUI

struct CreditsView: View {
    private let notices = [
        ("MBoard contributors", "MBoard"),
        ("Nara Mini, Htet Myat and CMUdict", "NaraMini"),
        ("Burmese vocabulary", "BurmeseWords-LICENSE"),
        ("ONNX Runtime", "Runtime-LICENSE"),
        ("ONNX Runtime notices", "Runtime-Notices")
    ]

    var body: some View {
        List(notices, id: \.1) { title, file in
            NavigationLink(title) {
                ScrollView {
                    if let url = Bundle.main.url(forResource: file, withExtension: "txt", subdirectory: "Licenses"),
                       let notice = try? String(contentsOf: url, encoding: .utf8) {
                        Text(notice).font(.footnote).burmeseLineSpacing(notice, relativeTo: .footnote)
                            .textSelection(.enabled).padding()
                    }
                }
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            }
        }
        .navigationTitle("Credits and Licenses")
    }
}
