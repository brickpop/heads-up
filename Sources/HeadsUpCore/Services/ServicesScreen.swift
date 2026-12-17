import Foundation

/// What the Services tab shows at one moment, ready to draw (contract, slice 5), as
/// `FocusScreen` and `CaffeineScreen` do. The view calls `ServiceStore.screen(at:)` each second.
public struct ServicesScreen: Equatable, Sendable {
    /// "Services · 2 running"
    public let label: String
    /// "Logs are always recorded, hidden until you open them"; nil while there are no rows.
    public let note: String?
    /// The header's "Edit…": `AppModel.openServicesSettings()`.
    public let edit: String
    /// The --warn notice bar while services can't have their own permissions (R10).
    public let isolationNotice: IsolationNotice?
    /// While services.json can't be used: shown in place of the list or the empty state.
    public let fileProblem: FileProblemCard?
    /// Shown in place of the list when there are no services.
    public let empty: Empty?
    public let rows: [Row]

    public struct IsolationNotice: Equatable, Sendable {
        public let title: String
        public let text: String
        /// "OK": `dismissIsolationNotice()`.
        public let ok: String
    }

    public struct Empty: Equatable, Sendable {
        public let title: String
        public let text: String
        /// "Add a service…": `AppModel.addService()`.
        public let add: String
    }

    public enum Status: Equatable, Sendable {
        /// A gray dot.
        case stopped
        /// An accent ring.
        case starting
        /// A green dot.
        case running
        /// A --danger dot with a small ×.
        case failed
    }

    /// The colour of a row's meta line.
    public enum MetaStyle: Equatable, Sendable {
        /// --ink-2
        case secondary
        /// The accent colour: running.
        case accent
        /// --warn: running while its port is silent, or a service that can't start.
        case warn
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public let id: ServiceDefinition.ID
        public let name: String
        public let status: Status
        /// ":3000 · 42m", "Starting… waiting for :3000", "Running · nothing on :3000 yet",
        /// "Exited with code 1 · 2 min ago", "Restarting in 5 s · stopped by SIGTERM" (--warn,
        /// counting down), "Kept stopping since 3:12 PM · gave up after 5 restarts",
        /// "Can't start · enter a command to run", or nil.
        public let meta: String?
        public let metaStyle: MetaStyle
        /// "npm run dev · ~/code/web-app"
        public let commandLine: String
        /// Keep the Mac awake while it runs: the cup glyph after the meta.
        public let keepsAwake: Bool
        /// Restart if it stops: the arrow glyph after the meta.
        public let restarts: Bool
        /// The hold's state while it applies (starting, running or waiting to restart, with Keep
        /// awake on); nil otherwise. It picks the cup's tooltip and colour (`--warn` when refused).
        public let awake: AwakeState?
        /// The cup's tooltip: "Keeping your Mac awake", "Not keeping your Mac awake while you're
        /// away", "Keeps your Mac awake while it runs, until you've been away 2h"…
        public let keepAwakeHelp: String
        /// It runs and the user has been away for its limit: the cup is tertiary until they're back.
        public let keepAwakeAway: Bool
        /// The Logs toggle shows: the log has lines. A service never started, or just cleared, has
        /// none until its next line.
        public let hasLogs: Bool
        /// The drawer is open (`log` is set).
        public let logsOpen: Bool
        /// A small --warn dot on the Logs toggle: running while its port is silent.
        public let logsWarning: Bool
        /// The row's button.
        public let action: RowAction
        /// "Web dev server, running, keeps your Mac awake while it runs, restarts if it stops"
        public let accessibilityLabel: String
        /// "restarting in 5 seconds" while a restart waits; nil otherwise.
        public let accessibilityValue: String?
        /// Running with a known port: a click on the row outside its buttons, or on the `:port`,
        /// is `AppModel.openServiceInBrowser(id)`. Nil otherwise: the row isn't clickable.
        public let link: Link?
        /// The drawer, while open.
        public let log: Log?
    }

