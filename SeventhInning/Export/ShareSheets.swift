// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import MessageUI
import SwiftUI
import UniformTypeIdentifiers

/// The system share sheet for files.
struct ActivityView: UIViewControllerRepresentable {
  let items: [URL]

  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: items, applicationActivities: nil)
  }

  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// A Mail compose sheet with the files attached.
struct MailView: UIViewControllerRepresentable {
  @Environment(\.dismiss) private var dismiss
  let recipient: String
  let subject: String
  let body: String
  let attachments: [URL]

  func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

  func makeUIViewController(context: Context) -> MFMailComposeViewController {
    let mail = MFMailComposeViewController()
    mail.mailComposeDelegate = context.coordinator
    if !recipient.isEmpty { mail.setToRecipients([recipient]) }
    mail.setSubject(subject)
    mail.setMessageBody(body, isHTML: false)
    for url in attachments {
      guard let data = try? Data(contentsOf: url) else { continue }
      let type =
        UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
        ?? "application/octet-stream"
      mail.addAttachmentData(data, mimeType: type, fileName: url.lastPathComponent)
    }
    return mail
  }

  func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

  final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
    let dismiss: DismissAction
    init(dismiss: DismissAction) { self.dismiss = dismiss }

    func mailComposeController(
      _ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult,
      error: Error?
    ) {
      dismiss()
    }
  }
}
