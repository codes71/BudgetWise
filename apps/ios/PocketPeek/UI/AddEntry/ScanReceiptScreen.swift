import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import PocketPeekCore

/// 13 Scan receipt: take or choose a photo, send it for reading after consent, then review the draft entries.
///
/// The photo and its result are kept as the `scan` draft, so a scan survives leaving the screen.
struct ScanReceiptScreen: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.addEntryActions) private var flow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var owner = ""
    @State private var consent = false
    @State private var picker: PhotosPickerItem?
    @State private var cameraAllowed = false
    @State private var checkedCamera = false
    @State private var retaking = false
    @State private var preparing = false
    @StateObject private var shutter = ReceiptShutter()
    @State private var image: Data?
    @State private var result: ScanResult?
    @State private var scanning = false
    @State private var error: String?
    @State private var request: Task<Void, Never>?
    @State private var showReview = false
    @State private var showEditor = false
    @State private var pendingReplacement: Replacement?
    @State private var showReplacementConfirmation = false
    @State private var requestID = UUID()
    @State private var flashOn = false
    @State private var capturedCount = 0

    private let forced = AddEntryForced.state(for: "scan")
    private static let night = Color(hex: 0x101512)
    private static let well = Color(hex: 0x1B221E)

    private enum Replacement {
        case retake, readAgain, photo(Data)
    }

    private var showingCamera: Bool { (image == nil || retaking) && !scanning && !preparing }
    private var hasCamera: Bool {
        if forced == "denied" || forced == "camera" { return true }
        return UIImagePickerController.isSourceTypeAvailable(.camera)
    }
    private var liveCamera: Bool { showingCamera && hasCamera && cameraAllowed }
    private var busy: Bool { preparing || scanning }
    private var reviewableResult: ScanResult? {
        guard let result, canReview(result) else { return nil }
        return result
    }
    private var goodResult: ScanResult? { retaking ? nil : reviewableResult }
    private var badResult: ScanResult? {
        guard let result, !retaking, image != nil, !canReview(result) else { return nil }
        return result
    }

    var body: some View {
        Group {
            if owner.isEmpty {
                ProgressView().tint(PP.Color.forest).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ppSheetNavBar(store.text("Scan receipt", "ပြေစာဖတ်မည်"), cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"), onCancel: close)
            } else if consent {
                scanner
            } else {
                consentPage
            }
        }
        .navigationDestination(isPresented: $showReview) {
            if let result {
                ReviewDraftContent(original: result.entries, source: .scan, owner: owner, receipt: result, image: image,
                                   onSaved: { self.result = nil; self.image = nil; showReview = false; close() },
                                   onRetake: { showReview = false; retake() })
            }
        }
        .navigationDestination(isPresented: $showEditor) { EntryEditorScreen() }
        .confirmationDialog(store.text("Replace this review?", "ဒီစစ်ဆေးမှုကို အစားထိုးမလား"),
                            isPresented: $showReplacementConfirmation, titleVisibility: .visible) {
            if let pendingReplacement {
                Button(store.text("Continue", "ဆက်လုပ်မည်"), role: .destructive) { replace(pendingReplacement) }
            }
            Button(store.text("Keep current review", "လက်ရှိ စစ်ဆေးမှုကို ထားမည်"), role: .cancel) {}
        } message: {
            Text(store.text("A successful new scan will replace your corrections.",
                            "ဓာတ်ပုံအသစ်ကို ဖတ်နိုင်ပါက ပြင်ထားသည့် စာရင်းများကို အစားထိုးပါမည်။"))
        }
        .onChange(of: showReplacementConfirmation) { _, visible in
            if !visible { pendingReplacement = nil }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: capturedCount)
        .task { load() }
        .task(id: consent) {
            guard consent, image == nil, !checkedCamera, forced == nil else { return }
            await openCamera()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, checkedCamera, forced == nil {
                cameraAllowed = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
            }
        }
        .onChange(of: picker) { _, item in
            guard let item else { return }
            cancelRequest()
            preparing = true
            error = nil
            let current = requestID
            request = Task {
                defer { if requestID == current { preparing = false }; picker = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw APIError.invalidResponse }
                    async let preparation = prepareReceiptImage(data)
                    let prepared = try await preparation
                    guard !Task.isCancelled, requestID == current, store.session?.user.id == owner else { return }
                    preparing = false
                    requestReplacement(.photo(prepared))
                } catch { if requestID == current, !Task.isCancelled { self.error = error.localizedDescription } }
            }
        }
        .onChange(of: store.session?.user.id) { _, _ in close() }
        .onDisappear { if !showReview { cancelRequest() } }
    }

    // MARK: Consent

    private var consentPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PP.Space.xxl) {
                VStack(alignment: .leading, spacing: PP.Space.m) {
                    Image(systemName: "doc.text.viewfinder")
                        .font(.system(size: 26, weight: .regular))
                        .foregroundStyle(PP.Color.forest)
                        .frame(width: 56, height: 56)
                        .background(PP.Color.mint, in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
                        .accessibilityHidden(true)
                    Text(store.text("Set up receipt scanning", "ပြေစာဖတ်ရန် ပြင်ဆင်မည်"))
                        .ppText(.largeTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(store.text("Scan a receipt or KPay screenshot, then review the entries before saving.", "ပြေစာ သို့မဟုတ် KPay ပုံကို ဖတ်ပြီး မသိမ်းမီ စာရင်းမူကြမ်းများကို စစ်ဆေးပါ။"))
                        .ppText(.body, color: PP.Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                PPCard(verticalPadding: PP.Space.s) {
                    detail("photo", title: store.text("What gets shared", "ပေးပို့မည့် အချက်အလက်"),
                           text: store.text("When you take or choose a photo, Pocket Peek sends it, payment details and category names to OpenAI or Anthropic to make draft entries.", "ဓာတ်ပုံရိုက်သည့်အခါ သို့မဟုတ် ရွေးချယ်သည့်အခါ Pocket Peek က ထိုပုံ၊ ငွေပေးချေမှုအသေးစိတ်နဲ့ အမျိုးအစားအမည်တွေကို OpenAI သို့မဟုတ် Anthropic ဆီပို့ပြီး စာရင်းမူကြမ်းဖန်တီးပါမယ်။"))
                    PPDivider()
                    detail("hand.raised", title: store.text("Data retention", "အချက်အလက် သိမ်းဆည်းမှု"),
                           text: store.text("Providers may keep inputs and outputs for safety or legal reasons, normally up to 30 days with exceptions.", "လုံခြုံရေး သို့မဟုတ် ဥပဒေအရ ဝန်ဆောင်မှုပေးသူများက ပေးပို့ထားတဲ့ အချက်အလက်နဲ့ ရလဒ်များကို ပုံမှန် ရက် ၃၀ အထိ သို့မဟုတ် ခြွင်းချက်အရ ပိုကြာစွာ သိမ်းဆည်းနိုင်ပါတယ်။"))
                }
            }
            .padding(.horizontal, PP.Space.screen)
            .padding(.top, PP.Space.l)
            .ppScrollBottomPadding()
        }
        .ppBottomBar {
            VStack(spacing: PP.Space.xs) {
                PrimaryButton(store.text("Allow receipt scanning", "ပြေစာဖတ်ရန် ခွင့်ပြုမည်")) {
                    guard store.session?.user.id == owner else { return }
                    if forced == nil { store.setConsent("scan", owner: owner, allowed: true) }
                    consent = true
                }
                .accessibilityIdentifier("scan-allow")
                TextButton(store.text("Enter it myself", "ကိုယ်တိုင်ထည့်မည်"), action: typeInstead)
                    .frame(minHeight: 48)
                    .accessibilityHint(store.text("Enter an entry without sending a photo.", "ဓာတ်ပုံမပို့ဘဲ ကိုယ်တိုင်စာရင်းထည့်နိုင်ပါတယ်။"))
            }
        }
        .ppSheetNavBar(store.text("AI setup", "AI ပြင်ဆင်မှု"), cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"), onCancel: close)
    }

    private func detail(_ symbol: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: PP.Space.m) {
            CategoryIconTile(systemImage: symbol)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).ppText(.bodyStrong)
                Text(text).ppText(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, PP.Space.m)
        .accessibilityElement(children: .combine)
    }

    // MARK: Scanner (dark)

    private var scanner: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    Text(hint)
                        .ppText(.secondary, color: .white)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, PP.Space.xxl)
                        .padding(.top, 12)
                        .padding(.bottom, 16)
                    viewport
                        .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? 220 : 280, maxHeight: .infinity)
                        .background(Self.well, in: RoundedRectangle(cornerRadius: PP.Radius.card, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: PP.Radius.card, style: .continuous))
                        .padding(.horizontal, PP.Space.screen)
                    status
                    controls
                }
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { darkBar }
        .background(Self.night.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .interactiveDismissDisabled(busy)
    }

    private var hint: String {
        if busy { return store.text("This may take a minute.", "တစ်မိနစ်ခန့် ကြာနိုင်ပါတယ်။") }
        if image != nil, !retaking { return store.text("Check the photo, then review the entries.", "ဓာတ်ပုံကိုစစ်ပြီး စာရင်းများကို စစ်ဆေးပါ။") }
        if liveCamera || forced == "camera" { return store.text("Fit the whole receipt in the frame", "ပြေစာတစ်စောင်လုံးကို ဘောင်ထဲထည့်ပါ") }
        return store.text("Choose a clear photo of one receipt or a KPay screenshot.", "ပြေစာတစ်စောင်၏ ရှင်းလင်းသောပုံ သို့မဟုတ် KPay ပုံရွေးပါ။")
    }

    private var darkBar: some View {
        ZStack {
            Text(store.text("Scan receipt", "ပြေစာဖတ်မည်"))
                .ppText(.bodyStrong, color: .white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 60)
                .accessibilityAddTraits(.isHeader)
            HStack {
                darkCircle("xmark", label: store.text("Close", "ပိတ်မည်"), action: close)
                Spacer(minLength: 8)
                if liveCamera || forced == "camera", forced == "camera" || UIImagePickerController.isFlashAvailable(for: .rear) {
                    darkCircle(flashOn ? "bolt.fill" : "bolt.slash", label: store.text("Flash", "ဖလက်ရှ်")) {
                        flashOn.toggle()
                        shutter.camera?.cameraFlashMode = flashOn ? .on : .off
                    }
                    .accessibilityValue(flashOn ? store.text("On", "ဖွင့်ထားသည်") : store.text("Off", "ပိတ်ထားသည်"))
                }
            }
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .frame(minHeight: PP.Size.navBar)
        .frame(maxWidth: .infinity)
        .background(Self.night)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func darkCircle(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: PP.Size.touch, height: PP.Size.touch)
                .background(Color.white.opacity(0.14), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Viewport

    @ViewBuilder private var viewport: some View {
        if let image, !retaking {
            ReceiptPhoto(data: image, label: store.text("Selected receipt", "ရွေးထားသောပြေစာ"))
                .padding(PP.Space.m)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { if busy { Self.night.opacity(0.45) } }
        } else if preparing {
            ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if forced == "camera" {
            Color.clear.overlay { ScanBrackets() }
        } else if liveCamera {
            CameraCapture(shutter: shutter) { captured in
                if let captured { capturedCount += 1; prepare(captured) }
            }
            .overlay { ScanBrackets().allowsHitTesting(false) }
            .accessibilityHidden(true)
        } else if hasCamera, checkedCamera, !cameraAllowed {
            viewportMessage("camera.fill", title: store.text("Camera access is off", "ကင်မရာခွင့်ပြုချက် ပိတ်ထားသည်"),
                            text: store.text("Allow camera access in Settings to take a photo, or choose a photo instead.",
                                             "ဓာတ်ပုံရိုက်ရန် ဆက်တင်တွင် ကင်မရာကို ခွင့်ပြုပါ။ ဓာတ်ပုံရွေးလည်း ရပါတယ်။"),
                            actionTitle: store.text("Open iPhone Settings", "iPhone ဆက်တင်ဖွင့်မည်")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        } else if !hasCamera {
            viewportMessage("camera.fill", title: store.text("Camera is not available", "ကင်မရာ မရနိုင်ပါ"),
                            text: store.text("This device has no camera to use. Choose a photo instead.",
                                             "ဒီစက်မှာ သုံးနိုင်တဲ့ ကင်မရာ မရှိပါ။ ဓာတ်ပုံရွေးပါ။"))
        } else {
            ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func viewportMessage(_ symbol: String, title: String, text: String,
                                 actionTitle: String? = nil, action: (() -> Void)? = nil) -> some View {
        VStack(spacing: PP.Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(PP.Color.mint)
                .frame(width: 56, height: 56)
                .background(Color.white.opacity(0.08), in: Circle())
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "slash.circle.fill").font(.system(size: 18)).foregroundStyle(PP.Color.sun)
                }
                .accessibilityHidden(true)
            Text(title).ppText(.sectionHeading, color: .white).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(text).ppText(.secondary, color: .white.opacity(0.78)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .ppText(.bodyStrong, color: PP.Color.forest)
                        .padding(.horizontal, PP.Space.xl)
                        .frame(minHeight: PP.Size.touch)
                        .background(PP.Color.mint, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, PP.Space.xs)
            }
        }
        .padding(PP.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Status and controls

    @ViewBuilder private var status: some View {
        VStack(spacing: PP.Space.m) {
            if busy {
                statusPill(store.text("Reading your photo…", "ဓာတ်ပုံဖတ်နေပါသည်…"), symbol: nil)
            } else if let goodResult {
                statusPill(goodResult.kind == "receipt" ? store.text("Receipt found", "ပြေစာတွေ့ပါပြီ") : store.text("Payment found", "ငွေပေးချေမှုတွေ့ပါပြီ"),
                           symbol: "checkmark")
            }
            if let badResult, !busy {
                darkNotice(scanProblem(badResult))
            }
            if let error { darkNotice(error) }
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, 16)
        .frame(maxWidth: .infinity)
    }

    private func statusPill(_ title: String, symbol: String?) -> some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold)).accessibilityHidden(true)
            } else {
                ProgressView().tint(PP.Color.ink).controlSize(.small)
            }
            Text(title).ppText(.secondaryStrong, color: PP.Color.ink).lineLimit(2).multilineTextAlignment(.center)
        }
        .foregroundStyle(PP.Color.ink)
        .padding(.horizontal, PP.Space.l)
        .padding(.vertical, 6)
        .frame(minHeight: 36)
        .background(PP.Color.sun, in: Capsule())
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .combine)
    }

    private func darkNotice(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(PP.Color.sun).accessibilityHidden(true)
            Text(message).ppText(.secondary, color: .white).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(PP.Space.m)
        .background(Self.well, in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: PP.Radius.cardSmall, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var controls: some View {
        VStack(spacing: PP.Space.m) {
            if busy {
                darkPill(store.text("Cancel scan", "ဖတ်ခြင်းရပ်မည်"), filled: false) { cancelRequest() }
            } else if retaking, reviewableResult != nil {
                darkPill(store.text("Back to review", "စစ်ဆေးမှုသို့ ပြန်သွားမည်"), filled: false) {
                    retaking = false
                    error = nil
                    showReview = true
                }
            } else if image != nil, !retaking {
                if goodResult != nil {
                    darkPill(store.text("Review entries", "စာရင်းစစ်ဆေးမည်"), filled: true) { showReview = true }
                }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: PP.Space.s)) : AnyLayout(HStackLayout(spacing: PP.Space.s))
                layout {
                    if hasCamera {
                        darkPill(store.text("Retake photo", "ဓာတ်ပုံပြန်ရိုက်မည်"), filled: false) { requestReplacement(.retake) }
                    }
                    darkPill(store.text("Read again", "ပြန်ဖတ်မည်"), filled: goodResult == nil) { requestReplacement(.readAgain) }
                }
            }
            bottomRow
        }
        .padding(.horizontal, PP.Space.screen)
        .padding(.top, busy || (image != nil && !retaking) ? 16 : 24)
        .padding(.bottom, 12)
    }

    private func darkPill(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .ppText(.bodyStrong, color: filled ? PP.Color.forest : .white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, PP.Space.l)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(filled ? PP.Color.mint : Self.well, in: Capsule())
                .overlay { if !filled { Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var bottomRow: some View {
        let photosTitle = store.text("Photos", "ဓာတ်ပုံများ")
        return HStack(alignment: .top) {
            PhotosPicker(selection: $picker, matching: .images) {
                sideControl("photo.on.rectangle", title: photosTitle)
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityLabel(store.text("Choose a photo for AI", "ဖတ်ရန်ဓာတ်ပုံရွေးမည်"))
            .accessibilityIdentifier("scan-photos")
            Spacer(minLength: 8)
            Button { shutter.capture() } label: {
                Circle().fill(.white).frame(width: 60, height: 60)
                    .frame(width: 76, height: 76)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 4) }
            }
            .buttonStyle(.plain)
            .disabled(!liveCamera || shutter.busy)
            .opacity(liveCamera || forced == "camera" ? 1 : 0.25)
            .accessibilityLabel(store.text("Take photo", "ဓာတ်ပုံရိုက်မည်"))
            .accessibilityIdentifier("scan-shutter")
            Spacer(minLength: 8)
            Button(action: typeInstead) {
                sideControl("keyboard", title: store.text("Type it", "ရိုက်ထည့်မည်"))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.text("Enter it myself", "ကိုယ်တိုင်ထည့်မည်"))
            .accessibilityIdentifier("scan-type")
        }
        .padding(.horizontal, 24)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func sideControl(_ symbol: String, title: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Self.well, in: Circle())
                .overlay { Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1) }
            Text(title).ppText(.caption, color: .white).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(minWidth: 76)
        .contentShape(Rectangle())
    }

    // MARK: Behaviour

    private func load() {
        guard owner.isEmpty, let id = store.session?.user.id else { return }
        owner = id
        consent = store.consent("scan", owner: id)
        #if DEBUG
        if let forced {
            consent = forced != "consent"
            checkedCamera = true
            switch forced {
            case "reading": image = AddEntryDebug.sampleReceipt; scanning = true
            case "unknown": image = AddEntryDebug.sampleReceipt; result = ScanResult(kind: "unknown", reason: "multiple")
            case "currency": image = AddEntryDebug.sampleReceipt; result = ScanResult(kind: "unknown", reason: "foreign_currency", currency: "THB")
            case "failed":
                image = AddEntryDebug.sampleReceipt
                error = store.text("Sign in to your account to scan receipts. Demo mode makes no server calls.", "ပြေစာဖတ်ရန် သင့်အကောင့်နဲ့ ဝင်ပါ။ ဒီမိုက ဆာဗာကို မခေါ်ပါ။")
            case "found": image = AddEntryDebug.sampleReceipt; result = DebugSamples.scanResult(store)
            default: break
            }
            return
        }
        #endif
        if let restored = store.loadDraft(ScanDraft.self, owner: id, key: "scan") { image = restored.image; result = restored.result }
    }

    private func close() {
        cancelRequest()
        if let close = flow.close { close() } else { dismiss() }
    }

    /// "Type": the keypad editor, with nothing sent anywhere.
    private func typeInstead() {
        cancelRequest()
        if let switchTo = flow.switchTo { switchTo(.manual) } else { showEditor = true }
    }

    private func retake() {
        retaking = true
        error = nil
        guard forced == nil else { return }
        Task { await openCamera() }
    }

    private func requestReplacement(_ replacement: Replacement) {
        // Opening the scanner directly can also restore an edited review. Editing has already been confirmed when retaking.
        if !retaking, let result = reviewableResult {
            let review = ReviewState.restore(entries: result.entries, owner: owner, source: .scan, receipt: result,
                                             transcript: nil, existingReceipt: [], store: store)
            if review.hasCorrections(comparedWith: result.entries) {
                pendingReplacement = replacement
                showReplacementConfirmation = true
                return
            }
        }
        replace(replacement)
    }

    private func replace(_ replacement: Replacement) {
        switch replacement {
        case .retake: retake()
        case .readAgain: scan()
        case .photo(let data): scan(replacementPhoto: data)
        }
    }

    private func prepare(_ captured: UIImage) {
        cancelRequest()
        preparing = true
        error = nil
        let current = requestID
        request = Task {
            defer { if current == requestID { preparing = false } }
            do {
                guard let data = captured.jpegData(compressionQuality: 1) else { throw APIError.invalidResponse }
                async let preparation = prepareReceiptImage(data)
                let prepared = try await preparation
                guard !Task.isCancelled, requestID == current, store.session?.user.id == owner else { return }
                preparing = false
                requestReplacement(.photo(prepared))
            } catch { if requestID == current, !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }

    private func scan(replacementPhoto: Data? = nil) {
        guard !scanning, consent, let photo = replacementPhoto ?? image,
              let grant = store.session, grant.user.id == owner else { return }
        let keepingPreviousReview = reviewableResult != nil
        // Keep the first photo for retry. A photo with a usable review is replaced only after a usable response.
        if !keepingPreviousReview, let replacementPhoto {
            image = replacementPhoto
            retaking = false
            result = nil
            persist()
        }
        guard !store.isDemo else {
            error = store.text("Sign in to your account to scan receipts. Demo mode makes no server calls.", "ပြေစာဖတ်ရန် သင့်အကောင့်နဲ့ ဝင်ပါ။ ဒီမိုက ဆာဗာကို မခေါ်ပါ။")
            return
        }
        requestID = UUID()
        let current = requestID
        scanning = true
        error = nil
        if !keepingPreviousReview, replacementPhoto == nil {
            result = nil
            persist()
        }
        request = Task {
            defer { if requestID == current { scanning = false } }
            do {
                let response = try await store.api.scan(token: grant.token, image: photo)
                guard !Task.isCancelled, requestID == current, store.session?.user.id == owner else { return }
                if keepingPreviousReview, !canReview(response) {
                    error = scanProblem(response)
                    return
                }
                if forced == nil, !store.saveDraft(ScanDraft(image: photo, result: response), owner: owner, key: "scan") {
                    return
                }
                if keepingPreviousReview, forced == nil,
                   let key = ReviewState.draftKey(source: .scan, existingReceipt: []) {
                    store.clearDraft(owner: owner, key: key)
                }
                image = photo
                retaking = false
                result = response
                if canReview(response) { showReview = true }
            } catch {
                if !Task.isCancelled, requestID == current { self.error = error.localizedDescription }
            }
        }
    }

    private func cancelRequest() { requestID = UUID(); request?.cancel(); scanning = false; preparing = false }

    private func openCamera() async {
        guard hasCamera else { checkedCamera = true; return }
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

    private func persist() {
        guard forced == nil, let image else { return }
        store.saveDraft(ScanDraft(image: image, result: result), owner: owner, key: "scan")
    }

    private func canReview(_ result: ScanResult) -> Bool { result.kind != "unknown" && !result.entries.isEmpty }

    private func scanProblem(_ result: ScanResult) -> String {
        if result.kind == "unknown" { return unknownMessage(result) }
        return store.text("No entries found. Try a clearer photo or enter it manually.", "စာရင်းမတွေ့ပါ။ ပိုရှင်းတဲ့ပုံကို သုံးပါ သို့မဟုတ် ကိုယ်တိုင်ထည့်ပါ။")
    }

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

// MARK: Camera

/// The four Mint corner marks of the scan frame.
private struct ScanBrackets: View {
    var body: some View {
        GeometryReader { geometry in
            let inset: CGFloat = 18, arm: CGFloat = 36, radius: CGFloat = 10
            let box = CGRect(origin: .zero, size: geometry.size).insetBy(dx: inset, dy: inset)
            Path { path in
                for (corner, dx, dy) in [(CGPoint(x: box.minX, y: box.minY), CGFloat(1), CGFloat(1)),
                                         (CGPoint(x: box.maxX, y: box.minY), -1, 1),
                                         (CGPoint(x: box.maxX, y: box.maxY), -1, -1),
                                         (CGPoint(x: box.minX, y: box.maxY), 1, -1)] {
                    path.move(to: CGPoint(x: corner.x, y: corner.y + dy * arm))
                    path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * radius))
                    path.addQuadCurve(to: CGPoint(x: corner.x + dx * radius, y: corner.y), control: corner)
                    path.addLine(to: CGPoint(x: corner.x + dx * arm, y: corner.y))
                }
            }
            .stroke(PP.Color.mint, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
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
            self.shutter = shutter
            self.completion = completion
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            shutter.busy = false
            completion(nil)
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            shutter.busy = false
            completion(info[.originalImage] as? UIImage)
        }
    }
}