    /// How a running service with a port opens in the browser.
    public struct Link: Equatable, Sendable {
        /// ":3000", underlined in the meta while the pointer is over the row.
        public let portLabel: String
        /// The tooltip: "Open localhost:3000".
        public let help: String
        /// The row's VoiceOver action: "Open in browser".
        public let accessibilityAction: String
    }

    /// A row's button, the same width whatever it shows.
    public enum RowAction: Equatable, Sendable {
        /// "Start" (primary): `ServiceStore.start(_:)`.
        case start(title: String)
        /// While it runs, starts or waits to restart: one split control, "Restart" and the stop
        /// icon, whose tooltip is `stop`. Each asks first: `ServiceStore.askToConfirm(_:_:)`. The
        /// labels are what VoiceOver reads: "Restart Web", "Stop Web". Restart is disabled
        /// (`canRestart` false) while the service waits for the shell's environment.
        case restartOrStop(restart: String, stop: String, restartLabel: String, stopLabel: String, canRestart: Bool)
        /// After Restart or the stop icon: "Confirm" (warning), `ServiceStore.confirm(_:)`.
        /// VoiceOver reads `label`: "Confirm restart Web" or "Confirm stop Web".
        case confirm(title: String, label: String)
        /// "Edit…" (secondary), for a service from services.json that breaks a rule and can't
        /// start: `AppModel.editService(_:)`.
        case edit(title: String)
    }

    public struct Log: Equatable, Sendable {
        /// Oldest first; never empty, since the drawer opens only on a log with lines.
        public let lines: [LogLineScreen]
        public let clear: String
    }

    /// One log line: the time in --ink-3, then the text, with its web addresses as links.
    public struct LogLineScreen: Equatable, Sendable, Identifiable {
        /// The line's number in the log, which stays the same as older lines drop off.
        public let id: Int
        /// "14:03:27"
        public let time: String
        /// The text, cut into plain runs and web addresses when the line arrived.
        public let parts: [LogPart]
    }
}

extension ServiceStore {
    /// The Services tab at `now`. Log times are in `timeZone`.
    public func screen(at now: Date, timeZone: TimeZone = .current) -> ServicesScreen {
        let running = snapshot.running
        return ServicesScreen(
            label: Strings.Services.tabLabel(running: running),
            note: definitions.isEmpty || loadError != nil ? nil : Strings.Services.tabNote, edit: Strings.Services.edit,
            isolationNotice: showsIsolationNotice
                ? ServicesScreen.IsolationNotice(
                    title: Strings.Services.isolationTitle, text: Strings.Services.isolationText,
                    ok: Strings.Services.ok) : nil,
            fileProblem: loadError.map { FileProblemCard($0, kind: .services) },
            empty: definitions.isEmpty && loadError == nil
                ? ServicesScreen.Empty(
                    title: Strings.Services.emptyTitle, text: Strings.Services.emptyText,
                    add: Strings.Services.addService)
                : nil,
            rows: definitions.map { row($0, now: now, timeZone: timeZone) })
    }

    /// A row's button: Restart and stop while it is active, whatever its definition says, so
    /// stopping is always there, and Confirm once one of them was clicked; otherwise Start, or
    /// Edit… when it can't start.
    static func action(
        name: String, isActive: Bool, canRestart: Bool, confirming: PendingConfirm.Action?, canStart: Bool
    ) -> ServicesScreen.RowAction {
        if isActive, let confirming {
            return .confirm(
                title: Strings.Services.confirmVerb, label: Strings.Services.confirmAction(confirming, name: name))
        }
        if isActive {
            return .restartOrStop(
                restart: Strings.Services.restartVerb, stop: Strings.Services.stopVerb,
                restartLabel: Strings.Services.restartAction(name), stopLabel: Strings.Services.stopAction(name),
                canRestart: canRestart)
        }
        if !canStart { return .edit(title: Strings.Services.edit) }
        return .start(title: Strings.Services.startVerb)
    }

