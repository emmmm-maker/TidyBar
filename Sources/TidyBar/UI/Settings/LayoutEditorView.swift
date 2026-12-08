import SwiftUI
import TidyBarCore

/// 拖拽式菜单栏三分区编辑器（显示 / 隐藏 / 始终隐藏），同时支持右键与快捷菜单无障碍移动。
struct LayoutEditorView: View {
    let appState: AppState
    @State private var searchText: String = ""
    @State private var hoveredDropSection: MenuBarSection?

    var body: some View {
        VStack(spacing: 0) {
            headerToolbar
            Divider()

            if !appState.permissions.accessibilityGranted {
                permissionBlockedState
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        ForEach(MenuBarSection.allCases) { section in
                            sectionBoard(for: section)
                        }
                    }
                    .padding(20)
                }
            }
        }
    }

    private var headerToolbar: some View {
        HStack(spacing: 10) {
            Text("菜单栏布局")
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .fixedSize()

            Picker("预设", selection: Binding(
                get: { appState.workspace.activeProfileID },
                set: { appState.selectProfile($0) }
            )) {
                ForEach(appState.workspace.profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }
            .labelsHidden()
            .frame(width: 118)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                TextField("筛选应用...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(width: 118)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))

            Picker("新项目默认放入", selection: Binding(
                get: { appState.activeProfile.newItemDefaultSection },
                set: { newSection in
                    var profile = appState.activeProfile
                    profile.newItemDefaultSection = newSection
                    appState.activeProfile = profile
                }
            )) {
                Text("新项目 → 显示").tag(MenuBarSection.shown)
                Text("新项目 → 隐藏").tag(MenuBarSection.hidden)
                Text("新项目 → 始终隐藏").tag(MenuBarSection.alwaysHidden)
            }
            .labelsHidden()
            .frame(width: 132)

            Button {
                appState.refreshMenuBarItems()
            } label: {
                if appState.isScanning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .disabled(appState.isScanning)
            .help("立即重新扫描菜单栏")
            .accessibilityLabel("重新扫描菜单栏")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var permissionBlockedState: some View {
        VStack(spacing: 14) {
            Image(systemName: "hand.raised.slash")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("需要辅助功能权限才能扫描菜单栏项目")
                .font(.system(size: 15, weight: .semibold))
            HStack(spacing: 10) {
                Button("前往系统设置授权") {
                    appState.permissionManager.requestAccessibilityPermission()
                }
                .buttonStyle(.borderedProminent)
                Button("重新检测") {
                    appState.refreshMenuBarItems()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sectionBoard(for section: MenuBarSection) -> some View {
        let items = filteredItems(in: section)
        let isTargeted = hoveredDropSection == section

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(section.displayTitle, systemImage: section.symbolName)
                    .font(.system(size: 13, weight: .semibold))

                Text("\(items.count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))

                Spacer()

                if section == .hidden && !items.isEmpty {
                    Button("预览悬浮栏") {
                        appState.showFloatingBar(includeAlwaysHidden: false)
                    }
                    .controlSize(.small)
                }
            }

            Group {
                if items.isEmpty {
                    HStack {
                        Spacer()
                        Text(searchText.isEmpty ? "将任意图标拖放到此区域" : "无匹配项目")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                        Spacer()
                    }
                    .frame(minHeight: 54)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 188, maximum: 280), spacing: 10)],
                        alignment: .leading,
                        spacing: 10
                    ) {
                        ForEach(items) { item in
                            itemChip(item, currentSection: section)
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isTargeted ? Color.accentColor.opacity(0.10) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isTargeted ? Color.accentColor : Color.primary.opacity(0.09),
                        style: StrokeStyle(lineWidth: isTargeted ? 1.5 : 1, dash: items.isEmpty ? [5, 4] : [])
                    )
            )
            .dropDestination(for: String.self) { droppedIDs, _ in
                guard let itemID = droppedIDs.first,
                      appState.discoveredItems.contains(where: { $0.id == itemID })
                else {
                    return false
                }
                appState.moveItem(itemID, to: section)
                return true
            } isTargeted: { targeting in
                hoveredDropSection = targeting ? section : (hoveredDropSection == section ? nil : hoveredDropSection)
            }
        }
    }

    private func itemChip(_ item: MenuBarItem, currentSection: MenuBarSection) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: appState.image(for: item))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 20, height: 20)

            Text(item.displayName)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)

            Spacer(minLength: 4)

            Menu {
                ForEach(MenuBarSection.allCases) { target in
                    if target != currentSection {
                        Button("移至「\(target.displayTitle)」") {
                            appState.moveItem(item.id, to: target)
                        }
                    }
                }
                Divider()
                Button("立即点击触发菜单") {
                    appState.activateItem(item)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .help("\(item.displayName)\n\(item.bundleIdentifier)")
        .draggable(item.id)
        .contextMenu {
            ForEach(MenuBarSection.allCases) { target in
                if target != currentSection {
                    Button("移至「\(target.displayTitle)」") {
                        appState.moveItem(item.id, to: target)
                    }
                }
            }
            Divider()
            Button("立即点击触发菜单") {
                appState.activateItem(item)
            }
        }
    }

    private func filteredItems(in section: MenuBarSection) -> [MenuBarItem] {
        let base = appState.items(in: section)
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter {
            $0.displayName.localizedCaseInsensitiveContains(trimmed)
                || $0.bundleIdentifier.localizedCaseInsensitiveContains(trimmed)
        }
    }
}
