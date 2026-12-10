import SwiftUI
import MeetingCore

struct DomainPickerPopover: View {
    @Binding var selectedDomainID: String
    var appLanguage: AppLanguage = .vietnamese
    let onSelect: () -> Void

    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool

    private func t(_ vi: String, _ en: String) -> String {
        appLanguage.text(vi, en)
    }

    private var filteredDomains: [TranslationDomain] {
        TranslationDomain.search(searchText)
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(t("Chuyên ngành dịch", "Translation Domain"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(StudioTheme.inkPrimary)

                    Spacer()

                    if selectedDomainID != TranslationDomain.defaultID {
                        Button(t("Mặc định", "Default")) {
                            selectedDomainID = TranslationDomain.defaultID
                            onSelect()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(StudioTheme.accentTealBright)
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioTheme.inkMuted)

                    TextField(t("Tìm chuyên ngành (IT, tài chính, ERP, y tế...)", "Search domain (IT, finance, ERP, healthcare...)"), text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkPrimary)
                        .focused($isSearchFocused)

                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(StudioTheme.inkMuted)
                        }
                        .buttonStyle(.plain)
                        .help(t("Xóa từ khóa tìm kiếm", "Clear search query"))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(StudioTheme.controlFillSolid)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                )
            }
            .padding(12)
            .background(StudioTheme.toolbarSurface)

            Divider()

            if filteredDomains.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(StudioTheme.inkMuted)
                    Text(t("Không tìm thấy chuyên ngành phù hợp", "No matching domain found"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(StudioTheme.inkSecondary)
                    Button(t("Dùng chế độ Bình thường", "Use General Mode")) {
                        selectedDomainID = TranslationDomain.defaultID
                        onSelect()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioTheme.accentTeal)
                    .controlSize(.small)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if isSearching {
                            Text(appLanguage.format("{0} chuyên ngành phù hợp", "{0} matching domains", "\(filteredDomains.count)"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(StudioTheme.inkMuted)
                                .padding(.horizontal, 6)
                                .padding(.top, 4)

                            ForEach(filteredDomains) { domain in
                                domainRow(domain)
                            }
                        } else {
                            ForEach(DomainCategory.allCases) { category in
                                let items = filteredDomains.filter { $0.category == category }
                                if !items.isEmpty {
                                    Text(category.displayName(in: appLanguage).uppercased())
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(StudioTheme.inkMuted)
                                        .padding(.horizontal, 6)
                                        .padding(.top, category == .general ? 2 : 8)
                                        .padding(.bottom, 2)

                                    ForEach(items) { domain in
                                        domainRow(domain)
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                }
            }
        }
        .frame(width: 340, height: 390)
        .background(StudioTheme.canvasRecessed)
        .preferredColorScheme(.dark)
        .onAppear {
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
    }

    private func domainRow(_ domain: TranslationDomain) -> some View {
        let isSelected = domain.id.caseInsensitiveCompare(selectedDomainID) == .orderedSame
        return Button {
            selectedDomainID = domain.id
            onSelect()
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(domain.localizedDisplayName(in: appLanguage))
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? StudioTheme.accentTealBright : StudioTheme.inkPrimary)
                        .lineLimit(1)

                    if appLanguage.isVietnamese {
                        Text(domain.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(StudioTheme.inkMuted)
                            .lineLimit(1)
                    } else {
                        Text(domain.localizedShortLabel(in: appLanguage))
                            .font(.system(size: 11))
                            .foregroundStyle(StudioTheme.inkMuted)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(StudioTheme.accentEmerald)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color(hex: 0x113334, alpha: 0.95) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isSelected ? StudioTheme.accentTealBright.opacity(0.4) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