    private func row(_ definition: ServiceDefinition, now: Date, timeZone: TimeZone) -> ServicesScreen.Row {
        let state = state(definition.id)
        // Waiting for the shell's environment looks like Starting, with Stop.
        let waiting = isWaitingForEnvironment(definition.id)
        let silent = silentPorts.contains(definition.id)
        let status: ServicesScreen.Status
        var meta: String?
        var metaStyle = ServicesScreen.MetaStyle.secondary
        var spoken: String?
        switch state {
        case _ where waiting, .starting:
            status = .starting
            meta = Strings.Services.startingMeta(port: definition.port)
        case .stopped:
            status = .stopped
        case .running(_, let since, let port):
            status = .running
            if silent, let port {
                meta = Strings.Services.silentMeta(port: port)
                metaStyle = .warn
            } else {
                meta = Strings.Services.runningMeta(
                    port: port, uptime: Format.minutes(now.timeIntervalSince(since), rounding: .up))
                metaStyle = .accent
            }
        case .waitingToRestart(_, let at, let lastExit):
            // The starting ring, with Stop; the view redraws the countdown each second.
            status = .starting
            let seconds = max(1, Int(at.timeIntervalSince(now).rounded(.up)))
            meta = Strings.Services.restartingMeta(seconds: seconds, exit: Strings.Services.exitPhrase(lastExit))
            metaStyle = .warn
            spoken = Strings.Services.restartingAccessibility(seconds: seconds)
        case .failed(_, _, let since?):
            status = .failed
            var calendar = Calendar.current
            calendar.timeZone = timeZone
            meta = Strings.Services.gaveUpMeta(
                since: Format.time(since, calendar: calendar), restarts: Self.maxRestarts)
        case .failed(let code, let at, nil):
            status = .failed
            meta = Strings.Services.failedMeta(code: code, ago: Strings.Services.ago(at, now: now))
        }
        // A service that breaks a rule can only have been read from services.json; it never ran.
        let problem = state.isLive ? nil : definition.firstProblem
        if let problem {
            meta = Strings.Services.cantStart(problem)
            metaStyle = .warn
        }
        let logLines = logLines(definition.id)
        let logsOpen = openLogs == definition.id && !logLines.isEmpty
        let isAway = away.contains(definition.id)
        return ServicesScreen.Row(
            id: definition.id, name: definition.name, status: status, meta: meta, metaStyle: metaStyle,
            commandLine: Strings.Services.actionSubtitle(command: definition.command, cwd: definition.cwd),
            keepsAwake: definition.keepAwake != .off, restarts: definition.restartOnExit, awake: awake[definition.id],
            keepAwakeHelp: Strings.Services.keepAwakeTooltip(
                awake[definition.id], limit: definition.keepAwake, away: isAway),
            keepAwakeAway: isAway,
            hasLogs: !logLines.isEmpty, logsOpen: logsOpen, logsWarning: silent && state.isLive,
            action: Self.action(
                name: definition.name, isActive: isActive(definition.id), canRestart: canRestart(definition.id),
                confirming: pendingConfirm?.id == definition.id ? pendingConfirm?.action : nil,
                canStart: problem == nil),
            accessibilityLabel: Strings.Services.rowAccessibility(
                name: definition.name, status: status, keepsAwake: definition.keepAwake != .off,
                awake: awake[definition.id], limit: definition.keepAwake, away: isAway,
                restarts: definition.restartOnExit),
            accessibilityValue: spoken,
            link: localURL(definition.id).flatMap(\.port).map {
                ServicesScreen.Link(
                    portLabel: Strings.Services.portLabel($0), help: Strings.Services.openLocalhost($0),
                    accessibilityAction: Strings.Services.openInBrowser)
            },
            log: logsOpen
                ? ServicesScreen.Log(
                    lines: logLines.map { line in
                        ServicesScreen.LogLineScreen(
                            id: line.id, time: LogRing.time(line.time, timeZone: timeZone), parts: line.parts)
                    },
                    clear: Strings.Services.clear) : nil)
    }
}
