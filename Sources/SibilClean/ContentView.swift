import AppKit
import SwiftUI

private enum Page: String, CaseIterable, Identifiable {
    case overview = "Overview", clean = "Smart Clean", apps = "Apps", disk = "Disk Analyzer"
    case status = "System Status", developer = "Developer", tools = "Mole Tools", history = "History", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: "house"
        case .clean: "sparkles"
        case .apps: "square.stack.3d.up"
        case .disk: "chart.pie"
        case .status: "waveform.path.ecg"
        case .developer: "chevron.left.forwardslash.chevron.right"
        case .tools: "wrench.and.screwdriver"
        case .history: "clock.arrow.circlepath"
        case .settings: "gearshape"
        }
    }
}

private enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system = "System", light = "Light", dark = "Dark"
    var id: String { rawValue }
    var scheme: ColorScheme? { self == .system ? nil : (self == .light ? .light : .dark) }
}

private struct CleanupRecord: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var count: Int
    var bytes: Int64
    var failed: Int
}

struct ContentView: View {
    @Binding var showUpdate: Bool
    @AppStorage("sibilclean.appearance") private var appearance = AppearanceChoice.system.rawValue
    @AppStorage("sibilclean.history") private var historyData = Data()
    @State private var page: Page = .overview
    @State private var candidates: [CleanerCandidate] = []
    @State private var selected = Set<String>()
    @State private var expanded = Set<CleanerCategory>()
    @State private var snapshot: DeviceSnapshot?
    @State private var scanning = false
    @State private var lastScan: Date?
    @State private var reviewing: [CleanerCandidate] = []
    @State private var showReview = false
    @State private var moving = false
    @State private var outcome: CleanerOutcome?
    @State private var apps: [ScannedApp] = []
    @State private var appsLoading = false
    @State private var appsScanned = false
    @State private var appSearch = ""
    @State private var appExpanded: String?
    @State private var appDetails: [String: [LeftoverItem]] = [:]
    @State private var appDetailsLoading = Set<String>()
    @State private var appReview: ScannedApp?
    @State private var reviewingLeftovers: [LeftoverItem] = []
    @State private var selectedLeftovers = Set<String>()
    @State private var showAppReview = false
    @State private var appOutcome: CleanerOutcome?

    @State private var toolBusy = false
    @State private var toolMessage: String?
    @State private var moleculeHealth: MoleHealth?
    @State private var folderListing: DiskListing?
    @State private var folderName = ""
    @State private var slimApp: URL?
    @State private var slimPlan: MoleOffline.SlimPreview?
    @State private var optimizationItems: [CleanerCandidate] = []
    @State private var optimizationSelection = Set<String>()
    @State private var optimizationTitle = ""

