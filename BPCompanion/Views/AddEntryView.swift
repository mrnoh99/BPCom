import SwiftUI
import SwiftData
import PhotosUI

/// "+" screen: Basic (BP / pulse / date) and Note tabs.
/// Body weight is not entered here — it comes from Apple Health (e.g. YUNMAI) in Reports › Weight.
/// Also used to edit an existing reading from History.
struct AddEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    private let editing: Reading?

    private enum Tab: String, CaseIterable { case basic = "Basic", note = "Note" }
    private enum BasicPicker { case values, date }

    @State private var tab: Tab = .basic
    @State private var basicPicker: BasicPicker = .values

    @State private var systolic: Int?
    @State private var diastolic: Int?
    @State private var pulse: Int?
    /// When the pulse came from Apple Watch (via Health); cleared when the wheel is turned.
    @State private var watchPulseDate: Date?
    @State private var watchMessage: String?
    @State private var fetchingWatch = false
    @State private var date: Date
    @State private var drug: Bool

    // Reading the monitor display from a photo
    @State private var showScanCamera = false
    @State private var showScanPhotos = false
    @State private var scanItem: PhotosPickerItem?
    @State private var scanBusy = false
    @State private var scanMessage: String?
    @State private var scanDebug: String?
    @State private var scanDebugImage: UIImage?
    /// The photo being read, shown small while reading and after.
    @State private var scanPreview: UIImage?
    @State private var showScanPreviewLarge = false
    /// What the photo reading filled in, to tell on Save whether it was changed by hand.
    @State private var scannedReading: (reading: BPMonitorReading, fromDevice: Bool)?
    @State private var scanError = false
    @State private var scanJPEG: Data?
    @State private var confirmScanAI = false

    @State private var note: String
    @State private var starred: Bool
    @State private var confirmDelete = false
    @FocusState private var noteFocused: Bool

    // Defaults when nothing was recorded before
    private static let defaultSys = 120, defaultDia = 80, defaultPulse = 70

    /// - Parameters:
    ///   - editing: reading to edit, or `nil` to add a new one.
    ///   - template: latest reading, used to pre-fill a new entry (like the reference app).
    init(editing: Reading?, template: Reading?) {
        self.editing = editing
        let src = editing ?? template
        _systolic = State(initialValue: src?.systolic ?? Self.defaultSys)
        _diastolic = State(initialValue: src?.diastolic ?? Self.defaultDia)
        _pulse = State(initialValue: src?.pulse ?? Self.defaultPulse)
        _date = State(initialValue: editing?.date ?? .now)
        _drug = State(initialValue: src?.drug ?? false)

        _note = State(initialValue: editing?.note ?? "")
        _starred = State(initialValue: editing?.starred ?? false)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                tabBar
                ZStack {
                    Theme.sheetGradient.ignoresSafeArea()
                    VStack(spacing: 0) {
                        switch tab {
                        case .basic: basicTab
                        case .note: noteTab
                        }
                    }
                }
            }
            .background(Theme.sheetGradient.ignoresSafeArea())
            .navigationTitle(editing == nil ? "Add Entry" : "Edit Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(systolic == nil || diastolic == nil)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .foregroundStyle(.white)
            .tint(.white)
            .confirmationDialog("Delete this reading?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let editing {
                        HealthSync.shared.remove(ids: [editing.id])
                        context.delete(editing)
                    }
                    dismiss()
                }
            }
        }
        .presentationBackground(Theme.orangeDeep)
        .fullScreenCover(isPresented: $showScanCamera) {
            CameraPicker { image in Task { await scanMonitor(image) } }
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showScanPreviewLarge) {
            if let preview = scanPreview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                    .padding()
                    .presentationDetents([.medium, .large])
                    .onTapGesture { showScanPreviewLarge = false }
            }
        }
        .photosPicker(isPresented: $showScanPhotos, selection: $scanItem, matching: .images)
        .onChange(of: scanItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await scanMonitor(image)
                }
                scanItem = nil
            }
        }
        .confirmationDialog("Send this photo to an AI service?", isPresented: $confirmScanAI,
                            titleVisibility: .visible) {
            Button("Send") {
                UserDefaults.standard.set(true, forKey: AIFoodAnalyzer.consentKey)
                Task { await readMonitorWithAI() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The photo of the monitor is sent over the internet to the AI service(s) you set up in Settings to read the numbers. Nothing else is sent.")
        }
        .task {
            // New entry: take the Apple Watch heart rate of the last 10 minutes, if any.
            if editing == nil { await fetchWatchPulse(auto: true) }
        }
    }

    // MARK: Tabs header

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { t in
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        tab = t
                        noteFocused = (t == .note)
                    }
                } label: {
                    VStack(spacing: 8) {
                        Text(t.rawValue)
                            .font(.subheadline)
                            .foregroundStyle(tab == t ? .white : .white.opacity(0.6))
                        Rectangle()
                            .fill(tab == t ? Color.white : .clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
    }

    // MARK: Basic

    private var basicTab: some View {
        VStack(spacing: 0) {
            card {
                VStack(spacing: 26) {
                    HStack {
                        Spacer().frame(width: 24)
                        Spacer()
                        Text("\(systolic.map(String.init) ?? "---")/\(diastolic.map(String.init) ?? "---")")
                            .font(.system(size: 40, weight: .regular))
                            .monospacedDigit()
                        Spacer()
                        clearButton { systolic = nil; diastolic = nil; basicPicker = .values }
                    }
                    VStack(spacing: 6) {
                        HStack {
                            watchButton
                            Spacer()
                            (Text(pulse.map(String.init) ?? "--").font(.title2)
                             + Text(" bpm").font(.subheadline))
                                .foregroundColor(.white.opacity(0.85))
                            Spacer()
                            clearButton { pulse = nil; watchPulseDate = nil; basicPicker = .values }
                        }
                        if let d = watchPulseDate, pulse != nil {
                            Label("Apple Watch · \(d.formatted(.relative(presentation: .named)))",
                                  systemImage: "applewatch")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.85))
                        } else if let watchMessage {
                            Text(watchMessage)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    Text(Fmt.dateTime(date))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .onTapGesture { basicPicker = .date }
                }
                .padding(.vertical, 30)
                .frame(maxWidth: .infinity)
                // The photo sits in the card's top-left corner, so the layout does not grow.
                .overlay(alignment: .topLeading) {
                    scanThumbnail.padding(.leading, 12).padding(.top, 10)
                }
            }

            scanArea

            HStack {
                pickerModeToggle
                Spacer()
                Toggle(isOn: $drug) {
                    Text("Drug").font(.title3)
                }
                .toggleStyle(SwitchToggleStyle(tint: Theme.orangeLight))
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.top, 30)

            if editing != nil {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Delete Reading", systemImage: "trash")
                        .font(.subheadline)
                }
                .tint(.white)
                .padding(.top, 14)
            }

            Spacer(minLength: 8)

            wheelArea {
                switch basicPicker {
                case .values: bpWheels
                case .date:
                    DatePicker("", selection: $date, displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    // MARK: Read the monitor from a photo

    /// The photo being read, in the corner of the numbers card (it must not cover the wheels below).
    /// Tap to see it large.
    @ViewBuilder private var scanThumbnail: some View {
        if let preview = scanPreview {
            Button { showScanPreviewLarge = true } label: {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFill()
                    // Small while it is being read, larger once the reading is done.
                    .frame(width: scanBusy ? 48 : 66, height: scanBusy ? 60 : 88)
                    .animation(.easeInOut(duration: 0.25), value: scanBusy)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.8), lineWidth: 1))
                    .overlay { if scanBusy { ProgressView().tint(.white) } }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Photo being read. Tap to enlarge")
        }
    }

    /// "Scan monitor" menu plus the result line.
    private var scanArea: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
            Menu {
                Button { showScanCamera = true } label: { Label("Take Photo", systemImage: "camera") }
                    .disabled(!CameraPicker.isAvailable)
                Button { showScanPhotos = true } label: { Label("Choose Photo", systemImage: "photo") }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: scanBusy ? "hourglass" : "camera.viewfinder")
                    Text(scanBusy ? "Reading…" : "Read from monitor photo")
                }
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(.white.opacity(0.25)))
                .overlay(Capsule().stroke(.white.opacity(0.8), lineWidth: 1))
            }
            .disabled(scanBusy)
            }
            if let scanMessage {
                Text(scanMessage)
                    .font(.caption)
                    .foregroundStyle(scanError ? Color.yellow : .white.opacity(0.9))
                    .multilineTextAlignment(.center)
            }
            if let scanDebug, !scanDebug.isEmpty {
                Text("On-device: " + scanDebug)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
            }
            if let ui = scanDebugImage {
                ShareLink(item: Image(uiImage: ui), preview: SharePreview("Monitor reading", image: Image(uiImage: ui))) {
                    Label("Share diagnostic image", systemImage: "square.and.arrow.up").font(.system(size: 10))
                }
                .foregroundStyle(.white.opacity(0.7))
            }
            if scanJPEG != nil, !scanBusy {
                Button {
                    if UserDefaults.standard.bool(forKey: AIFoodAnalyzer.consentKey) {
                        Task { await readMonitorWithAI() }
                    } else {
                        confirmScanAI = true
                    }
                } label: {
                    Label("Read with AI instead", systemImage: "sparkles").font(.caption)
                }
                .buttonStyle(.plain)
                .underline()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    /// Reads the photo on the device and fills the wheels; the numbers are always to be checked.
    private func scanMonitor(_ image: UIImage) async {
        scanBusy = true
        scanError = false
        scanMessage = nil
        scanDebug = nil
        scanDebugImage = nil
        scanPreview = image.resized(maxSide: 900)
        scanJPEG = image.resized(maxSide: 1280).jpegData(compressionQuality: 0.7)
        defer { scanBusy = false }
        let outcome = await BPMonitorScanner.scan(image.resized(maxSide: 1600))
        scanDebugImage = outcome.debugImage
        let aiReady = scanJPEG != nil && AIProviderChain.hasAnyConfiguredProvider()
            && UserDefaults.standard.bool(forKey: AIFoodAnalyzer.consentKey)
        // Text recognition misreads seven-segment digits (a 7 as 1): prefer the AI when it is allowed.
        if let r = outcome.reading, !(outcome.fromText && aiReady) {
            apply(r, via: "Read from the photo")
            scanDebug = outcome.debug
            return
        }
        // Not readable on the device: ask the AI straight away when it is set up and already
        // allowed; otherwise offer the button.
        if aiReady {
            scanMessage = "The phone could not read it — asking the AI…"
            scanDebug = outcome.debug
            await readMonitorWithAI()
            return
        }
        scanError = true
        let seen = outcome.seen.isEmpty ? "no numbers" : "numbers seen: " + outcome.seen.prefix(8).map(String.init).joined(separator: ", ")
        scanMessage = "Could not read the display (\(seen)). Retake the photo straight on without glare, or tap “Read with AI instead”."
        scanDebug = outcome.debug
    }

    private func readMonitorWithAI() async {
        guard let jpeg = scanJPEG else { return }
        guard AIProviderChain.hasAnyConfiguredProvider() else {
            scanError = true
            scanMessage = AIError.noKey.localizedDescription
            return
        }
        scanBusy = true
        scanError = false
        defer { scanBusy = false }
        do {
            let (r, provider, isFallback) = try await AIBPAnalyzer.analyze(jpeg: jpeg)
            apply(r, via: isFallback ? "Read by \(provider.shortName) (backup)" : "Read by \(provider.shortName)")
        } catch {
            scanError = true
            scanMessage = error.localizedDescription
        }
    }

    private func apply(_ r: BPMonitorReading, via source: String) {
        basicPicker = .values
        // The wheels below turn to the numbers that were read.
        withAnimation(.easeInOut(duration: 0.6)) {
            systolic = r.systolic
            diastolic = r.diastolic
            if let p = r.pulse { pulse = p; watchPulseDate = nil }
        }
        scannedReading = (r, source.hasPrefix("Read from the photo"))
        scanMessage = "\(source): \(r.text). Check the numbers against the monitor, then Save."
    }

    private var pickerModeToggle: some View {
        HStack(spacing: 0) {
            modeButton(.values, systemImage: "heart.fill", color: .red)
            modeButton(.date, systemImage: "clock", color: Theme.orangeDeep)
        }
        .padding(3)
        .background(Capsule().fill(.white.opacity(0.25)))
        .overlay(Capsule().stroke(.white.opacity(0.8), lineWidth: 1))
    }

    private func modeButton(_ mode: BasicPicker, systemImage: String, color: Color) -> some View {
        Button {
            basicPicker = mode
        } label: {
            Image(systemName: systemImage)
                .foregroundStyle(basicPicker == mode ? color : .white)
                .frame(width: 44, height: 26)
                .background(Capsule().fill(basicPicker == mode ? Color.white : .clear))
        }
        .buttonStyle(.plain)
    }

    private var bpWheels: some View {
        HStack(spacing: 0) {
            wheel(Binding(get: { systolic ?? Self.defaultSys }, set: { systolic = $0 }), 50...260)
            unit("mmHg")
            wheel(Binding(get: { diastolic ?? Self.defaultDia }, set: { diastolic = $0 }), 30...180)
            unit("mmHg")
            wheel(Binding(get: { pulse ?? Self.defaultPulse }, set: { pulse = $0; watchPulseDate = nil }), 30...220)
            unit("bpm")
        }
    }

    // MARK: Note

    private var noteTab: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                card {
                    TextEditor(text: $note)
                        .focused($noteFocused)
                        .scrollContentBackground(.hidden)
                        .foregroundStyle(.white)
                        .padding(8)
                        .frame(height: 200)
                }
                Button { starred.toggle() } label: {
                    Image(systemName: starred ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(starred ? Color.yellow : .white)
                }
                .padding(.top, 2)
                .padding(.trailing, 2)
                .accessibilityLabel("Star")
            }
            Spacer()
        }
    }

    // MARK: Building blocks

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.75), lineWidth: 1))
            .padding(.horizontal, 10)
            .padding(.top, 34)
    }

    private func clearButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(Theme.orangeDeep, .white)
                .font(.title3)
        }
        .buttonStyle(.plain)
        .frame(width: 24)
        .padding(.trailing, 12)
        .accessibilityLabel("Clear")
    }

    private func wheelArea<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity)
            .frame(height: 200)
            .background(Color.black.ignoresSafeArea(edges: .bottom))
            .environment(\.colorScheme, .dark)
    }

    private func wheel(_ selection: Binding<Int>, _ range: ClosedRange<Int>, prefix: String = "") -> some View {
        Picker("", selection: selection) {
            ForEach(range, id: \.self) { v in
                Text("\(prefix)\(v)").tag(v)
            }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private func unit(_ s: String) -> some View {
        Text(s).font(.subheadline).foregroundStyle(.white).fixedSize()
    }

    // MARK: Apple Watch pulse

    /// Reads the latest Apple Watch heart rate (last 10 minutes) from Health.
    private var watchButton: some View {
        Button {
            Task { await fetchWatchPulse(auto: false) }
        } label: {
            Group {
                if fetchingWatch { ProgressView().tint(.white) }
                else { Image(systemName: "applewatch.radiowaves.left.and.right") }
            }
            .font(.title3)
            .foregroundStyle(.white)
            .frame(width: 24)
        }
        .buttonStyle(.plain)
        .padding(.leading, 12)
        .accessibilityLabel("Pulse from Apple Watch")
    }

    private func fetchWatchPulse(auto: Bool) async {
        fetchingWatch = true
        defer { fetchingWatch = false }
        if let w = await HealthSync.shared.latestWatchPulse(within: 10) {
            pulse = w.bpm
            watchPulseDate = w.date
            watchMessage = nil
        } else if !auto {
            watchMessage = "No Apple Watch heart rate in the last 10 minutes. Open the Heart Rate app on your Watch, then tap again."
        }
    }

    // MARK: Save

    private func save() {
        guard let s = systolic, let d = diastolic else { return }
        let p = pulse ?? 0
        if let scanned = scannedReading {
            let exact = scanned.reading.systolic == s && scanned.reading.diastolic == d
                && (scanned.reading.pulse == nil || scanned.reading.pulse == p)
            MonitorScanStats.record(fromDevice: scanned.fromDevice, exact: exact)
        }
        if let r = editing {
            r.systolic = s
            r.diastolic = d
            r.pulse = p
            r.date = date
            r.drug = drug
            r.note = note
            r.starred = starred
            try? context.save()
            HealthSync.shared.upsert([r])
        } else {
            let r = Reading(date: date, systolic: s, diastolic: d, pulse: p,
                            drug: drug, note: note, starred: starred)
            context.insert(r)
            try? context.save()
            HealthSync.shared.upsert([r])
        }
        dismiss()
    }
}
