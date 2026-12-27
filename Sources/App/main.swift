import AppKit
import Foundation
import CoreLocation
import UniformTypeIdentifiers
import UserNotifications
import CryptoKit

// UI tokens match the Android AutoTurn palettes without touching VPN state.
enum UITheme: String, CaseIterable {
    case dark, light, system
    var title:String { switch self { case .dark:return "Тёмная"; case .light:return "Светлая"; case .system:return "Как в системе" } }
}
enum Palette {
    static private(set) var isLight = false
    static func resolve(_ theme:UITheme) -> Bool {
        switch theme {
        case .dark:return false
        case .light:return true
        case .system:return NSApp.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .aqua
        }
    }
    static func apply(_ theme:UITheme) { isLight = resolve(theme) }
    static var appearance:NSAppearance? { NSAppearance(named:isLight ? .aqua : .darkAqua) }
    static func color(_ hex:UInt32) -> NSColor { NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1) }
    static var bg:NSColor { color(isLight ? 0xF5F2EB : 0x101010) }
    static var panel:NSColor { color(isLight ? 0xEEEBE4 : 0x181818) }
    static var ink:NSColor { color(isLight ? 0x191918 : 0xE8E4D9) }
    static var dim:NSColor { color(isLight ? 0x68645D : 0xAAA79F) }
    static var red:NSColor { color(isLight ? 0xCF332D : 0xF0443E) }
    static var green:NSColor { color(isLight ? 0x296744 : 0x8CDBAD) }
    static var line:NSColor { color(isLight ? 0xD5D0C7 : 0x353535) }
    static var selected:NSColor { color(isLight ? 0xE5E0D5 : 0x242220) }
    static var onAccent:NSColor { isLight ? .white : bg }
}
private enum Design {
    static let radius:CGFloat = 11
    static let cardRadius:CGFloat = 16
    static func mono(_ size:CGFloat,weight:NSFont.Weight = .medium) -> NSFont { NSFont.monospacedSystemFont(ofSize:size,weight:weight) }
    static func display(_ size:CGFloat) -> NSFont { NSFont.systemFont(ofSize:size,weight:.black) }
}
func card(_ content:NSView,inset:CGFloat = 16) -> NSView {
    let view = NSView(); fill(view,color:Palette.panel); view.layer?.cornerRadius = Design.cardRadius
    view.layer?.borderWidth = 1; view.layer?.borderColor = Palette.line.cgColor
    pin(content,inside:view,inset:inset); return view
}
func flexibleSpace() -> NSView {
    let view = NSView(); view.setContentHuggingPriority(.init(1),for:.horizontal); view.setContentCompressionResistancePriority(.init(1),for:.horizontal); return view
}
func label(_ text: String, size: CGFloat = 12, color: NSColor = Palette.ink) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString:text); field.font = Design.mono(size,weight:.regular); field.textColor = color; field.isSelectable = false; return field
}
func stack(_ views: [NSView] = [], vertical: Bool = true, spacing: CGFloat = 12) -> NSStackView {
    let s = NSStackView(views:views); s.orientation = vertical ? .vertical : .horizontal; s.alignment = vertical ? .leading : .centerY; s.spacing = spacing; s.distribution = .fill; s.translatesAutoresizingMaskIntoConstraints = false; s.setContentHuggingPriority(.init(1),for:.horizontal); s.setContentHuggingPriority(.init(1),for:.vertical); return s
}
func line() -> NSView { let view = NSView(); view.wantsLayer = true; view.layer?.backgroundColor = Palette.line.cgColor; view.heightAnchor.constraint(equalToConstant:1).isActive = true; return view }
func fill(_ view: NSView, color: NSColor = Palette.bg) { view.wantsLayer = true; view.layer?.backgroundColor = color.cgColor }
func pin(_ view: NSView, inside parent: NSView, inset: CGFloat = 24) { parent.addSubview(view); view.translatesAutoresizingMaskIntoConstraints = false; NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo:parent.leadingAnchor,constant:inset),view.trailingAnchor.constraint(equalTo:parent.trailingAnchor,constant:-inset),view.topAnchor.constraint(equalTo:parent.topAnchor,constant:inset),view.bottomAnchor.constraint(equalTo:parent.bottomAnchor,constant:-inset)]) }
final class ActionButton: NSButton {
    var actionBlock: (() -> Void)?
    var primary: Bool { didSet { syncAccessibilityState() } }
    var tracksSelection = false { didSet { syncAccessibilityState() } }
    var tabStyle = false
    var rowStyle = false
    var menuStyle = false
    var cornerRadius: CGFloat = Design.radius
    var creamPrimary = false
    var menuIcon: String?
    var profileSubtitle: String?
    var profileState: String? { didSet { syncAccessibilityState() } }
    var profileMark = ""
    init(_ text: String, primary: Bool = false, action: @escaping () -> Void) {
        self.primary = primary
        super.init(frame:.zero); title = text; actionBlock = action; target = self; self.action = #selector(invokeAction)
        isBordered = false; font = Design.mono(12)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultHigh,for:.horizontal)
        setContentCompressionResistancePriority(.required,for:.horizontal)
        setContentCompressionResistancePriority(.required,for:.vertical)
    }
    private func syncAccessibilityState() {
        if let profileState = profileState { setAccessibilityValue(profileState) }
        else if tracksSelection { setAccessibilityValue(primary ? "Выбрано" : "Не выбрано") }
        if tracksSelection { setAccessibilitySelected(primary) }
    }
    override var intrinsicContentSize: NSSize { NSSize(width:ceil((title as NSString).size(withAttributes:[.font:font!]).width)+26,height:menuStyle ? 30 : 38) }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx:0.5,dy:0.5)
        let background:NSColor, border:NSColor?, textColor:NSColor
        if tabStyle {
            background = primary ? Palette.selected : Palette.bg; border = nil; textColor = primary ? Palette.ink : Palette.dim
        } else if rowStyle {
            background = primary ? Palette.selected : Palette.panel; border = primary ? Palette.red : Palette.line; textColor = Palette.ink
        } else if menuStyle {
            background = Palette.bg; border = nil; textColor = Palette.ink
        } else if !isEnabled {
            background = Palette.panel; border = Palette.line; textColor = Palette.dim
        } else if primary {
            background = creamPrimary ? Palette.ink : Palette.red; border = background; textColor = creamPrimary ? Palette.bg : Palette.onAccent
        } else {
            background = Palette.panel; border = Palette.line; textColor = Palette.ink
        }
        let radius = tabStyle || rowStyle ? Design.radius : cornerRadius
        let shape = NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius)
        background.setFill(); shape.fill()
        if let border = border { border.setStroke(); shape.lineWidth = 1; shape.stroke() }
        if tabStyle && primary {
            Palette.red.setFill(); NSBezierPath(roundedRect:NSRect(x:bounds.midX-12,y:isFlipped ? bounds.height-6 : 4,width:24,height:3),xRadius:1.5,yRadius:1.5).fill()
        }
        let attributes: [NSAttributedString.Key:Any] = [.font:font!, .foregroundColor:isEnabled ? textColor : Palette.dim]
        let titleSize = (title as NSString).size(withAttributes:attributes)
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
        if let subtitle = profileSubtitle {
            let state = profileState ?? "резерв"
            let stateAttributes: [NSAttributedString.Key:Any] = [.font:Design.mono(10,weight:.regular),.foregroundColor:state == "активен" ? Palette.green : Palette.dim]
            let stateWidth = (state as NSString).size(withAttributes:stateAttributes).width
            let textLeft:CGFloat = 30, textRight = max(textLeft+20,bounds.width-stateWidth-25)
            let titleY = isFlipped ? bounds.midY-17 : bounds.midY+1
            let subtitleY = isFlipped ? bounds.midY+2 : bounds.midY-16
            (profileMark as NSString).draw(at:NSPoint(x:11,y:(bounds.height-titleSize.height)/2),withAttributes:[.font:font!,.foregroundColor:primary ? Palette.red : Palette.dim])
            (title as NSString).draw(in:NSRect(x:textLeft,y:titleY,width:max(20,textRight-textLeft),height:17),withAttributes:[.font:font!,.foregroundColor:Palette.ink,.paragraphStyle:paragraph])
            (subtitle as NSString).draw(in:NSRect(x:textLeft,y:subtitleY,width:max(20,bounds.width-textLeft-12),height:14),withAttributes:[.font:Design.mono(10,weight:.regular),.foregroundColor:Palette.dim,.paragraphStyle:paragraph])
            (state as NSString).draw(at:NSPoint(x:bounds.width-stateWidth-12,y:titleY+2),withAttributes:stateAttributes)
        } else {
            var x:CGFloat = rowStyle ? 12 : 7
            if let name = menuIcon, let image = NSImage(systemSymbolName:name,accessibilityDescription:nil) {
                let icon = NSImage(size:NSSize(width:14,height:14),flipped:false) { r in
                    image.draw(in:r); Palette.ink.setFill(); r.fill(using:.sourceAtop); return true
                }
                icon.draw(in:NSRect(x:7,y:(bounds.height-14)/2,width:14,height:14)); x = 28
            }
            paragraph.alignment = rowStyle || menuStyle || menuIcon != nil ? .left : .center
            (title as NSString).draw(in:NSRect(x:x,y:(bounds.height-titleSize.height)/2+(tabStyle && primary ? (isFlipped ? -2 : 2) : 0),width:max(1,bounds.width-x-7),height:titleSize.height+1),withAttributes:[.font:font!,.foregroundColor:isEnabled ? textColor : Palette.dim,.paragraphStyle:paragraph])
        }
        if window?.firstResponder === self { Palette.red.setStroke(); let focus = NSBezierPath(roundedRect:bounds.insetBy(dx:3,dy:3),xRadius:8,yRadius:8); focus.lineWidth = 2; focus.stroke() }
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func invokeAction() { actionBlock?() }
}
final class PixelMark: NSView {
    override func draw(_ dirtyRect:NSRect) {
        Palette.red.setFill()
        for row in 0..<3 { for column in 0..<3 where row != 1 || column != 1 {
            NSRect(x:CGFloat(column)*9,y:CGFloat(row)*9,width:7,height:7).fill()
        } }
    }
}
// A static, state-based visual accent, not a traffic/throughput chart.
final class ConnectionSignal: NSView {
    var phase:Phase = .setup { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        let count = 12, gap:CGFloat = 4, item = max(1,(bounds.width-CGFloat(count-1)*gap)/CGFloat(count))
        let color = phase == .connected ? Palette.green : [.connecting,.recovering,.error].contains(phase) ? Palette.red : Palette.line
        color.setFill()
        for i in 0..<count { NSBezierPath(roundedRect:NSRect(x:CGFloat(i)*(item+gap),y:2,width:item,height:7),xRadius:3,yRadius:3).fill() }
    }
}
final class FlippedDocument: NSView { override var isFlipped: Bool { true } }
final class StackScroll: NSScrollView {
    let items: NSStackView
    init(_ items:NSStackView) {
        self.items = items
        super.init(frame:.zero)
        hasVerticalScroller = true; scrollsDynamically = true; usesPredominantAxisScrolling = true; drawsBackground = false; borderType = .noBorder
        let document = FlippedDocument(frame:.zero); documentView = document
        items.translatesAutoresizingMaskIntoConstraints = true; document.addSubview(items)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        guard let document = documentView else { return }
        let width = contentView.bounds.width
        items.frame.size.width = width
        items.layoutSubtreeIfNeeded()
        let height = max(1,ceil(items.fittingSize.height))
        document.frame = NSRect(x:0,y:0,width:width,height:max(contentView.bounds.height,height))
        items.frame = NSRect(x:0,y:0,width:width,height:height)
    }
}
func heading(_ text:String) -> NSTextField { let field = label(text,size:31); field.font = Design.display(31); paintHeading(field,text); return field }
func paintHeading(_ field:NSTextField,_ text:String) {
    let attributed = NSMutableAttributedString(string:text,attributes:[.font:field.font!, .foregroundColor:Palette.ink])
    if text.hasSuffix("_") { attributed.addAttribute(.foregroundColor,value:Palette.red,range:NSRange(location:(text as NSString).length-1,length:1)) }
    field.attributedStringValue = attributed
}
final class ConsoleSurface: ProfileDropView {
    let header = NSView(), navigation = NSView(), content = NSView(), bottom = NSView()
    var sidebarAppearance = false
    override var isFlipped: Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        autoresizingMask = [.width,.height]
        for child in [header,navigation,content,bottom] { addSubview(child) }
        fill(self)
    }
    required init?(coder:NSCoder) { fatalError() }
    // Full-size content only paints the background behind AppKit's native
    // title bar. All interactive content starts below its safe layout rect.
    var titlebarInset:CGFloat { max(0,bounds.height-(window?.contentLayoutRect.height ?? bounds.height)) }
    override func layout() {
        super.layout()
        let top = titlebarInset
        header.frame = NSRect(x:24,y:top,width:bounds.width-48,height:76)
        if sidebarAppearance {
            navigation.frame = NSRect(x:18,y:top+94,width:158,height:max(0,bounds.height-top-150))
            content.frame = NSRect(x:204,y:top+96,width:bounds.width-228,height:max(0,bounds.height-top-154))
        } else {
            navigation.frame = NSRect(x:24,y:top+78,width:bounds.width-48,height:48)
            content.frame = NSRect(x:24,y:top+144,width:bounds.width-48,height:max(0,bounds.height-top-206))
        }
        bottom.frame = NSRect(x:24,y:bounds.height-42,width:bounds.width-48,height:42)
    }
    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        Palette.line.setFill(); let top = titlebarInset
        for y in [top+76,bounds.height-42] { NSRect(x:0,y:y,width:bounds.width,height:1).fill() }
        if sidebarAppearance { NSRect(x:186,y:top+76,width:1,height:max(0,bounds.height-top-118)).fill() }
        else { NSRect(x:0,y:top+126,width:bounds.width,height:1).fill() }
    }

}

