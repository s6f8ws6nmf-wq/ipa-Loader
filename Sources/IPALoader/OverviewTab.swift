import AppKit

final class OverviewTab: NSObject {
    let view = NSView()
    private let engine = Engine.shared
    private let lastLabel = UI.label("")
    private let nextLabel = UI.label("", secondary: true)
    private let intervalLabel = UI.label("", secondary: true)
    private let progressLabel = UI.label("", size: 11, secondary: true)
    private let spinner = NSProgressIndicator()
    private var runButton: NSButton!
    private let logView: NSTextView
    private let logScroll: NSScrollView
    private var shownLogCount = -1

    static let df: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; return f }()

    override init() {
        logScroll = NSTextView.scrollableTextView()
        logView = logScroll.documentView as! NSTextView
        super.init()
        logView.isEditable = false
        logView.isSelectable = true
        logView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        logScroll.borderType = .bezelBorder
        logScroll.translatesAutoresizingMaskIntoConstraints = false

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        runButton = UI.button("Obnoviť teraz", self, #selector(runNow))

        let info = UI.column([lastLabel, nextLabel, intervalLabel], spacing: 4)
        let spacer = NSView(); spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let top = UI.row([info, spacer, spinner, progressLabel, runButton])
        progressLabel.lineBreakMode = .byTruncatingTail
        progressLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let logTitle = UI.label("Záznam", bold: true)

        view.addSubview(top); view.addSubview(logTitle); view.addSubview(logScroll)
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            top.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            top.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            logTitle.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 14),
            logTitle.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            logScroll.topAnchor.constraint(equalTo: logTitle.bottomAnchor, constant: 6),
            logScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            logScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            logScroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16)
        ])
        refresh()
    }

    @objc func runNow() { engine.run(force: true) }

    func refresh() {
        let c = engine.config
        lastLabel.stringValue = "Posledná úspešná obnova: " + (c.lastSuccess.map { OverviewTab.df.string(from: $0) } ?? "zatiaľ nikdy")
        if let due = engine.nextDue {
            nextLabel.stringValue = "Ďalšia obnova: " + (due <= Date() ? "hneď, ako bude zariadenie v sieti" : OverviewTab.df.string(from: due))
        } else {
            nextLabel.stringValue = "Ďalšia obnova: hneď, ako bude zariadenie v sieti"
        }
        intervalLabel.stringValue = "Interval: " + c.interval.title
        runButton.isEnabled = !engine.running
        progressLabel.stringValue = engine.running ? engine.progress : ""
        if engine.running { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        if engine.log.count != shownLogCount || engine.log.count >= 400 {
            shownLogCount = engine.log.count
            logView.string = engine.log.joined(separator: "\n")
            logView.scrollToEndOfDocument(nil)
        }
    }
}
