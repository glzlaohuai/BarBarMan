//
//  OnboardingView.swift
//  BarBarMan
//

import AppKit
import Observation
import SwiftUI

@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private unowned let environment: AppEnvironment
    private var window: NSWindow?
    private var model: OnboardingModel?

    init(environment: AppEnvironment) {
        self.environment = environment
        super.init()
    }

    func show() {
        if let window {
            AppActivation.shared.windowWillShow()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let model = OnboardingModel(environment: environment)
        model.onFinish = { [weak self] openPanel in
            self?.window?.close()
            if openPanel {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(350))
                    self?.environment.panel.show()
                }
            }
        }
        self.model = model

        let controller = NSHostingController(rootView: OnboardingView(model: model))
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = String(localized: "Welcome to BarBarMan")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.setContentSize(NSSize(width: 680, height: 600))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.identifier = NSUserInterfaceItemIdentifier("BarBarMan.Onboarding")
        window.center()
        self.window = window

        AppActivation.shared.windowWillShow()
        environment.permissions.beginPolling()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        environment.permissions.endPolling()
        window = nil
        model = nil
    }
}

@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int, CaseIterable {
        case welcome, permissions, arrange, done
    }

    @ObservationIgnored unowned let environment: AppEnvironment
    @ObservationIgnored var onFinish: ((Bool) -> Void)?

    var step: Step = .welcome
    var keepVisible: Set<ItemIdentifier> = []
    var isApplying = false
    var progress: Double = 0
    private var didPreselect = false

    init(environment: AppEnvironment) {
        self.environment = environment
        // Coming back after "Quit & Reopen" (Screen Recording) — skip the welcome page.
        if environment.permissions.accessibility {
            step = .permissions
        }
    }

    var permissions: PermissionsManager { environment.permissions }
    var menuBar: MenuBarManager { environment.menuBar }

    func next() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        if next == .arrange {
            environment.menuBar.requestRefresh()
            environment.menuBar.captureImages(force: true)
            preselectIfNeeded()
        }
        step = next
    }

    func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    /// Apple's own status items (Wi‑Fi, Battery, Sound…) are good candidates to keep visible.
    private func preselectIfNeeded() {
        guard !didPreselect else { return }
        didPreselect = true
        keepVisible = Set(menuBar.regularItems.filter { $0.source?.isControlCenter == true }.map(\.identifier))
    }

    func toggle(_ identifier: ItemIdentifier) {
        if keepVisible.contains(identifier) {
            keepVisible.remove(identifier)
        } else {
            keepVisible.insert(identifier)
        }
    }

    func applyLayout() {
        guard !isApplying else { return }
        isApplying = true
        Task {
            await environment.menuBar.applyInitialLayout(keepingVisible: keepVisible) { [weak self] value in
                withAnimation(.easeOut(duration: 0.2)) { self?.progress = value }
            }
            environment.menuBar.updateCollapseState()
            isApplying = false
            withAnimation(Theme.springSoft) { step = .done }
        }
    }
}

struct OnboardingView: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        ZStack {
            OnboardingBackground()

            VStack(spacing: 0) {
                StepIndicator(current: model.step)
                    .padding(.top, 26)

                ZStack {
                    switch model.step {
                    case .welcome: WelcomeStep(model: model).transition(.stepTransition)
                    case .permissions: PermissionsStep(model: model).transition(.stepTransition)
                    case .arrange: ArrangeStep(model: model).transition(.stepTransition)
                    case .done: DoneStep(model: model).transition(.stepTransition)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(Theme.springSoft, value: model.step)
            }
        }
        .frame(width: 680, height: 600)
    }
}

private extension AnyTransition {
    static var stepTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 30)),
            removal: .opacity.combined(with: .offset(x: -30))
        )
    }
}

