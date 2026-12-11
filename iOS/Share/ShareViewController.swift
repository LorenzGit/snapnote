import SwiftUI
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private var hosted: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        preferredContentSize = CGSize(width: 720, height: 760)
        view.backgroundColor = .systemBackground
        show(ProgressView("Opening image…"))
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        guard let provider = items.flatMap({ $0.attachments ?? [] }).first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }) else { fail(MobileImage.Failure.unreadable); return }

        provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] url, _ in
            // The provider owns this URL only for the duration of its callback.
            if let url, let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
                DispatchQueue.main.async { self?.open(data) }
            } else {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
                    if let data {
                        DispatchQueue.main.async { self?.open(data) }
                    } else if provider.canLoadObject(ofClass: UIImage.self) {
                        provider.loadObject(ofClass: UIImage.self) { object, imageError in
                            let bytes = (object as? UIImage)?.pngData()
                            DispatchQueue.main.async {
                                if let bytes { self?.open(bytes) }
                                else { self?.fail(imageError ?? MobileImage.Failure.unreadable) }
                            }
                        }
                    } else {
                        DispatchQueue.main.async { self?.fail(error ?? MobileImage.Failure.unreadable) }
                    }
                }
            }
        }
    }

    private func open(_ data: Data) {
        do {
            let draft = try DraftSession(data: data)
            show(MobileEditor(session: draft, inExtension: true) { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            })
        } catch { fail(error) }
    }
    private func fail(_ error: Error) {
        show(VStack(spacing: 16) {
            Text(error.localizedDescription).multilineTextAlignment(.center)
            Button("Close") { [weak self] in self?.extensionContext?.cancelRequest(withError: error) }
        }.padding())
    }
    private func show<V: View>(_ content: V) {
        hosted?.willMove(toParent: nil)
        hosted?.view.removeFromSuperview()
        hosted?.removeFromParent()
        let host = UIHostingController(rootView: content)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        hosted = host
    }
}
