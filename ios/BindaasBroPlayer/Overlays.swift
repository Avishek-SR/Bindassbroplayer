import SwiftUI

// MARK: - Downloads Modal

struct DownloadsOverlayView: View {
    @EnvironmentObject private var controller: PlayerController

    var body: some View {
        let sorted = controller.downloads.values.sorted { lhs, rhs in
            let lRank = lhs.isActive ? 0 : (lhs.isCompleted ? 1 : 2)
            let rRank = rhs.isActive ? 0 : (rhs.isCompleted ? 1 : 2)
            if lRank != rRank { return lRank < rRank }
            return lhs.taskId > rhs.taskId
        }

        ZStack {
            Color.black.opacity(0.84).ignoresSafeArea().onTapGesture { controller.showDownloadsDialog = false }
            VStack(spacing: 12) {
                HStack {
                    Label("Downloads (\(sorted.count))", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                    Spacer()
                    if sorted.contains(where: { $0.isCompleted || $0.isFailed }) {
                        Button("Clear") { controller.clearFinishedDownloads() }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(GoldPalette.textGoldLight)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .goldCard(cornerRadius: 8)
                    }
                    Button("Close") { controller.showDownloadsDialog = false }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(GoldPalette.textOnGold)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(GoldPalette.goldSelectedPill)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Text("Saved to Files → On My iPhone → Bindaas Bro Player")
                    .font(.system(size: 11))
                    .foregroundColor(GoldPalette.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if sorted.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle").font(.system(size: 40)).foregroundColor(GoldPalette.goldPrimary.opacity(0.6))
                        Text("No downloads yet").font(.system(size: 15, weight: .bold)).foregroundColor(GoldPalette.goldBright)
                        Text("Tap Download on any Movie or Episode for offline playback.")
                            .font(.system(size: 12))
                            .foregroundColor(GoldPalette.textMuted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.vertical, 40)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(sorted) { task in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(task.title)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundColor(GoldPalette.goldBright)
                                            .lineLimit(1)
                                        Text(downloadDetailText(task))
                                            .font(.system(size: 11))
                                            .foregroundColor(task.isFailed ? GoldPalette.errorRose : GoldPalette.textMuted)
                                            .lineLimit(1)
                                        if task.isActive || task.isCompleted {
                                            ProgressView(value: task.isCompleted ? 1.0 : Double(task.progressPercent) / 100.0)
                                                .tint(GoldPalette.goldBright)
                                        }
                                    }
                                    if task.isCompleted {
                                        Button { controller.playOfflineDownload(task) } label: {
                                            Text("Play")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundColor(GoldPalette.textOnGold)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(GoldPalette.goldSelectedPill)
                                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                        }
                                    }
                                    Button { controller.removeDownload(task.key) } label: {
                                        Image(systemName: "trash").foregroundColor(GoldPalette.amberWarn)
                                    }
                                }
                                .padding(10)
                                .goldCard(cornerRadius: 10, background: GoldPalette.obsidianCard, borderColor: GoldPalette.goldHairline)
                            }
                        }
                    }
                    .frame(maxHeight: 360)
                }
            }
            .padding(18)
            .frame(maxWidth: 540)
            .goldCard(cornerRadius: 16, background: GoldPalette.obsidianPanel, borderColor: GoldPalette.goldPrimary, borderWidth: 1.4)
            .padding(18)
        }
    }

    private func downloadDetailText(_ t: DownloadTaskInfo) -> String {
        let dlMb = Double(t.bytesDownloaded) / 1_048_576.0
        let totMb = Double(t.bytesTotal) / 1_048_576.0
        let speed = OrderHelpers.formatBytesSpeed(t.speedBytesPerSec)
        let speedSuffix = speed.isEmpty ? "" : " • \(speed)"
        if t.isCompleted {
            return t.bytesTotal > 0 ? String(format: "%.1f MB • Completed", totMb) : "Completed • Offline ready"
        }
        if t.isFailed { return "Failed or cancelled" }
        if t.bytesTotal > 0 { return String(format: "%.1f / %.1f MB (%d%%)%@", dlMb, totMb, t.progressPercent, speedSuffix) }
        if t.bytesDownloaded > 0 { return String(format: "%.1f MB downloaded%@", dlMb, speedSuffix) }
        return "Queued..."
    }
}