private struct OnboardingBackground: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.5, 0], [1, 0],
                    [0, 0.5], [0.6, 0.45], [1, 0.5],
                    [0, 1], [0.5, 1], [1, 1],
                ],
                colors: [
                    Color(red: 0.42, green: 0.36, blue: 0.98).opacity(0.32), Color(red: 0.58, green: 0.40, blue: 0.96).opacity(0.18), Color(red: 0.98, green: 0.55, blue: 0.75).opacity(0.22),
                    Color(red: 0.30, green: 0.55, blue: 0.98).opacity(0.16), .clear, Color(red: 0.55, green: 0.45, blue: 0.98).opacity(0.12),
                    .clear, Color(red: 0.36, green: 0.62, blue: 0.98).opacity(0.10), .clear,
                ]
            )
        }
        .ignoresSafeArea()
    }
}

private struct StepIndicator: View {
    let current: OnboardingModel.Step

    var body: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingModel.Step.allCases, id: \.rawValue) { step in
                Capsule()
                    .fill(step.rawValue <= current.rawValue ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.15)))
                    .frame(width: step == current ? 22 : 7, height: 7)
            }
        }
        .animation(Theme.springSnappy, value: current)
    }
}

// MARK: - Steps

private struct WelcomeStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: Color.accentColor.opacity(0.35), radius: 24, y: 10)

            VStack(spacing: 8) {
                Text("Welcome to BarBarMan")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Your whole menu bar, neatly tucked into one beautiful panel.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 14) {
                FeatureRow(symbol: "square.grid.2x2.fill", color: .indigo,
                           title: "Tuck everything away",
                           detail: "Keep only what matters in the menu bar. Everything else is one click away.")
                FeatureRow(symbol: "cursorarrow.click.2", color: .blue,
                           title: "Works like the real thing",
                           detail: "Clicking an item in the panel opens its own menu, exactly as in the menu bar.")
                FeatureRow(symbol: "wand.and.stars", color: .purple,
                           title: "Smart Rules",
                           detail: "Bring items back automatically — on low battery, a Wi‑Fi network, an external display…")
            }
            .padding(20)
            .frame(width: 470)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))

            Spacer(minLength: 0)

            Button {
                model.next()
            } label: {
                Text("Get Started")
                    .font(.headline)
                    .frame(width: 200, height: 30)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.bottom, 34)
        }
        .padding(.horizontal, 40)
    }
}

