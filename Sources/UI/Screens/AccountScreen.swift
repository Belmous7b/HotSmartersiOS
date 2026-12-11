import SwiftUI
import PhotosUI
import UIKit

/// Shows activation status/plan/expiry, device MAC + key, profile and stats.
/// Mirrors Android `AccountScreen`.
struct AccountScreen: View {
    let onBack: () -> Void

    @EnvironmentObject var repo: ContentRepository
    @EnvironmentObject var activation: ActivationStore

    @State private var name = ""
    @State private var avatarPath = ""
    @State private var editName = false
    @State private var tempName = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var screenTime = ""
    @State private var favCount = 0
    @State private var playlists: [Playlist] = []

    private var plan: String { activation.current?.plan ?? "" }
    private var planLabel: String {
        switch plan { case "half_year": return "6 Months"; case "year": return "1 Year"
        case "lifetime": return "Lifetime"; case "trial": return "Trial"; case "": return "—"; default: return plan }
    }
    private var expiry: String {
        if plan == "lifetime" { return "Lifetime" }
        if let e = activation.current?.expiresAt { return String(e.prefix(10)) }
        return "—"
    }

    var body: some View {
        VStack(spacing: 0) {
            ApkTopBar(title: tr("Account"), onBack: onBack)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    profileCard

                    VStack(alignment: .leading, spacing: 0) {
                        ApkSectionHeader(icon: "chart.bar.fill", title: tr("Your stats"))
                        VStack(spacing: 0) {
                            statRow(tr("Screen time"), screenTime)
                            statRow(tr("Playlists"), "\(playlists.count)")
                            statRow(tr("Favorites"), "\(favCount)")
                            statRow(tr("Current library"), "\(repo.live.count) live • \(repo.movies.count) movies • \(repo.series.count) series")
                        }
                        .padding(.horizontal, 18).padding(.vertical, 6)
                        .apkCard()
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        ApkSectionHeader(icon: "laptopcomputer.and.iphone", title: tr("Device"))
                        VStack(spacing: 0) {
                            statRow("MAC", DeviceId.get())
                            statRow(tr("Key"), DeviceId.key())
                            statRow(tr("Subscription"), planLabel)
                            statRow(tr("Expires"), expiry)
                            statRow(tr("Playlist"), repo.sourceLabel.ifBlank("—"))
                        }
                        .padding(.horizontal, 18).padding(.vertical, 6)
                        .apkCard()
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        ApkSectionHeader(icon: "list.bullet.rectangle.fill", title: tr("Your playlists"))
                        VStack(spacing: 0) {
                            if playlists.isEmpty {
                                Text(tr("None yet.")).font(.system(size: 15)).foregroundStyle(Color.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                            } else {
                                ForEach(playlists) { p in statRow(p.name, p.type.rawValue.uppercased()) }
                            }
                        }
                        .padding(.horizontal, 18).padding(.vertical, 6)
                        .apkCard()
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
            }
        }
        .brandBackground()
        .task { reload() }
        .onChange(of: photoItem) { item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self) {
                    if let path = saveAvatar(data) { Prefs.setProfileAvatar(path); avatarPath = path }
                }
            }
        }
        .appDialog(isPresented: $editName) {
            AppDialogCard(title: "Your name", confirmText: "Save",
                          onConfirm: { Prefs.setProfileName(tempName.trimmingCharacters(in: .whitespaces)); name = tempName.trimmingCharacters(in: .whitespaces); editName = false },
                          dismissText: "Cancel", onDismiss: { editName = false }) {
                TextField("Name", text: $tempName).padding(12).background(Color.darkSurface2).clipShape(RoundedRectangle(cornerRadius: 10)).foregroundStyle(.white)
            }
        }
    }

    /// APK profile card: crimson-tinted panel, avatar in a red ring with a camera
    /// badge, name + edit, a green status chip, and MAC / KEY chips on the right.
    private var profileCard: some View {
        HStack(alignment: .center, spacing: 18) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        Color(hex: 0x1C1C22)
                        if !avatarPath.isEmpty, let img = loadAvatar(avatarPath) {
                            Image(uiImage: img).resizable().scaledToFill()
                        } else {
                            Text(String(name.prefix(1)).ifBlank("?").uppercased())
                                .font(.system(size: 30, weight: .bold)).foregroundStyle(Color.hotRed)
                        }
                    }
                    .frame(width: 84, height: 84)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.hotRed, lineWidth: 2.5))
                    Image(systemName: "camera.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.hotRed, in: Circle())
                        .overlay(Circle().stroke(Color(hex: 0x16161A), lineWidth: 2))
                        .offset(x: 4, y: 4)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text(name.ifBlank("Guest")).font(.system(size: 24, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Button { tempName = name; editName = true } label: {
                        Image(systemName: "pencil").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                if !plan.isEmpty {
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: 0x22C58B)).frame(width: 7, height: 7)
                        Text(planLabel).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0x22C58B))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color(hex: 0x22C58B).opacity(0.14), in: Capsule())
                }
                Text(tr("Tap the photo to change it")).font(.system(size: 12)).foregroundStyle(Color.textSecondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                idChip("MAC", DeviceId.get())
                idChip("KEY", DeviceId.key())
            }
        }
        .padding(20)
        .background(
            LinearGradient(colors: [Color(hex: 0x4A0B14), Color(hex: 0x1A0A0E), Color(hex: 0x121216)],
                           startPoint: .leading, endPoint: .trailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.hotRed.opacity(0.25), lineWidth: 1))
    }

    private func idChip(_ label: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 11, weight: .heavy)).kerning(0.6).foregroundStyle(Color.hotRed)
            Text(value).font(.system(size: 14, weight: .semibold).monospacedDigit()).foregroundStyle(.white).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Color.textSecondary).font(.system(size: 15))
            Spacer()
            Text(value).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(1)
        }
        .padding(.vertical, 10)
    }

    private func reload() {
        name = Prefs.profileName()
        avatarPath = Prefs.profileAvatar()
        screenTime = StatsStore.formatted()
        favCount = FavoritesStore.items().count
        playlists = Prefs.playlists()
    }

    private func loadAvatar(_ path: String) -> UIImage? { UIImage(contentsOfFile: path) }

    private func saveAvatar(_ data: Data) -> String? {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("avatar_\(Int(Date().timeIntervalSince1970)).jpg")
        do { try data.write(to: file); return file.path } catch { return nil }
    }
}
