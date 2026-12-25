import Foundation
import QuickLookUI
import UniformTypeIdentifiers

/// Quick Look creates this class by name: see NSExtensionPrincipalClass in Extension-Info.plist.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let url = request.fileURL
        let data = try Data(contentsOf: url)

        let html: String
        var height = 170
        if let summary = try? MIDISummary(data: data) {
            html = PreviewHTML.page(for: summary, fileName: url.lastPathComponent)
            for part in summary.parts { height += part.notes.isEmpty ? 32 : 86 }
        } else {
            html = PreviewHTML.errorPage(fileName: url.lastPathComponent)
        }

        let size = CGSize(width: 760, height: min(height, 800))
        return QLPreviewReply(dataOfContentType: .html, contentSize: size) { reply in
            reply.stringEncoding = .utf8
            return Data(html.utf8)
        }
    }
}