private struct FeatureRow: View {
    let symbol: String
    let color: Color
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SymbolBadge(symbol: symbol, color: color, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PermissionsStep: View {
    let model: OnboardingModel

    var body: some View {
        let permissions = model.permissions

        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Text("Two quick permissions")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("They let BarBarMan see, arrange and open your menu bar items.\nEverything stays on your Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 26)

            VStack(spacing: 12) {
                PermissionCard(kind: .accessibility, isGranted: permissions.accessibility, isRequired: true, permissions: permissions)
                PermissionCard(kind: .screenRecording, isGranted: permissions.screenRecording, isRequired: false, permissions: permissions)
                if permissions.screenRecordingNeedsRelaunch {
                    HStack {
                        Label("Relaunch BarBarMan to finish enabling Screen Recording.", systemImage: "arrow.clockwise")
                            .font(.callout)
                        Spacer()
                        Button("Relaunch") { PermissionsManager.relaunch() }
                            .controlSize(.small)
                    }
                    .padding(12)
                    .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .frame(width: 540)

            Spacer(minLength: 0)

            NavigationButtons(model: model, canContinue: permissions.accessibility) {
                if !permissions.accessibility {
                    Text("Accessibility is required to continue.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 40)
    }
}

private struct ArrangeStep: View {
    let model: OnboardingModel

    var body: some View {
        let items = model.menuBar.regularItems.filter { !$0.identifier.isUnresolved }

        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Text("What should stay in the menu bar?")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Pick the items you always want to see. Everything else goes into the panel — you can change this anytime.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
            }
            .padding(.top, 26)

            ScrollView {
                if items.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Looking at your menu bar…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(132), spacing: 10), count: 4), spacing: 10) {
                        ForEach(items) { item in
                            ChoiceTile(item: item, model: model)
                        }
                    }
                    .padding(4)
                }
            }
            .frame(width: 580, height: 290)
            .disabled(model.isApplying)

            Spacer(minLength: 0)

            if model.isApplying {
                VStack(spacing: 8) {
                    ProgressView(value: model.progress)
                        .frame(width: 260)
                    Text("Tidying up your menu bar…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 38)
            } else {
                NavigationButtons(model: model, canContinue: !items.isEmpty, continueTitle: "Tidy Up My Menu Bar", action: model.applyLayout) {
                    Text("\(model.keepVisible.count) will stay in the menu bar")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
        }
        .padding(.horizontal, 40)
    }
}

private struct ChoiceTile: View {
    let item: MenuBarItem
    let model: OnboardingModel
    @State private var hovering = false

    var body: some View {
        let selected = model.keepVisible.contains(item.identifier)
        Button {
            withAnimation(Theme.springSnappy) { model.toggle(item.identifier) }
        } label: {
            VStack(spacing: 8) {
                ItemIconView(item: item, entry: model.environment.images.entry(for: item.identifier), maxSize: CGSize(width: 100, height: 20))
                    .frame(height: 26)
                Text(model.environment.preferences.name(for: item))
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(selected ? .primary : .secondary)
            }
            .frame(width: 132, height: 76)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hovering ? 0.07 : 0.04))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.06), lineWidth: selected ? 1.5 : 1)
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.4))
                    .padding(7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct DoneStep: View {
    let model: OnboardingModel
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            ZStack {
                Circle()
                    .fill(Color.accentColor.gradient)
                    .frame(width: 92, height: 92)
                    .shadow(color: Color.accentColor.opacity(0.4), radius: 20, y: 8)
                Image(systemName: "checkmark")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce, value: appeared)
            }
            .scaleEffect(appeared ? 1 : 0.6)
            .opacity(appeared ? 1 : 0)

            VStack(spacing: 8) {
                Text("You’re all set")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Your menu bar is tidy. Whenever you need something, it’s right here:")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            // A little menu bar with BarBarMan's icon highlighted.
            HStack(spacing: 14) {
                Spacer()
                Image(nsImage: GlyphRenderer.image(for: model.environment.settings.glyph, pointSize: 20))
                    .renderingMode(.template)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.25), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(alignment: .bottom) {
                        Image(systemName: "arrowtriangle.up.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.accentColor)
                            .offset(y: 22)
                    }
                Image(systemName: "switch.2").foregroundStyle(.white.opacity(0.9))
                Text(Date.now, format: .dateTime.hour().minute())
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.horizontal, 16)
            .frame(width: 380, height: 36)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.25, blue: 0.52), Color(red: 0.34, green: 0.22, blue: 0.56)], startPoint: .leading, endPoint: .trailing))
            }
            .padding(.bottom, 16)

            Spacer(minLength: 0)

            HStack(spacing: 12) {
                Button("Open Settings") {
                    model.onFinish?(false)
                    model.environment.showSettings()
                }
                .buttonStyle(.glass)
                .controlSize(.large)

                Button {
                    model.onFinish?(true)
                } label: {
                    Text("Open the Panel").font(.headline).frame(width: 170)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.bottom, 34)
        }
        .padding(.horizontal, 40)
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.1)) { appeared = true }
        }
    }
}

private struct NavigationButtons<Leading: View>: View {
    let model: OnboardingModel
    let canContinue: Bool
    var continueTitle: LocalizedStringKey = "Continue"
    var action: (() -> Void)?
    @ViewBuilder let leading: () -> Leading

    var body: some View {
        HStack(spacing: 12) {
            Button("Back") { model.back() }
                .buttonStyle(.glass)
                .controlSize(.large)
            leading()
            Spacer()
            Button {
                if let action { action() } else { model.next() }
            } label: {
                Text(continueTitle).font(.headline).padding(.horizontal, 8)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!canContinue)
        }
        .frame(width: 580)
        .padding(.bottom, 34)
    }
}