    private var bytes: Int64 { candidates.reduce(0) { $0 + $1.bytes } }
    private var chosen: [CleanerCandidate] { candidates.filter { selected.contains($0.id) } }
    private var selectedBytes: Int64 { chosen.reduce(0) { $0 + $1.bytes } }
    private var history: [CleanupRecord] { (try? JSONDecoder().decode([CleanupRecord].self, from: historyData)) ?? [] }
    private var filteredApps: [ScannedApp] {
        guard !appSearch.isEmpty else { return apps }
        return apps.filter { $0.name.localizedCaseInsensitiveContains(appSearch) || $0.bundleID?.localizedCaseInsensitiveContains(appSearch) == true }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.stroke).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch page {
                        case .overview: overview
                        case .clean: cleanPage
                        case .apps: appsPage
                        case .disk: diskPage
                        case .status: statusPage
                        case .developer: developerPage
                        case .tools: toolsPage
                        case .history: historyPage
                        case .settings: settingsPage
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: 1140, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                if page == .clean || page == .developer { actionBar }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 14)
            .background(Theme.canvas)
        }
        .background(Theme.canvas)
        .frame(minWidth: 850, idealWidth: 1080, minHeight: 610, idealHeight: 740)
        .preferredColorScheme(AppearanceChoice(rawValue: appearance)?.scheme)
        .tint(Theme.accent)
        .task {
            refreshDevice()
            if lastScan == nil { scan() }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if Task.isCancelled { break }
                if page == .overview || page == .status || page == .disk { refreshDevice() }
            }
        }
        .onChange(of: page) { _, value in
            if value == .apps && !appsScanned { scanApps() }
            if value == .status || value == .disk { refreshDevice() }
            if value == .developer || value == .clean { outcome = nil }
        }
        .sheet(isPresented: $showReview) { reviewSheet }
        .sheet(isPresented: $showAppReview) { appReviewSheet }
        .sheet(isPresented: $showUpdate) { UpdateSheet() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 11) {
                Image(systemName: "sparkle")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(LinearGradient(colors: [Color(hex: 0x6E98FF), Theme.accent, Color(hex: 0x315AEB)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12))
                Text("SibilClean")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 22)
            ForEach(Page.allCases.filter { $0 != .settings }) { item in sidebarButton(item) }
            Spacer()
            sidebarButton(.settings)
        }
        .padding(.top, 42)
        .padding(.horizontal, 11)
        .padding(.bottom, 20)
        .frame(width: 216)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
    }

    private func sidebarButton(_ item: Page) -> some View {
        Button { page = item } label: {
            HStack(spacing: 13) {
                Image(systemName: item.icon)
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 23)
                    .foregroundStyle(page == item ? Theme.accent : Theme.textMuted)
                Text(item.rawValue)
                    .font(.system(size: 14, weight: page == item ? .semibold : .medium))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 12)
            .background(page == item ? Theme.accentSurface : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(page == item ? .isSelected : [])
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 34, weight: .bold, design: .default)).tracking(-1.3).foregroundStyle(Theme.textPrimary)
            Text(detail).font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.textMuted)
        }
    }

    private var overview: some View {
        Group {
            heading("Your Mac, refreshed.", "Keep your Mac clean and in your control.")
            CleanCard {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 22) { storageDonut; heroDetail; Divider().overlay(Theme.stroke).frame(height: 124); categoryLegend }
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 18) { storageDonut; heroDetail }
                        Divider().overlay(Theme.stroke)
                        categoryLegend
                    }
                }
            }
            metrics
            protectionBar
        }
    }

    private var storageDonut: some View {
        ZStack {
            Circle().stroke(Theme.stroke, style: StrokeStyle(lineWidth: 19))
            if bytes > 0 {
                ForEach(Array(CleanerCategory.allCases.enumerated()), id: \.offset) { index, category in
                    let preceding = CleanerCategory.allCases.prefix(index).reduce(Int64.zero) { $0 + categoryBytes($1) }
                    let start = CGFloat(Double(preceding) / Double(bytes))
                    let end = CGFloat(Double(preceding + categoryBytes(category)) / Double(bytes))
                    if end > start {
                        Circle().trim(from: start, to: end)
                            .stroke(categoryColor(category), style: StrokeStyle(lineWidth: 19, lineCap: .butt))
                            .rotationEffect(.degrees(-90))
                    }
                }
            }
            VStack(spacing: 5) {
                Text(scanning ? "…" : ByteFormat.string(bytes))
                    .font(.system(size: 25, weight: .bold)).foregroundStyle(Theme.textPrimary).monospacedDigit()
                    .minimumScaleFactor(0.7).lineLimit(1)
                Text("Reclaimable").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textMuted)
            }.padding(16)
        }
        .frame(width: 166, height: 166)
        .accessibilityLabel("Reclaimable space")
        .accessibilityValue(ByteFormat.string(bytes))
    }

    private var heroDetail: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label("Local scan", systemImage: "magnifyingglass")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
                .padding(.vertical, 5).padding(.horizontal, 9)
                .background(Theme.accentSurface, in: Capsule())
            Text(scanning ? "Scanning your Mac…" : "\(ByteFormat.string(bytes)) reclaimable")
                .font(.system(size: 23, weight: .bold)).tracking(-0.3).foregroundStyle(Theme.textPrimary)
            Text(scanning ? "Finding eligible local files." : "Review eligible cache files and build artifacts before anything is moved to Trash.")
                .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button { page = .clean } label: {
                HStack(spacing: 9) { Text("Review cleanup"); Image(systemName: "arrow.right") }
            }
            .buttonStyle(CleanButtonStyle())
            .disabled(scanning || moving)
        }
        .frame(minWidth: 205, maxWidth: .infinity, alignment: .leading)
    }

    private var categoryLegend: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(CleanerCategory.allCases) { category in
                HStack(spacing: 8) {
                    Circle().fill(categoryColor(category)).frame(width: 10, height: 10)
                    Text(category.label).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(ByteFormat.string(categoryBytes(category))).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.textMuted).monospacedDigit().lineLimit(1)
                }
            }
        }
        .frame(minWidth: 144, maxWidth: 200)
    }

    private func categoryBytes(_ category: CleanerCategory) -> Int64 { candidates.filter { $0.category == category }.reduce(0) { $0 + $1.bytes } }
    private func categoryColor(_ category: CleanerCategory) -> Color {
        switch category {
        case .appCaches: Theme.accent
        case .browserCaches: Color(hex: 0xA58AF7)
        case .logs: Color(hex: 0xC5B7F6)
        case .developer: Color(hex: 0x5FA8E9)
        case .installers: Color(hex: 0xB6C2DF)
        }
    }

    private var metrics: some View {
        let diskUsed = max(0, (snapshot?.totalStorage ?? 0) - (snapshot?.freeStorage ?? 0))
        let diskTotal = snapshot?.totalStorage ?? 0
        let usedMemory = snapshot?.usedMemory ?? 0
        let totalMemory = snapshot?.totalMemory ?? 0
        let cpu = snapshot?.cpuPercent
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 150), spacing: 14), count: 3), spacing: 14) {
            metric("Storage", "internaldrive", diskTotal > 0 ? ByteFormat.string(diskUsed) : "—", diskTotal > 0 ? "of \(ByteFormat.string(diskTotal))" : "Unavailable", diskTotal > 0 ? Double(diskUsed) / Double(diskTotal) : nil, Theme.accent)
            metric("Memory", "memorychip", totalMemory > 0 ? ByteFormat.string(usedMemory) : "—", totalMemory > 0 ? "of \(ByteFormat.string(totalMemory))" : "Unavailable", totalMemory > 0 ? Double(usedMemory) / Double(totalMemory) : nil, Theme.violet)
            metric("CPU", "cpu", cpu.map { "\(Int($0.rounded()))%" } ?? "—", cpu == nil ? "Sampling…" : "utilization", cpu.map { $0 / 100 }, Theme.accent)
        }
    }

    private func metric(_ name: String, _ icon: String, _ value: String, _ suffix: String, _ progress: Double?, _ color: Color) -> some View {
        CleanCard {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 9) {
                    Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(color)
                        .frame(width: 40, height: 40).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    Text(name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(value).font(.system(size: 23, weight: .bold)).foregroundStyle(Theme.textPrimary).lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
                    Text(suffix).font(.system(size: 11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                }
                HStack(spacing: 7) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.stroke)
                            if let progress { Capsule().fill(color).frame(width: geo.size.width * min(1, max(0, progress))) }
                        }
                    }.frame(height: 8)
                    Text(progress.map { "\(Int(min(1, max(0, $0)) * 100))%" } ?? "—")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.textMuted).monospacedDigit()
                }
            }
        }
    }

    private var protectionBar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.shield").font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.accent)
                    .frame(width: 45, height: 45).background(Theme.accentSurface, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Protected by default").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.textPrimary)
                    Text("Only explicitly reviewed items can be moved to Trash.").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                protectionBadge("Projects", "folder")
                protectionBadge("Passwords & keys", "key")
                protectionBadge("Personal files", "doc")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.protectionSurface, in: RoundedRectangle(cornerRadius: 15))
    }

    private func protectionBadge(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(Theme.card.opacity(0.84), in: Capsule())
    }

    private var cleanPage: some View {
        Group {
            heading("Smart Clean", "Review specific candidates. Nothing is deleted automatically.")
            scanSummary
            if let outcome { outcomeBanner(outcome) }
            if scanning && candidates.isEmpty {
                CleanCard { ProgressView("Scanning eligible folders…").frame(maxWidth: .infinity).padding(35) }
            } else {
                ForEach(CleanerCategory.allCases) { category in
                    categoryCard(category)
                }
            }
            protectionBar
        }
    }
    private var developerPage: some View {
        Group {
            heading("Developer", "Review rebuildable artifacts. Your source and signing data stay protected.")
            scanSummary
            if let outcome { outcomeBanner(outcome) }
            categoryCard(.developer)
            protectionBar
        }
        .onAppear { selected = Set(chosen.filter { $0.category == .developer }.map(\.id)) }
    }

    private var scanSummary: some View {
        CleanCard {
            HStack(spacing: 16) {
                Image(systemName: "sparkles").font(.system(size: 25, weight: .medium)).foregroundStyle(Theme.accent)
                    .frame(width: 57, height: 57).background(Theme.accentSurface, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text(scanning ? "Scanning…" : "\(ByteFormat.string(bytes)) found")
                        .font(.system(size: 23, weight: .bold)).foregroundStyle(Theme.textPrimary)
                    Text(scanning ? "Checking allowed locations" : "\(candidates.count) eligible items · Select only what you want to move")
                        .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                }
                Spacer()
                if scanning { ProgressView().controlSize(.small) }
                Button("Scan again", action: scan).buttonStyle(CleanButtonStyle(prominent: false)).disabled(scanning || moving)
            }
        }
    }

    private func categoryCard(_ category: CleanerCategory) -> some View {
        let items = candidates.filter { $0.category == category }
        let checked = !items.isEmpty && items.allSatisfy { selected.contains($0.id) }
        let total = items.reduce(Int64.zero) { $0 + $1.bytes }
        return CleanCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 11) {
                    Toggle("Select \(category.label)", isOn: Binding(get: { checked }, set: { value in
                        if value { selected.formUnion(items.map(\.id)) } else { selected.subtract(items.map(\.id)) }
                    }))
                    .labelsHidden().toggleStyle(.checkbox).disabled(items.isEmpty || scanning || moving)
                    Image(systemName: category.icon).font(.system(size: 18)).foregroundStyle(categoryColor(category))
                        .frame(width: 37, height: 37).background(categoryColor(category).opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(category.label).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        Text(category.subtitle).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(ByteFormat.string(total)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.textPrimary).monospacedDigit()
                        Text("\(items.count) items").font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                    }
                    if !items.isEmpty {
                        Button { if expanded.contains(category) { expanded.remove(category) } else { expanded.insert(category) } } label: {
                            Image(systemName: expanded.contains(category) ? "chevron.up" : "chevron.down")
                                .font(.system(size: 12, weight: .semibold)).frame(width: 24, height: 24).foregroundStyle(Theme.textMuted)
                        }.buttonStyle(.plain).accessibilityLabel("Show individual files")
                    }
                }
                if expanded.contains(category) && !items.isEmpty {
                    Divider().overlay(Theme.stroke)
                    ForEach(items) { candidate in
                        HStack(spacing: 10) {
                            Toggle("Select \(candidate.path.lastPathComponent)", isOn: Binding(get: { selected.contains(candidate.id) }, set: { value in
                                if value { selected.insert(candidate.id) } else { selected.remove(candidate.id) }
                            })).labelsHidden().toggleStyle(.checkbox).disabled(moving || scanning)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(candidate.path.lastPathComponent).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textPrimary)
                                Text(candidate.path.path).font(.system(size: 10)).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle).help(candidate.path.path)
                            }
                            Spacer()
                            Text(ByteFormat.string(candidate.bytes)).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textMuted).monospacedDigit()
                        }.padding(.vertical, 3)
                    }
                }
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(chosen.count) selected · \(ByteFormat.string(selectedBytes))").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text("Review exact paths before moving anything to Trash.").font(.system(size: 11)).foregroundStyle(Theme.textMuted)
            }
            Spacer()
            Button("Clear selection") { selected.removeAll() }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(selected.isEmpty || scanning || moving)
            Button { reviewing = chosen; showReview = true } label: {
                HStack { Text("Review selection"); Image(systemName: "arrow.right") }
            }.buttonStyle(CleanButtonStyle()).disabled(chosen.isEmpty || scanning || moving)
        }
        .padding(18).background(Theme.card)
        .overlay(alignment: .top) { Rectangle().fill(Theme.stroke).frame(height: 1) }
    }

    private var reviewSheet: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label("Review before moving to Trash", systemImage: "trash").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.textPrimary)
            Text("\(reviewing.count) selected items · approximately \(ByteFormat.string(reviewing.reduce(0) { $0 + $1.bytes })). Moving to Trash does not immediately free disk space.")
                .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(reviewing) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.path.lastPathComponent).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textPrimary)
                                Text(item.path.path).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.textMuted).textSelection(.enabled)
                            }
                            Spacer()
                            Text(ByteFormat.string(item.bytes)).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textMuted).monospacedDigit()
                        }
                        Divider().overlay(Theme.stroke)
                    }
                }.padding(14)
            }.frame(minHeight: 120, maxHeight: 290).background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") { showReview = false }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(moving)
                Button("Move to Trash", action: moveReviewed).buttonStyle(CleanButtonStyle()).disabled(moving || reviewing.isEmpty)
            }
        }.padding(25).frame(width: 620).background(Theme.canvas).interactiveDismissDisabled(moving)
    }

    private func outcomeBanner(_ result: CleanerOutcome) -> some View {
        CleanCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("\(result.movedCount) items moved to Trash", systemImage: result.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(result.failures.isEmpty ? Theme.okDot : Theme.coral)
                Text("Approximate size moved: \(ByteFormat.string(result.movedBytes)). Space is reclaimed only after Trash is emptied.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                if !result.failures.isEmpty {
                    Text("\(result.failures.count) items could not be moved:").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.coral)
                    ForEach(Array(result.failures.enumerated()), id: \.offset) { _, failure in
                        Text(failure).font(.system(size: 11)).foregroundStyle(Theme.textMuted).textSelection(.enabled)
                    }
                }
            }
        }
    }

    private var appsPage: some View {
        Group {
            heading("Apps", "Inspect installed apps and their associated files, then review exactly what to move to Trash.")
            CleanCard {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.textMuted)
                    TextField("Search apps", text: $appSearch).textFieldStyle(.plain)
                    Button("Refresh", action: scanApps).buttonStyle(CleanButtonStyle(prominent: false)).disabled(appsLoading)
                }
            }
            if let appOutcome { outcomeBanner(appOutcome) }
            if appsLoading && apps.isEmpty { CleanCard { ProgressView("Loading apps…").frame(maxWidth: .infinity).padding(20) } }
            if filteredApps.isEmpty && !appsLoading { CleanCard { Text("No matching apps").foregroundStyle(Theme.textMuted) } }
            ForEach(filteredApps, id: \.path) { app in
                appCard(app)
            }
        }
    }

    private func appCard(_ app: ScannedApp) -> some View {
        let id = app.path.path
        return CleanCard {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 11) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: id)).resizable().frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        Text(app.bundleID ?? id).font(.system(size: 11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                    }
                    Spacer()
                    Button(appExpanded == id ? "Hide details" : "Inspect files") {
                        if appExpanded == id { appExpanded = nil } else { appExpanded = id; scanAppDetails(app) }
                    }.buttonStyle(CleanButtonStyle(prominent: false))
                }
                if appExpanded == id {
                    Divider().overlay(Theme.stroke)
                    if appDetailsLoading.contains(id) { ProgressView("Inspecting…").controlSize(.small) }
                    else if appDetails[id]?.isEmpty == true { Text("No matching files found in eligible locations.").font(.system(size: 12)).foregroundStyle(Theme.textMuted) }
                    else {
                        ForEach(appDetails[id] ?? []) { item in
                            HStack {
                                Text(item.url.path).font(.system(size: 11)).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle).help(item.url.path)
                                Spacer()
                                Text(ByteFormat.string(item.size)).font(.system(size: 11)).foregroundStyle(Theme.textMuted).monospacedDigit()
                            }
                        }
                    }
                    if !appDetailsLoading.contains(id) {
                        HStack {
                            Spacer()
                            Button("Review app removal…") {
                                appReview = app
                                reviewingLeftovers = appDetails[id] ?? []
                                selectedLeftovers.removeAll()
                                showAppReview = true
                            }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(moving || appsLoading)
                        }
                    }
                }
            }
        }
    }

    private var appReviewSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let app = appReview {
                Label("Review app removal", systemImage: "trash").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Text("Review the application and choose any associated files you also want moved to Trash. Protected or unavailable paths will be skipped.")
                    .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        Label(app.name, systemImage: "app").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        Text(app.path.path).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.textMuted).textSelection(.enabled)
                        Divider().overlay(Theme.stroke)
                        if !reviewingLeftovers.isEmpty {
                            Text("Optional associated files").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                            Text("These may contain app settings or user data. Leave unchecked if unsure.").font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                            ForEach(reviewingLeftovers) { item in
                                HStack {
                                    Toggle("Select \(item.url.lastPathComponent)", isOn: Binding(get: { selectedLeftovers.contains(item.id) }, set: { value in
                                        if value { selectedLeftovers.insert(item.id) } else { selectedLeftovers.remove(item.id) }
                                    })).labelsHidden().toggleStyle(.checkbox).disabled(moving)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.url.lastPathComponent).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textPrimary)
                                        Text(item.url.path).font(.system(size: 10)).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle).help(item.url.path)
                                    }
                                    Spacer()
                                    Text(ByteFormat.string(item.size)).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                                }
                            }
                        } else { Text("No associated files were found.").font(.system(size: 12)).foregroundStyle(Theme.textMuted) }
                    }.padding(14)
                }.frame(minHeight: 140, maxHeight: 300).background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    Spacer()
                    Button("Cancel") { showAppReview = false }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(moving)
                    Button("Move to Trash", action: moveReviewedApp).buttonStyle(CleanButtonStyle()).disabled(moving)
                }
            }
        }.padding(25).frame(width: 620).background(Theme.canvas).interactiveDismissDisabled(moving)
    }

    private var diskPage: some View {
        Group {
            heading("Disk Analyzer", "See how much storage is used and what the local scan found.")
            CleanCard {
                VStack(alignment: .leading, spacing: 17) {
                    HStack {
                        Label("Startup disk", systemImage: "internaldrive").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Button("Refresh", action: refreshDevice).buttonStyle(CleanButtonStyle(prominent: false))
                    }
                    if let s = snapshot, s.totalStorage > 0 {
                        let used = max(0, s.totalStorage - s.freeStorage)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 8).fill(Theme.stroke)
                                RoundedRectangle(cornerRadius: 8).fill(Theme.accent).frame(width: geo.size.width * min(1, max(0, Double(used) / Double(s.totalStorage))))
                            }
                        }.frame(height: 24)
                        HStack { Text("\(ByteFormat.string(used)) used"); Spacer(); Text("\(ByteFormat.string(s.freeStorage)) available") }.font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textMuted)
                    } else { Text("Storage data unavailable").foregroundStyle(Theme.textMuted) }
                }
            }
            CleanCard {
                HStack(spacing: 25) {
                    storageDonut
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Eligible cleanup candidates").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        categoryLegend
                        Button("Review cleanup") { page = .clean }.buttonStyle(CleanButtonStyle())
                    }
                }
            }
            CleanCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Text("Folder Analyzer").font(.title3.bold()); Spacer(); Button("Choose local folder…") { chooseFolder() }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy) }
                    if toolBusy { ProgressView() }
                    if !folderName.isEmpty { Text(folderName).font(.caption).foregroundStyle(Theme.textMuted) }
                    if let listing = folderListing {
                        if listing.incomplete { Text("Partial scan · unavailable, cloud or external paths skipped.").font(.caption).foregroundStyle(Theme.textMuted) }
                        ForEach(listing.entries.prefix(100)) { item in
                            HStack { Text(URL(fileURLWithPath: item.path).lastPathComponent).lineLimit(1); Spacer(); Text(ByteFormat.string(item.bytes)).monospacedDigit() }.font(.caption).foregroundStyle(Theme.textPrimary)
                        }
                    }
                    if let toolMessage { Text(toolMessage).font(.caption).foregroundStyle(Theme.textMuted) }
                }
            }
            protectionBar
        }
    }
    private var statusPage: some View {
        Group {
            heading("System Status", "Live local readings for storage, memory and CPU.")
            metrics
            CleanCard {
                HStack {
                    Label("Refreshes every five seconds", systemImage: "waveform.path.ecg").foregroundStyle(Theme.textMuted)
                    Spacer()
                    Button("Refresh", action: refreshDevice).buttonStyle(CleanButtonStyle(prominent: false))
                }
            }
        }
    }
    private var toolsPage: some View {
        Group {
            heading("Mole Tools", "Local previews and reviewed tools from Mole V1.78.0. No network or administrator access.")
            CleanCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Optimize & diagnose", systemImage: "gauge.with.dots.needle.67percent").font(.title3.bold())
                        Spacer()
                        Button("Run health check") { runHealth() }.buttonStyle(CleanButtonStyle()).disabled(toolBusy)
                    }
                    if let health = moleculeHealth {
                        Text("Memory: \(health.memory_used_gb, specifier: "%.2f") / \(health.memory_total_gb, specifier: "%.2f") GiB · Uptime: \(health.uptime_days, specifier: "%.1f") days").foregroundStyle(Theme.textMuted)
                        ForEach(health.optimizations) { action in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(action.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                                Text(action.description).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                                optimizeAction(action.action, title: action.name)
                            }.padding(.vertical, 4)
                        }
                    }
                }
            }
            if !optimizationTitle.isEmpty {
                CleanCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(optimizationTitle).font(.title3.bold())
                        Text("Review exact local paths. Nothing is selected automatically; every move is recoverable in Trash.").font(.caption).foregroundStyle(Theme.textMuted)
                        if optimizationItems.isEmpty { Text("No safe local candidates found.").font(.caption).foregroundStyle(Theme.textMuted) }
                        ForEach(optimizationItems) { item in
                            HStack {
                                Toggle("Select \(item.path.lastPathComponent)", isOn: Binding(get: { optimizationSelection.contains(item.id) }, set: { enabled in if enabled { optimizationSelection.insert(item.id) } else { optimizationSelection.remove(item.id) } })).labelsHidden().toggleStyle(.checkbox)
                                VStack(alignment: .leading) { Text(item.path.lastPathComponent); Text(item.path.path).font(.caption2).foregroundStyle(Theme.textMuted).textSelection(.enabled) }
                                Spacer(); Text(ByteFormat.string(item.bytes)).font(.caption)
                            }
                        }
                        Button("Review selected…") {
                            reviewing = optimizationItems.filter { optimizationSelection.contains($0.id) }; showReview = true
                        }.buttonStyle(CleanButtonStyle()).disabled(optimizationSelection.isEmpty || toolBusy || moving)
                    }
                }
            }
            CleanCard {
                HStack {
                    VStack(alignment: .leading, spacing: 4) { Text("Project Purge").font(.title3.bold()); Text("Choose a local project to preview rebuildable artifacts. Source and backups are protected.").font(.caption).foregroundStyle(Theme.textMuted) }
                    Spacer()
                    Button("Choose project…") { chooseProject() }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy || moving || scanning)
                }
            }
            CleanCard {
                HStack {
                    VStack(alignment: .leading, spacing: 4) { Text("Installer cleanup").font(.title3.bold()); Text("Review local DMG, PKG, MPKG, ISO and XIP downloads.").font(.caption).foregroundStyle(Theme.textMuted) }
                    Spacer()
                    Button("Review installers") { page = .clean; expanded.insert(.installers); scan() }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy || moving || scanning)
                }
            }
            CleanCard {
                HStack {
                    VStack(alignment: .leading, spacing: 4) { Text("Slim application preview").font(.title3.bold()); Text("Inspect eligible Intel slices across the whole bundle; optionally save a verified Apple Silicon copy. Originals stay untouched.").font(.caption).foregroundStyle(Theme.textMuted) }
                    Spacer()
                    Button("Choose app…") { chooseSlim() }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy)
                    if slimApp != nil { Button("Save slim copy…") { saveSlimCopy() }.buttonStyle(CleanButtonStyle()).disabled(toolBusy) }
                }
            }
            if toolBusy { ProgressView("Working locally…") }
            if let toolMessage { CleanCard { Text(toolMessage).foregroundStyle(Theme.textMuted).textSelection(.enabled) } }
            protectionBar
        }
    }
    @ViewBuilder private func optimizeAction(_ action: String, title: String) -> some View {
        switch action {
        case "cache_refresh", "saved_state_cleanup", "fix_broken_configs":
            Button("Preview local files…") { previewOptimization(action, title: title) }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy || moving)
        case "prevent_network_dsstore":
            HStack {
                Button("Enable prevention…") { reviewPreferences(action) }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy)
                Button("Restore defaults…") { reviewPreferences(action, restore: true) }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy)
            }
        case "legacy_overrides_audit":
            Button("Review overrides…") { reviewPreferences(action) }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy)
        case "disk_verify":
            Button("Verify startup volume…") { reviewMaintenance(.diskVerify) }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy)
        case "network_optimization":
            Button("Flush local directory cache…") { reviewMaintenance(.dnsCache) }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy)
            Text("No DNS lookup or administrator-only mDNSResponder signal.").font(.caption2).foregroundStyle(Theme.textMuted)
        case "launch_agents_cleanup":
            Button("Audit local LaunchAgents") { auditLaunchAgents() }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy)
        case "periodic_maintenance":
            Text("Periodic scripts are unavailable on macOS 26+.").font(.caption).foregroundStyle(Theme.textMuted)
        case "network_stack_optimize":
            Text("Unavailable: flushing routes/ARP can disrupt active connections and requires administrator access.").font(.caption).foregroundStyle(Theme.textMuted)
        case "disk_permissions_repair", "spotlight_index_optimize", "spotlight_orphan_rules_cleanup":
            Text("Unavailable: privileged system changes require a signed, separately authorized helper; this build does not install one.").font(.caption).foregroundStyle(Theme.textMuted)
        case "quarantine_cleanup":
            Text("Unavailable: download security records are preserved.").font(.caption).foregroundStyle(Theme.textMuted)
        case "sqlite_vacuum", "notification_cleanup", "coreduet_cleanup", "shared_file_list_repair":
            Text("Unavailable: modifying active private OS databases can lose user data or alter synced state.").font(.caption).foregroundStyle(Theme.textMuted)
        case "login_items_audit":
            Button("Inspect local login registrations…") { reviewMaintenance(.loginAudit) }.buttonStyle(CleanButtonStyle(prominent: false)).disabled(toolBusy)
            Text("Read-only output; does not unload or modify registrations.").font(.caption2).foregroundStyle(Theme.textMuted)
        default: Text("Unavailable on this build.").font(.caption).foregroundStyle(Theme.textMuted)
        }
    }
    private func previewOptimization(_ action: String, title: String) {
        toolBusy = true; optimizationTitle = title; optimizationItems = []; optimizationSelection = []
        Task { optimizationItems = await Task.detached(priority: .utility) { CleanerEngine.scanOptimization(action) }.value; toolBusy = false }
    }
    private func reviewPreferences(_ action: String, restore: Bool = false) {
        let plan = LocalMaintenance.preview(action, restore: restore)
        toolMessage = nil
        guard !plan.isEmpty else { toolMessage = "No matching preference changes needed."; return }
        let alert = NSAlert(); alert.messageText = "Review local preference changes"
        alert.informativeText = plan.map { "\($0.key): \($0.current.rawValue) → \($0.desired == .absent ? "macOS default" : $0.desired.rawValue)" }.joined(separator: "\n") + "\n\nOnly these keys change. No app is restarted. Finder may apply changes next launch."
        alert.addButton(withTitle: "Apply changes"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let failed = LocalMaintenance.apply(plan)
        toolMessage = failed.isEmpty ? "Local preferences updated and verified." : "Some keys could not be changed: " + failed.joined(separator: ", ")
    }
    private func reviewMaintenance(_ action: LocalMaintenance.Action) {
        let alert = NSAlert(); alert.messageText = action == .diskVerify ? "Verify startup volume" : action == .loginAudit ? "Inspect local login registrations" : "Flush local directory cache"
        alert.informativeText = action == .diskVerify ? "Read-only verification of the mounted startup filesystem. macOS may reject the request or require its own authorization. No repairs are made. This can take several minutes." : action == .loginAudit ? "Read-only local background and login registrations. The report stays in this window; no data is sent and no registrations are changed." : "Flush the local directory cache without DNS lookup or root access. Active lookups may use a fresh cache later. The administrator-only mDNSResponder signal is not sent."
        alert.addButton(withTitle: "Run local command"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        toolBusy = true; toolMessage = nil
        Task { let result = await Task.detached(priority: .utility) { Result { try LocalMaintenance.execute(action) } }.value
            switch result { case .success(let output): toolMessage = output; case .failure(let e): toolMessage = "Operation did not complete: " + e.localizedDescription }
            toolBusy = false
        }
    }
    private func auditLaunchAgents() {
        toolBusy = true; toolMessage = nil
        Task { let result = await Task.detached(priority: .utility) { LocalMaintenance.launchAgentAudit() }.value
            toolMessage = result.isEmpty ? "No missing local LaunchAgent programs found in readable entries." : result.map { "\($0.name): \($0.detail)" }.joined(separator: "\n")
            toolBusy = false
        }
    }

    private func runHealth() {
        toolBusy = true; toolMessage = nil
        Task { let result = await Task.detached(priority: .utility) { Result { try MoleOffline.health() } }.value
            switch result { case .success(let health): moleculeHealth = health; case .failure(let e): toolMessage = e.localizedDescription }
            toolBusy = false
        }
    }
    private func chooseProject() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        toolBusy = true; toolMessage = nil
        Task { let result = await Task.detached(priority: .utility) { Result { try CleanerEngine.scanProject(url) } }.value
            switch result {
            case .success(let items):
                candidates.removeAll { item in items.contains { $0.path == item.path } }; candidates += items
                selected.removeAll(); expanded.insert(.developer); page = .developer
                if items.isEmpty { toolMessage = "No safe, rebuildable artifacts found for that project."; page = .tools }
            case .failure(let e): toolMessage = e.localizedDescription
            }
            toolBusy = false
        }
    }
    private func chooseSlim() {
        let panel = NSOpenPanel(); panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, url.pathExtension.lowercased() == "app", MoleOffline.local(url) else { return }
        toolBusy = true; toolMessage = nil; slimApp = nil; slimPlan = nil
        Task { let result = await Task.detached(priority: .utility) { Result { try MoleOffline.slimPreview(url) } }.value
            switch result { case .success(let plan):
                toolMessage = "\(url.lastPathComponent): \(ByteFormat.string(plan.bytes)) of Intel code across \(plan.slices.count) eligible binaries.\n" + plan.slices.prefix(40).map { $0.relative }.joined(separator: "\n")
                if plan.bytes > 0 { slimApp = url; slimPlan = plan }
            case .failure(let e): toolMessage = e.localizedDescription }
            toolBusy = false
        }
    }
    private func saveSlimCopy() {
        guard let app = slimApp, let reviewed = slimPlan else { return }
        let panel = NSSavePanel(); panel.nameFieldStringValue = app.deletingPathExtension().lastPathComponent + "-AppleSilicon.app"
        panel.message = "A separate local copy will be processed. Originals are never modified. The copy must retain its original Developer ID signature."
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        // Save panel is the explicit authorization for the one named new file.
        guard !FileManager.default.fileExists(atPath: destination.path) else { toolMessage = "Choose an unused filename; no existing app will be replaced."; return }
        toolBusy = true; toolMessage = nil
        Task { let result = await Task.detached(priority: .utility) { Result { try MoleOffline.slimCopy(app, destination: destination, reviewed: reviewed) } }.value
            switch result { case .success: toolMessage = "Verified copy saved at \(destination.path). Original unchanged."
            case .failure(let e): toolMessage = "No copy published. Original unchanged. \(e.localizedDescription)" }
            toolBusy = false
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        toolBusy = true; folderListing = nil; folderName = url.path; toolMessage = nil
        Task { let result = await Task.detached(priority: .utility) { Result { try MoleOffline.folder(url) } }.value
            switch result { case .success(let listing): folderListing = listing; case .failure(let e): toolMessage = e.localizedDescription }
            toolBusy = false
        }
    }

    private var historyPage: some View {
        Group {
            heading("History", "Local records of reviewed cleanup actions.")
            if history.isEmpty { CleanCard { Label("No cleanup actions yet.", systemImage: "clock").foregroundStyle(Theme.textMuted).padding(15) } }
            ForEach(history) { record in
                CleanCard {
                    HStack {
                        Image(systemName: "trash").foregroundStyle(Theme.accent).font(.system(size: 18))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(record.count) items moved to Trash").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textPrimary)
                            Text(record.date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(ByteFormat.string(record.bytes)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                            if record.failed > 0 { Text("\(record.failed) failed").font(.system(size: 11)).foregroundStyle(Theme.coral) }
                        }
                    }
                }
            }
        }
    }
    private var settingsPage: some View {
        Group {
            heading("Settings", "Make SibilClean yours.")
            CleanCard {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Appearance").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        Text("Choose a light or dark interface, or follow macOS.").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                    }
                    Spacer()
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppearanceChoice.allCases) { choice in Text(choice.rawValue).tag(choice.rawValue) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 210)
                }
            }
            CleanCard {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Updates").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        Text("Check the latest release and download verified updates.").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                    }
                    Spacer()
                    Button { showUpdate = true } label: { Label("Check for Updates", systemImage: "arrow.triangle.2.circlepath") }.buttonStyle(CleanButtonStyle(prominent: false))
                }
            }
            protectionBar
        }
    }

    private func scan() {
        guard !scanning, !moving else { return }
        scanning = true
        selected.removeAll()
        Task {
            let result = await Task.detached(priority: .utility) { CleanerEngine.scan() }.value
            candidates = result
            lastScan = .now
            scanning = false
        }
    }
    private func refreshDevice() {
        Task {
            let current = await Task.detached(priority: .utility) { CleanerEngine.diskSnapshot() }.value
            snapshot = current
        }
    }
    private func scanApps() {
        guard !appsLoading else { return }
        appsLoading = true
        appDetails = [:]
        appExpanded = nil
        Task {
            let result = await Task.detached(priority: .utility) { CleanerEngine.scanApps() }.value
            apps = result
            appsLoading = false
            appsScanned = true
        }
    }
    private func scanAppDetails(_ app: ScannedApp) {
        let id = app.path.path
        guard appDetails[id] == nil, !appDetailsLoading.contains(id) else { return }
        appDetailsLoading.insert(id)
        Task {
            let result = await Task.detached(priority: .utility) { CleanerEngine.appLeftovers(bundleID: app.bundleID, name: app.name) }.value
            appDetails[id] = result
            appDetailsLoading.remove(id)
        }
    }
    private func recordCleanup(_ result: CleanerOutcome) {
        var records = history
        records.insert(CleanupRecord(date: .now, count: result.movedCount, bytes: result.movedBytes, failed: result.failures.count), at: 0)
        historyData = (try? JSONEncoder().encode(Array(records.prefix(100)))) ?? historyData
    }
    private func moveReviewedApp() {
        guard !moving, let app = appReview else { return }
        let leftovers = reviewingLeftovers.filter { selectedLeftovers.contains($0.id) }
        moving = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { CleanerEngine.trashApps([app], leftovers: leftovers) }.value
            appOutcome = result
            recordCleanup(result)
            moving = false
            showAppReview = false
            appReview = nil
            reviewingLeftovers = []
            selectedLeftovers.removeAll()
            scanApps()
            scan()
            refreshDevice()
        }
    }
    private func moveReviewed() {
        guard !moving, !reviewing.isEmpty else { return }
        moving = true
        let frozenPlan = reviewing
        Task {
            let result = await Task.detached(priority: .userInitiated) { CleanerEngine.trash(frozenPlan) }.value
            outcome = result
            if page == .tools { toolMessage = "Moved \(result.movedCount) selected items to Trash. \(result.failures.count) skipped/failed."; optimizationItems = []; optimizationSelection = [] }
            recordCleanup(result)
            moving = false
            showReview = false
            reviewing = []
            selected.removeAll()
            scan()
            refreshDevice()
        }
    }
}
