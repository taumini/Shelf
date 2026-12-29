import SwiftUI
import AppKit

/// 设置项右侧的问号图标，悬停显示说明，避免长段说明把窗口撑高。
private struct HelpTip: View {
    let text: String

    var body: some View {
        Image(systemName: "questionmark.circle")
            .font(.system(size: 12))
            .foregroundColor(.secondary)
            .help(text)
            .accessibilityLabel(text)
    }
}

struct SettingsView: View {
    @ObservedObject var updater: Updater
    @AppStorage(Updater.autoUpdateKey) private var autoUpdate = true

    private var updateButtonTitle: String {
        switch updater.phase {
        case .checking: return "正在检查…"
        case .downloading: return "正在下载…"
        case .downloaded: return "安装并重启"
        case .installing: return "正在安装…"
        case .available: return "下载更新"
        default: return "检查更新"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                    .resizable()
                    .frame(width: 40, height: 40)
                    .cornerRadius(9)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shelf")
                        .font(.system(size: 16, weight: .semibold))
                    Text("个人图书管理")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("软件更新")
                    .font(.system(size: 12, weight: .semibold))
                HStack {
                    Toggle("自动更新", isOn: $autoUpdate)
                    Spacer()
                    HelpTip(text: "每次启动 Shelf 时检查一次 GitHub Releases，发现新版本时弹窗提示「更新 / 忽略」；点击更新后下载，下载完成点「安装并重启」即可。关闭后仍可手动点击「检查更新」。")
                }
                HStack(spacing: 8) {
                    Button(updateButtonTitle) { updater.primaryAction() }
                        .controlSize(.small)
                        .disabled(updater.isBusy)
                    Button("项目主页") { NSWorkspace.shared.open(Updater.homepageURL) }
                        .controlSize(.small)
                    if case .failed = updater.phase {
                        Button("手动更新") {
                            NSWorkspace.shared.open(updater.releasePageURL ?? Updater.fallbackReleasePageURL)
                        }
                        .controlSize(.small)
                    }
                    Spacer()
                }
                updateDetail
            }

            Divider()

            HStack {
                Spacer()
                Text(AppVersion.display)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
        }
        .padding(20)
        .frame(width: 410, alignment: .leading)
    }

    @ViewBuilder
    private var updateDetail: some View {
        switch updater.phase {
        case .idle:
            EmptyView()
        case .checking:
            Text("正在检查 GitHub 上的最新版本…")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .upToDate:
            Text("已是最新版本（v\(Updater.currentVersion)）")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        case .available(let version):
            Text("发现新版本 v\(version)（当前 v\(Updater.currentVersion)）")
                .font(.system(size: 10))
                .foregroundColor(.green)
        case .downloading(_, let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress)
                    .frame(width: 200)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundColor(.secondary)
            }
        case .downloaded(let version):
            Text("v\(version) 已下载，点击「安装并重启」完成更新。")
                .font(.system(size: 10))
                .foregroundColor(.green)
                .fixedSize(horizontal: false, vertical: true)
        case .installing(let version):
            Text("正在安装 v\(version)，完成后会自动重启…")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        case .failed(let detail):
            Text("更新失败：\(detail)")
                .font(.system(size: 10))
                .foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