// An SSID is one opaque name, not a CSV token. Keep exactly the names already
// loaded from settings; a previous release's split tokens cannot be inferred.
struct TrustedSSIDList {
    private(set) var names: [String]
    init(_ names: [String]) { self.names = names }
    mutating func add(_ name: String) throws {
        guard !name.isEmpty, name.utf8.count <= 32 else { throw AppError.message("Имя Wi-Fi должно содержать от 1 до 32 байт UTF-8.") }
        guard !names.contains(where:{ $0.utf8.elementsEqual(name.utf8) }) else { return }
        guard names.count < 32 else { throw AppError.message("Можно сохранить не более 32 домашних сетей.") }
        names.append(name)
    }
    mutating func remove(at index: Int) { guard names.indices.contains(index) else { return }; names.remove(at:index) }
}

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    var settings = Settings(), status = ServiceStatus()
    var applicationVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—"
        return "AutoTurn \(version) · сборка \(build)"
    }
    var switchingProfileName: String?
    var configurationRevision = 0
    var configuredServiceInstance: String?
    var settingsReadError: String?
    var persistedRouting: RoutingSettings?
    var recoveryRequestedWhileLocked = false
    let setup = SetupAssistantState()
    // Native smoke fixtures exercise the production startup driver without
    // granting permissions or modifying the user's installed service.
    var setupTestReadiness: SetupReadiness?
    var setupTestCanRequestLocation = false
    var setupTestActionRunner: ((SetupAutomaticAction) -> Void)?
    let profileImports = ProfileImportQueue()
    func saveSettings(allowRouteChanges: Bool = false) throws {
        guard settingsReadError == nil else { throw AppError.message("Связка ключей недоступна. Сохранённые профили не изменены.") }
        guard let baseline = persistedRouting else { throw AppError.message("Дождись загрузки сохранённых настроек") }
        do {
            let routing = try Storage.save(settings,expectedRouting:baseline,allowRouteChanges:allowRouteChanges)
            settings.routing = routing; persistedRouting = routing
            setup.keychainError = nil; setup.needsSettingsSave = false
        }
        catch let error as RoutingPersistenceConflict {
            settings.routing = error.current; persistedRouting = error.current
            routingFeedback = error.localizedDescription; throw error
        }
        catch let error as RoutingPersistenceFailure { routingFeedback = error.localizedDescription; throw error }
        catch { setup.keychainError = error.localizedDescription; setup.needsSettingsSave = true; DispatchQueue.main.async { [weak self] in self?.auditSetup() }; throw error }
    }
    func retrySettings() {
        do {
            var loaded = try Storage.load()
            if recoveryRequestedWhileLocked { loaded.mode = .off }
            settings = loaded; homeDraft = nil; persistedRouting = loaded.routing; settingsReadError = nil; recoveryRequestedWhileLocked = false
            do { try Storage.restoreLaunchAtLogin(&settings) } catch { showError(error) }
            persistAndConfigure(); buildPage(); observer.report()
        } catch { settingsReadError = error.localizedDescription; buildPage() }
        setup.loadingKeychain = false; auditSetup(force:true)
    }
    var serviceAvailable = false, busy = false, checkingConnection = false, checkingUpdate = false, polling = false
    var window: NSWindow!, body = NSView(), page = NSStackView(), footer: NSTextField!
    var tab = "Соединение"
    let routingDatabase = RoutingDatabase(cacheURL: CommandLine.arguments.contains("--ui-self-check") || CommandLine.arguments.contains("--render-preview") ? URL(fileURLWithPath:"/dev/null") : nil)
    var routingSelectedID: String?, routingQuery = "", routingFeedback = ""
    var routingBusy = false
    var routingTimer: Timer?
    var routingList: NSStackView?
    var routingSearch: NSSearchField?
    var routingStatusLabel: NSTextField?
    var testRoutingAppearance: RoutingAppearance?
    var routingAppearance: RoutingAppearance { testRoutingAppearance ?? RoutingAppearance(rawValue:UserDefaults.standard.string(forKey:"appearance.routing") ?? "") ?? .console }
    var testConsoleAppearance: ConsoleAppearance?
    var consoleAppearance: ConsoleAppearance { testConsoleAppearance ?? ConsoleAppearance(rawValue:UserDefaults.standard.string(forKey:"appearance.console") ?? "") ?? .console }
    var testMenuAppearance: MenuAppearance?
    var uiTheme:UITheme = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of:"--preview-theme"), i+1 < args.count, let theme = UITheme(rawValue:args[i+1]) { return theme }
        return UITheme(rawValue:UserDefaults.standard.string(forKey:"appearance.theme") ?? "dark") ?? .dark
    }()
    var menuAppearance: MenuAppearance { testMenuAppearance ?? MenuAppearance(rawValue:UserDefaults.standard.string(forKey:"appearance.menu") ?? "") ?? .instrument }
    var homeDraft: TrustedSSIDList?
    var homeRows: NSStackView?
    weak var homeEntryField:NSTextField?
    var homeDraftMessage: NSTextField?
    var homeSaveButton: ActionButton?
    var homeNetworkLabel:NSTextField?
    var eventsLogField: NSTextField?
    var eventsScroll: StackScroll?
    var navigation: NSStackView?
    var statusItem: NSStatusItem!, popover = StableMenuPanel()
    var localClickMonitor: Any?, globalClickMonitor: Any?, resignObserver: NSObjectProtocol?
    var renderedMenuRevision = "", observedRevision = "", renderedStatusRevision = ""
    var lastStatusRefresh = Date.distantPast
    let observeLiveNetwork = CommandLine.arguments.contains("--observe-live-network")
    let client = ServiceClient(), updater = Updater()
    let observer: NetworkObserver = {
        if CommandLine.arguments.contains("--ui-self-check") || CommandLine.arguments.contains("--render-preview") {
            return NetworkObserver(sampling:{ NetworkObservation(available:false,interface:nil,ssid:nil,gateway:nil) },monitoring:false)
        }
        return NetworkObserver()
    }()
    let updateHistory = UpdateHistory()
    var updateTimer: Timer?
    var consoleProfileButtons: [(Profile,ActionButton)] = []
    var consoleEventsField:NSTextField?
    var connectionCheckField:NSTextField?
    var notifyingVersions = Set<String>()
    var recoveringNetwork = false
    var timer: Timer?, connectionTitle: NSTextField?, connectionMessage: NSTextField?, connectionNetwork: NSTextField?, connectionProfile: NSTextField?, connectionGuard: NSTextField?
    let liveNetworkTest = CommandLine.arguments.contains("--live-network-test")
    var connectionSignal:ConnectionSignal?, connectionSignalLabel:NSTextField?
    var testExitCode: Int32 = 0
    var testTimer: Timer?
    let preview = CommandLine.arguments.contains("--render-preview") || CommandLine.arguments.contains("--ui-self-check")
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        Palette.apply(uiTheme)
        setup.loadingKeychain = !preview
        if let icon = ApplicationArtwork.icon { NSApp.applicationIconImage = icon }
        if !preview { settingsReadError = "Проверяем доступ к сохранённым профилям…"; updater.restoreCandidate() }
        buildWindow(); buildStatusItem()
        if CommandLine.arguments.contains("--ui-self-check") { checkInterface(); return }; if preview { renderPreview(); return }
        observer.changed = { [weak self] network in guard let self = self else { return }; self.updateHomeNetwork(network); self.auditSetup(); guard self.serviceAvailable, !self.setup.installingService else { return }; self.client.send(RPCRequest(command:"network",settings:nil,network:network)) { self.accept($0,quiet:true) } }
        observer.accessChanged = { [weak self] in self?.auditSetup(); self?.updateStatus() }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(woke),name:NSWorkspace.didWakeNotification,object:nil)
        refresh()
        timer = Timer(timeInterval:1,repeats:true) { [weak self] _ in
            guard let self = self else { return }
            self.refreshThemeIfNeeded()
            if self.popover.isShown || self.observeLiveNetwork || Date().timeIntervalSince(self.lastStatusRefresh) >= 5 { self.refresh() }
            if Date().timeIntervalSince(self.setup.lastRead) >= 15 { self.auditSetup() }
            self.drainProfileImports()
            self.advanceAutomaticSetup()
        }
        RunLoop.main.add(timer!,forMode:.common)
        if !CommandLine.arguments.contains("--background") { openWindow() }
        if liveNetworkTest { beginLiveNetworkTest() }
        else { setupAutomaticUpdates(); setupRoutingUpdates() }
        auditSetup(force:true)
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            if !Storage.canReadWithoutPrompt() {
                DispatchQueue.main.sync {
                    self?.setup.keychainPromptNeeded = true
                    self?.auditSetup(force:true)
                }
            }
            let result = Result { try Storage.load() }
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(var loaded):
                    if self.recoveryRequestedWhileLocked { loaded.mode = .off }
                    self.settings = loaded; self.homeDraft = nil; self.persistedRouting = loaded.routing; self.settingsReadError = nil
                    do { try Storage.restoreLaunchAtLogin(&self.settings) } catch { self.showError(error) }
                case .failure(let error): self.settingsReadError = error.localizedDescription
                }
                self.setup.loadingKeychain = false
                self.buildPage(); self.updateStatus(); self.refresh(); self.observer.report(); self.auditSetup(force:true)
            }
        }
    }
    func buildWindow() {
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:760,height:700),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title = "AutoTurn / Пульт"; window.contentMinSize = NSSize(width:700,height:700); window.delegate = self; window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true; window.titleVisibility = .visible
        buildChrome(); buildPage(); window.center()
    }
    func buildChrome() {
        window.appearance = Palette.appearance; window.backgroundColor = Palette.bg
        let size = window.contentView?.bounds.size ?? NSSize(width:760,height:700)
        let container = ConsoleSurface(frame:NSRect(origin:.zero,size:size)); window.contentView = container
        container.dropped = { [weak self] files in self?.acceptProfileDrop(files) ?? false }
        let mark = PixelMark(frame:.zero); mark.translatesAutoresizingMaskIntoConstraints = false
        mark.widthAnchor.constraint(equalToConstant:25).isActive = true; mark.heightAnchor.constraint(equalToConstant:25).isActive = true
        let word = label("AUTOTURN_",size:23)
        let brandFont = NSFont.systemFont(ofSize:23,weight:.semibold)
        let wordText = NSMutableAttributedString(string:"AUTO",attributes:[.font:brandFont,.foregroundColor:Palette.ink])
        wordText.append(NSAttributedString(string:"TURN_",attributes:[.font:brandFont,.foregroundColor:Palette.red])); word.attributedStringValue = wordText
        let identity = stack([word,label("HL100 / VPN CLIENT",size:10,color:Palette.dim)],spacing:3)
        let spacer = NSView(); spacer.setContentHuggingPriority(.init(1),for:.horizontal)
        let edition = label("AMNEZIAWG 3.1  /  MACOS",size:10,color:Palette.dim); edition.alignment = .right
        let brand = stack([mark,identity,spacer,edition],vertical:false,spacing:14); pin(brand,inside:container.header,inset:0)
        navigation = stack(vertical:false,spacing:10); pin(navigation!,inside:container.navigation,inset:0)
        body = container.content
        let credit = stack([label("powered by",size:11,color:Palette.dim),label("LENCHA_",size:11,color:Palette.red)],vertical:false,spacing:7)
        footer = label("ПОДГОТОВКА",size:11,color:Palette.dim)
        let foot = stack([credit,NSView(),label(applicationVersion,size:10,color:Palette.dim),NSView(),footer],vertical:false); pin(foot,inside:container.bottom,inset:0)
        window.contentView?.layoutSubtreeIfNeeded()
    }
    func refreshThemeIfNeeded() {
        guard NSApp.modalWindow == nil, Palette.resolve(uiTheme) != Palette.isLight else { return }
        applyTheme(uiTheme,save:false)
    }
    func applyTheme(_ theme:UITheme,save:Bool = true) {
        uiTheme = theme
        if save && !preview { UserDefaults.standard.set(theme.rawValue,forKey:"appearance.theme") }
        let entryDraft = homeEntryField?.currentEditor()?.string ?? homeEntryField?.stringValue
        let editingHomeEntry = homeEntryField?.currentEditor() != nil
        let scrollPosition = (body.subviews.first as? StackScroll)?.contentView.bounds.origin
        Palette.apply(theme)
        buildChrome(); buildPage(); updateStatus()
        if let entryDraft = entryDraft { homeEntryField?.stringValue = entryDraft }
        if editingHomeEntry, let entry = homeEntryField { window.makeFirstResponder(entry) }
        if let position = scrollPosition, let scroll = body.subviews.first as? StackScroll {
            window.contentView?.layoutSubtreeIfNeeded(); scroll.contentView.scroll(to:position); scroll.reflectScrolledClipView(scroll.contentView)
        }
        if let panel = setup.window {
            panel.appearance = Palette.appearance; panel.backgroundColor = Palette.bg
            if panel.isVisible { setup.rendered = ""; presentSetupIfNeeded() }
        }
        renderedMenuRevision = ""; refreshOpenMenu()
    }
    func buildNavigation() {
        guard let nav = navigation else { return }
        let sidebar = consoleAppearance == .workspace
        (window.contentView as? ConsoleSurface)?.sidebarAppearance = sidebar
        window.contentView?.needsLayout = true
        nav.orientation = sidebar ? .vertical : .horizontal
        nav.alignment = sidebar ? .leading : .centerY
        nav.arrangedSubviews.forEach { nav.removeArrangedSubview($0); $0.removeFromSuperview() }
        for name in ["Соединение","Профили","Маршруты","Домашняя сеть","События","Настройки"] {
            let button = ActionButton(name == "Профили" ? "Профили \(settings.profiles.count)" : name == "Домашняя сеть" ? "Дом" : name,primary:tab == name) { [weak self] in self?.selectTab(name) }
            button.tabStyle = true; button.tracksSelection = true; if sidebar { button.widthAnchor.constraint(equalToConstant:158).isActive = true }; button.font = NSFont.systemFont(ofSize:11,weight:tab == name ? .semibold : .medium); nav.addArrangedSubview(button)
        }
        nav.addArrangedSubview(NSView())
        if let release = updater.candidate {
            let update = ActionButton("● Обновить",primary:true) { [weak self] in self?.activateUpdate() }
            update.toolTip = "Доступна версия " + release.version; nav.addArrangedSubview(update)
        }
    }
    func selectTab(_ name:String) {
        tab = name; buildPage()
        guard !preview, window.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        body.alphaValue = 0.65
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            body.animator().alphaValue = 1
        }
    }
    func buildPage() {
        renderedStatusRevision = ""
        buildNavigation()
        window.contentView?.layoutSubtreeIfNeeded()
        body.subviews.forEach { $0.removeFromSuperview() }; page = stack(spacing:12); let scroll = StackScroll(page); pin(scroll,inside:body,inset:0)
        consoleProfileButtons = []; consoleEventsField = nil; connectionCheckField = nil
        homeRows = nil; homeEntryField = nil; homeDraftMessage = nil; homeSaveButton = nil; homeNetworkLabel = nil
        eventsLogField = nil; eventsScroll = nil
        connectionTitle = nil; connectionMessage = nil; connectionNetwork = nil; connectionProfile = nil; connectionGuard = nil; connectionSignal = nil; connectionSignalLabel = nil
        if profileImports.count > 0 { page.addArrangedSubview(label("Профилей в очереди: \(profileImports.count). Импорт начнётся после текущей операции и проверки доступа.",size:11,color:Palette.green)) }
        if let error = settingsReadError {
            page.addArrangedSubview(label(setup.loadingKeychain ? "Читаем сохранённые профили_" : "Связка ключей недоступна_",size:22))
            page.addArrangedSubview(label(error + "\nРазблокируй Связку ключей и повтори чтение. Сохранённые профили не изменены.",size:13,color:Palette.dim))
            page.addArrangedSubview(label(connectionDescription(),size:13))
            if !setup.loadingKeychain { page.addArrangedSubview(ActionButton("Повторить чтение профилей",primary:true) { [weak self] in self?.retrySettings() }) }
            page.addArrangedSubview(ActionButton("Восстановить обычный интернет") { [weak self] in self?.emergencyRestore() })
        } else { switch tab {
        case "Маршруты": routingPage()
        case "Профили": profilesPage()
        case "Домашняя сеть": homePage()
        case "События": eventsPage()
        case "Настройки": settingsPage()
        default: connectionPage()
        } }
        for view in page.arrangedSubviews where !(view is ActionButton) { view.widthAnchor.constraint(equalTo:page.widthAnchor).isActive = true }
        page.addArrangedSubview(NSView())
    }
    func connectionPage() {
        let appearance = consoleAppearance
        let left = stack(spacing:12), right = stack(spacing:10)
        let rightCard = card(right,inset:16)
        let panels = stack([left,rightCard],vertical:false,spacing:20); panels.alignment = .top
        let narrow = appearance == .workspace
        if !narrow { rightCard.widthAnchor.constraint(equalToConstant:258).isActive = true }
        left.setContentHuggingPriority(.init(1),for:.horizontal)
        let hero = stack(spacing:9)
        hero.addArrangedSubview(label("[ 01 / CONNECTION ]",size:11,color:appearance == .contrast ? Palette.panel : Palette.red))
        connectionTitle = heading(titleForStatus()); connectionTitle?.font = Design.display(36); paintHeading(connectionTitle!,titleForStatus()); connectionMessage = label(connectionDescription(),size:12,color:Palette.dim)
        if appearance == .contrast {
            connectionTitle?.font = Design.display(34)
            connectionTitle?.textColor = Palette.bg; connectionMessage?.textColor = Palette.panel
        }
        hero.addArrangedSubview(connectionTitle!); connectionTitle?.widthAnchor.constraint(equalTo:hero.widthAnchor).isActive = true
        hero.addArrangedSubview(connectionMessage!); connectionMessage?.widthAnchor.constraint(equalTo:hero.widthAnchor).isActive = true
        let mode = modeButtons(); mode.widthAnchor.constraint(equalToConstant:294).isActive = true; hero.addArrangedSubview(mode)
        if appearance == .contrast {
            let card = NSView(); fill(card,color:Palette.ink); card.layer?.cornerRadius = Design.cardRadius
            pin(hero,inside:card,inset:18); left.addArrangedSubview(card); card.widthAnchor.constraint(equalTo:left.widthAnchor).isActive = true
        } else { left.addArrangedSubview(hero); hero.widthAnchor.constraint(equalTo:left.widthAnchor).isActive = true }
        connectionNetwork = label(networkDescription(),size:11); connectionProfile = label(profileDescription(),size:11)
        connectionGuard = label(directAccessDescription(),size:11,color:guardColor())
        connectionCheckField = label(verificationDescription(),size:11)
        let facts = stack(spacing:14)
        let badge = label(signalDescription(),size:10,color:signalColor()); connectionSignalLabel = badge
        let signalHeader = stack([label("LINK / СОСТОЯНИЕ",size:10,color:Palette.dim),flexibleSpace(),badge],vertical:false,spacing:6)
        facts.addArrangedSubview(signalHeader); signalHeader.widthAnchor.constraint(equalTo:facts.widthAnchor).isActive = true
        let indicator = ConnectionSignal(frame:.zero); indicator.phase = displayPhase; connectionSignal = indicator
        facts.addArrangedSubview(indicator); indicator.heightAnchor.constraint(equalToConstant:11).isActive = true; indicator.widthAnchor.constraint(equalTo:facts.widthAnchor).isActive = true
        let separator = line(); facts.addArrangedSubview(separator); separator.widthAnchor.constraint(equalTo:facts.widthAnchor).isActive = true
        func cell(_ name:String,_ value:NSTextField) -> NSStackView {
            let cell = stack([label(name,size:10,color:Palette.dim),value],spacing:5)
            value.widthAnchor.constraint(equalTo:cell.widthAnchor).isActive = true
            cell.setContentHuggingPriority(.init(1),for:.horizontal); return cell
        }
        for pair in [[cell("СЕТЬ",connectionNetwork!),cell("ПРОФИЛЬ",connectionProfile!)],[cell("ПРОВЕРКА",connectionCheckField!),cell("ПРЯМОЙ ДОСТУП",connectionGuard!)]] {
            let row = stack(pair,vertical:false,spacing:18); row.distribution = .fillEqually; row.alignment = .top
            facts.addArrangedSubview(row); row.widthAnchor.constraint(equalTo:facts.widthAnchor).isActive = true
        }
        let details = card(facts,inset:14); left.addArrangedSubview(details); details.widthAnchor.constraint(equalTo:left.widthAnchor).isActive = true
        let check = ActionButton(checkingConnection ? "Проверяем HTTPS…" : "Проверить связь",primary:true) { [weak self] in self?.command("check") }; check.isEnabled = serviceAvailable && !checkingConnection
        let next = ActionButton("Следующий профиль ↗") { [weak self] in self?.command("next") }; next.isEnabled = serviceAvailable && settings.profiles.count > 1
        check.font = NSFont.monospacedSystemFont(ofSize:11,weight:.regular); next.font = check.font
        let actions = narrow ? stack([check,next],spacing:8) : stack([check,next],vertical:false,spacing:8)
        left.addArrangedSubview(actions)
        if !narrow { actions.distribution = .fillEqually; actions.widthAnchor.constraint(equalTo:left.widthAnchor).isActive = true }
        left.addArrangedSubview(ActionButton("Восстановить обычный интернет") { [weak self] in self?.emergencyRestore() })
        if !serviceAvailable { left.addArrangedSubview(ActionButton("Установить VPN-службу…") { [weak self] in self?.installService() }) }
        left.addArrangedSubview(label("При сбое — резерв по порядку. VPN-направления защищены от прямого доступа при работающей блокировке.",size:10,color:Palette.dim))
        right.addArrangedSubview(label("ПРОФИЛИ / ПО ПОРЯДКУ",size:10,color:Palette.red))
        for profile in settings.profiles.prefix(3) {
            let current = profile.id == (status.profileID ?? settings.selectedID)
            let button = ActionButton(String(profile.name.prefix(19)),primary:current) { [weak self] in self?.requestProfileSwitch(profile) }
            button.rowStyle = true; button.profileSubtitle = profile.id == settings.primaryProfileID ? "Основной · AmneziaWG" : "AmneziaWG"; button.profileState = current ? selectedProfileState() : "резерв"; button.profileMark = current ? "✓" : "·"; button.font = NSFont.monospacedSystemFont(ofSize:11,weight:.regular); button.toolTip = profile.name; button.setAccessibilityLabel(profile.name); button.tracksSelection = true
            right.addArrangedSubview(button)
            button.heightAnchor.constraint(equalToConstant:50).isActive = true; button.widthAnchor.constraint(equalTo:right.widthAnchor).isActive = true
            consoleProfileButtons.append((profile,button))
        }
        let add = ActionButton("+ Добавить профиль",primary:settings.profiles.isEmpty) { [weak self] in self?.importProfile() }; right.addArrangedSubview(add); add.widthAnchor.constraint(equalTo:right.widthAnchor).isActive = true
        right.addArrangedSubview(line()); right.addArrangedSubview(label("ПОСЛЕДНИЕ СОБЫТИЯ",size:10,color:Palette.dim))
        consoleEventsField = label(status.events.isEmpty ? "Пока нет событий" : status.events.suffix(2).joined(separator:"\n"),size:10,color:Palette.dim); right.addArrangedSubview(consoleEventsField!)
        if appearance == .contrast {
            left.removeArrangedSubview(left.arrangedSubviews.first!); let card = left.subviews.first { $0.subviews.contains(hero) }!
            left.constraints.filter { $0.firstItem === card || $0.secondItem === card }.forEach { $0.isActive = false }; card.removeFromSuperview(); page.addArrangedSubview(card); card.widthAnchor.constraint(equalTo:page.widthAnchor).isActive = true
            page.addArrangedSubview(panels)
        } else if narrow {
            page.addArrangedSubview(left)
            page.addArrangedSubview(rightCard)
        } else { page.addArrangedSubview(panels) }
    }
    func modeButtons() -> NSStackView {
        let modes = stack(vertical:false,spacing:6)
        for (mode,title) in [(Mode.auto,"Авто"),(.on,"Включить"),(.off,"Выключить")] {
            let button = ActionButton(title,primary:settings.mode == mode) { [weak self] in self?.setMode(mode) }
            button.tracksSelection = true; modes.addArrangedSubview(button)
        }
        modes.distribution = .fillEqually
        return modes
    }
    func profilesPage() {
        page.addArrangedSubview(label("[ 02 / PROFILES ]",size:11,color:Palette.red)); page.addArrangedSubview(heading("Свои сети_")); page.addArrangedSubview(label("Проверяем по порядку. Одновременно работает один VPN.",color:Palette.dim))
        page.addArrangedSubview(ActionButton("+ Добавить профиль",primary:true) { [weak self] in self?.importProfile() })
        page.addArrangedSubview(label("Выбери .conf или перетащи файлы в окно. Можно добавить несколько.",size:11,color:Palette.dim))
        page.addArrangedSubview(profileDropZone { [weak self] in self?.acceptProfileDrop($0) ?? false })
        let list = stack(spacing:8)
        let scroll = StackScroll(list)
        if settings.profiles.isEmpty { list.addArrangedSubview(label("Профилей пока нет. Добавь конфигурацию AmneziaWG.",color:Palette.dim)) }
        for (index,profile) in settings.profiles.enumerated() {
            let row = stack(vertical:false,spacing:6)
            let active = profile.id == (status.profileID ?? settings.selectedID)
            let select = ActionButton("\(active ? "✓" : String(index+1))  \(String(profile.name.prefix(consoleAppearance == .workspace ? 14 : 22)))",primary:active) { [weak self] in self?.requestProfileSwitch(profile) }
            select.rowStyle = true; select.tracksSelection = true; select.setAccessibilityLabel(profile.name); select.setContentHuggingPriority(.init(1),for:.horizontal); select.setContentCompressionResistancePriority(.defaultLow,for:.horizontal); row.addArrangedSubview(select)
            let protocolLabel = label("AWG 3.1",size:11,color:Palette.dim); protocolLabel.widthAnchor.constraint(equalToConstant:68).isActive = true; row.addArrangedSubview(protocolLabel)
            let up = ActionButton("↑") { [weak self] in guard let self = self, index > 0, index < self.settings.profiles.count else { return }; self.settings.profiles.swapAt(index,index-1); self.persistAndConfigure() }
            up.isEnabled = index > 0; up.setAccessibilityLabel("Переместить \(profile.name) выше"); up.toolTip = "Переместить выше"; row.addArrangedSubview(up)
            let down = ActionButton("↓") { [weak self] in guard let self = self, index+1 < self.settings.profiles.count else { return }; self.settings.profiles.swapAt(index,index+1); self.persistAndConfigure() }
            down.isEnabled = index+1 < settings.profiles.count; down.setAccessibilityLabel("Переместить \(profile.name) ниже"); down.toolTip = "Переместить ниже"; row.addArrangedSubview(down)
            let primary = profile.id == settings.primaryProfileID
            let primaryButton = ActionButton(primary ? "★ Основной" : "☆ Основной",primary:primary) { [weak self] in self?.settings.primaryID = profile.id; self?.persistAndConfigure() }
            primaryButton.tracksSelection = true; primaryButton.setAccessibilityLabel("Основной профиль \(profile.name)"); primaryButton.toolTip = "Каждое новое подключение начинается с основного профиля. При отказе используются резервные."
            row.addArrangedSubview(primaryButton)
            row.addArrangedSubview(ActionButton("Удалить") { [weak self] in self?.removeProfile(profile) })
            list.addArrangedSubview(row); row.widthAnchor.constraint(equalTo:list.widthAnchor).isActive = true
        }
        scroll.heightAnchor.constraint(equalToConstant:CGFloat(min(284,max(56,settings.profiles.count*48)))).isActive = true; page.addArrangedSubview(scroll)
        page.addArrangedSubview(label("Новое подключение всегда начинается с основного профиля. Если он не отвечает — пробуем резервные по порядку. На рабочем резерве остаёмся до следующего подключения.",size:11,color:Palette.dim))
    }
    func homePage() {
        page.addArrangedSubview(label("[ 03 / TRUSTED NETWORKS ]",size:11,color:Palette.red)); page.addArrangedSubview(heading("Дома — без VPN_")); page.addArrangedSubview(label("В режиме «Авто» VPN отключается только в одной из сохранённых Wi-Fi сетей.",color:Palette.dim))
        homeDraft = homeDraft ?? TrustedSSIDList(settings.homeSSIDs)
        homeNetworkLabel = label(homeNetworkDescription(observer.snapshot())); page.addArrangedSubview(homeNetworkLabel!)
        page.addArrangedSubview(ActionButton("Настройки геолокации macOS…") { [weak self] in self?.requestHomePermission() })
        let rows = stack(spacing:6); homeRows = rows; page.addArrangedSubview(rows)
        let field = NSTextField(string:""); field.font = NSFont.monospacedSystemFont(ofSize:13,weight:.regular); field.textColor = Palette.ink; field.backgroundColor = Palette.panel; field.bezelStyle = .roundedBezel; field.placeholderAttributedString = NSAttributedString(string:"Точное имя одной Wi-Fi сети",attributes:[.foregroundColor:Palette.dim,.font:field.font!]); field.setAccessibilityLabel("Имя домашней Wi-Fi сети"); field.heightAnchor.constraint(equalToConstant:30).isActive = true; page.addArrangedSubview(field); homeEntryField = field
        let row = stack(vertical:false,spacing:8)
        row.addArrangedSubview(ActionButton("Добавить имя") { [weak self,weak field] in
            guard let self = self, let field = field else { return }
            if self.addHomeSSID(field.stringValue) { field.stringValue = "" }
        })
        row.addArrangedSubview(ActionButton("Добавить текущую") { [weak self] in
            guard let self = self else { return }
            guard let ssid = self.observer.snapshot().ssid else {
                self.homeDraftMessage?.stringValue = "Имя сети недоступно. Для Wi-Fi разреши геолокацию и нажми снова. Ethernet не имеет имени Wi-Fi."
                if self.observer.snapshot().available && self.observer.locationPermissionMissing { self.requestHomePermission() }
                return
            }
            _ = self.addHomeSSID(ssid)
        })
        row.addArrangedSubview(flexibleSpace()); page.addArrangedSubview(row)
        homeDraftMessage = label("Добавляй сети по одной. Запятые и пробелы в имени сохраняются буквально.",size:11,color:Palette.dim); page.addArrangedSubview(homeDraftMessage!)
        let save = ActionButton("Сохранить сети",primary:true) { [weak self] in self?.saveHomeSSIDs() }; homeSaveButton = save; page.addArrangedSubview(save)
        refreshHomeRows()
        let login = NSButton(checkboxWithTitle:"Запускать AutoTurn при входе",target:self,action:#selector(toggleLogin(_:))); login.state = settings.launchAtLogin ? .on : .off; page.addArrangedSubview(login)
        page.addArrangedSubview(label("Для чтения имени Wi-Fi macOS требует геолокацию. Ethernet и Wi-Fi с неизвестным именем считаются внешней сетью. В режиме «Авто» AutoTurn пытается подключить VPN, если домашняя сеть не подтверждена.",size:11,color:Palette.dim))
        if !settings.homeSSIDs.isEmpty { page.addArrangedSubview(label("Если обновляешься с 1.0.7 или старше и в имени сети есть запятая или пробелы по краям, проверь сохранённый список: прежняя версия могла изменить имя.",size:11,color:Palette.dim)) }
    }
    func requestHomePermission() {
        if !preview { UserDefaults.standard.removeObject(forKey:"setup.locationSkipped") }
        observer.requestPermission()
    }
    func homeNetworkDescription(_ network: NetworkObservation) -> String {
        if let name = network.ssid { return "Текущий Wi-Fi: \(name)" }
        return network.available ? "Текущий Wi-Fi: имя недоступно (возможно Ethernet)" : "Нет подтверждённого сетевого подключения"
    }
    func refreshHomeRows() {
        guard let rows = homeRows, let draft = homeDraft else { return }
        rows.arrangedSubviews.forEach { rows.removeArrangedSubview($0); $0.removeFromSuperview() }
        if draft.names.isEmpty { rows.addArrangedSubview(label("Домашних сетей пока нет.",size:11,color:Palette.dim)) }
        for (index,name) in draft.names.enumerated() {
            let title = label("«\(name)»",size:12); title.isSelectable = true; title.setContentHuggingPriority(.init(1),for:.horizontal)
            let delete = ActionButton("Удалить") { [weak self] in self?.homeDraft?.remove(at:index); self?.refreshHomeRows() }
            delete.setAccessibilityLabel("Удалить домашнюю сеть \(name)")
            let row = stack([title,NSView(),delete],vertical:false,spacing:8); rows.addArrangedSubview(row); row.widthAnchor.constraint(equalTo:rows.widthAnchor).isActive = true
        }
        homeSaveButton?.isEnabled = !draft.names.elementsEqual(settings.homeSSIDs,by:{ $0.utf8.elementsEqual($1.utf8) })
        page.needsLayout = true
        window.contentView?.needsLayout = true
    }
    @discardableResult func addHomeSSID(_ name:String) -> Bool {
        do { try homeDraft?.add(name); homeDraftMessage?.stringValue = "Список подготовлен. Нажми «Сохранить сети», чтобы применить."; refreshHomeRows(); return true }
        catch { homeDraftMessage?.stringValue = error.localizedDescription; return false }
    }
    func saveHomeSSIDs() {
        guard let draft = homeDraft else { return }
        let previous = settings.homeSSIDs
        settings.homeSSIDs = draft.names
        if persistAndConfigure() {
            homeDraftMessage?.stringValue = "Домашние сети сохранены."
            if !draft.names.isEmpty && settings.mode == .auto && !preview { UserDefaults.standard.removeObject(forKey:"setup.locationSkipped"); auditSetup() }
        } else { settings.homeSSIDs = previous; refreshHomeRows() }
    }
    func settingsPage() {
        page.addArrangedSubview(label("[ 05 / PREFERENCES ]",size:11,color:Palette.red))
        page.addArrangedSubview(heading("Настройки_"))
        page.addArrangedSubview(label(applicationVersion,size:12,color:Palette.dim))
        page.addArrangedSubview(label("// ОФОРМЛЕНИЕ",size:11,color:Palette.red))
        let themeRow = stack(vertical:consoleAppearance == .workspace,spacing:8)
        for theme in UITheme.allCases {
            let button = ActionButton(theme.title,primary:uiTheme == theme) { [weak self] in self?.applyTheme(theme) }
            button.tracksSelection = true; themeRow.addArrangedSubview(button)
        }
        if themeRow.orientation == .horizontal { themeRow.addArrangedSubview(flexibleSpace()) }
        page.addArrangedSubview(themeRow)
        page.addArrangedSubview(line())
        page.addArrangedSubview(ActionButton("Проверить разрешения и настройку…",primary:true) { [weak self] in self?.auditSetup(force:true); self?.presentSetupIfNeeded(explicit:true) })
        dnsPreferences()
        page.addArrangedSubview(label("ОФОРМЛЕНИЕ ШТОРКИ",size:11,color:Palette.dim))
        let options = stack(vertical:false,spacing:8)
        for style in MenuAppearance.allCases {
            let button = ActionButton(style.title,primary:menuAppearance == style) { [weak self] in
                UserDefaults.standard.set(style.rawValue,forKey:"appearance.menu")
                self?.buildPage(); self?.refreshOpenMenu()
            }; button.tracksSelection = true; options.addArrangedSubview(button)
        }
        options.addArrangedSubview(flexibleSpace()); page.addArrangedSubview(options)
        page.addArrangedSubview(label("Оформление меняется сразу. Режим VPN и профили сохраняются.",size:11,color:Palette.dim))
        page.addArrangedSubview(label("ОФОРМЛЕНИЕ ПУЛЬТА",size:11,color:Palette.dim))
        let consoles = stack(vertical:consoleAppearance == .workspace,spacing:8)
        for style in ConsoleAppearance.allCases {
            let button = ActionButton(style.title,primary:consoleAppearance == style) { [weak self] in
                UserDefaults.standard.set(style.rawValue,forKey:"appearance.console"); self?.buildPage()
            }; button.tracksSelection = true; consoles.addArrangedSubview(button)
        }
        if consoles.orientation == .horizontal { consoles.addArrangedSubview(flexibleSpace()) }; page.addArrangedSubview(consoles)
        page.addArrangedSubview(label("ОФОРМЛЕНИЕ МАРШРУТОВ",size:11,color:Palette.dim))
        let routeThemes = stack(vertical:consoleAppearance == .workspace,spacing:8)
        for style in RoutingAppearance.allCases {
            let button = ActionButton(style.title,primary:routingAppearance == style) { [weak self] in UserDefaults.standard.set(style.rawValue,forKey:"appearance.routing"); self?.buildPage() }; button.tracksSelection = true; routeThemes.addArrangedSubview(button)
        }
        if routeThemes.orientation == .horizontal { routeThemes.addArrangedSubview(flexibleSpace()) }; page.addArrangedSubview(routeThemes)
        page.addArrangedSubview(line())
        page.addArrangedSubview(label("ОБНОВЛЕНИЯ / GITHUB",size:11,color:Palette.dim))
        page.addArrangedSubview(label("Проверяем раз в час, пока AutoTurn запущен. После сна — при пробуждении. Уведомление приходит только для новой версии.",color:Palette.dim))
        page.addArrangedSubview(ActionButton(updater.candidate.map { "● Обновить до \($0.version)" } ?? "Проверить обновления",primary:updater.candidate != nil) { [weak self] in self?.activateUpdate() })
        page.addArrangedSubview(ActionButton("Настройки уведомлений macOS…") {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
        })
        let login = NSButton(checkboxWithTitle:"Запускать AutoTurn при входе",target:self,action:#selector(toggleLogin(_:)))
        login.state = settings.launchAtLogin ? .on : .off; page.addArrangedSubview(login)
    }
    func activateUpdate() {
        guard !checkingUpdate else { return }
        popover.performClose(nil)
        if let release = updater.candidate { presentUpdate(release) } else { checkUpdates() }
    }
    func showMoreMenu() {
        let menu = NSMenu()
        func add(_ title:String,_ action:@escaping () -> Void) { menu.addItem(ClosureMenuItem(title,action:action)) }
        add("Маршруты…") { [weak self] in self?.tab = "Маршруты"; self?.openWindow() }
        add("Настройки…") { [weak self] in self?.tab = "Настройки"; self?.openWindow() }
        add("Домашние сети…") { [weak self] in self?.tab = "Домашняя сеть"; self?.openWindow() }
        add("+ Добавить профиль…") { [weak self] in self?.openWindow(); self?.importProfile() }
        add("Диагностика…") { [weak self] in self?.tab = "События"; self?.openWindow() }
        add("Проверить обновления…") { [weak self] in self?.checkUpdates() }
        menu.addItem(.separator())
        add("Завершить…") { [weak self] in self?.quit() }
        if let view = popover.contentViewController?.view { menu.popUp(positioning:nil,at:NSPoint(x:170,y:view.bounds.height-58),in:view) }
    }
    func updateHomeNetwork(_ network:NetworkObservation) { homeNetworkLabel?.stringValue = homeNetworkDescription(network) }
    func eventsPage() {
        page.addArrangedSubview(label("[ 04 / EVENT LOG ]",size:11,color:Palette.red))
        page.addArrangedSubview(heading("Что произошло_"))
        let log = stack(spacing:12)
        let entry = label(eventsDescription(),size:11,color:Palette.dim); entry.isSelectable = true
        log.addArrangedSubview(entry); entry.widthAnchor.constraint(equalTo:log.widthAnchor).isActive = true; eventsLogField = entry
        let scroll = StackScroll(log); scroll.heightAnchor.constraint(equalToConstant:260).isActive = true; page.addArrangedSubview(scroll); eventsScroll = scroll
        page.addArrangedSubview(ActionButton("Экспорт диагностики") { [weak self] in self?.exportDiagnostics() })
    }
    func eventsDescription() -> String {
        let content = status.events.isEmpty ? "Событий пока нет." : status.events.joined(separator:"\n\n")
        let error = [status.eventLogError,status.guardPersistenceError].compactMap { $0 }.map { "\n\nЖурнал: \($0)" }.joined()
        return (serviceAvailable ? "" : "Служба недоступна · последние полученные данные\n\n") + content + error
    }
    func updateEvents() {
        guard let field = eventsLogField, let scroll = eventsScroll else { return }
        let text = eventsDescription(); guard field.stringValue != text else { return }
        let oldOrigin = scroll.contentView.bounds.origin
        field.stringValue = text; scroll.needsLayout = true; scroll.layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to:scroll.contentView.constrainBoundsRect(NSRect(origin:oldOrigin,size:scroll.contentView.bounds.size)).origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }
    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        statusItem.button?.image = StatusIcon.unknown.image; statusItem.button?.title = ""
        statusItem.button?.target = self; statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.toolTip = "AutoTurn · powered by LENCHA"
        popover.onClose = { [weak self] in self?.stopPopoverMonitoring() }
    }
    func menuView() -> NSView {
        let style = menuAppearance, width:CGFloat = 332, inset:CGFloat = 20, inner:CGFloat = 292
        let view = FlippedDocument(frame:NSRect(x:0,y:0,width:width,height:600)); fill(view)
        view.layer?.cornerRadius = style == .instrument ? 4 : 14
        var y:CGFloat = 18
        func place(_ child:NSView,_ height:CGFloat,_ x:CGFloat = 20,_ w:CGFloat = 292) {
            child.translatesAutoresizingMaskIntoConstraints = true
            child.frame = NSRect(x:x,y:y,width:w,height:height); view.addSubview(child)
        }
        func rule() { place(line(),1); y += 16 }
        func row(_ title:String,_ height:CGFloat = 34,_ action:@escaping () -> Void) {
            let button = ActionButton(title,action:action); button.menuStyle = true; place(button,height); y += height
        }
        let brand = label("AUTOTURN_",size:15); brand.font = NSFont.systemFont(ofSize:16,weight:.bold); paintHeading(brand,"AUTOTURN_"); place(brand,22,20,220)
        place(label("HL100",size:10,color:Palette.dim),18,268,44); y += 38
        if style == .instrument { rule() }
        let stateTitle:String
        switch displayPhase {
            case .home: stateTitle = "Дома"
            case .connected: stateTitle = status.routingMode == .rules ? "VPN по правилам" : "Под защитой"
            case .connecting: stateTitle = "Проверяем связь"
            case .recovering: stateTitle = "Восстановление"
            case .waiting: stateTitle = "Ждём сеть"
            case .off: stateTitle = "Выключено"
            case .setup: stateTitle = "Добавь профиль"
            case .error: stateTitle = "Нужно внимание"
        }
        let cardTop = y
        if style == .card {
            let card = NSView(); fill(card,color:Palette.ink); card.layer?.cornerRadius = Design.cardRadius
            place(card,110); y += 12
        } else if style == .instrument {
            let accent = NSView(); fill(accent,color:Palette.red); place(accent,83,20,3)
        }
        let heroX:CGFloat = style == .instrument ? 35 : style == .card ? 32 : 20
        let heroWidth = width-heroX-32
        let title = label(stateTitle + (style == .instrument ? "_" : ""),size:style == .card ? 26 : 23,color:style == .card ? Palette.bg : Palette.ink)
        title.font = Design.display(style == .card ? 25 : 23)
        if style == .instrument { paintHeading(title,title.stringValue) }
        place(title,32,heroX,heroWidth); y += 38
        let network = label(networkDescription(),size:11,color:style == .card ? Palette.panel : Palette.dim)
        network.maximumNumberOfLines = 1; network.lineBreakMode = .byTruncatingTail
        place(network,18,heroX,heroWidth); y += 24
        let detail = label(menuConnectionDescription(),size:11,color:style == .card ? Palette.panel : displayPhase == .connected ? Palette.green : Palette.dim)
        place(detail,18,heroX,heroWidth); y = max(y+34,cardTop+(style == .card ? 124 : 0))
        let segmentGap:CGFloat = 5, segmentWidth = (inner-2*segmentGap)/3
        for (index,mode) in [Mode.auto,.on,.off].enumerated() {
            let button = ActionButton(["Авто","Вкл.","Выкл."][index],primary:settings.mode == mode) { [weak self] in self?.setMode(mode) }
            button.cornerRadius = 8; button.creamPrimary = false; button.tracksSelection = true
            place(button,34,inset+CGFloat(index)*(segmentWidth+segmentGap),segmentWidth)
        }
        y += 52
        if style == .instrument {
            rule()
            let check = verificationDescription()
            place(label("Проверка",size:10,color:Palette.dim),18,20,92); place(label(check,size:10),18,115,197); y += 27
            place(label("Прямой доступ",size:10,color:Palette.dim),18,20,118)
            place(label(directAccessDescription(),size:10),28,144,168); y += 37; rule()
        }
        place(label("ПРОФИЛИ / \(String(format:"%02d",settings.profiles.count))",size:10,color:Palette.dim),16); y += 22
        let currentID = status.profileID ?? settings.selectedID ?? settings.profiles.first?.id
        let shown = style == .card ? settings.profiles.filter { $0.id == currentID } : Array(settings.profiles.prefix(3))
        for profile in shown {
            let index = settings.profiles.firstIndex { $0.id == profile.id } ?? 0
            let selected = profile.id == currentID
            let button = ActionButton(profile.name,primary:selected) { [weak self] in self?.requestProfileSwitch(profile) }
            button.rowStyle = true; button.profileSubtitle = profile.id == settings.primaryProfileID ? "Основной · AmneziaWG" : "AmneziaWG"; button.profileMark = selected ? "✓" : String(format:"%02d",index+1)
            button.profileState = selected ? selectedProfileState() : "резерв"
            button.toolTip = profile.name; button.setAccessibilityLabel(profile.name); button.tracksSelection = true; place(button,50); y += 56
        }
        if settings.profiles.isEmpty { row("+ Добавить профиль…") { [weak self] in self?.importProfile() } }
        else if style == .card || settings.profiles.count > 3 { row("Все профили…") { [weak self] in self?.tab = "Профили"; self?.openWindow() } }
        y += 12
        row("Восстановить обычный интернет") { [weak self] in self?.emergencyRestore() }
        let check = ActionButton(checkingConnection ? "Проверяем HTTPS…" : "Проверить связь",primary:style == .calm) { [weak self] in self?.command("check") }
        check.cornerRadius = Design.radius; check.isEnabled = serviceAvailable && !checkingConnection; place(check,36,20,246)
        let next = ActionButton("→") { [weak self] in self?.command("next") }; next.toolTip = "Следующий профиль"; next.setAccessibilityLabel("Следующий профиль"); next.isEnabled = serviceAvailable && settings.profiles.count > 1; next.cornerRadius = check.cornerRadius; place(next,36,274,38); y += 50
        if needsLocationPermission() { row("Разрешить определение Wi-Fi…") { [weak self] in self?.observer.requestPermission() } }
        if let release = updater.candidate {
            let update = ActionButton("● Обновить до \(release.version)",primary:true) { [weak self] in self?.activateUpdate() }
            update.cornerRadius = check.cornerRadius; place(update,36); y += 48
        }
        rule()
        let console = ActionButton("Открыть пульт ↗") { [weak self] in self?.openWindow() }; console.menuStyle = true; place(console,28,20,214)
        let more = ActionButton("Ещё ···") { [weak self] in self?.showMoreMenu() }; more.menuStyle = true; place(more,28,240,72); y += 40
        let credit = label("powered by LENCHA_",size:10,color:Palette.dim)
        let signature = NSMutableAttributedString(string:credit.stringValue,attributes:[.font:credit.font!,.foregroundColor:Palette.dim])
        signature.addAttribute(.foregroundColor,value:Palette.red,range:(credit.stringValue as NSString).range(of:"LENCHA_")); credit.attributedStringValue = signature
        place(credit,18); y += 30
        view.frame.size.height = y; return view
    }
    func menuRevision() -> String {
        ([settings.mode.rawValue,settings.routing.mode.rawValue,displayPhase.rawValue,switchingProfileName ?? "",connectionDescription(),networkDescription(),status.profileID ?? "",settings.selectedID ?? "",settings.primaryProfileID ?? "",directAccessDescription(),verificationDescription(),menuConnectionDescription(),String(serviceAvailable),String(checkingConnection),String(updater.candidate?.build ?? 0),menuAppearance.rawValue,uiTheme.rawValue,String(Palette.isLight)] + settings.profiles.map { $0.id + $0.name }).joined(separator:"\u{1f}")
    }
    func refreshOpenMenu() {
        guard popover.isShown, renderedMenuRevision != menuRevision() else { return }
        let updated = menuView()
        popover.contentViewController?.view = updated
        popover.contentSize = updated.frame.size
        renderedMenuRevision = menuRevision()
    }
    func handlePopoverClick(_ event:NSEvent) {
        guard popover.isShown else { return }
        if event.window === popover.contentViewController?.view.window || event.window === statusItem.button?.window { return }
        popover.performClose(nil)
    }
    func stopPopoverMonitoring() {
        if let monitor = localClickMonitor { NSEvent.removeMonitor(monitor); localClickMonitor = nil }
        if let monitor = globalClickMonitor { NSEvent.removeMonitor(monitor); globalClickMonitor = nil }
        if let observer = resignObserver { NotificationCenter.default.removeObserver(observer); resignObserver = nil }
    }
    @objc func togglePopover() {
        if popover.isShown { popover.performClose(nil); return }
        let controller = NSViewController(); controller.view = menuView()
        popover.contentViewController = controller; popover.contentSize = controller.view.frame.size
        renderedMenuRevision = menuRevision()
        guard let button = statusItem.button else { return }
        popover.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        controller.view.window?.makeKey()
        stopPopoverMonitoring()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown,.rightMouseDown,.otherMouseDown]
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching:clicks) { [weak self] event in self?.handlePopoverClick(event); return event }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching:clicks) { [weak self] _ in self?.popover.performClose(nil) }
        resignObserver = NotificationCenter.default.addObserver(forName:NSApplication.didResignActiveNotification,object:NSApp,queue:.main) { [weak self] _ in self?.popover.performClose(nil) }
        if !preview { refresh() }
    }
    func openWindow() { popover.performClose(nil); buildPage(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true) }
    func needsLocationPermission() -> Bool {
        guard !preview, settings.mode == .auto, !settings.homeSSIDs.isEmpty, observer.locationPermissionMissing else { return false }
        let network = observer.snapshot()
        return network.available && network.ssid == nil
    }
    // Only the helper can confirm the applied routing policy. The local settings
    // describe the user's intention, which may not have been applied yet.
    var displayPhase: Phase {
        if !serviceAvailable { return settings.profiles.isEmpty && (settingsReadError == nil || setup.loadingKeychain) ? .setup : .error }
        if status.mode != settings.mode { return .connecting }
        if status.phase == .connected && (!status.guardActive || status.verifiedAt == nil || status.routingMode == nil) { return .error }
        return status.phase
    }
    func networkDescription() -> String {
        if serviceAvailable { return status.network }
        let observed = observer.snapshot()
        return observed.ssid ?? (observed.available ? "Имя сети недоступно" : "Сеть не подтверждена")
    }
    func profileDescription() -> String {
        if serviceAvailable, let name = status.profileName { return name }
        return selectedProfile().map { "\($0.name) (выбран)" } ?? "не выбран"
    }
    func connectionDescription() -> String {
        if !serviceAvailable { return status.message }
        if let name = switchingProfileName { return "Переключаемся на «\(name)». Дождись завершения подключения и проверки связи." }
        let description: String
        if status.mode != settings.mode { description = "Служба ещё не подтвердила выбранный режим." }
        else if status.phase == .connected && displayPhase != .connected { description = "VPN или правила защиты не подтверждены службой. Проверь связь и версию VPN-службы." }
        else if displayPhase == .connected {
            let confirmed = status.routingMode == .rules ? "Через VPN — выбранные направления. Остальное напрямую." : "VPN подключён · проверен полный туннель."
            description = status.routingMode != settings.routing.mode ? confirmed + " Новый режим ещё не подтверждён." : confirmed
        }
        else { description = status.message }
        return needsLocationPermission() ? description + " Имя Wi-Fi недоступно: домашняя сеть не подтверждена. Для «Авто» проверь геолокацию." : description
    }
    func menuConnectionDescription() -> String {
        if !serviceAvailable { return displayPhase == .setup ? "VPN ещё не настроен" : "Нет ответа VPN-службы" }
        switch displayPhase {
        case .home: return "Интернет через роутер"
        case .connected: return status.routingMode == .rules ? "По правилам; остальное прямо" : "Весь интернет через VPN"
        case .off: return "Автоматика приостановлена"
        case .recovering,.waiting,.connecting: return status.guardActive ? "Блокировка включена" : "Защита не подтверждена"
        case .error: return "Защита не подтверждена"
        case .setup: return "VPN ещё не настроен"
        }
    }
    func titleForStatus() -> String {
        if serviceAvailable && switchingProfileName != nil { return "Переключаем профиль_" }
        switch displayPhase {
        case .setup:return "Начнём с профиля_"
        case .home:return "Ты дома_"
        case .connecting:return "Проверяем связь_"
        case .connected:return status.routingMode == .rules ? "VPN по правилам_" : "Под защитой_"
        case .waiting:return "Ждём сеть_"
        case .recovering:return "Восстанавливаем_"
        case .off:return "Выключено вручную_"
        case .error:return "Нужно внимание_"
        }
    }
    func verificationDescription() -> String {
        if !serviceAvailable { return "Нет ответа службы" }
        if checkingConnection { return "Проверяем HTTPS…" }
        if displayPhase == .home { return "VPN не требуется" }
        if displayPhase == .off { return "VPN выключен" }
        if displayPhase == .connected, let date = status.verifiedAt {
            let formatter = DateFormatter(); formatter.dateFormat = "HH:mm:ss"
            return "HTTPS · " + formatter.string(from:date)
        }
        return "Не подтверждена"
    }
    func directAccessDescription() -> String {
        guard serviceAvailable else { return "Не подтверждён" }
        if status.guardActive {
            if status.routingMode == .all && displayPhase == .connected { return "Заблокирован" }
            if status.routingMode == .rules && displayPhase == .connected { return "Вне VPN-правил" }
            return "Вкл.; режим неизвестен"
        }
        if [.home,.off,.setup].contains(displayPhase) { return "Разрешён" }
        return "Не подтверждён"
    }
    func guardColor() -> NSColor { serviceAvailable && status.guardActive && displayPhase == .connected ? Palette.green : Palette.dim }
    func selectedProfileState() -> String {
        if displayPhase == .connected { return "активен" }
        if displayPhase == .home || displayPhase == .off { return "готов" }
        return serviceAvailable && displayPhase != .error ? "проверка" : "выбран"
    }
    func selectedProfile() -> Profile? { settings.profiles.first { $0.id == settings.selectedID } ?? settings.profiles.first }
    func signalDescription() -> String {
        switch displayPhase {
        case .connected:return "■ ПРОВЕРЕНО"
        case .home:return "■ ДОМА"
        case .off:return "■ ВЫКЛЮЧЕНО"
        case .setup:return "■ НАСТРОЙКА"
        case .connecting:return "■ ПОДКЛЮЧЕНИЕ"
        case .recovering:return "■ ВОССТАНОВЛЕНИЕ"
        case .waiting:return "■ ОЖИДАНИЕ"
        case .error:return "■ ВНИМАНИЕ"
        }
    }
    func signalColor() -> NSColor { displayPhase == .connected ? Palette.green : [.connecting,.recovering,.error].contains(displayPhase) ? Palette.red : Palette.dim }
    func updateStatus() {
        if !preview { observer.setAutomationActive(settingsReadError == nil && settings.mode == .auto && !settings.homeSSIDs.isEmpty && !settings.profiles.isEmpty) }
        updateEvents()
        let revision = menuRevision() + consoleAppearance.rawValue + profileDescription() + status.events.suffix(2).joined(separator:"\n")
        guard renderedStatusRevision != revision else { return }
        renderedStatusRevision = revision
        if let title = connectionTitle { paintHeading(title,titleForStatus()); if consoleAppearance == .contrast { title.textColor = Palette.bg; title.attributedStringValue = NSAttributedString(string:titleForStatus(),attributes:[.font:title.font!,.foregroundColor:Palette.bg]) } }; connectionMessage?.stringValue = connectionDescription(); connectionNetwork?.stringValue = networkDescription(); connectionProfile?.stringValue = profileDescription(); connectionGuard?.stringValue = directAccessDescription(); connectionCheckField?.stringValue = verificationDescription(); connectionGuard?.textColor = guardColor()
        connectionSignal?.phase = displayPhase; connectionSignalLabel?.stringValue = signalDescription(); connectionSignalLabel?.textColor = signalColor()
        for (profile,button) in consoleProfileButtons {
            button.primary = profile.id == (status.profileID ?? settings.selectedID)
            button.profileState = button.primary ? selectedProfileState() : "резерв"
            button.needsDisplay = true
        }
        consoleEventsField?.stringValue = status.events.isEmpty ? "Пока нет событий" : status.events.suffix(2).joined(separator:"\n")
        let modeName = settings.mode == .auto ? "АВТО" : settings.mode == .on ? "ВРУЧНУЮ" : "ВЫКЛЮЧЕНО"
        let phaseNames: [Phase:String] = [.setup:"НАСТРОЙКА",.home:"ДОМА",.connecting:"ПОДКЛЮЧЕНИЕ",.connected:"ПРОВЕРЕНО",.waiting:"ОЖИДАНИЕ",.recovering:"РЕЗЕРВ",.off:"ПАУЗА",.error:"ОШИБКА"]
        footer?.stringValue = "\(modeName) / \(phaseNames[displayPhase] ?? "")"
        let icon = StatusIcon.state(displayPhase,missingLocation:false).image
        if statusItem.button?.image !== icon { statusItem.button?.image = icon }
        statusItem.button?.title = ""; statusItem.button?.toolTip = "AutoTurn · \(connectionDescription())"
        refreshOpenMenu()
        if observeLiveNetwork && observedRevision != menuRevision() {
            observedRevision = menuRevision()
            let network = observer.snapshot()
            let home = Policy.isHome(network.ssid,homes:settings.homeSSIDs)
            print("OBSERVE \(ISO8601DateFormatter().string(from:Date())) mode=\(settings.mode.rawValue) phase=\(status.phase.rawValue) guard=\(status.guardActive) physicalAvailable=\(network.available) ssidKnown=\(network.ssid != nil) home=\(home) menuOpen=\(popover.isShown)")
            fflush(stdout)
        }
    }
    func refresh() {
        guard !busy && !polling else { return }
        lastStatusRefresh = Date(); polling = true
        client.send(RPCRequest(command:"status",settings:nil,network:nil)) { [weak self] result in
            guard let self = self else { return }
            self.polling = false; let was = self.serviceAvailable; self.accept(result,quiet:true)
            // A launchd restart can happen entirely between two successful polls.
            // Re-send in-memory profiles even when no IPC failure was observed.
            let restarted = self.status.serviceInstance.map { $0 != self.configuredServiceInstance } ?? false
            if self.serviceAvailable && (!was || restarted) && self.settingsReadError == nil && !self.settings.profiles.isEmpty { self.persistAndConfigure() }
            if was != self.serviceAvailable { self.buildPage() }
        }
    }
    func recordConfiguredInstance(_ result: Result<RPCResponse,Error>) {
        if case .success(let reply) = result { configuredServiceInstance = reply.status.serviceInstance }
    }
    func accept(_ result: Result<RPCResponse,Error>, quiet: Bool = false) {
        setup.serviceChecked = true
        switch result {
        case .success(let response):
            serviceAvailable = true; status = response.status
            if !response.ok && !quiet { showError(AppError.message(response.error ?? "Ошибка службы")) }
        case .failure(let error):
            serviceAvailable = false; status.phase = .error; status.guardActive = false; status.verifiedAt = nil; status.routingMode = nil
            status.profileID = nil; status.profileName = nil; status.tunnel = nil; status.network = "Сеть не подтверждена"
            status.message = FileManager.default.fileExists(atPath:"/Library/LaunchDaemons/ru.hl100.autoturn.helper.plist") ? "Служба недоступна. Её состояние и блокировку сейчас подтвердить нельзя." : "VPN-служба недоступна. Импортируй профиль и установи VPN-службу."
            if !quiet { showError(error) }
        }
        if !busy && [.connected,.off,.home,.error,.setup,.waiting].contains(status.phase) { switchingProfileName = nil }
        if !busy, status.phase == .connected, let id = status.profileID, settings.profiles.contains(where:{ $0.id == id }) { settings.selectedID = id }
        updateStatus()
        auditSetup()
    }
    func emergencyRestore() {
        popover.performClose(nil)
        guard !recoveringNetwork else { return }; recoveringNetwork = true
        if settingsReadError != nil { recoveryRequestedWhileLocked = true }
        configurationRevision += 1
        settings.mode = .off
        do { if !preview { try saveSettings() } } catch { routingFeedback = "Режим выключен; сохранить настройки не удалось: " + error.localizedDescription }
        busy = true
        client.send(RPCRequest(command:"recover",settings:nil,network:nil)) { [weak self] result in
            guard let self = self else { return }; self.busy = false; self.accept(result,quiet:true); self.buildPage()
            if case .success(let response) = result, response.ok { self.recoveringNetwork = false; self.info("Настройки VPN сняты. Автоматика выключена; профили и маршруты сохранены. Прямой доступ разрешён — проверь обычное подключение.") }
            else { self.emergencyRestoreWithAdministrator() }
        }
    }
    func emergencyRestoreWithAdministrator() {
        // Independent root helper path also works if authenticated IPC is unavailable.
        let script = "do shell script " + appleString("'/Library/Application Support/AutoTurn/AutoTurnHelper' --emergency-recover") + " with administrator privileges"
        busy = true
        DispatchQueue.global().async { [weak self] in
            let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/osascript"); process.arguments = ["-e",script]; process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
            var success = false
            do { try process.run(); process.waitUntilExit(); success = process.terminationStatus == 0 } catch {}
            DispatchQueue.main.async {
                guard let self = self else { return }; self.busy = false; self.recoveringNetwork = false
                if success { self.persistAndConfigure(); self.info("Настройки AutoTurn сняты с правами администратора. Автоматика выключена.") }
                else { self.info("Восстановление не подтверждено. Если macOS запросила пароль администратора, разреши восстановление и повтори.") }
            }
        }
    }
    func command(_ command: String) {
        if command == "next" {
            let profiles = settings.connectionOrder
            guard profiles.count > 1 else { return }
            let index = profiles.firstIndex { $0.id == (status.profileID ?? settings.selectedID) } ?? 0
            requestProfileSwitch(profiles[(index+1) % profiles.count]); return
        }
        guard !busy else { return }
        guard serviceAvailable else { showError(AppError.message("Сначала импортируй профиль и установи VPN-службу")); return }
        if command == "check" {
            if status.phase == .home || status.phase == .off {
                info(status.phase == .home ? "Ты в домашней сети: VPN не используется. Эта кнопка проверяет доступ в интернет через VPN; домашнее подключение она сейчас не проверяет." : "VPN выключен вручную. Эта кнопка проверяет доступ в интернет через VPN; прямое подключение она сейчас не проверяет.")
                return
            }
            checkingConnection = true
        }
        busy = true
        if command == "check" { buildPage(); refreshOpenMenu() }
        let startedAt = Date()
        client.send(RPCRequest(command:command,settings:nil,network:nil)) { [weak self] result in
            guard let self = self else { return }
            self.busy = false; self.checkingConnection = false; self.accept(result)
            if command == "check" {
                self.buildPage(); self.refreshOpenMenu()
                if case .success(let response) = result, response.ok {
                    if response.status.phase == .connected, let verified = response.status.verifiedAt, verified >= startedAt {
                        self.info("Доступ в интернет через VPN подтверждён HTTPS-запросом. " + self.verificationDescription() + (self.settings.routing.mode == .rules ? " Проверка туннеля не проверяет прямой доступ сайтов в режиме «По правилам»." : ""))
                    } else {
                        self.info(response.status.phase == .connecting ? "Проверка запущена. Дождись нового времени HTTPS в поле «Проверка» или сообщения об ошибке." : "Доступ через VPN пока не подтверждён: " + response.status.message)
                    }
                }
            }
        }
    }
    func requestProfileSwitch(_ profile: Profile) {
        guard settings.profiles.contains(where:{ $0.id == profile.id }) else { return }
        let decision = ProfileSelectionDecision.evaluate(target:profile.id,current:status.profileID ?? settings.selectedID,busy:busy,pending:switchingProfileName != nil,phase:status.phase)
        if decision == .wait {
            let name = switchingProfileName ?? status.profileName ?? selectedProfile()?.name ?? "VPN"
            info("Сейчас идёт подключение или проверка профиля «\(name)». Дождись завершения, затем выбери другой профиль. Чтобы прервать подключение, нажми «Выключить».")
            return
        }
        guard decision == .confirm else { return }
        let detail = status.phase == .off || status.phase == .home ? "Выбрать профиль «\(profile.name)»? VPN сейчас отключён и включаться не будет." : "Текущее VPN-соединение будет прервано. Подключимся к «\(profile.name)» и проверим связь. До завершения проверки переключение на другие профили недоступно."
        guard confirm("Переключить профиль на «\(profile.name)»?",detail:detail) else { return }
        // A native confirmation runs its own event loop; state may change while
        // the dialog is open. Never start a second switch in that interval.
        guard !busy, switchingProfileName == nil, status.phase != .connecting, status.phase != .recovering else {
            info("Подключение уже началось. Дождись завершения и повтори выбор."); return
        }
        switchingProfileName = profile.name
        settings.selectedID = profile.id
        persistAndConfigure()
        if !busy { switchingProfileName = nil }
        updateStatus()
    }
    @discardableResult func persistAndConfigure(allowRouteChanges: Bool = false) -> Bool {
        do { try saveSettings(allowRouteChanges:allowRouteChanges) } catch { showError(error); return false }
        buildPage()
        guard serviceAvailable else { return true }
        guard status.dnsProtocol == 1 else { installService(); return true }; busy = true
        configurationRevision += 1
        let revision = configurationRevision
        client.send(RPCRequest(command:"configure",settings:settings,network:observer.snapshot())) { [weak self] result in
            guard let self = self, revision == self.configurationRevision else { return }
            self.recordConfiguredInstance(result); self.busy = false; self.accept(result); self.observer.report()
        }
        return true
    }
    func setMode(_ mode: Mode) {
        if mode == .off && !liveNetworkTest && !confirm("Отключить VPN?",detail:"Вне дома интернет сможет идти напрямую. Автоматика будет выключена до возврата в Авто.") { return }
        guard mode == .off || !settings.profiles.isEmpty else { tab = "Профили"; openWindow(); return }
        if settingsReadError != nil { guard mode == .off else { openWindow(); return }; recoveryRequestedWhileLocked = true }
        if mode != .off, let baseline = persistedRouting {
            do { settings.routing = try Storage.routingStore.load(fallback:baseline); persistedRouting = settings.routing }
            catch { showError(error); return }
        }
        if mode == .auto && !preview { UserDefaults.standard.removeObject(forKey:"setup.locationSkipped") }
        settings.mode = mode
        if mode != .off && serviceAvailable && status.dnsProtocol != 1 { persistAndConfigure(); return }
        buildPage(); refreshOpenMenu()
        configurationRevision += 1
        let revision = configurationRevision
        let snapshot = settings
        // Apply the user's network action before Keychain persistence. In particular,
        // Off must not depend on reading/validating profiles or an unlocked Keychain.
        busy = true
        let request = mode == .off ? RPCRequest(command:"stop",settings:nil,network:nil) : RPCRequest(command:"configure",settings:snapshot,network:observer.snapshot())
        client.send(request) { [weak self] result in
            guard let self = self, revision == self.configurationRevision else { return }
            self.recordConfiguredInstance(result); self.accept(result); self.observer.report()
            do { try self.saveSettings() } catch { self.info("Режим применён к службе, но настройки не сохранены: " + error.localizedDescription) }
            self.busy = false
        }
    }
    func importProfile() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension:"conf") ?? .plainText]; panel.allowsMultipleSelection = true; panel.canChooseDirectories = false
        panel.title = "Добавить профиль AmneziaWG"; panel.prompt = "Добавить"
        guard panel.runModal() == .OK else { return }; importProfiles(panel.urls)
    }
    func acceptProfileDrop(_ files:[URL]) -> Bool {
        guard profileImports.enqueue(files) else { return false }
        buildPage(); auditSetup()
        if settingsReadError != nil || setup.keychainError != nil { presentSetupIfNeeded(explicit:true) }
        drainProfileImports()
        return true
    }
    func drainProfileImports() {
        if !preview && !busy && !setup.loadingKeychain && settingsReadError == nil && setup.keychainError == nil && setup.needsSettingsSave { persistAndConfigure(); return }
        guard !preview, let batch = profileImports.takeIfIdle(!busy && !setup.loadingKeychain && settingsReadError == nil && setup.keychainError == nil) else { return }
        importProfiles(batch.urls,access:batch)
    }
    func importProfiles(_ files:[URL], access:ProfileImportBatch? = nil) {
        guard !busy, !files.isEmpty else { return }
        guard files.allSatisfy({ $0.isFileURL && $0.pathExtension.lowercased() == "conf" }) else { showError(AppError.message("Нужен файл AmneziaWG с расширением .conf")); return }
        guard settingsReadError == nil else { openWindow(); return }
        busy = true
        let batch = access ?? ProfileImportBatch(files)
        // The helper resolves server names through the physical network at
        // connection time. The system resolver here may be our own fake-IP DNS.
        DispatchQueue.global().async { let result = Result { try batch.urls.map { file -> Profile in try Profile.parse(String(contentsOf:file,encoding:.utf8),name:file.deletingPathExtension().lastPathComponent) } }; DispatchQueue.main.async { self.busy = false; switch result { case .success(let profiles): guard self.settings.profiles.count + profiles.count <= 32 else { self.showError(AppError.message("Максимум 32 профиля")); return }; self.tab = "Профили"; self.settings.profiles += profiles; if self.settings.selectedID == nil { self.settings.selectedID = profiles.first?.id }; if self.settings.primaryID == nil { self.settings.primaryID = self.settings.primaryProfileID }; self.persistAndConfigure(); case .failure(let error):self.showError(error) } } }
    }
    func removeProfile(_ profile: Profile) { guard confirm("Удалить \(profile.name)?",detail:"Профиль будет удалён из Keychain приложения.") else { return }; settings.profiles.removeAll { $0.id == profile.id }; if settings.selectedID == profile.id { settings.selectedID = settings.profiles.first?.id }; if settings.primaryID == profile.id { settings.primaryID = settings.profiles.first?.id }; if settings.profiles.isEmpty { settings.mode = .off }; persistAndConfigure() }
    @objc func toggleLogin(_ sender: NSButton) { do { try Storage.setLaunchAtLogin(sender.state == .on); settings.launchAtLogin = sender.state == .on; try saveSettings() } catch { sender.state = settings.launchAtLogin ? .on : .off; showError(error) } }
    @objc func woke() { observer.networkChanged(); refresh(); checkAutomaticUpdates(); checkRoutingUpdates() }
    func installService(automatic: Bool = false) {
        guard !busy, !setup.installingService else { return }
        guard !settings.profiles.isEmpty else { tab = "Профили"; openWindow(); return }
        setup.automation.noteServiceRequest()
        busy = true; setup.serviceChecked = false; setup.serviceMessage = "Проверяем существующую VPN-службу…"; auditSetup()
        ServiceVerification.wait(attempts:automatic ? 4 : 1,request:{ done in self.client.send(RPCRequest(command:"status",settings:nil,network:nil),completion:done) },schedule:{ retry in DispatchQueue.main.asyncAfter(deadline:.now()+0.4,execute:retry) }) { [weak self] result in
            guard let self = self else { return }
            self.busy = false; self.accept(result,quiet:true)
            if case .success(let reply) = result, reply.ok, reply.status.dnsProtocol == 1 {
                self.setup.serviceMessage = ""; self.persistAndConfigure(); self.auditSetup(); return
            }
            self.beginServiceInstallation(automatic:automatic)
        }
    }
    func beginServiceInstallation(automatic: Bool = false) {
        let installed = FileManager.default.fileExists(atPath:"/Library/LaunchDaemons/ru.hl100.autoturn.helper.plist")
        let title = installed ? "Обновить VPN-службу AutoTurn?" : "Установить VPN-службу AutoTurn?"
        guard automatic || confirm(title,detail:"Служба создаёт VPN, DNS и защиту трафика с правами администратора. Приложение проверит её готовность после установки. Подтверди системный запрос macOS.") else { setup.serviceMessage = ""; auditSetup(); return }
        guard let script = Bundle.main.url(forResource:"install-service",withExtension:"sh") else { showError(AppError.message("Установщик не найден")); return }
        setup.installingService = true; setup.serviceMessage = "Устанавливаем и запускаем VPN-службу…"; auditSetup()
        runInstaller(script:script,app:Bundle.main.bundleURL) { [weak self] installerResult in
            guard let self = self else { return }
            self.busy = true; self.setup.serviceMessage = "Ожидаем ответ VPN-службы…"; self.auditSetup()
            ServiceVerification.wait(request:{ done in self.client.send(RPCRequest(command:"status",settings:nil,network:nil),completion:done) },schedule:{ retry in DispatchQueue.main.asyncAfter(deadline:.now()+0.3,execute:retry) }) { result in
                self.setup.installingService = false; self.busy = false
                self.accept(result,quiet:true)
                if case .success(let reply) = result, reply.ok, reply.status.dnsProtocol == 1 {
                    self.setup.serviceMessage = ""; self.persistAndConfigure()
                } else {
                    let detail: String
                    if case .failure(let error) = installerResult { detail = error.localizedDescription }
                    else { detail = "Служба ещё не ответила. Нажми «Проверить службу» для повторной проверки." }
                    self.setup.serviceMessage = detail
                    self.showError(AppError.message(detail))
                }
                self.buildPage(); self.auditSetup()
            }
        }
    }
    func runInstaller(script: URL, app: URL, completion: @escaping (Result<Void,Error>) -> Void) {
        busy = true
        let shell = "/bin/sh " + quote(script.path) + " " + quote(app.path) + " " + String(getuid())
        let apple = "do shell script " + appleString(shell) + " with administrator privileges"
        DispatchQueue.global().async { var error: NSDictionary?; let result = NSAppleScript(source:apple)?.executeAndReturnError(&error); DispatchQueue.main.async { self.busy = false; completion(error == nil && result != nil ? .success(()) : .failure(AppError.message("Установка отменена или не выполнена. Текущие настройки сохранены."))) } }
    }
    func setupAutomaticUpdates() {
        let center = UNUserNotificationCenter.current(); center.delegate = self
        updateTimer = Timer(timeInterval:60,repeats:true) { [weak self] _ in self?.checkAutomaticUpdates() }
        RunLoop.main.add(updateTimer!,forMode:.common)
        checkAutomaticUpdates()
    }
    func checkAutomaticUpdates() {
        guard !checkingUpdate, !busy, updateHistory.isDue() else { return }
        performUpdateCheck(manual:false)
    }
    func checkUpdates() {
        guard !checkingUpdate else { return }
        performUpdateCheck(manual:true)
    }
    func performUpdateCheck(manual:Bool) {
        checkingUpdate = true; updateHistory.attempted()
        updater.check { [weak self] result in
            guard let self = self else { return }; self.checkingUpdate = false
            switch result {
            case .failure(let error): if manual { self.showError(error) }
            case .success(let release):
                self.updateHistory.succeeded(); self.buildNavigation(); self.refreshOpenMenu()
                if self.tab == "Настройки" { self.buildPage() }
                if let release = release {
                    if manual { self.presentUpdate(release) }
                    else if self.updateHistory.shouldNotify(version:release.version,build:release.build) { self.notifyUpdate(release) }
                } else if manual { self.info("Установлена актуальная версия AutoTurn.") }
            }
        }
    }
    func presentUpdate(_ release:MacRelease) {
        guard confirm("Доступен AutoTurn \(release.version)",detail:release.notes + "\n\nПрофили и настройки сохранятся. Скачать обновление?") else { return }
        checkingUpdate = true
        updater.download(release) { [weak self] result in
            guard let self = self else { return }; self.checkingUpdate = false
            switch result { case .failure(let error):self.showError(error); case .success(let url):self.offerInstallation(url,release:release) }
        }
    }
    func notifyUpdate(_ release:MacRelease) {
        guard updateHistory.shouldNotify(version:release.version,build:release.build), !notifyingVersions.contains(release.version) else { return }
        notifyingVersions.insert(release.version)
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            guard settings.authorizationStatus == .authorized else { DispatchQueue.main.async { self?.notifyingVersions.remove(release.version) }; return }
            let content = UNMutableNotificationContent()
            content.title = "Доступен AutoTurn \(release.version)"
            content.body = "Нажми, чтобы открыть обновление. Профили и настройки сохранятся."
            let request = UNNotificationRequest(identifier:"autoturn-update-\(release.build)",content:content,trigger:nil)
            center.add(request) { error in DispatchQueue.main.async { self?.notifyingVersions.remove(release.version); if error == nil { self?.updateHistory.notified(version:release.version,build:release.build) } } }
        }
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions) -> Void) { completionHandler([.banner,.list]) }
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler completionHandler:@escaping () -> Void) {
        DispatchQueue.main.async { self.openWindow(); self.activateUpdate() }; completionHandler()
    }
    func offerInstallation(_ archive: URL, release: MacRelease) {
        guard confirm("Обновление проверено",detail:"Установить и перезапустить AutoTurn? Профили сохранятся. Для обновления VPN-службы macOS запросит права администратора.") else { return }
        let directory = archive.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/ditto"); process.arguments = ["-x","-k",archive.path,directory.path]; try process.run(); process.waitUntilExit(); guard process.terminationStatus == 0 else { throw AppError.message("Не удалось распаковать пакет") }
            let app = directory.appendingPathComponent("AutoTurn.app")
            try Updater.validateBundle(app,release:release)
            guard let bundle = Bundle(url:app), bundle.bundleIdentifier == "ru.hl100.autoturn", bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String == String(release.build), let script = bundle.url(forResource:"install-service",withExtension:"sh") else { throw AppError.message("В пакете другая версия приложения") }
            runInstaller(script:script,app:app) { result in switch result { case .failure(let error):self.showError(error); case .success: let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/open"); process.arguments = ["-n","/Applications/AutoTurn.app"]; try? process.run(); NSApp.terminate(nil) } }
        } catch { showError(error) }
    }
    func exportDiagnostics() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "AutoTurn-diagnostics.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        client.send(RPCRequest(command:"status",settings:nil,network:nil)) { [weak self] result in
            guard let self = self else { return }
            var serviceNote = "service=available"
            if case .success(let response) = result { self.status = response.status }
            else { serviceNote = "service=unavailable; showing last received status" }
            #if arch(arm64)
            let architecture = "arm64"
            #else
            let architecture = "x86_64"
            #endif
            let network = self.observer.snapshot()
            let home = Policy.isHome(network.ssid,homes:self.settings.homeSSIDs)
            let status = self.status
            let text = "AutoTurn \(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") ?? "unknown") build=\(Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") ?? "unknown")\n\(ProcessInfo.processInfo.operatingSystemVersionString) architecture=\(architecture)\n\(ISO8601DateFormatter().string(from:Date()))\n\(serviceNote)\nphase=\(status.phase.rawValue) appMode=\(self.settings.mode.rawValue) serviceMode=\(status.mode.rawValue) guard=\(serviceNote == "service=available" ? String(status.guardActive) : "unknown") confirmedRouting=\(serviceNote == "service=available" ? status.routingMode?.rawValue ?? "unknown" : "unknown")\nmessage=\(status.message)\navailable=\(network.available) ssidKnown=\(network.ssid != nil) home=\(home) locationPermissionMissing=\(self.observer.locationPermissionMissing)\neventLogError=\(status.eventLogError ?? "none")\nguardPersistenceError=\(status.guardPersistenceError ?? "none")\n" + status.events.joined(separator:"\n")
            do { try text.write(to:url,atomically:true,encoding:.utf8) } catch { self.showError(error) }
        }
    }
    func quit() {
        if !serviceAvailable {
            let helperInstalled = FileManager.default.fileExists(atPath:"/Library/LaunchDaemons/ru.hl100.autoturn.helper.plist")
            if helperInstalled {
                guard confirm("Завершить без подтверждения отключения VPN?",detail:"VPN-служба недоступна. Блокировка может остаться включённой. Отмени завершение и попробуй «Восстановить обычный интернет», если нужно снять блокировку.") else { return }
            } else {
                guard confirm("Завершить AutoTurn?",detail:"Состояние VPN-службы не подтверждено.") else { return }
            }
            NSApp.terminate(nil); return
        }
        guard confirm("Отключить VPN и завершить?",detail:"После подтверждённого отключения VPN прямой доступ будет разрешён. Закрытие одного пульта не отключает VPN.") else { return }
        busy = true; client.send(RPCRequest(command:"stop",settings:nil,network:nil)) { result in
            self.busy = false
            switch result {
            case .success(let response) where response.ok && response.status.phase == .off && !response.status.guardActive: NSApp.terminate(nil)
            default:self.accept(result); self.info("Не удалось подтвердить отключение VPN. AutoTurn остаётся открыт.")
            }
        }
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool {
        if sender === setup.window { setup.reviewing = false; setup.automation.deferred = true }
        sender.orderOut(nil); return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { false }
    func confirm(_ title:String,detail:String) -> Bool { popover.performClose(nil); NSApp.activate(ignoringOtherApps:true); let alert = ApplicationArtwork.alert(title:title,detail:detail); alert.addButton(withTitle:"Продолжить"); alert.addButton(withTitle:"Отмена"); return alert.runModal() == .alertFirstButtonReturn }
    func showError(_ error:Error) { info(error.localizedDescription) }
    func info(_ text:String) { popover.performClose(nil); NSApp.activate(ignoringOtherApps:true); let alert = ApplicationArtwork.alert(title:"AutoTurn",detail:text); alert.addButton(withTitle:"OK"); alert.runModal() }
    private func quote(_ text:String) -> String { "'" + text.replacingOccurrences(of:"'",with:"'\\''") + "'" }
    private func appleString(_ text:String) -> String { "\"" + text.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"") + "\"" }
    func beginLiveNetworkTest() {
        func report(_ text:String) { print(text); fflush(stdout) }
        let started = Date()
        if observer.snapshot().ssid == nil { observer.requestPermission() }
        testTimer = Timer.scheduledTimer(withTimeInterval:0.5,repeats:true) { [weak self] _ in
            guard let self = self else { return }
            if Date().timeIntervalSince(started) > 35 { self.finishLiveNetworkTest("Home Wi-Fi or service not available; check location permission"); return }
            guard self.serviceAvailable, !self.busy, !self.polling, let ssid = self.observer.snapshot().ssid else { return }
            self.testTimer?.invalidate()
            if !Policy.isHome(ssid,homes:self.settings.homeSSIDs) { self.settings.homeSSIDs.append(ssid); report("Added current Wi-Fi to home networks for the requested home test") }
            if self.settings.profiles.isEmpty, let index = CommandLine.arguments.firstIndex(of:"--live-network-test"), index+1 < CommandLine.arguments.count {
                do { var profile = try Profile.parse(String(contentsOfFile:CommandLine.arguments[index+1],encoding:.utf8),name:"MacBook"); profile.resolvedIP = try Storage.resolve(profile.endpointHost); self.settings.profiles = [profile]; self.settings.selectedID = profile.id } catch { self.finishLiveNetworkTest(error.localizedDescription); return }
            }
            guard !self.settings.profiles.isEmpty else { self.finishLiveNetworkTest("No VPN profiles"); return }
            report("Live test starts: current Wi-Fi is identified; home profile configured; no keys printed")
            self.runLiveStep(0)
        }
    }
    func runLiveStep(_ index:Int) {
        let steps: [(Mode,Phase)] = [(.on,.connected),(.auto,.home),(.on,.connected),(.off,.off),(.auto,.home)]
        guard index < steps.count else { finishLiveNetworkTest(nil); return }
        let (mode,expected) = steps[index]
        print("BEGIN application mode \(mode.rawValue)"); fflush(stdout)
        setMode(mode)
        let started = Date(); var steadySince: Date?
        testTimer = Timer.scheduledTimer(withTimeInterval:0.5,repeats:true) { [weak self] _ in
            guard let self = self else { return }
            if Date().timeIntervalSince(started) > 40 { self.finishLiveNetworkTest("Timeout switching to \(mode.rawValue): \(self.status.message)"); return }
            guard !self.busy, !self.polling else { return }
            guard self.status.phase == expected else { steadySince = nil; if self.status.phase == .error { self.finishLiveNetworkTest(self.status.message) }; return }
            guard self.status.guardActive == (mode == .on) else { self.finishLiveNetworkTest("Wrong guard state in \(mode.rawValue)"); return }
            if steadySince == nil { steadySince = Date() }
            let requiredHold: TimeInterval = mode == .auto ? 12 : 1
            guard Date().timeIntervalSince(steadySince!) >= requiredHold else { return }
            self.testTimer?.invalidate()
            DispatchQueue.global().async {
                let process = Process(); process.executableURL = URL(fileURLWithPath:"/usr/bin/curl"); process.arguments = ["--silent","--fail","--noproxy","*","--max-time","7","https://www.apple.com/library/test/success.html"]
                process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
                var success = false
                do { try process.run(); process.waitUntilExit(); success = process.terminationStatus == 0 } catch {}
                guard success else { DispatchQueue.main.async { self.finishLiveNetworkTest("Direct HTTPS failed in \(mode.rawValue)") }; return }
                let configuration = URLSessionConfiguration.ephemeral; configuration.timeoutIntervalForRequest = 7; configuration.timeoutIntervalForResource = 10
                let session = URLSession(configuration:configuration)
                session.dataTask(with:URL(string:"https://www.apple.com/library/test/success.html")!) { data,response,error in
                    let nativeSuccess = error == nil && (response as? HTTPURLResponse)?.statusCode == 200 && !(data?.isEmpty ?? true)
                    session.finishTasksAndInvalidate()
                    DispatchQueue.main.async {
                        guard nativeSuccess else { self.finishLiveNetworkTest("Native macOS HTTPS failed in \(mode.rawValue): \(error?.localizedDescription ?? "HTTP response")"); return }
                        print("PASS application \(mode.rawValue): phase=\(expected.rawValue), guard=\(self.status.guardActive), curl and native URLSession HTTPS work; hold=\(Int(requiredHold))s"); fflush(stdout)
                        self.runLiveStep(index+1)
                    }
                }.resume()
            }
        }
    }
    func finishLiveNetworkTest(_ error:String?) {
        testTimer?.invalidate()
        if let error = error {
            testExitCode = 1; fputs("LIVE TEST FAILED: \(error)\n",stderr)
            settings.mode = .off; try? saveSettings()
            client.send(RPCRequest(command:"stop",settings:nil,network:nil)) { _ in NSApp.terminate(nil) }
        } else {
            print("LIVE APPLICATION TEST PASSED: on -> auto(home) -> on -> off -> auto(home), actual HTTPS in every mode. App and service used their normal configure/network paths. Final mode is auto at home."); fflush(stdout)
            NSApp.terminate(nil)
        }
    }
    func checkInterface() {
        func require(_ condition:Bool,_ message:String) { if !condition { fputs("UI check failed: \(message)\n",stderr); exit(1) } }
        func buttons(_ view:NSView) -> [ActionButton] { (view as? ActionButton).map { [$0] } ?? view.subviews.flatMap { buttons($0) } }
        let routingPicker = RoutingPicker(database:routingDatabase,query:"te")
        require(routingPicker.rows.arrangedSubviews.contains { ($0 as? NSButton)?.title == "Telegram" },"routing picker must suggest Telegram while typing")
        routingPicker.selected.insert("telegram"); routingPicker.search.stringValue = "chatgpt.com"; routingPicker.updateRows()
        require(routingPicker.selected.contains("telegram") && routingPicker.rows.arrangedSubviews.contains { ($0 as? NSButton)?.title.hasPrefix("Своё правило:") == true },"routing selection must survive search and offer custom domains")
        require(routingPicker.rows.arrangedSubviews.contains { ($0 as? NSButton)?.identifier?.rawValue == "openai" },"domain alias must suggest its service")
        routingPicker.search.stringValue = "twitter.com"; routingPicker.updateRows()
        require(routingPicker.rows.arrangedSubviews.contains { ($0 as? NSButton)?.identifier?.rawValue == "x" },"Twitter alias must offer X even before its list is downloaded")
        routingPicker.search.stringValue = ""; routingPicker.updateRows(); routingPicker.layoutSubtreeIfNeeded()
        require(routingPicker.rows.arrangedSubviews.count > 5 && routingPicker.subviews.compactMap { $0 as? NSScrollView }.first!.frame.height >= 330,"routing picker must show a tall scrollable catalog")
        let longAlert = ApplicationArtwork.alert(title:"Доступен AutoTurn 1.0.1",detail:String(repeating:"Длинное описание обновления: домены, маршруты, исправления.\n",count:400))
        longAlert.addButton(withTitle:"Скачать обновление"); longAlert.addButton(withTitle:"Отмена"); longAlert.layout()
        require(longAlert.accessoryView is NSScrollView,"long release notes must scroll")
        require(longAlert.window.frame.height <= (NSScreen.main?.visibleFrame.height ?? 768),"long release notes exceed visible screen")
        for button in longAlert.buttons { let frame = button.convert(button.bounds,to:longAlert.window.contentView); require(frame.minY >= 0 && frame.maxY <= longAlert.window.contentView!.bounds.height,"long release notes hide modal actions") }
        require(ApplicationArtwork.icon != nil,"bundled application artwork")
        let iconAlert = ApplicationArtwork.alert(title:"AutoTurn",detail:"Icon check")
        require(iconAlert.icon === ApplicationArtwork.icon && !iconAlert.icon.isTemplate,"dialog must use bundled application artwork")
        var iconImages = Set<Data>()
        for icon in StatusIcon.allCases {
            let image = icon.image
            require(image === icon.image,"status artwork must be reused between polls")
            require(image.isTemplate && image.size == NSSize(width:18,height:18),"status icon dimensions/template")
            guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data:data) else { require(false,"status icon rasterization"); return }
            require(bitmap.pixelsWide >= 18 && bitmap.pixelsHigh >= 18,"status icon raster size")
            iconImages.insert(data)
        }
        require(iconImages.count == StatusIcon.allCases.count,"status icons must differ visually")
        require(StatusIcon.state(.home,missingLocation:false) == .home && StatusIcon.state(.connected,missingLocation:false) == .connected && StatusIcon.state(.connected,missingLocation:true) == .unknown,"status icon home/VPN/permission mapping")
        var grantedReview = SetupReadiness()
        grantedReview.keychainReady = true; grantedReview.profileReady = true; grantedReview.locationGranted = true; grantedReview.serviceReady = true; grantedReview.notifications = .allowed
        setupTestReadiness = grantedReview
        presentSetupIfNeeded(explicit:true)
        require(setup.window?.isVisible == true && setup.reviewing,"Manual permission check did not show completed setup")
        for _ in 0..<100 { presentSetupIfNeeded() }
        require(setup.window?.isVisible == true,"Background permission audit dismissed manual success window")
        require(buttons(setup.window!.contentView!).contains { $0.title == "Готово" },"Manual permission success has no close action")
        performSetupAction(.finish)
        require(setup.window?.isVisible == false && !setup.reviewing,"Done did not dismiss manual permission result")
        presentSetupIfNeeded()
        require(setup.window?.isVisible == false,"Automatic launch unnecessarily reopened completed setup")
        presentSetupIfNeeded(explicit:true)
        _ = windowShouldClose(setup.window!)
        require(!setup.reviewing && setup.window?.isVisible == false,"Window close left manual review active")
        setupTestReadiness = nil; setup.automation = SetupAutomation()
        require(!SetupReadiness.requiresLocation(mode:.off,skipped:false) && !SetupReadiness.requiresLocation(mode:.on,skipped:false) && SetupReadiness.requiresLocation(mode:.auto,skipped:false) && !SetupReadiness.requiresLocation(mode:.auto,skipped:true),"Manual/wired setup unnecessarily requires location, or Auto did not opt in")
        var setupPolicy = SetupReadiness()
        require(!SetupAssistantState.shouldOffer(setupPolicy,newBuild:false,loadingKeychain:true,serviceChecked:false),"Routine launch opened permissions while cached profiles were still loading")
        require(!SetupAssistantState.shouldOffer(setupPolicy,newBuild:true,loadingKeychain:true,serviceChecked:false),"Update opened a permission step before checking existing access")
        require(SetupAssistantState.shouldOffer(setupPolicy,newBuild:true,loadingKeychain:true,serviceChecked:false,keychainPromptNeeded:true),"Keychain prompt lost its explanation")
        setupPolicy.keychainReady = true; setupPolicy.profileReady = true; setupPolicy.locationGranted = true; setupPolicy.serviceReady = true; setupPolicy.notifications = .allowed
        require(!SetupAssistantState.shouldOffer(setupPolicy,newBuild:false,loadingKeychain:false,serviceChecked:true),"Granted permissions reopened the guide at routine launch")
        require(!SetupAssistantState.shouldOffer(setupPolicy,newBuild:true,loadingKeychain:false,serviceChecked:true),"Granted permissions reopened setup after an update")
        setupPolicy.locationGranted = false
        require(SetupAssistantState.shouldOffer(setupPolicy,newBuild:false,loadingKeychain:false,serviceChecked:true),"Revoked permission failed to reopen the guide")
        for stage in SetupStage.allCases {
            var state = SetupReadiness(); state.keychainReady = true; state.profileReady = true; state.locationGranted = true; state.serviceReady = true; state.notifications = .allowed
            switch stage {
            case .keychain: state.keychainReady = false
            case .profile: state.profileReady = false
            case .location: state.locationGranted = false
            case .service: state.serviceReady = false
            case .notifications: state.notifications = .denied
            case .ready: break
            }
            let panel = NSWindow(contentRect:NSRect(x:0,y:0,width:580,height:620),styleMask:[.titled,.closable],backing:.buffered,defer:false)
            panel.isReleasedWhenClosed = false
            panel.contentView = SetupAssistantView.make(state,loading:false,version:"1.0.4",action:{ _ in })
            panel.contentView?.layoutSubtreeIfNeeded()
            require(!buttons(panel.contentView!).isEmpty,"Setup stage has no recovery action")
            for button in buttons(panel.contentView!) {
                let frame = button.convert(button.bounds,to:panel.contentView)
                require(frame.minY >= -1 && frame.maxY <= panel.contentView!.bounds.height+1 && frame.maxX <= 581,"Setup action clipped at stage \(stage.rawValue)")
            }
            if stage == .notifications { require(buttons(panel.contentView!).contains { $0.title == "Продолжить без уведомлений" },"Optional notification skip missing") }
            if stage == .location { require(buttons(panel.contentView!).contains { $0.title == "Продолжить без домашнего Wi-Fi" },"Optional home Wi-Fi skip missing") }
            if let directory = ProcessInfo.processInfo.environment["AT_SETUP_PREVIEW_DIRECTORY"], let view = panel.contentView,
               let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:bitmap)
                if let data = bitmap.representation(using:.png,properties:[:]) {
                    let folder = URL(fileURLWithPath:directory); try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                    try? data.write(to:folder.appendingPathComponent(stage.rawValue + ".png"))
                }
            }
            panel.close()
        }
        for checking in [true,false] {
            var state = SetupReadiness(); state.keychainReady = true; state.profileReady = true; state.locationGranted = true; state.notifications = .allowed
            state.serviceChecked = !checking; state.serviceInstalling = !checking
            let view = SetupAssistantView.make(state,loading:false,version:"1.0.4",action:{_ in})
            require(!buttons(view).contains { $0.title.contains("Установить") },"Unfinished service check or installation offered duplicate installation")
        }
        let sample = Profile(name:"Резервный профиль с длинным названием",addresses:["10.0.0.2/32"],dns:["1.1.1.1"],mtu:1280,interface:[:],peer:[:],endpointHost:"198.51.100.10",endpointPort:51820,resolvedIP:"198.51.100.10")
        for profiles in [[],[sample,sample,sample]] {
            settings.profiles = profiles
            for width in [CGFloat(700),760,1000] {
                window.setContentSize(NSSize(width:width,height:700))
                for name in ["Соединение","Профили","Маршруты","Домашняя сеть","События","Настройки"] {
                    tab = name; buildPage(); window.contentView?.layoutSubtreeIfNeeded()
                    require(abs(window.contentView!.bounds.width-width)<1,"window width changed")
                    require(body.bounds.width == width-48,"content margins")
                    for button in buttons(body) { require(button.frame.width > 20 && button.frame.height >= 36,"button collapsed in \(name)") }
                    if name == "Профили" || (name == "Соединение" && profiles.isEmpty) {
                        require(buttons(body).contains { $0.title == "+ Добавить профиль" },"import button missing")
                    }
                    for view in page.arrangedSubviews { require(view.frame.minY >= -1 && view.frame.maxY <= page.bounds.height+1,"clipped content in \(name)") }
                }
            }
            let menu = menuView(); menu.layoutSubtreeIfNeeded(); require(buttons(menu).contains { $0.title == "Ещё ···" },"menu management missing")
            require(menu.bounds.width == 332,"menu width differs from approved design")
            require(buttons(menu).contains { $0.title == "Открыть пульт ↗" },"console shortcut missing")
            require(buttons(menu).contains { $0.title == "Восстановить обычный интернет" },"menu emergency recovery missing")
            require(buttons(menu).filter { $0.profileSubtitle != nil }.count == profiles.count,"menu profile rows missing")
            for button in buttons(menu) {
                let frame = button.convert(button.bounds,to:menu)
                require(frame.minX >= 20 && frame.maxX <= 312.1 && frame.minY >= 0 && frame.maxY <= menu.bounds.height,"clipped menu action")
                if button.profileSubtitle != nil { require(frame.height == 50 && button.rowStyle,"menu profile layout") }
            }
            func checkCredits(_ view:NSView) { if let field = view as? NSTextField, field.stringValue.contains("LENCHA_") { let frame = field.convert(field.bounds,to:menu); require(frame.width > 40 && frame.maxX <= menu.bounds.width && frame.minX >= 0 && frame.minY >= 0,"clipped menu credit") }; view.subviews.forEach { checkCredits($0) } }
            checkCredits(menu)
            let mark = menu.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "HL100" }
            require(mark != nil && mark!.frame.width >= mark!.intrinsicContentSize.width,"HL100 label clipped")
        }
        tab = "Профили"; buildPage(); window.contentView?.layoutSubtreeIfNeeded()
        let ups = buttons(body).filter { $0.title == "↑" }, downs = buttons(body).filter { $0.title == "↓" }
        require(!ups.isEmpty && !ups.first!.isEnabled && !downs.last!.isEnabled && ups.first!.accessibilityLabel()?.contains("Переместить") == true,"Profile reorder edges or accessible purpose missing")
        checkingConnection = true
        settings.mode = .auto; tab = "Соединение"; buildPage()
        require(buttons(body).first { $0.title == "Авто" }?.accessibilityValue() as? String == "Выбрано","Chosen mode missing accessible selection state")
        require(buttons(body).contains { $0.title == "Проверяем HTTPS…" && !$0.isEnabled },"console check must show progress and prevent repeats")
        for appearance in MenuAppearance.allCases {
            testMenuAppearance = appearance
            require(buttons(menuView()).contains { $0.title == "Проверяем HTTPS…" && !$0.isEnabled },"menu check must show progress and prevent repeats")
        }
        checkingConnection = false; testMenuAppearance = nil
        let mockRelease = MacRelease(version:"9.9.9",build:999,minimumOS:"13.0",archiveURL:"",sha256:"",signature:"",notes:"")
        updater.candidate = mockRelease
        for appearance in MenuAppearance.allCases {
            testMenuAppearance = appearance
            for phase in [Phase.home,.connected,.recovering,.off,.setup] {
                status.phase = phase
                let menu = menuView(); menu.layoutSubtreeIfNeeded()
                require(buttons(menu).contains { $0.title == "● Обновить до 9.9.9" },"available update missing from menu")
                for button in buttons(menu) {
                    let frame = button.convert(button.bounds,to:menu)
                    require(frame.minX >= 20 && frame.maxX <= 312.1 && frame.maxY <= menu.bounds.height,"menu theme clips action")
                }
            }
        }
        testMenuAppearance = nil
        for appearance in ConsoleAppearance.allCases {
            testConsoleAppearance = appearance
            for width in [CGFloat(700),760] {
                window.setContentSize(NSSize(width:width,height:700))
                for name in ["Соединение","Профили","Маршруты","Домашняя сеть","События","Настройки"] {
                    tab = name; buildPage(); window.contentView?.layoutSubtreeIfNeeded()
                    require(abs(window.contentView!.bounds.width-width)<1,"theme changed window size")
                    for button in buttons(body) {
                        let frame = button.convert(button.bounds,to:body)
                        require(button.frame.width > 20 && button.frame.height >= 36,"theme collapsed control")
                        require(frame.minX >= -1 && frame.maxX <= body.bounds.width+1,"theme action exceeds content width")
                    }
                    if name == "Соединение" { require(buttons(body).contains { $0.title == "Проверить связь" },"console theme lost check action"); require(buttons(body).contains { $0.title == "Восстановить обычный интернет" },"console emergency recovery missing") }
                    if name == "Настройки" { require(Set(buttons(body).map { $0.title }).isSuperset(of:ConsoleAppearance.allCases.map(\.title)),"console themes missing") }
                }
            }
        }
        testConsoleAppearance = nil
        require(RoutingDatabase.validCatalog(routingDatabase.snapshot.catalog),"bundled route catalog invalid")
        require(routingDatabase.snapshot.services["google"]?.domains.contains("google.com") == true,"Google domain seed missing from bundle")
        require(routingDatabase.snapshot.services["anthropic"]?.domains.contains("claude.ai") == true,"Claude domain seed missing from bundle")
        settings.routing.mode = .rules
        settings.routing.rules = [RoutingRule(name:"YouTube",serviceID:"youtube",sourcePath:"source2/youtube.txt",baseDomains:["youtube.com","googlevideo.com","ytimg.com"]),RoutingRule(name:"Свой сервер",domains:["panel.hl100.ru"],destination:.direct)]
        for appearance in RoutingAppearance.allCases {
            testRoutingAppearance = appearance
            for width in [CGFloat(700),760] {
                window.setContentSize(NSSize(width:width,height:700)); tab = "Маршруты"; buildPage(); window.contentView?.layoutSubtreeIfNeeded()
                require(buttons(body).contains { $0.title == "Обновить базы" },"route database action missing")
                require(buttons(body).contains { $0.title == "Импорт" } && buttons(body).contains { $0.title == "Экспорт" },"route import/export missing")
                for button in buttons(body) { let frame = button.convert(button.bounds,to:body); require(frame.minX >= -1 && frame.maxX <= body.bounds.width+1,"route theme action exceeds content width") }
            }
        }
        testRoutingAppearance = nil; settings.routing = RoutingSettings()
        tab = "Настройки"; buildPage(); window.contentView?.layoutSubtreeIfNeeded()
        require(buttons(body).filter { MenuAppearance.allCases.map(\.title).contains($0.title) }.count == 3,"appearance choices missing")
        require(buttons(body).contains { $0.title == "● Обновить до 9.9.9" },"settings update missing")
        require(navigation!.arrangedSubviews.compactMap { $0 as? ActionButton }.contains { $0.title == "● Обновить" },"global update badge missing")
        for width in [CGFloat(700),760] {
            window.setContentSize(NSSize(width:width,height:700)); window.contentView?.layoutSubtreeIfNeeded()
            for button in navigation!.arrangedSubviews.compactMap({ $0 as? ActionButton }) {
                require(button.frame.maxX <= navigation!.bounds.width+1 && button.frame.minX >= 0,"navigation/update indicator clipped")
            }
        }
        updater.candidate = nil
        tab = "Домашняя сеть"; buildPage(); window.contentView?.layoutSubtreeIfNeeded()
        let homeField = page.arrangedSubviews.compactMap { $0 as? NSTextField }.first { $0.placeholderString != nil || $0.placeholderAttributedString != nil }!
        let existingHomes = ["ExistingHome", " Дом ", "Дом,5G"]
        homeDraft = TrustedSSIDList(existingHomes); refreshHomeRows()
        require(homeDraft?.names == existingHomes,"Existing home networks were re-parsed or rewritten")
        homeField.stringValue = "Дом,5G"
        require(addHomeSSID(homeField.stringValue) && homeDraft?.names.count == 3,"Duplicate literal SSID was not ignored")
        require(addHomeSSID("  spaced  ") && homeDraft?.names.last == "  spaced  ","SSID leading/trailing whitespace was lost")
        require(!addHomeSSID("") && !addHomeSSID(String(repeating:"é",count:17)),"Invalid home SSID passed byte-limit validation")
        require(!Policy.isHome("5G",homes:homeDraft!.names) && Policy.isHome("Дом,5G",homes:homeDraft!.names),"Comma-containing SSID granted trust to a different Wi-Fi")
        require(!Policy.isHome("Дом",homes:homeDraft!.names),"Whitespace is not literal in trusted SSID")
        require(addHomeSSID("é") && addHomeSSID("e\u{301}") && homeDraft?.names.count == 6,"Canonically equivalent SSIDs were silently merged")
        require(!Policy.isHome("e\u{301}",homes:["é"]),"Canonically distinct network was granted trust")
        var full = TrustedSSIDList((1...32).map { "Home-\($0)" })
        do { try full.add("Overflow"); require(false,"Trusted SSID list allowed more than 32 names") } catch {}
        let encodedHomes = try! JSONEncoder().encode(homeDraft!.names)
        require((try! JSONDecoder().decode([String].self,from:encodedHomes)).map { Array($0.utf8) } == homeDraft!.names.map { Array($0.utf8) },"SSID round-trip changed bytes")
        updateHomeNetwork(NetworkObservation(available:true,interface:"en0",ssid:"SecondHome",gateway:"192.0.2.1"))
        require(homeNetworkLabel?.stringValue == "Текущий Wi-Fi: SecondHome","home label not updated live")
        updateHomeNetwork(NetworkObservation(available:true,interface:"en0",ssid:nil,gateway:"192.0.2.1"))
        require(homeNetworkLabel?.stringValue.contains("недоступно") == true && !Policy.isHome(nil,homes:homeDraft!.names),"Unknown network was treated as home")
        homeDraft = nil
        serviceAvailable = true; settings.mode = .auto; status.mode = .auto; status.phase = .connected; status.guardActive = true; status.verifiedAt = Date(); status.routingMode = .all
        let before = settings.routing.mode; settings.routing.mode = .rules
        require(displayPhase == .connected && directAccessDescription() == "Заблокирован" && connectionDescription().contains("Новый режим"),"Pending rule change misrepresented applied full-tunnel mode")
        status.routingMode = .rules
        require(titleForStatus().contains("VPN по правилам") && directAccessDescription() == "Вне VPN-правил" && connectionDescription().contains("Остальное напрямую"),"Confirmed split tunnel claimed full protection")
        for appearance in MenuAppearance.allCases {
            testMenuAppearance = appearance
            let visible = menuView().subviews.compactMap { $0 as? NSTextField }.map(\.stringValue)
            require(visible.contains("По правилам; остальное прямо") && !visible.contains("Весь интернет через VPN"),"Split routing misrepresented in \(appearance.rawValue) menu")
        }
        testMenuAppearance = nil
        status.phase = .recovering; status.routingMode = nil; status.verifiedAt = nil
        require(menuConnectionDescription() == "Блокировка включена" && directAccessDescription() == "Вкл.; режим неизвестен","Recovery implied confirmed routing")
        status.phase = .connected; status.routingMode = .all; status.verifiedAt = Date()
        accept(.failure(AppError.message("Simulated IPC unavailable")),quiet:true)
        require(!serviceAvailable && status.verifiedAt == nil && status.routingMode == nil && displayPhase != .connected && directAccessDescription() == "Не подтверждён" && verificationDescription() == "Нет ответа службы","IPC loss exposed stale protection or direct-access claim")
        for appearance in MenuAppearance.allCases {
            testMenuAppearance = appearance
            let visible = menuView().subviews.compactMap { $0 as? NSTextField }.map(\.stringValue)
            require(!visible.contains("Под защитой") && !visible.contains("Весь интернет через VPN") && !visible.contains("Заблокирован"),"Stale protection shown in \(appearance.rawValue) menu")
        }
        testMenuAppearance = nil; settings.routing.mode = before
        serviceAvailable = true; status.phase = .off; status.mode = .off; settings.mode = .off; status.guardActive = false
        require(directAccessDescription() == "Разрешён" && verificationDescription() == "VPN выключен","Confirmed Off not displayed as direct access")
        settings.mode = .auto; status.mode = .auto; status.phase = .home
        tab = "События"; status.events = (1...40).map { "Событие \($0)" }; buildPage(); window.contentView?.layoutSubtreeIfNeeded()
        let eventField = eventsLogField!, eventScroll = eventsScroll!
        eventScroll.contentView.scroll(to:NSPoint(x:0,y:30)); let origin = eventScroll.contentView.bounds.origin
        status.events.append("Новое событие"); updateStatus()
        require(eventsLogField === eventField && eventsLogField!.stringValue.contains("Новое событие"),"Event view reconstructs or fails live update")
        require(eventScroll.contentView.bounds.origin == origin,"Event view lost scroll position")
        status.guardPersistenceError = "Тестовая ошибка записи журнала"; updateStatus()
        require(eventsLogField?.stringValue.contains("Тестовая ошибка записи журнала") == true,"Guard persistence failure was hidden in Events")
        status.guardPersistenceError = nil; status.events = []; serviceAvailable = false; tab = "Домашняя сеть"; buildPage()
        let pasteboard = NSPasteboard.withUniqueName(); defer { pasteboard.releaseGlobally() }
        pasteboard.writeObjects([URL(fileURLWithPath:"/tmp/test.conf") as NSURL,URL(fileURLWithPath:"/tmp/unrelated.txt") as NSURL])
        let surface = window.contentView as! ConsoleSurface
        require(surface.files(pasteboard).map { $0.lastPathComponent } == ["test.conf"],"file drop filtering")
        let previousDrop = surface.dropped
        surface.dropped = { [weak self] in self?.profileImports.enqueue($0) ?? false }
        busy = true
        require(surface.receive(pasteboard) && profileImports.count == 1,"Busy connection discarded a profile drop")
        require(profileImports.takeIfIdle(!busy) == nil,"Busy drop queue drained prematurely")
        busy = false
        require(profileImports.takeIfIdle(!busy)?.urls.first?.lastPathComponent == "test.conf","Dropped file was not retained until import could start")
        surface.dropped = nil
        require(!surface.receive(pasteboard),"Drop was reported successful without an import handler")
        surface.dropped = previousDrop
        let legacyDrop = NSPasteboard.withUniqueName(); defer { legacyDrop.releaseGlobally() }
        legacyDrop.declareTypes([ProfileDropView.legacyFiles],owner:nil)
        legacyDrop.setPropertyList(["/tmp/legacy.CONF"],forType:ProfileDropView.legacyFiles)
        require(surface.files(legacyDrop).map(\.lastPathComponent) == ["legacy.CONF"],"Legacy Finder file drop was ignored")
        settings.profiles = []; serviceAvailable = true; status.phase = .home; status.message = "Домашняя сеть · через роутер"; status.mode = .auto; settings.mode = .auto
        togglePopover(); require(popover.isShown,"popover did not open")
        let previousView = popover.contentViewController!.view
        status.phase = .connected; status.message = "VPN подключён · трафик проверен"; status.guardActive = true; status.verifiedAt = Date(); status.routingMode = .all
        updateStatus()
        require(popover.isShown && popover.contentViewController!.view !== previousView,"open menu did not refresh in place")
        require(popover.window.styleMask.contains(.nonactivatingPanel),"menu must not activate another Space")
        require(popover.window.collectionBehavior.contains(.fullScreenAuxiliary),"menu missing full-screen support")
        let fixedFrame = popover.window.frame
        let anchorWindow = statusItem.button!.window!
        let anchorFrame = anchorWindow.frame
        anchorWindow.setFrameOrigin(NSPoint(x:anchorFrame.minX,y:anchorFrame.minY+60))
        require(popover.window.frame == fixedFrame && popover.isShown,"menu followed auto-hiding status-bar anchor")
        // A live status refresh must keep the menu's screen anchor, too.
        status.network += " · обновлено"; updateStatus()
        require(popover.window.frame.maxY == fixedFrame.maxY && popover.window.frame.maxX == fixedFrame.maxX,"live refresh moved floating menu")
        anchorWindow.setFrame(anchorFrame,display:false)
        let unchangedView = popover.contentViewController!.view; updateStatus()
        require(popover.contentViewController!.view === unchangedView,"unchanged status rebuilt menu")
        if let inside = NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:popover.contentViewController!.view.window!.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) {
            handlePopoverClick(inside); require(popover.isShown,"inside click closed menu")
        }
        if let outside = NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:1) {
            handlePopoverClick(outside); require(!popover.isShown,"outside click did not close menu")
        }
        stopPopoverMonitoring()
        require(localClickMonitor == nil && globalClickMonitor == nil && resignObserver == nil,"popover monitors leaked")
        settingsReadError = "Simulated locked Keychain"; buildPage(); window.contentView?.layoutSubtreeIfNeeded()
        require(buttons(body).contains { $0.title == "Повторить чтение профилей" },"locked Keychain lost retry action")
        require(buttons(body).contains { $0.title == "Восстановить обычный интернет" },"locked Keychain lost emergency recovery")
        do { try saveSettings(); require(false,"locked Keychain allowed overwriting unread settings") } catch {}
        settingsReadError = nil; buildPage()
        // Exercise auditSetup -> production automatic driver in the native
        // application. Only OS permission/installation side effects are replaced.
        for mode in Mode.allCases {
            settings.mode = mode; busy = false; setup.automation = SetupAutomation()
            var readiness = SetupReadiness(); readiness.keychainReady = true; readiness.profileReady = true; readiness.locationRequired = SetupReadiness.requiresLocation(mode:mode,skipped:false); readiness.locationGranted = mode == .auto; readiness.notifications = .allowed
            setupTestReadiness = readiness
            var calls: [SetupAutomaticAction] = []
            setupTestActionRunner = { action in calls.append(action); self.busy = true }
            auditSetup()
            require(calls == [.service],"Startup waited for Add Service button in \(mode)")
            for _ in 0..<100 { auditSetup(); advanceAutomaticSetup() }
            require(calls == [.service],"In-flight installer started twice")
            readiness.serviceReady = true; setupTestReadiness = readiness; busy = false
            auditSetup()
            require(calls == [.service] && settings.mode == mode,"Installer completion repeated a prompt or changed Off/Auto/On")
        }
        settings.mode = .auto; busy = false; setup.automation = SetupAutomation()
        var chain = SetupReadiness(); chain.keychainReady = true; chain.profileReady = true; chain.notifications = .notRequested
        setupTestReadiness = chain; setupTestCanRequestLocation = true
        var chainCalls: [SetupAutomaticAction] = []
        setupTestActionRunner = { action in chainCalls.append(action); if action == .service { self.busy = true } }
        auditSetup(); auditSetup()
        require(chainCalls == [.location],"Fresh setup did not begin with one native location request")
        performSetupAction(.skipLocation)
        require(chainCalls == [.location,.service],"Location skip did not automatically advance to service installation")
        chain.locationRequired = false
        chain.serviceReady = true; setupTestReadiness = chain; busy = false; auditSetup()
        require(chainCalls == [.location,.service,.notifications],"Ready service did not automatically advance to notifications")
        chain.notifications = .allowed; setupTestReadiness = chain
        for _ in 0..<100 { auditSetup() }
        require(chainCalls.count == 3 && settings.mode == .auto,"Completed startup reopened prompts or changed Auto mode")
        setup.automation = SetupAutomation()
        setupTestActionRunner = { _ in require(false,"Already-granted startup prompted unnecessarily") }
        auditSetup()
        setupTestReadiness = nil; setupTestActionRunner = nil; setupTestCanRequestLocation = false; setup.automation = SetupAutomation(); busy = false
        // Appearance-only switching preserves the live model and the native
        // window controls; test both palettes, system choice, and min width.
        let savedTheme = uiTheme, savedMode = settings.mode, savedProfiles = settings.profiles.map(\.id)
        testConsoleAppearance = .console; tab = "Домашняя сеть"; buildPage()
        homeEntryField?.stringValue = "Несохранённое имя , 5G"
        for theme in UITheme.allCases {
            window.setContentSize(NSSize(width:700,height:700)); applyTheme(theme,save:false)
            window.contentView?.layoutSubtreeIfNeeded()
            require(uiTheme == theme && Palette.isLight == Palette.resolve(theme),"Theme palette did not change")
            require(settings.mode == savedMode && settings.profiles.map(\.id) == savedProfiles,"Appearance changed VPN model")
            require(homeEntryField?.stringValue == "Несохранённое имя , 5G","Theme discarded pending SSID input")
            guard let surface = window.contentView as? ConsoleSurface else { require(false,"Console surface missing"); return }
            require(window.titlebarAppearsTransparent && window.styleMask.contains(.fullSizeContentView),"Titlebar appearance detached from console")
            require(surface.header.frame.minY >= surface.titlebarInset-1,"Header overlaps native titlebar")
            for kind in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] {
                guard let control = window.standardWindowButton(kind) else { require(false,"Missing native window control"); continue }
                let frame = surface.convert(control.convert(control.bounds,to:nil),from:nil)
                require(!control.isHidden && frame.maxY <= surface.header.frame.minY+1,"Native traffic lights overlap content")
            }
        }
        applyTheme(savedTheme,save:false); tab = "Соединение"; buildPage()
        print("Appearance checks passed: dark/light/system switching, unsaved SSID and VPN model preserved, native traffic lights outside content at 700 pt.")
        print("Native startup workflow passed: Off/Auto/On, old or missing service, manual mode without location, optional Wi-Fi skip, delayed installer and already-granted setup. OS side effects replaced; no installed-service changes.")
        print("UX regressions passed: exact SSIDs, applied routing status and IPC loss, accessible profile/mode controls, live Events and scroll position.")
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<1000 { updateStatus() }
        let milliseconds = (CFAbsoluteTimeGetCurrent()-start)*1000/1000
        print(String(format:"Unchanged UI update: %.3f ms per call (1000 calls); no layout rebuild. This is not a display FPS measurement.",milliseconds))
        print("UI checks passed: six tabs, three menu themes, update indicators, profile layouts, open menu refresh without reopening, unchanged status preserves view, inside/outside clicks, monitor cleanup and file drop. No Keychain or network changes.")
        NSApp.terminate(nil)
    }
    func renderPreview() {
        status = ServiceStatus(phase:.setup,mode:.auto,profileID:nil,profileName:nil,network:"Проверка сети начнётся после настройки",message:"Импортируй AmneziaWG .conf и установи VPN-службу",guardActive:false,verifiedAt:nil,events:[],tunnel:nil)
        if let index = CommandLine.arguments.firstIndex(of:"--preview-tab"), index+1 < CommandLine.arguments.count { tab = CommandLine.arguments[index+1] }
        if CommandLine.arguments.contains("--preview-profiles") {
            settings.profiles = ["Основной","Резервный","Дальний"].map { Profile(name:$0,addresses:["10.0.0.2/32"],dns:["1.1.1.1"],mtu:1280,interface:[:],peer:[:],endpointHost:"198.51.100.10",endpointPort:51820,resolvedIP:"198.51.100.10") }; settings.selectedID = settings.profiles.first?.id
        }
        if CommandLine.arguments.contains("--preview-connected") {
            serviceAvailable = true
            status = ServiceStatus(phase:.connected,mode:.auto,profileID:settings.selectedID,profileName:selectedProfile()?.name,network:"Другая Wi-Fi-сеть",message:"VPN подключён · связь проверена",guardActive:true,verifiedAt:Date(),events:[],tunnel:nil)
            status.routingMode = .all
        }
        if let i = CommandLine.arguments.firstIndex(of:"--preview-console-style"), i+1 < CommandLine.arguments.count { testConsoleAppearance = ConsoleAppearance(rawValue:CommandLine.arguments[i+1]) }
        if let i = CommandLine.arguments.firstIndex(of:"--preview-routing-style"), i+1 < CommandLine.arguments.count { testRoutingAppearance = RoutingAppearance(rawValue:CommandLine.arguments[i+1]) }
        if tab == "Маршруты" {
            settings.routing.mode = .rules
            settings.routing.rules = ["youtube","telegram","openai","github"].compactMap { id in guard let entry = routingDatabase.snapshot.services[id] else { return nil }; return RoutingRule(name:entry.name,serviceID:id,sourcePath:entry.sourcePath,baseDomains:entry.domains,destination:id == "github" ? .direct : .vpn) }
            settings.routing.rules.append(RoutingRule(name:"Мой сервер",domains:["panel.hl100.ru"],destination:.direct)); routingSelectedID = settings.routing.rules.first?.id
        }
        if let i = CommandLine.arguments.firstIndex(of:"--preview-menu-style"), i+1 < CommandLine.arguments.count { testMenuAppearance = MenuAppearance(rawValue:CommandLine.arguments[i+1]) }
        let args = CommandLine.arguments
        let previewWidth = args.firstIndex(of:"--preview-width").flatMap { $0+1 < args.count ? Double(args[$0+1]) : nil } ?? 760
        window.setContentSize(NSSize(width:max(700,min(previewWidth,1400)),height:700)); window.contentView?.layoutSubtreeIfNeeded()
        buildPage(); updateStatus(); window.contentView?.layoutSubtreeIfNeeded()
        guard let i = CommandLine.arguments.firstIndex(of:"--render-preview"), i+1 < CommandLine.arguments.count, let windowView = window.contentView else { NSApp.terminate(nil); return }
        let view = CommandLine.arguments.contains("--preview-menu") ? menuView() : CommandLine.arguments.contains("--preview-window-frame") ? windowView.superview ?? windowView : windowView
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { NSApp.terminate(nil); return }
        view.cacheDisplay(in:view.bounds,to:bitmap); if let data = bitmap.representation(using:.png,properties:[:]) { try? data.write(to:URL(fileURLWithPath:CommandLine.arguments[i+1])) }
        print("Native AppKit preview rendered \(view.bounds); no Keychain, helper or network changes performed")
        NSApp.terminate(nil)
    }
}
if CommandLine.arguments.contains("--restore-stored-settings") { exit(DNSLiveCheck.restoreStored()) }
if CommandLine.arguments.contains("--dns-live-check-stored") { exit(DNSLiveCheck.run()) }

