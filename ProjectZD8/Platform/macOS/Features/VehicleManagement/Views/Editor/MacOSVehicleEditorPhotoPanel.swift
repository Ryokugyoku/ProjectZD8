#if os(macOS)
import SwiftUI

/// macOS 車両エディタの左パネルで車両写真プレビューと選択・削除操作を表示します。
struct MacOSVehicleEditorPhotoPanel: View {
    /// 現在の車両写真データです。
    let photoData: Data?
    /// 車両表示タイトル文字列です。
    let displayName: String
    /// 車両識別子文字列です。
    let displayIdentifier: String
    /// 保存処理の実行中フラグです。
    let isSaving: Bool
    /// 写真ファイル選択ダイアログを開く操作です。
    let onChoosePhoto: () -> Void
    /// 設定済み写真を削除する操作です。
    let onRemovePhoto: () -> Void

    /// 写真カード、選択ボタン、削除ボタンを縦に配置します。
    ///
    /// 責務: macOS 車両エディタの写真確認・差し替え・削除 UI をシステムカードとして提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            photoPreview
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(displayName)
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(2)
                Text(displayIdentifier)
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, DesignSpacingTokens.xs)

            Button {
                onChoosePhoto()
            } label: {
                Label("garage.photo.choose", systemImage: "photo.on.rectangle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(isSaving)

            if photoData != nil {
                Button(role: .destructive) {
                    onRemovePhoto()
                } label: {
                    Label("garage.photo.remove", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.destructiveRed)
                .controlSize(.large)
                .disabled(isSaving)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 車両写真または統一プレースホルダーのプレビュー枠です。
    private var photoPreview: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return Group {
            if let photoData, let image = NSImage(data: photoData) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    DesignColorTokens.backgroundSecondary
                    Image(systemName: "car.side.fill")
                        .font(.system(size: 52, weight: .semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 220)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}
#endif
