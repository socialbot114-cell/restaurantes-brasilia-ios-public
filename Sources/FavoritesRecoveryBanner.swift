import SwiftUI

struct FavoritesRecoveryBanner: View {
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)

            Text("Não conseguimos ler seus favoritos salvos. Guardamos uma cópia e você pode favoritar de novo.")
                .font(.footnote)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("Entendi", action: onDismiss)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier("favorites-recovery-dismiss")
        }
        .padding(14)
        .background(Theme.softSurface, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("favorites-recovery-banner")
    }
}