// Explicit local route export for upgrade preservation checks; never prints or
// exports VPN profiles, keys, SSIDs, or the rest of the Keychain record.
if let index = CommandLine.arguments.firstIndex(of:"--export-routes"), index+1 < CommandLine.arguments.count {
    do {
        let settings = try Storage.load(useIndependentRouting:false)
        let file = URL(fileURLWithPath:CommandLine.arguments[index+1])
        try JSONEncoder().encode(RoutingExport(routing:settings.routing)).write(to:file,options:.atomic)
        guard chmod(file.path,0o600) == 0 else { throw AppError.message("Не удалось защитить экспорт маршрутов") }
        print("Exported \(settings.routing.rules.count) routing rules; no VPN profiles or keys exported")
        exit(0)
    } catch { fputs((error.localizedDescription + "\n"),stderr); exit(1) }
}
// Read-only diagnostics: parse the supplied file without Keychain, UI or tunnel changes.
if CommandLine.arguments.contains("--settings-fingerprint") {
    do {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Storage.load(useIndependentRouting:false))
        print(SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()); exit(0)
    } catch { fputs("Settings preservation check failed; no profile data printed\n",stderr); exit(1) }
}
if CommandLine.arguments.contains("--check-update-feed") {
    let updater = Updater()
    var olderBuild: Int?
    if let index = CommandLine.arguments.firstIndex(of:"--installed-build"), index+1 < CommandLine.arguments.count { olderBuild = Int(CommandLine.arguments[index+1]) }
    updater.check(installedBuildOverride:olderBuild) { result in
        switch result {
        case .failure(let error): fputs("Update feed failed: \(error.localizedDescription)\n",stderr); exit(1)
        case .success(nil): print("Signed GitHub update feed checked; installed version is current"); exit(0)
        case .success(let release?):
            print("Signed GitHub update verified: \(release.version), build \(release.build)")
            if CommandLine.arguments.contains("--download-update-test") {
                updater.download(release) { result in
                    switch result { case .failure(let error):fputs("Download verification failed: \(error.localizedDescription)\n",stderr); exit(1); case .success: print("GitHub archive downloaded; SHA-256 and Ed25519 signature verified. No installation or network configuration changes."); exit(0) }
                }
            } else { exit(0) }
        }
    }
    dispatchMain()
}
if let index = CommandLine.arguments.firstIndex(of:"--validate-profile"), index+1 < CommandLine.arguments.count {
    do {
        let file = URL(fileURLWithPath:CommandLine.arguments[index+1])
        let profile = try Profile.parse(String(contentsOf:file,encoding:.utf8),name:"Validation")
        _ = try profile.validated()
        _ = try profile.uapi(ip:"198.51.100.1")
        print("AmneziaWG profile validated, including helper transport and UAPI serialization. No keys printed, stored or sent; no network changes.")
        exit(0)
    } catch { fputs("Profile validation failed: \(error.localizedDescription)\n",stderr); exit(1) }
}
// Sanitized status for live sleep/wake checks; no keys, SSIDs or server IPs.
if CommandLine.arguments.contains("--network-status") {
    do {
        let response = try IPC.request(RPCRequest(command:"status",settings:nil,network:nil))
        let status = response.status
        print("STATUS mode=\(status.mode.rawValue) phase=\(status.phase.rawValue) guard=\(status.guardActive) routingTUN=\(if_nametoindex("utun99") != 0) events=\(status.events.count)")
        exit(response.ok ? 0 : 1)
    } catch { fputs("Network status unavailable: \(error.localizedDescription)\n",stderr); exit(1) }
}
if CommandLine.arguments.contains("--recover-network-check") {
    do { let reply = try IPC.request(RPCRequest(command:"recover",settings:nil,network:nil)); guard reply.ok && reply.status.phase == .off && !reply.status.guardActive else { throw AppError.message(reply.error ?? "Network cleanup not confirmed") }; print("Emergency recovery confirmed: Off, guard released; saved settings untouched"); exit(0) }
    catch { fputs((error.localizedDescription + "\n"),stderr); exit(1) }
}
if CommandLine.arguments.contains("--routing-live-check-stored") {
    do {
        let settings = try Storage.load()
        guard let profile = settings.profiles.first(where: { $0.id == settings.selectedID }) ?? settings.profiles.first else { throw AppError.message("Нет сохранённого VPN-профиля") }
        exit(RoutingLiveCheck.run(profile:profile))
    } catch { fputs("LIVE ROUTING CHECK FAILED: \(error.localizedDescription)\n",stderr); exit(1) }
}
if let index = CommandLine.arguments.firstIndex(of:"--routing-live-check"), index+1 < CommandLine.arguments.count {
    exit(RoutingLiveCheck.run(profilePath:CommandLine.arguments[index+1]))
}
if let index = CommandLine.arguments.firstIndex(of:"--ipc-test-client"), index+1 < CommandLine.arguments.count {
    do { let fd = try IPC.connect(CommandLine.arguments[index+1]); defer { close(fd) }; let answer = String(data:try IPC.readLine(fd:fd),encoding:.utf8); guard answer == "allowed" else { throw AppError.message("Client was rejected") }; print("Signed app IPC authentication passed; no settings or network changes"); exit(0) } catch { fputs("IPC authentication test failed\n",stderr); exit(1) }
}
let app = NSApplication.shared
if let index = CommandLine.arguments.firstIndex(of:"--render-alert-preview"), index+1 < CommandLine.arguments.count {
    app.setActivationPolicy(.accessory)
    if let icon = ApplicationArtwork.icon { app.applicationIconImage = icon }
    let alert = ApplicationArtwork.alert(title:"Доступен AutoTurn 0.1.8",detail:"Иконка приложения загружается напрямую из установленного пакета. Профили и настройки сохранятся. Скачать обновление?")
    alert.addButton(withTitle:"Продолжить"); alert.addButton(withTitle:"Отмена")
    alert.window.appearance = NSAppearance(named:.darkAqua)
    alert.layout()
    let view = alert.window.contentView!
    view.layoutSubtreeIfNeeded()
    let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:bitmap)
    try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[index+1]))
    print("Real NSAlert preview rendered; no settings, modal or network changes")
    exit(0)
}
let controller = Controller(); app.delegate = controller; app.run()
if controller.liveNetworkTest { exit(controller.testExitCode) }
