import SwiftUI

/// Options for one Home note. Archive is the only enabled action, and only for an editable note. Its request keeps the
/// sheet open with progress; the sheet cannot be dismissed until the server answers.
struct HomeNoteOptionsSheet: View {
    let note: NoteTitleItem
    let archiving: Bool
    let onArchive: () -> Void

    private var canArchive: Bool { note.editable && !archiving }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("home_note_options_subtitle_label")
                        .font(.system(size: 13))
                        .foregroundStyle(ThemeColors.textSecondary)
                }
            } icon: {
                Image(systemName: "folder")
                    .foregroundStyle(AppColors.iconFolder)
            }
            .padding(.bottom, 12)
            .accessibilityIdentifier("home_note_options_title")
            Divider()
            // Favorites, Move to and Rename are not available yet: shown, disabled, and never acting.
            unavailableRow(
                systemImage: "star",
                title: "home_note_favorite_label",
                identifier: "home_note_favorite_action"
            )
            unavailableRow(
                systemImage: "folder",
                title: "home_note_move_label",
                identifier: "home_note_move_action"
            )
            unavailableRow(
                systemImage: "pencil",
                title: "home_note_rename_label",
                identifier: "home_note_rename_action"
            )
            archiveRow
        }
        .padding(EdgeInsets(top: 16, leading: 16, bottom: 12, trailing: 16))
        .presentationDragIndicator(.visible)
    }

    private func unavailableRow(systemImage: String, title: LocalizedStringKey, identifier: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.system(size: 15))
            .foregroundStyle(ThemeColors.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .opacity(0.5)
            .disabled(true)
            .accessibilityIdentifier(identifier)
    }

    // The label stays "Archive" while the request is in flight; the icon becomes a turning 270-degree arc.
    private var archiveRow: some View {
        Button(action: archiveIfAllowed) {
            HStack(spacing: 12) {
                if archiving {
                    ArchiveProgressArc()
                        .frame(width: 18, height: 18)
                        .accessibilityIdentifier("home_note_archive_progress")
                } else {
                    Image(systemName: "archivebox")
                        .font(.system(size: 16))
                }
                Text("home_note_archive_label")
                Spacer(minLength: 0)
            }
            .font(.system(size: 15))
            .foregroundStyle(ThemeColors.error)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A read-only row is disabled. An in-flight row stays red like the Android row, so it is locked without
        // `.disabled`: no dimming, no hit testing, no VoiceOver activation.
        .disabled(!note.editable)
        .allowsHitTesting(canArchive)
        .accessibilityRespondsToUserInteraction(canArchive)
        .accessibilityValue(archiving ? Text("home_note_archive_in_progress_label") : Text(verbatim: ""))
        .opacity(note.editable || archiving ? 1 : 0.5)
        .accessibilityIdentifier("home_note_archive_action")
    }

    private func archiveIfAllowed() {
        guard canArchive else { return }
        onArchive()
    }
}

/// The approved progress frame: a 270-degree arc, 1.5 pt round-capped stroke, turning while the request is in flight.
private struct ArchiveProgressArc: View {
    @State private var turned = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(ThemeColors.error, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .rotationEffect(.degrees(turned ? 360 : 0))
            .onAppear {
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { turned = true }
            }
    }
}

/// Shown over Home when the archive was not applied; the note is unchanged and OK returns to Home.
struct HomeArchiveFailedDialog: View {
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                Text("home_note_archive_failed_title_label")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ThemeColors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("home_note_archive_failed_message_label")
                    .font(.system(size: 14))
                    .foregroundStyle(ThemeColors.textSecondary)
                HStack {
                    Spacer(minLength: 0)
                    Button(action: onDismiss) {
                        Text("home_note_archive_failed_ok_label")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ThemeColors.textPrimary)
                            .padding(.horizontal, 24)
                            .frame(height: 40)
                            .background(AppColors.gray, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home_note_archive_failed_ok")
                }
            }
            .padding(24)
            .frame(maxWidth: 330, alignment: .leading)
            .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("home_note_archive_failed_dialog")
        }
    }
}
