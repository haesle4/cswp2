import SwiftUI

/// Thin strip at the top: session menu on the left, page turning in the middle, writing tools on the right.
struct TopToolbar: View {
    let canvas: CanvasController
    let session: PracticeSession
    let settingsEditor: StudySettingsEditor
    let backup: DataBackup
    let serverAddress: ServerAddressEditor
    let progress: ProgressLoader
    @State private var showingSettings = false
    @State private var showingProgress = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                showingSettings = true
            } label: {
                Label("Session", systemImage: "slider.horizontal.3")
            }
            .popover(isPresented: $showingSettings, arrowEdge: .top) {
                SessionSettingsView(editor: settingsEditor, today: session.today, backup: backup,
                                    serverAddress: serverAddress, isPresented: $showingSettings)
            }

            Button {
                showingProgress = true
            } label: {
                Label("Progress", systemImage: "chart.bar")
            }
            .padding(.leading, 12)
            .accessibilityIdentifier("toolbar.progress")
            .popover(isPresented: $showingProgress, arrowEdge: .top) {
                ProgressPopover(loader: progress)
            }

            Spacer()

            PageControls(session: session)

            Spacer()

            ForEach(DrawingTool.toolbarTools) { tool in
                ToolbarIconButton(title: tool.title, systemImage: tool.systemImage,
                                  isSelected: canvas.tool == tool) {
                    canvas.tool = tool
                }
            }

            Divider().frame(height: 24).padding(.horizontal, 6)

            ToolbarIconButton(title: "Undo", systemImage: "arrow.uturn.backward") { canvas.undo() }
                .disabled(!canvas.canUndo)
            ToolbarIconButton(title: "Redo", systemImage: "arrow.uturn.forward") { canvas.redo() }
                .disabled(!canvas.canRedo)
            ToolbarIconButton(title: "Clear page", systemImage: "trash") { canvas.clear() }
                .disabled(canvas.isEmpty)
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(.bar)
    }
}

/// "‹ Page 3 of 7 ›". Two-finger swipes on the page do the same.
private struct PageControls: View {
    let session: PracticeSession

    var body: some View {
        let index = session.navigator.index
        let pageCount = session.notebook.pages.count
        HStack(spacing: 2) {
            ToolbarIconButton(title: "Previous page", systemImage: "chevron.left") { session.turnPage(.back) }
                .disabled(index == 0)
            Text(index < pageCount ? "Page \(index + 1) of \(pageCount)" : "New page")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 110)
                .accessibilityIdentifier("page.indicator")
            ToolbarIconButton(title: "Next page", systemImage: "chevron.right") { session.turnPage(.forward) }
                .disabled(index >= session.sheetCount - 1)
        }
    }
}

private struct ToolbarIconButton: View {
    let title: String
    let systemImage: String
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .frame(width: 40, height: 36)
                .background(isSelected ? Color.accentColor.opacity(0.15) : .clear,
                            in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(title)
        .help(title)
    }
}
