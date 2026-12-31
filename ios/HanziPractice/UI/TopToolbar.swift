import SwiftUI

/// Thin strip at the top: session menu on the left, writing tools on the right.
struct TopToolbar: View {
    let canvas: CanvasController
    let settingsEditor: StudySettingsEditor
    let today: DailyStats?
    @State private var showingSettings = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                showingSettings = true
            } label: {
                Label("Session", systemImage: "slider.horizontal.3")
            }
            .popover(isPresented: $showingSettings, arrowEdge: .top) {
                SessionSettingsView(editor: settingsEditor, today: today, isPresented: $showingSettings)
            }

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