// MARK: - Parental PIN Overlay

struct ParentalPinOverlayView: View {
    @EnvironmentObject private var controller: PlayerController
    let mode: ParentalModalMode

    @State private var enteredPin = ""
    @State private var firstStepPin: String?
    @State private var errorMsg = ""

    var body: some View {
        let title: String = {
            switch mode {
            case .unlockSession: return "Parental Lock Required"
            case .disableLock: return "Enter PIN to Disable Lock"
            case .enableWithNewPin: return firstStepPin == nil ? "Create 4-Digit PIN" : "Confirm 4-Digit PIN"
            case .changePin: return firstStepPin == nil ? "Enter New 4-Digit PIN" : "Confirm New PIN"
            }
        }()

        ZStack {
            Color(hex: 0x040306, alpha: 0.90).ignoresSafeArea()
            VStack(spacing: 12) {
                HStack {
                    Label(title, systemImage: "lock.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                    Spacer()
                    Button { controller.parentalModalMode = nil } label: {
                        Image(systemName: "xmark")
                            .foregroundColor(GoldPalette.textGoldLight)
                            .padding(8)
                            .background(GoldPalette.goldTile)
                            .clipShape(Circle())
                    }
                }

                Text("Default PIN is 0000")
                    .font(.system(size: 12))
                    .foregroundColor(GoldPalette.textMuted)

                HStack(spacing: 12) {
                    ForEach(0..<4, id: \.self) { idx in
                        let filled = idx < enteredPin.count
                        ZStack {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(filled ? Color(hex: 0x2E220A) : Color(hex: 0x0E0B07))
                                .frame(width: 48, height: 46)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(!errorMsg.isEmpty ? GoldPalette.errorRose : (filled ? GoldPalette.goldBright : GoldPalette.goldHairline), lineWidth: 1.4))
                            if filled {
                                Circle().fill(GoldPalette.goldBright).frame(width: 12, height: 12)
                            }
                        }
                    }
                }

                if !errorMsg.isEmpty {
                    Text(errorMsg).font(.system(size: 12, weight: .semibold)).foregroundColor(GoldPalette.errorRose)
                }

                let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["CLR", "0", "DEL"]]
                VStack(spacing: 8) {
                    ForEach(rows, id: \.self) { row in
                        HStack(spacing: 10) {
                            ForEach(row, id: \.self) { key in
                                Button {
                                    handleKey(key)
                                } label: {
                                    Text(key)
                                        .font(.system(size: key == "CLR" || key == "DEL" ? 13 : 19, weight: .bold))
                                        .foregroundColor(GoldPalette.textGoldLight)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 46)
                                        .goldCard(cornerRadius: 10, background: GoldPalette.goldTile)
                                }
                                .buttonStyle(GoldPressButtonStyle())
                            }
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 360)
            .goldCard(cornerRadius: 18, background: GoldPalette.obsidianGlass, borderColor: GoldPalette.goldPrimary.opacity(0.8), borderWidth: 1.5)
            .padding(20)
        }
    }

    private func handleKey(_ key: String) {
        errorMsg = ""
        if key == "CLR" { enteredPin = ""; return }
        if key == "DEL" { if !enteredPin.isEmpty { enteredPin.removeLast() }; return }
        guard enteredPin.count < 4 else { return }
        enteredPin.append(key)
        guard enteredPin.count == 4 else { return }

        switch mode {
        case .unlockSession, .disableLock:
            if !controller.verifyParentalPin(enteredPin) {
                errorMsg = "Incorrect PIN. Try again."
                enteredPin = ""
            }
        case .enableWithNewPin, .changePin:
            if let first = firstStepPin {
                if first == enteredPin {
                    let isEnable: Bool
                    if case .enableWithNewPin = mode { isEnable = true } else { isEnable = false }
                    controller.saveNewParentalPin(enteredPin, enableParental: isEnable)
                } else {
                    errorMsg = "PINs did not match. Try again."
                    firstStepPin = nil
                    enteredPin = ""
                }
            } else {
                firstStepPin = enteredPin
                enteredPin = ""
            }
        }
    }
}

// MARK: - Category Lock Manager

struct CategoryLockManagerView: View {
    @EnvironmentObject private var controller: PlayerController
    @State private var activeTab: MediaSection = .live

