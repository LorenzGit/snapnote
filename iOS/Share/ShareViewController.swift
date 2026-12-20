import SwiftUI
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private lazy var draft = DraftSession()
    private var request: Progress?
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        preferredContentSize = CGSize(width: 720, height: 760)
        view.backgroundColor = .systemBackground
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        guard let provider = items.flatMap({ $0.attachments ?? [] }).first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }) else { fail(MobileImage.Failure.unreadable); return }

        let type = provider.registeredContentTypes.first { $0.conforms(to: .image) } ?? .image
        request = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { [weak self] url, _ in
            // The provider owns this URL only for the duration of its callback.
            if let url, let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
                self?.prepare { try MobileImage(data: data) }
            } else {
                DispatchQueue.main.async { self?.loadData(from: provider) }
            }
        }

        show(MobileEditor(session: draft, inExtension: true) { [weak self] in self?.close() })
    }

    private func show<V: View>(_ content: V) {
        if let previous = children.first {
            previous.willMove(toParent: nil)
            previous.view.removeFromSuperview()
            previous.removeFromParent()
        }
        let host = UIHostingController(rootView: content)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    private func loadData(from provider: NSItemProvider) {
        guard !finished else { return }
        request = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, error in
            if let data {
                self?.prepare { try MobileImage(data: data) }
            } else {
                DispatchQueue.main.async {
                    guard let self, !self.finished else { return }
                    guard provider.canLoadObject(ofClass: UIImage.self) else {
                        self.fail(error ?? MobileImage.Failure.unreadable)
                        return
                    }
                    self.request = provider.loadObject(ofClass: UIImage.self) { [weak self] object, imageError in
                        self?.prepare {
                            guard let image = object as? UIImage else { throw imageError ?? MobileImage.Failure.unreadable }
                            return try MobileImage(image: image)
                        }
                    }
                }
            }
        }
    }

    private nonisolated func prepare(load: @escaping () throws -> MobileImage) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result(catching: load)
            DispatchQueue.main.async {
                guard let self, !self.finished else { return }
                self.request = nil
                do { self.draft.open(try result.get()) }
                catch { self.fail(error) }
            }
        }
    }

    private func close() {
        guard !finished else { return }
        finished = true
        request?.cancel()
        extensionContext?.completeRequest(returningItems: nil)
    }

    private func fail(_ error: Error) {
        show(VStack(spacing: 16) {
            Text(error.localizedDescription).multilineTextAlignment(.center)
            Button("Close") { [weak self] in self?.extensionContext?.cancelRequest(withError: error) }
        }.padding())
    }
}
