import AppKit
import MMXLauncherPlusKit
import SwiftUI

struct InstallPage: View {
    @Environment(AppModel.self) private var model
    let state: InstallState

    var body: some View {
        ScrollView {
            VStack(spacing: Space.xl) {
                Text(state.title)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: Space.lg) {
                    ForEach(InstallState.Step.allCases, id: \.self) { step in
                        row(step)
                    }

                    if !state.logTail.isEmpty {
                        Divider()
                            .gridProbe("install-log-divider", area: "install-steps", edge: "card")

                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("Build Output")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(state.logTail.enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                }
                            }
                        }
                        .padding(Space.md)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardBackground(Radius.control)
                        .gridProbe("install-log", area: "install-steps", edge: "card")
                    }
                }
                .frame(width: 520, alignment: .leading)
                .padding(Space.xxl)
                .cardBackground()
                .gridArea("install-steps", inset: Space.xxl)

                footer
            }
            .padding(Space.section)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle(state.game.displayName)
        .onChange(of: state.step) {
            AccessibilityNotification.Announcement(state.title(of: state.step)).post()
        }
        .onChange(of: state.failure) {
            if let failure = state.failure {
                AccessibilityNotification.Announcement(failure).post()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard !state.missingTools.isEmpty, BuildTools.checkStatus(in: DataFolder.tools).hasCommandLineTools,
                  BuildTools.checkStatus(in: DataFolder.tools).hasCargo
            else { return }
            model.retryInstall()
        }
    }

    private func row(_ step: InstallState.Step) -> some View {
        let status = status(of: step)
        return HStack(alignment: .top, spacing: Space.md) {
            Group {
                switch status {
                case .pending:
                    Image(systemName: "circle")
                        .foregroundStyle(.tertiary)
                case .active:
                    ProgressView()
                        .controlSize(.small)
                case .done:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .failed:
                    Image(systemName: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                }
            }
            .frame(width: Space.xl, height: Space.lg)
            .gridProbe("icon-\(step)", area: "install-steps", edge: nil)

            VStack(alignment: .leading, spacing: Space.xs) {
                Text(state.title(of: step))
                    .foregroundStyle(status == .pending ? .secondary : .primary)

                if step == .compile, status == .active, state.compileTotal > 0 {
                    ProgressView(
                        value: Double(min(state.compiled, state.compileTotal)),
                        total: Double(state.compileTotal)
                    )
                    .tint(Palette.accent)
                    .accessibilityLabel("Compiling")
                    .accessibilityValue("\(state.compiled) of \(state.compileTotal)")

                    Text("\(state.compiled) of \(state.compileTotal) files")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                if status == .failed, let failure = state.failure {
                    Text(failure)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if state.missingTools.contains(.commandLineTools) {
                        Text("Free from Apple, about 1 GB, installed once.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .gridProbe("step-\(step)", area: "install-steps")
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(status.spoken)
    }

    @ViewBuilder
    private var footer: some View {
        if state.finishedName != nil {
            EmptyView()
        } else if state.failure != nil {
            HStack(spacing: Space.md) {
                Button("Cancel") { model.cancelInstall() }
                    .keyboardShortcut(.cancelAction)

                if state.missingTools.contains(.commandLineTools) {
                    Button("Install Command Line Tools") { model.installCommandLineTools() }
                } else {
                    Button("Show Log") { model.sidebar = .log }
                }

                Button("Try Again") { model.retryInstall() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        } else {
            Button("Cancel") { model.cancelInstall() }
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
        }
    }

    private enum Status: Equatable {
        case pending
        case active
        case done
        case failed

        var spoken: String {
            switch self {
            case .pending: String(localized: "Waiting")
            case .active: String(localized: "In progress")
            case .done: String(localized: "Done")
            case .failed: String(localized: "Failed")
            }
        }
    }

    private func status(of step: InstallState.Step) -> Status {
        if state.finishedName != nil { return .done }
        if step < state.step { return .done }
        if step > state.step { return .pending }
        return state.failure == nil ? .active : .failed
    }
}