    var body: some View {
        let categories: [MediaCategory] = {
            switch activeTab {
            case .live: return controller.content.liveCategories
            case .movies: return controller.content.vodCategories
            case .series: return controller.content.seriesCategories
            }
        }()

        ZStack {
            Color.black.opacity(0.88).ignoresSafeArea().onTapGesture { controller.showCategoryLockManager = false }
            VStack(spacing: 12) {
                HStack {
                    Label("Lock Categories", systemImage: "shield.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                    Spacer()
                    Button("Done") { controller.showCategoryLockManager = false }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(GoldPalette.textOnGold)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(GoldPalette.goldSelectedPill)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                HStack(spacing: 8) {
                    ForEach(MediaSection.allCases, id: \.self) { sec in
                        let sel = activeTab == sec
                        Button { activeTab = sec } label: {
                            Text(sec.displayTitle)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(sel ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(sel ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    Spacer()
                }
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(categories) { cat in
                            let manual = controller.settings.parentalLockedCategoryIds.contains(cat.id)
                            let auto = controller.settings.parentalLockAdultAuto && ParentalHelper.isAdultText(cat.name)
                            let locked = manual || auto
                            Button { controller.toggleCategoryLock(cat.id) } label: {
                                HStack {
                                    Image(systemName: locked ? "lock.fill" : "lock.open")
                                        .foregroundColor(locked ? GoldPalette.goldBright : GoldPalette.textMuted)
                                    Text("\(cat.name) (\(cat.count))")
                                        .font(.system(size: 13.5))
                                        .foregroundColor(GoldPalette.textGoldLight)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(manual ? "Locked" : (auto ? "Auto 18+" : "Open"))
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(locked ? GoldPalette.goldBright : GoldPalette.textMuted)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .goldCard(cornerRadius: 9, background: locked ? GoldPalette.goldHeroTile : GoldPalette.goldTile)
                            }
                        }
                    }
                }
                .frame(maxHeight: 380)
            }
            .padding(18)
            .frame(maxWidth: 520)
            .goldCard(cornerRadius: 16, background: GoldPalette.obsidianGlass, borderColor: GoldPalette.goldPrimary, borderWidth: 1.4)
            .padding(18)
        }
    }
}

// MARK: - Trial Expired Gate

struct TrialExpiredGateView: View {
    @EnvironmentObject private var controller: PlayerController

    var body: some View {
        let lic = controller.deviceLicense
        let qrUrl = lic.effectiveQrUrl()
        let actUrl = qrUrl.contains("?") ? "\(qrUrl)&tab=activate" : "\(qrUrl)?tab=activate"

        ZStack {
            Color(hex: 0x050407, alpha: 0.92).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    Label(lic.status == "banned" ? "Device Access Suspended" : "7-Day Free Trial Expired", systemImage: "lock.fill")
                        .font(.system(size: 19, weight: .heavy))
                        .foregroundColor(GoldPalette.goldBright)

                    Text("Scan or tap the QR code to auto-login on our activation portal and activate your MAC address.")
                        .font(.system(size: 13))
                        .foregroundColor(GoldPalette.textGoldLight)
                        .multilineTextAlignment(.center)

                    BindaasQrCodeBox(content: qrUrl, size: 120) {
                        controller.openExternalUrl(actUrl)
                    }

                    credentialTile("MAC Address", lic.macAddress)
                    credentialTile("Device Key", lic.deviceKey)

                    HStack(spacing: 10) {
                        Button { controller.syncCloudNow() } label: {
                            Label("Check Activation", systemImage: "arrow.clockwise")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(GoldPalette.textOnGold)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 10)
                                .background(GoldPalette.goldSelectedPill)
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        Button { controller.openExternalUrl(actUrl) } label: {
                            Label("Open Portal", systemImage: "safari")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(GoldPalette.goldBright)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 10)
                                .goldCard(cornerRadius: 9)
                        }
                        Button("Playlists") {
                            controller.showTrialExpiredGate = false
                            controller.navigate(to: .playlists)
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(GoldPalette.textGoldLight)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .goldCard(cornerRadius: 9)
                    }
                }
                .padding(22)
                .frame(maxWidth: 460)
                .goldCard(cornerRadius: 18, background: GoldPalette.obsidianPanel, borderColor: GoldPalette.goldBright, borderWidth: 1.6)
                .padding(20)
            }
        }
    }

    private func credentialTile(_ label: String, _ value: String) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(label).font(.system(size: 10.5)).foregroundColor(GoldPalette.textMuted)
                Text(value).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundColor(GoldPalette.goldBright)
            }
            Spacer()
            Button { controller.copyToClipboard(label: label, value: value) } label: {
                Image(systemName: "doc.on.doc").foregroundColor(GoldPalette.goldBright).padding(8).goldCard(cornerRadius: 6)
            }
        }
        .padding(11)
        .background(Color(hex: 0x0A0805))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GoldPalette.goldHairline, lineWidth: 1))
    }
}

