import SwiftUI
import PhotosUI
import UIKit
import ImageIO
import AVFoundation
import PocketPeekCore

private struct ScanDraft: Codable { var image: Data; var result: ScanResult? }
struct ScanView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var owner = ""
    @State private var consent = false
    @State private var picker: PhotosPickerItem?
    @State private var cameraAllowed = false
    @State private var checkedCamera = false
    @State private var retaking = false
    @State private var preparing = false
    @StateObject private var shutter = ReceiptShutter()
    @Environment(\.scenePhase) private var scenePhase
    @State private var image: Data?
    @State private var result: ScanResult?
    @State private var scanning = false
    @State private var error: String?
    @State private var request: Task<Void, Never>?
    @State private var showReview = false
    @State private var requestID = UUID()
    var body: some View {
        Group {
            if owner.isEmpty {
                ProgressView()
            } else if consent {
                acceptedScan
            } else {
                receiptSetup
            }
        }
        .navigationTitle(consent ? store.text("Scan receipt", "ပြေစာဖတ်မည်") : store.text("AI setup", "AI ပြင်ဆင်မှု"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { cancelRequest(); dismiss() } label: {
                    Label(store.text("Close", "ပိတ်မည်"), systemImage: "xmark")
                }
            }
        }
        .navigationDestination(isPresented: $showReview) { if let result { DraftReviewView(entries: result.entries, source: .scan, owner: owner, receipt: result, image: image, onSaved: { self.result = nil; self.image = nil; showReview = false; dismiss() }) } }
        .task {
            guard owner.isEmpty, let id = store.session?.user.id else { return }; owner = id; consent = store.consent("scan", owner: id)
            if let restored = store.loadDraft(ScanDraft.self, owner: id, key: "scan") { image = restored.image; result = restored.result }
        }
        .task(id: consent) {
            guard consent, image == nil, !checkedCamera else { return }
            await openCamera()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, checkedCamera {
                cameraAllowed = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
            }
        }
        .onChange(of: picker) { _, item in
            guard let item else { return }
            cancelRequest()
            preparing = true
            let current = requestID
            request = Task {
                defer { if requestID == current { preparing = false }; picker = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw APIError.invalidResponse }
                    async let preparation = prepareReceiptImage(data)
                    let prepared = try await preparation
                    guard !Task.isCancelled, requestID == current, store.session?.user.id == owner else { return }
                    image = prepared; retaking = false; preparing = false; result = nil; persist(); scan()
                } catch { if requestID == current, !Task.isCancelled { self.error = error.localizedDescription } }
            }
        }
        .onDisappear { cancelRequest() }
    }
    private var receiptSetup: some View {
        AISetupView(icon: "PocketReceipt",
                    title: store.text("Set up receipt scanning", "ပြေစာဖတ်ရန် ပြင်ဆင်မည်"),
                    summary: store.text("Scan a receipt or KPay screenshot, then review the entries before saving.", "ပြေစာ သို့မဟုတ် KPay ပုံကို ဖတ်ပြီး မသိမ်းမီ စာရင်းမူကြမ်းများကို စစ်ဆေးပါ။")) {
            SetupDetail(icon: "photo", title: store.text("What gets shared", "ပေးပို့မည့် အချက်အလက်"),
                        detail: store.text("When you take or choose a photo, Pocket Peek sends it, payment details and category names to OpenAI or Anthropic to make draft entries.", "ဓာတ်ပုံရိုက်သည့်အခါ သို့မဟုတ် ရွေးချယ်သည့်အခါ Pocket Peek က ထိုပုံ၊ ငွေပေးချေမှုအသေးစိတ်နဲ့ အမျိုးအစားအမည်တွေကို OpenAI သို့မဟုတ် Anthropic ဆီပို့ပြီး စာရင်းမူကြမ်းဖန်တီးပါမယ်။"))
            SetupDetail(icon: "hand.raised", title: store.text("Data retention", "အချက်အလက် သိမ်းဆည်းမှု"),
                        detail: store.text("Providers may keep inputs and outputs for safety or legal reasons, normally up to 30 days with exceptions.", "လုံခြုံရေး သို့မဟုတ် ဥပဒေအရ ဝန်ဆောင်မှုပေးသူများက ပေးပို့ထားတဲ့ အချက်အလက်နဲ့ ရလဒ်များကို ပုံမှန် ရက် ၃၀ အထိ သို့မဟုတ် ခြွင်းချက်အရ ပိုကြာစွာ သိမ်းဆည်းနိုင်ပါတယ်။"))
        } actions: {
            Button(store.text("Allow receipt scanning", "ပြေစာဖတ်ရန် ခွင့်ပြုမည်")) {
                guard store.session?.user.id == owner else { return }
                store.setConsent("scan", owner: owner, allowed: true)
                consent = true
            }.buttonStyle(PeekButtonStyle()).accessibilityIdentifier("scan-allow")
            NavigationLink { TransactionEditor() } label: {
                Text(store.text("Enter it myself", "ကိုယ်တိုင်ထည့်မည်")).frame(maxWidth: .infinity, minHeight: 44)
            }.accessibilityHint(store.text("Enter an entry without sending a photo.", "ဓာတ်ပုံမပို့ဘဲ ကိုယ်တိုင်စာရင်းထည့်နိုင်ပါတယ်။"))
        }
    }

    private var showingCamera: Bool { (image == nil || retaking) && !scanning && !preparing }
    private var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    private var photoPicker: some View {
        let title = store.text("Choose photo", "ဓာတ်ပုံရွေးမည်")
        return PhotosPicker(selection: $picker, matching: .images) {
            Label(title, systemImage: "photo.on.rectangle")
                .frame(minHeight: 44)
        }
        .accessibilityLabel(store.text("Choose a photo for AI", "ဖတ်ရန်ဓာတ်ပုံရွေးမည်"))
    }

    @ViewBuilder private var acceptedScan: some View {
        if showingCamera, hasCamera, cameraAllowed {
            VStack(alignment: .leading, spacing: 12) {
                Text(store.text("Scan a receipt", "ပြေစာဖတ်မည်"))
                    .font(store.journalFont(.largeTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
                CameraCapture(shutter: shutter) { captured in
                    if let captured { prepare(captured) }
                }
                .overlay {
                    Image(systemName: "viewfinder")
                        .resizable().aspectRatio(contentMode: .fit)
                        .padding(40).foregroundStyle(Color(hex: 0xBFE6D1)).allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .accessibilityHidden(true)
                if let error { NoticeView(message: error) }
                Text(store.text("Center one receipt in the frame", "ပြေစာတစ်စောင်ကို ဘောင်အလယ်မှာထားပါ"))
                    .font(.subheadline).foregroundStyle(.secondary)
                ZStack {
                    HStack { photoPicker.labelStyle(.iconOnly); Spacer() }
                    Button { shutter.capture() } label: {
                        Circle().fill(.white).padding(7).overlay { Circle().strokeBorder(PeekTheme.sage, lineWidth: 3) }
                            .frame(width: 66, height: 66)
                    }.buttonStyle(.plain).accessibilityLabel(store.text("Take photo", "ဓာတ်ပုံရိုက်မည်"))
                        .disabled(shutter.busy)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
            .background(Color(hex: 0x191A1D)).environment(\.colorScheme, .dark)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(scanTitle).font(store.journalFont(.largeTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
                    if let image, !retaking {
                        CapturedPhoto(data: image, label: store.text("Selected receipt", "ရွေးထားသောပြေစာ"))
                    }
                    if preparing || scanning {
                        ProgressView(store.text("Reading your photo…", "ဓာတ်ပုံဖတ်နေပါသည်…"))
                        Text(store.text("This may take a minute.", "တစ်မိနစ်ခန့် ကြာနိုင်ပါတယ်။")).foregroundStyle(PeekTheme.muted)
                    } else if let result, !retaking, result.kind == "unknown" || result.entries.isEmpty {
                        NoticeView(message: result.kind == "unknown" ? unknownMessage(result) :
                                    store.text("No entries found. Try a clearer photo or enter it manually.", "စာရင်းမတွေ့ပါ။ ပိုရှင်းတဲ့ပုံကို သုံးပါ သို့မဟုတ် ကိုယ်တိုင်ထည့်ပါ။"))
                    } else if image == nil || retaking {
                        Text(store.text("Choose a clear photo of one receipt or a KPay screenshot.", "ပြေစာတစ်စောင်၏ ရှင်းလင်းသောပုံ သို့မဟုတ် KPay ပုံရွေးပါ။"))
                            .foregroundStyle(PeekTheme.muted)
                        if hasCamera, checkedCamera, !cameraAllowed, let url = URL(string: UIApplication.openSettingsURLString) {
                            Link(store.text("Open iPhone Settings", "iPhone ဆက်တင်ဖွင့်မည်"), destination: url)
                        }
                    }
                    if let error { NoticeView(message: error) }
                }
                .frame(maxWidth: 580, alignment: .leading).padding(20).frame(maxWidth: .infinity)
            }
            .background(PeekTheme.ground)
            .safeAreaInset(edge: .bottom) { scanActions }
        }
    }

    private var scanTitle: String {
        if preparing || scanning { return store.text("Reading your photo", "ဓာတ်ပုံဖတ်နေသည်") }
        if image != nil, !retaking, let result, result.kind == "unknown" || result.entries.isEmpty {
            return store.text("Check your photo", "ဓာတ်ပုံစစ်ပါ")
        }
        if showingCamera, hasCamera, checkedCamera, !cameraAllowed { return store.text("Camera access is off", "ကင်မရာခွင့်ပြုချက် ပိတ်ထားသည်") }
        return store.text("Scan a receipt", "ပြေစာဖတ်မည်")
    }

    @ViewBuilder private var scanActions: some View {
        CaptureActionBar {
            if preparing || scanning {
                Button(store.text("Cancel scan", "ဖတ်ခြင်းရပ်မည်")) { cancelRequest() }.buttonStyle(CaptureSecondaryStyle())
            } else {
                if let result, !retaking, result.kind != "unknown", !result.entries.isEmpty {
                    Button(store.text("Review entries", "စာရင်းစစ်ဆေးမည်")) { showReview = true }.buttonStyle(PeekButtonStyle())
                }
                photoPicker.buttonStyle(CaptureSecondaryStyle())
                if image != nil, !retaking {
                    HStack {
                        if hasCamera {
                            Button(store.text("Retake photo", "ဓာတ်ပုံပြန်ရိုက်မည်")) {
                                retaking = true; error = nil
                                Task { await openCamera() }
                            }
                        }
                        Spacer()
                        Button(store.text("Read again", "ပြန်ဖတ်မည်")) { scan() }
                    }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
                NavigationLink { TransactionEditor() } label: {
                    Text(store.text("Enter it myself", "ကိုယ်တိုင်ထည့်မည်")).frame(minHeight: 44)
                }
            }
        }
    }

    private func prepare(_ captured: UIImage) {
        cancelRequest()
        preparing = true
        let current = requestID
        request = Task {
            defer { if current == requestID { preparing = false } }
            do {
                guard let data = captured.jpegData(compressionQuality: 1) else { throw APIError.invalidResponse }
                async let preparation = prepareReceiptImage(data)
                let prepared = try await preparation
                guard !Task.isCancelled, requestID == current, store.session?.user.id == owner else { return }
                image = prepared; retaking = false; preparing = false; result = nil; persist(); scan()
            } catch { if requestID == current, !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    private func scan() {
        guard !store.isDemo else { error = store.text("Sign in to your account to scan receipts. Demo mode makes no server calls.", "ပြေစာဖတ်ရန် သင့်အကောင့်နဲ့ ဝင်ပါ။ ဒီမိုက ဆာဗာကို မခေါ်ပါ။"); return }
        guard !scanning, consent, let image, let grant = store.session, grant.user.id == owner else { return }
        requestID = UUID(); let current = requestID
        scanning = true; error = nil; result = nil; persist()
        request = Task {
            defer { if requestID == current { scanning = false } }
            do {
                let response = try await store.api.scan(token: grant.token, image: image)
                guard !Task.isCancelled, requestID == current, store.session?.user.id == owner else { return }
                result = response; persist()
                if response.kind != "unknown", !response.entries.isEmpty { showReview = true }
            } catch {
                if !Task.isCancelled, requestID == current { self.error = error.localizedDescription }
            }
        }
    }
    private func cancelRequest() { requestID = UUID(); request?.cancel(); scanning = false; preparing = false }
    private func openCamera() async {
        guard hasCamera else { return }
        let allowed: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
        default: allowed = false
        }
        guard store.session?.user.id == owner else { return }
        checkedCamera = true
        cameraAllowed = allowed
    }
    private func persist() { if let image { store.saveDraft(ScanDraft(image: image, result: result), owner: owner, key: "scan") } }
    private func unknownMessage(_ result: ScanResult) -> String {
        switch result.reason {
        case "foreign_currency": return store.text("This photo uses \(result.currency ?? "another currency"). It cannot be saved as kyat.", "ဒီဓာတ်ပုံက ကျပ်ငွေမဟုတ်လို့ သိမ်းမရပါ။")
        case "multiple": return store.text("Use one receipt per photo.", "တစ်ပုံမှာ ပြေစာတစ်စောင်ပဲ ထည့်ပါ။")
        case "unsupported": return store.text("Use a receipt or a supported KPay screen.", "ပြေစာ သို့မဟုတ် KPay ပုံသုံးပါ။")
        case "not_money": return store.text("No receipt or payment found in this photo.", "ဒီပုံမှာ ပြေစာ သို့မဟုတ် ငွေလွှဲစာရင်း မတွေ့ပါ။")
        default: return store.text("The photo is unclear. Try a well-lit photo with the full receipt visible.", "ပုံမရှင်းပါ။ ပြေစာတစ်ခုလုံးကို အလင်းကောင်းကောင်းနဲ့ ပြန်ရိုက်ပါ။")
        }
    }
}
struct AISetupView<Details: View, Actions: View>: View {
    @EnvironmentObject private var store: AppStore
    let icon: String
    let title: String
    let summary: String
    @ViewBuilder let details: Details
    @ViewBuilder let actions: Actions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Image(icon).resizable().scaledToFit().padding(12).frame(width: 56, height: 56)
                        .background(PeekTheme.sage, in: RoundedRectangle(cornerRadius: 16)).accessibilityHidden(true)
                    Text(title).font(store.journalFont(.largeTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(summary).foregroundStyle(PeekTheme.muted).fixedSize(horizontal: false, vertical: true)
                }
                details
            }
            .padding(20).frame(maxWidth: 580, alignment: .leading).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { CaptureActionBar { actions } }
        .background(PeekTheme.ground)
    }
}

private struct SetupDetail: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 15) {
            Image(systemName: icon).font(.title3.weight(.medium)).foregroundStyle(PeekTheme.accent)
                .frame(width: 42, height: 42).background(PeekTheme.wash, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }
}
private final class ReceiptShutter: ObservableObject {
    weak var camera: UIImagePickerController?
    @Published var busy = false
    func capture() {
        guard let camera, !busy else { return }
        busy = true
        camera.takePicture()
    }
}

private struct CameraCapture: UIViewControllerRepresentable {
    let shutter: ReceiptShutter
    let completion: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(shutter: shutter, completion: completion) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.showsCameraControls = false
        picker.delegate = context.coordinator
        shutter.camera = picker
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let shutter: ReceiptShutter
        let completion: (UIImage?) -> Void
        init(shutter: ReceiptShutter, completion: @escaping (UIImage?) -> Void) {
            self.shutter = shutter; self.completion = completion
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            shutter.busy = false; completion(nil)
        }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            shutter.busy = false; completion(info[.originalImage] as? UIImage)
        }
    }
}

private struct CapturedPhoto: View {
    let data: Data
    let label: String
    @State private var photo: UIImage?
    var body: some View {
        Group {
            if let photo { Image(uiImage: photo).resizable().scaledToFit().accessibilityLabel(label) }
            else { ProgressView() }
        }
        .padding(14).frame(maxWidth: .infinity).frame(height: 240)
        .background(PeekTheme.wash, in: RoundedRectangle(cornerRadius: 20))
        .task(id: data) { photo = UIImage(data: data) }
    }
}

struct CaptureActionBar<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 8) { content }
            .frame(maxWidth: 580).padding(.horizontal, 20).padding(.vertical, 8)
            .frame(maxWidth: .infinity).background(PeekTheme.ground)
    }
}

struct CaptureSecondaryStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold)).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(PeekTheme.accent)
            .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 15))
            .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(PeekTheme.line) }
            .opacity(!enabled || configuration.isPressed ? 0.6 : 1)
    }
}
/// ImageIO downsamples before decoding, applies EXIF orientation, and strips location metadata.
func prepareReceiptImage(_ data: Data) throws -> Data {
    try Task.checkCancellation()
    guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 2000, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { throw APIError.invalidResponse }
    let oriented = UIImage(cgImage: image)
    for quality in [0.9, 0.8, 0.7, 0.6] {
        try Task.checkCancellation()
        if let jpeg = oriented.jpegData(compressionQuality: quality), jpeg.count <= 3 * 1024 * 1024 { return jpeg }
    }
    throw ScanImageError.tooLarge
}
private enum ScanImageError: LocalizedError { case tooLarge; var errorDescription: String? { "This photo is too large. Crop it to one receipt and try again." } }