// MARK: - Notifications & Support & Update Overlays

struct NotificationsOverlayView: View {
    @EnvironmentObject private var controller: PlayerController

    var body: some View {
        ZStack {
            Color(hex: 0x050407, alpha: 0.85).ignoresSafeArea().onTapGesture { controller.showNotificationsDialog = false }
            VStack(spacing: 12) {
                HStack {
                    Label("Notifications", systemImage: "bell.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                    Spacer()
                    if controller.unreadNotificationsCount > 0 {
                        Button("Mark All Read") { controller.markAllNotificationsRead() }
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(GoldPalette.liveGreen)
                    }
                    Button { controller.showNotificationsDialog = false } label: {
                        Image(systemName: "xmark").foregroundColor(GoldPalette.goldBright).padding(7).goldCard(cornerRadius: 8)
                    }
                }
                if controller.notifications.isEmpty {
                    Text("No notifications yet. Messages sent by Admin / Reseller appear here.")
                        .font(.system(size: 13))
                        .foregroundColor(GoldPalette.textMuted)
                        .padding(.vertical, 36)
                        .multilineTextAlignment(.center)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(controller.notifications) { item in
                                Button {
                                    if !item.isRead { controller.markNotificationRead(item.id) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            if !item.isRead { Circle().fill(GoldPalette.goldBright).frame(width: 8, height: 8) }
                                            Text(item.title).font(.system(size: 14, weight: .bold)).foregroundColor(GoldPalette.goldBright).lineLimit(1)
                                            Spacer()
                                            Text("\(item.senderName)").font(.system(size: 10.5)).foregroundColor(GoldPalette.textMuted)
                                        }
                                        Text(item.message).font(.system(size: 12.5)).foregroundColor(GoldPalette.textGoldLight).multilineTextAlignment(.leading)
                                    }
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .goldCard(cornerRadius: 12, background: item.isRead ? GoldPalette.glassicoCard : GoldPalette.glassicoFocusCard)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 340)
                }
            }
            .padding(18)
            .frame(maxWidth: 500)
            .goldCard(cornerRadius: 18, background: GoldPalette.glassicoPanel, borderColor: GoldPalette.goldBright, borderWidth: 1.4)
            .padding(18)
        }
    }
}

struct ContactSupportOverlayView: View {
    @EnvironmentObject private var controller: PlayerController

    var body: some View {
        let contact = controller.supportContact
        let lic = controller.deviceLicense
        let prefill = "Hello, I need support for Bindaas Bro Player (iOS). MAC: \(lic.macAddress) | Device Key: \(lic.deviceKey)"

        ZStack {
            Color(hex: 0x050407, alpha: 0.85).ignoresSafeArea().onTapGesture { controller.showContactDialog = false }
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Contact Owner & Support").font(.system(size: 17, weight: .bold)).foregroundColor(GoldPalette.goldBright)
                        Text("MAC: \(lic.macAddress) • Key: \(lic.deviceKey)").font(.system(size: 11)).foregroundColor(GoldPalette.textMuted)
                    }
                    Spacer()
                    Button { controller.showContactDialog = false } label: {
                        Image(systemName: "xmark").foregroundColor(GoldPalette.goldBright).padding(7).goldCard(cornerRadius: 8)
                    }
                }
                HStack(spacing: 10) {
                    let tg = contact.telegramHandle.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
                    if !tg.isEmpty {
                        supportTile("Telegram", "@\(tg)", "paperplane.fill", Color(hex: 0x38BDF8)) {
                            controller.openExternalUrl("https://t.me/\(tg.urlQueryEncoded)")
                        }
                    }
                    let wa = contact.whatsappNumber.filter(\.isNumber)
                    if !wa.isEmpty {
                        supportTile("WhatsApp", "+\(wa)", "message.fill", GoldPalette.liveGreen) {
                            controller.openExternalUrl("https://wa.me/\(wa)?text=\(prefill.urlQueryEncoded)")
                        }
                    }
                    let mail = contact.supportEmail.trimmingCharacters(in: .whitespaces)
                    if !mail.isEmpty {
                        supportTile("Email", mail, "envelope.fill", GoldPalette.goldBright) {
                            controller.openExternalUrl("mailto:\(mail)?subject=\("Bindaas Bro Player Support".urlQueryEncoded)&body=\(prefill.urlQueryEncoded)")
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 480)
            .goldCard(cornerRadius: 18, background: GoldPalette.glassicoPanel, borderColor: GoldPalette.goldBright, borderWidth: 1.4)
            .padding(18)
        }
    }

    private func supportTile(_ title: String, _ sub: String, _ icon: String, _ accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 22))
                    .foregroundColor(accent)
                    .frame(width: 46, height: 46)
                    .background(accent.opacity(0.16))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(accent.opacity(0.7), lineWidth: 1.2))
                Text(title).font(.system(size: 13.5, weight: .bold)).foregroundColor(GoldPalette.goldBright)
                Text(sub).font(.system(size: 10.5)).foregroundColor(GoldPalette.textMuted).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
            .goldCard(cornerRadius: 14, background: GoldPalette.glassicoCard)
        }
    }
}

struct AppUpdateOverlayView: View {
    @EnvironmentObject private var controller: PlayerController

    var body: some View {
        guard let info = controller.availableAppUpdate else { return AnyView(EmptyView()) }
        return AnyView(
            ZStack {
                Color(hex: 0x050407, alpha: 0.85).ignoresSafeArea()
                VStack(alignment: .leading, spacing: 12) {
                    Label("Update Available: v\(info.versionName)", systemImage: "arrow.down.app.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                    Text("Current: v\(AppConstants.versionName) → New: v\(info.versionName) (Build \(info.versionCode))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(GoldPalette.goldHighlight)
                    if !info.releaseNotes.isEmpty {
                        Text(info.releaseNotes)
                            .font(.system(size: 12.5))
                            .foregroundColor(GoldPalette.textGoldLight)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: 0x0A0805))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    HStack {
                        Spacer()
                        if !info.forceUpdate {
                            Button("Later") { controller.showAppUpdateDialog = false }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(GoldPalette.textGoldLight)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .goldCard(cornerRadius: 9)
                        }
                        Button("Update App") { controller.openUpdateUrl() }
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(GoldPalette.textOnGold)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(GoldPalette.goldSelectedPill)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                }
                .padding(20)
                .frame(maxWidth: 440)
                .goldCard(cornerRadius: 18, background: GoldPalette.glassicoPanel, borderColor: GoldPalette.goldBright, borderWidth: 1.5)
                .padding(20)
            }
        )
    }
}
