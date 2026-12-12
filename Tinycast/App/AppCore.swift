import AppKit

/// Single owner of every long-lived manager. Wired up once from the app delegate.
@MainActor
@Observable
final class AppCore {
    static let shared = AppCore()

    let launcherRanking: LauncherRankingStore
    let appIndex: AppIndex
    let customCommands = CustomCommandStore()
    let shellHistory = ShellCommandHistoryStore()
    let shellSession = ShellSession()
    let quicklinks = QuicklinkStore()
    let windowLayouts = WindowLayoutStore()
    let customWindowSizes = CustomWindowSizeStore()
    let rooms = RoomStore()
    let roomMinimums = RoomMinimumSizeStore()
    let roomParking = RoomParkingLedger(
        fileURL: AppPaths.applicationSupport().appendingPathComponent("room-parking.json"))
    let roomSession = RoomSession()
    let clipboardStore = ClipboardStore()
    @ObservationIgnored private var clipboardTextIndexer: ClipboardTextIndexer?
    let clipboardManager: ClipboardManager
    let snippetsStore: SnippetsStore
    let snippetListener = SnippetKeywordListener(
        syntheticEventTag: Paster.tinycastEventTag)
    let textInjector: TextInjector
    let hotKeys = HotKeyManager()
    let dictationAudioDucker = DictationAudioDucker()
    @ObservationIgnored private(set) lazy var dictationModels =
        DictationModelStore(idleRelease: settings.dictationIdleRelease)
    @ObservationIgnored private(set) lazy var hyperKey = HyperKeyManager(
        settings: settings, hotKeys: hotKeys)
    @ObservationIgnored private lazy var dictationKey = DictationKeyManager(hotKeys: hotKeys)
    let windowMover = WindowMover()
    let spaceSwitcher = SpaceSwitcher()
    let inputSourceSwitcher = InputSourceSwitcher()
    let settings: AppSettings
    /// Mirrors settings into settings.json; nil while the Backup pane's switch is off.
    @ObservationIgnored private var settingsFile: SettingsFileRepository?
    /// The file's launcher items, kept to apply a waiting record once its app is installed.
    @ObservationIgnored private var launcherSettingsFile: LauncherSettingsFile?
    @ObservationIgnored private var appearanceObservation: NSKeyValueObservation?
    /// The last verdict `trackChatRoute` acted on; nil until it has read one.
    @ObservationIgnored private var chatsRunTheirOwnTools: Bool?
    @ObservationIgnored private let iconStyle = IconStyleMonitor()
    let favorites = FavoritesStore()
    let visibility = VisibilityStore()
    let aliases = AliasStore()
    let fallbacks = FallbackStore()
    let calcHistory = CalculatorHistoryStore()
    let currencyRates = CurrencyRateStore()
    let regionNumberFormat = RegionNumberFormatMonitor()
    let calendarStore = CalendarStore()
    let meetingClock = MeetingClock()
    let supportReminders: SupportReminderStore
    let emojiIndex = EmojiIndex()
    let frequentEmoji = FrequentEmojiStore()
    let pinnedEmoji = PinnedEmojiStore()
    let runningApps = RunningAppsMonitor()
    let palette = PaletteState()
    let fileIndexer = FileIndexer()
    @ObservationIgnored private(set) lazy var fileSearch = FileSearchSession(index: fileIndexer.index)
    let dictionary = DictionarySession()
    let menuSearch = MenuSearchSession()
    let windowSwitch = WindowSwitchSession()
    let activationPolicy = ActivationPolicy()
    let uninstall = UninstallSession()
    let remoteSync: RemoteSyncStore
    let notesStore: NotesStore
    let extensions: ExtensionManager
    let chatHistory: ChatHistoryStore
    let aiChats: AIChatSurfacesState
    let aiSettings = AISettingsStore(
        environmentStore: .keychain,
        isAppleIntelligenceAvailable: { AppleIntelligenceProvider.status().isAvailable })
    let mcpSettings = MCPSettingsStore()
    let mcpOAuth = MCPOAuthManager()
    @ObservationIgnored private(set) lazy var mcp = MCPServerManager(oauth: mcpOAuth)
    let translationSettings = TranslationSettingsStore()
    @ObservationIgnored private var translationSettingsVisible = false
    let quickActionSettings = QuickActionSettingsStore()
    let customQuickActions = CustomQuickActionStore()
    let chatPresets = ChatPresetStore()
    let chatGPTSubscription = ChatGPTSubscriptionManager()
    let installedAI = InstalledAIManager()
    let planUsage = PlanUsageMonitor()
    @ObservationIgnored private var appliedLaunchRevisions: [InstalledAIKind: Int] = [:]

    /// Set when a layout editor should open with Settings; the pane consumes it.
    var pendingWindowLayoutEdit: WindowLayoutEditRequest?
    var pendingExtensionStoreInstall: ExtensionDeepLink.StoreInstall?

    @ObservationIgnored private(set) lazy var snippetCoordinator = SnippetCoordinator(
        store: snippetsStore, listener: snippetListener, injector: textInjector,
        clipboardStore: clipboardStore, appIndex: appIndex, settings: settings,
        windowController: windowController, paletteCoordinator: paletteCoordinator,
        palette: palette,
        showMessage: { [unowned self] in self.showMessage($0, tone: $1) }, core: self)
    @ObservationIgnored private(set) lazy var dictationCoordinator = DictationCoordinator(
        settings: settings, hotKeys: hotKeys, models: dictationModels, injector: textInjector,
        audioDucker: dictationAudioDucker,
        confirmEnable: { [unowned self] in
            await self.confirm(
                title: String(localized: "Enable Dictation?"),
                message: String(
                    localized: """
                        Tinycast needs microphone access for dictation and Accessibility to paste into \
                        other apps. Audio is processed on this Mac.
                        """),
                symbol: "waveform", confirmTitle: String(localized: "Continue"), tone: .neutral,
                confirmRole: .standard)
        },
        showMessage: { [unowned self] in self.showMessage($0, tone: $1) })
    @ObservationIgnored private(set) lazy var quicklinkCoordinator = QuicklinkCoordinator(
        store: quicklinks, settings: settings,
        appIndex: appIndex, injector: textInjector, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        windowController: windowController,
        paletteCoordinator: paletteCoordinator,
        clipboardHistory: { [unowned self] in self.snippetCoordinator.clipboardHistoryForExpansion() },
        core: self)

    @ObservationIgnored private(set) lazy var paletteCoordinator = PaletteCoordinator(
        palette: palette, settings: settings, appIndex: appIndex,
        fileSearch: fileSearch, menuSearch: menuSearch, windowSwitch: windowSwitch,
        windowController: windowController)
    /// Its own window and lifecycle: neither coordinator shows or closes the other's surface.
    @ObservationIgnored private(set) lazy var settingsCoordinator = SettingsCoordinator(core: self)
    @ObservationIgnored private(set) lazy var onboardingCoordinator = OnboardingCoordinator(
        core: self)
    @ObservationIgnored private(set) lazy var systemActionCoordinator = SystemActionCoordinator(
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var uninstallCoordinator = UninstallCoordinator(
        session: uninstall, palette: palette, paletteCoordinator: paletteCoordinator,
        appIndex: appIndex, runningApps: runningApps, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases, core: self)
    @ObservationIgnored private(set) lazy var extensionCoordinator = ExtensionCoordinator(
        extensions: extensions, palette: palette, paletteCoordinator: paletteCoordinator,
        settingsCoordinator: settingsCoordinator, settings: settings, core: self)
    @ObservationIgnored private(set) lazy var windowCommandCoordinator = WindowCommandCoordinator(
        settings: settings, paletteCoordinator: paletteCoordinator, windowMover: windowMover,
        spaceSwitcher: spaceSwitcher, customSizes: customWindowSizes)
    @ObservationIgnored private(set) lazy var customWindowSizeCoordinator =
        CustomWindowSizeCoordinator(
            store: customWindowSizes, settings: settings, appIndex: appIndex, hotKeys: hotKeys,
            favorites: favorites, visibility: visibility, ranking: launcherRanking,
            aliases: aliases, core: self)
    @ObservationIgnored private(set) lazy var windowShortcutPresetCoordinator =
        WindowShortcutPresetCoordinator(hotKeys: hotKeys, core: self)
    @ObservationIgnored private(set) lazy var windowLayoutCoordinator = WindowLayoutCoordinator(
        store: windowLayouts, settings: settings, appIndex: appIndex, hotKeys: hotKeys,
        favorites: favorites, visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var roomCoordinator = RoomCoordinator(
        store: rooms, minimums: roomMinimums, ledger: roomParking, session: roomSession,
        settings: settings, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases, palette: palette,
        paletteCoordinator: paletteCoordinator,
        hud: RoomHUDController(settings: settings, presenter: pillPresenter), core: self)
    @ObservationIgnored private(set) lazy var customCommandCoordinator = CustomCommandCoordinator(
        store: customCommands, shellHistory: shellHistory, shell: shellSession, settings: settings,
        appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        hotKeys: hotKeys, favorites: favorites, visibility: visibility,
        ranking: launcherRanking, aliases: aliases, activationPolicy: activationPolicy, core: self)
    @ObservationIgnored private(set) lazy var appleShortcutCoordinator = AppleShortcutCoordinator(
        settings: settings, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, core: self)
    /// Window state, not a preference: it rides `UserDefaults` like the active note's filename.
    private nonisolated static let noteFormattingBarKey = "notesFormattingBarExpanded"
    @ObservationIgnored private(set) lazy var notesCoordinator = NotesCoordinator(
        store: notesStore,
        settings: settings,
        appIndex: appIndex,
        core: self,
        defaults: .standard,
        isFormattingBarExpanded: UserDefaults.standard.object(forKey: Self.noteFormattingBarKey) as? Bool ?? true,
        saveFormattingBarExpanded: {
            UserDefaults.standard.set($0, forKey: Self.noteFormattingBarKey)
        })

    @ObservationIgnored private(set) lazy var launcherCoordinator = LauncherCoordinator(
        ranking: launcherRanking, windowController: windowController,
        paletteCoordinator: paletteCoordinator,
        settingsCoordinator: settingsCoordinator,
        customCommandCoordinator: customCommandCoordinator,
        systemActionCoordinator: systemActionCoordinator,
        quicklinkCoordinator: quicklinkCoordinator,
        windowCommandCoordinator: windowCommandCoordinator,
        windowLayoutCoordinator: windowLayoutCoordinator,
        snippetCoordinator: snippetCoordinator, fileSearchCoordinator: fileSearchCoordinator,
        menuSearchCoordinator: menuSearchCoordinator,
        windowSwitchCoordinator: windowSwitchCoordinator,
        notesCoordinator: notesCoordinator, extensionCoordinator: extensionCoordinator,
        calendarCoordinator: calendarCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var fallbackCoordinator = FallbackCoordinator(
        store: fallbacks, quicklinks: quicklinks, settings: settings, visibility: visibility,
        core: self)
    @ObservationIgnored private(set) lazy var clipboardCoordinator = ClipboardCoordinator(
        clipboardStore: clipboardStore, clipboardManager: clipboardManager, settings: settings,
        appIndex: appIndex, palette: palette, windowController: windowController,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var emojiCoordinator = EmojiCoordinator(
        frequentEmoji: frequentEmoji, settings: settings, windowController: windowController,
        paletteCoordinator: paletteCoordinator)
    @ObservationIgnored private(set) lazy var todayCoordinator = TodayCoordinator(core: self)
    @ObservationIgnored private(set) lazy var portCoordinator = PortCoordinator(core: self)
    @ObservationIgnored private(set) lazy var workflowsCoordinator = WorkflowsCoordinator(
        appIndex: appIndex, activation: activationPolicy)
    @ObservationIgnored private(set) lazy var finderCoordinator = FinderCoordinator(core: self)
    @ObservationIgnored private(set) lazy var finderFiles = FinderFileCoordinator(core: self)
    @ObservationIgnored private(set) lazy var finderInspect = FinderInspectCoordinator(core: self)
    @ObservationIgnored private(set) lazy var fileBatchCoordinator = FileBatchCoordinator(activation: activationPolicy)
    @ObservationIgnored private(set) lazy var localTransferCoordinator = LocalTransferCoordinator(activation: activationPolicy)
    @ObservationIgnored private(set) lazy var pomodoroStore = PomodoroStore(
        fileURL: AppPaths.applicationSupport().appendingPathComponent("pomodoro-state.json"),
        configuration: settings.pomodoroConfiguration, isEnabled: settings.pomodoroEnabled)
    @ObservationIgnored private(set) lazy var pomodoroCoordinator = PomodoroCoordinator(
        store: pomodoroStore, settings: settings, appIndex: appIndex, core: self)
    let todoReminders = TodoReminders()
    @ObservationIgnored private(set) lazy var todosCoordinator = TodosCoordinator(
        repository: TodoRepository(url: AppPaths.applicationSupport().appending(path: "todos.json")),
        activation: activationPolicy, reminders: todoReminders,
        requestProjectName: { [unowned self] original in
            if let original {
                return await dialogs.requestName(
                    title: String(localized: "Rename"), symbol: "pencil", initial: original,
                    confirm: DialogAction(title: String(localized: "Save")))
            }
            return await dialogs.requestName(
                title: String(localized: "New project"), symbol: "folder.badge.plus", initial: "",
                confirm: DialogAction(title: String(localized: "Create"), symbol: "plus"))
        },
        confirmDelete: { [unowned self] title, message in
            await self.confirm(
                title: title, message: message,
                symbol: "trash", confirmTitle: String(localized: "Delete"))
        })
    @ObservationIgnored private(set) lazy var qrCodeHistory = QRCodeHistoryStore(
        fileURL: AppPaths.applicationSupport().appendingPathComponent("qr-code-history.json"))
    @ObservationIgnored private(set) lazy var qrCodeCoordinator = QRCodeCoordinator(
        history: qrCodeHistory, palette: palette,
        report: { [weak self] message, failed in self?.showMessage(message, tone: failed ? .danger : .success) },
        hidePalette: { [weak self] in self?.paletteCoordinator.hidePalette(restoreFocus: false) })
    @ObservationIgnored private(set) lazy var calculatorCoordinator = CalculatorCoordinator(
        calcHistory: calcHistory, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var calendarCoordinator = CalendarCoordinator(
        store: calendarStore, clock: meetingClock, appIndex: appIndex, settings: settings,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var fileSearchCoordinator = FileSearchCoordinator(
        settings: settings, appIndex: appIndex, session: fileSearch, indexer: fileIndexer,
        palette: palette, paletteCoordinator: paletteCoordinator,
        windowController: windowController, core: self)
    @ObservationIgnored private(set) lazy var menuSearchCoordinator = MenuSearchCoordinator(
        settings: settings, appIndex: appIndex, session: menuSearch, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var windowSwitchCoordinator = WindowSwitchCoordinator(
        settings: settings, appIndex: appIndex, session: windowSwitch, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var cameraCoordinator = CameraCoordinator(core: self)
    @ObservationIgnored private(set) lazy var dictionaryCoordinator = DictionaryCoordinator(
        paletteCoordinator: paletteCoordinator)
    @ObservationIgnored private(set) lazy var supportCoordinator = SupportCoordinator(
        store: supportReminders, core: self)
    @ObservationIgnored private(set) lazy var utilityCoordinator = UtilityCoordinator(core: self, rates: currencyRates)
    @ObservationIgnored private(set) lazy var translationCoordinator = TranslationCoordinator(
        core: self, palette: paletteCoordinator, injector: textInjector)
    @ObservationIgnored private(set) lazy var quickActionCoordinator = QuickActionCoordinator(
        settings: settings, store: quickActionSettings, customActions: customQuickActions,
        injector: textInjector, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var mcpCoordinator = MCPCoordinator(
        settings: settings, store: mcpSettings, manager: mcp, core: self)
    /// Its own window and lifecycle, like Settings; Quick AI is the palette's half of the feature.
    @ObservationIgnored private(set) lazy var aiChatCoordinator = AIChatCoordinator(
        chats: aiChats, settings: settings, appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var planUsageCoordinator = PlanUsageCoordinator(
        monitor: planUsage, settings: settings, aiSettings: aiSettings, installedAI: installedAI,
        subscription: chatGPTSubscription, core: self)
    @ObservationIgnored private(set) lazy var quickAICoordinator = QuickAICoordinator(
        chats: aiChats, settings: settings, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)

    @ObservationIgnored private lazy var windowController = PaletteWindowController(core: self)
    /// Every pill shares this panel, so a later one replaces the earlier rather than stacking.
    @ObservationIgnored private lazy var pillPresenter = HUDPresenter(
        anchor: .edgeInset(Theme.Size.hudEdgeOffset), dwell: Theme.Duration.messageHUD,
        screen: { [settings] in settings.openOnCursorScreen ? .underCursor : .primary })
    @ObservationIgnored private lazy var messageHUD = MessageHUDController(
        settings: settings, presenter: pillPresenter)
    private(set) var isShowingDialog = false
    var isDimmingPaletteForDialog: Bool { isShowingDialog && windowController.isVisible }
    @ObservationIgnored private lazy var dialogs = DialogController(
        settings: settings,
        onPresentationChanged: { [weak self] isPresenting in
            guard let self else { return }
            isShowingDialog = isPresenting
        })
    private let healthTicker = HealthTicker()
    /// Resolved once by AppKit, so it is what this process shows until it relaunches.
    private let launchLocalization = Bundle.main.preferredLocalizations.first
    private var relaunchRequested = false

    private init() {
        let launcherRanking = LauncherRankingStore()
        let settings = AppSettings()
        let chatHistory = ChatHistoryStore(directory: AppPaths.applicationSupport())
        self.launcherRanking = launcherRanking
        self.settings = settings
        let deviceID = UserDefaults.standard.string(forKey: "remoteSyncDeviceID") ?? UUID().uuidString
        UserDefaults.standard.set(deviceID, forKey: "remoteSyncDeviceID")
        remoteSync = RemoteSyncStore(
            config: settings.remoteSyncConfig, directory: AppPaths.applicationSupport().appending(component: "RemoteSync"),
            tokens: RemoteSyncTokenStore(bundleIdentifier: Bundle.main.bundleIdentifier!), deviceID: deviceID)
        self.chatHistory = chatHistory
        supportReminders = SupportReminderStore(settings: settings)
        aiChats = AIChatSurfacesState(history: chatHistory)
        appIndex = AppIndex(ranking: launcherRanking, aliases: aliases)
        let clipboardManager = ClipboardManager(store: clipboardStore, settings: settings)
        self.clipboardManager = clipboardManager
        extensions = ExtensionManager(clipboardStore: clipboardStore)
        snippetsStore = SnippetsStore(repository: Self.snippetsRepository(for: settings))
        textInjector = TextInjector(
            clipboardManager: clipboardManager,
            settings: settings)
        let noteSelectionKey = "notesActiveFileName"
        notesStore = NotesStore(
            repository: Self.notesRepository(for: settings),
            pinnedIDs: Set((UserDefaults.standard.stringArray(forKey: "notesPinnedFileNames") ?? []).map(NoteID.init(rawValue:))),
            persistPins: { UserDefaults.standard.set($0.map(\.rawValue).sorted(), forKey: "notesPinnedFileNames") },
            loadSelection: {
                UserDefaults.standard.string(forKey: noteSelectionKey).map(NoteID.init(rawValue:))
            },
            saveSelection: { UserDefaults.standard.set($0?.rawValue, forKey: noteSelectionKey) })
    }

    func start(launchedByUser: Bool) {
        Signposts.interval("AppCore.start") {
            // Shorten AppKit's ~2–3s tooltip delay; registration domain, so a user default wins.
            UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 250])
            NSApp.setActivationPolicy(.accessory)
            todoReminders.openItem = { [weak self] in self?.todosCoordinator.show(itemID: $0) }
            todoReminders.start()
            finderCoordinator.start()
            fileBatchCoordinator.start()
            todosCoordinator.focusBridge = makeTodoFocusBridge()
            todosCoordinator.openSourceNote = { [weak self] name in self?.notesCoordinator.openSourceNote(name) }
            pomodoroCoordinator.onFocusCompleted = { [weak self] taskID, minutes in
                guard let taskID else { return }
                self?.todosCoordinator.recordCompletedPomodoro(taskID: taskID, minutes: minutes)
            }
            todosCoordinator.load()
            remoteSync.start(notes: notesStore, todos: todosCoordinator, focus: pomodoroStore)
            dictationAudioDucker.recover()
            applyAppearance()
            applyMotion()
            applyIconStyle()
            observeEffectiveAppearance()
            pinnedEmoji.onPersistenceFailure = { [weak self] in
                self?.showMessage(String(localized: "Couldn't save Emoji & Symbols pins"), tone: .danger)
            }

            appIndex.start(settings: settings)
            clipboardCoordinator.applyEnabled()
            extensions.start(appIndex: appIndex, coordinator: extensionCoordinator)
            extensionCoordinator.applyEnabled()
            fileSearchCoordinator.applyEnabled()
            windowSwitchCoordinator.applyEnabled()
            menuSearchCoordinator.applyEnabled()
            fileSearchCoordinator.applyPolicy()
            notesCoordinator.applyEnabled()
            pomodoroCoordinator.applyEnabled()
            installedAI.launchSettings = { [aiSettings] in aiSettings.launch(for: $0) }
            chatGPTSubscription.launchSettings = { [aiSettings] in aiSettings.launch(for: .codex) }
            aiChatCoordinator.applyEnabled()
            planUsageCoordinator.applyEnabled()
            mcpCoordinator.applyEnabled()
            customQuickActions.onChange = { [weak self] _ in
                self?.quickActionCoordinator.applyCustomQuickActionsPresence()
            }
            // Before `hotKeys.start` even when off: the prune reads it.
            customQuickActions.load()
            quickActionCoordinator.applyEnabled()
            customCommands.onChange = { [weak self] _ in
                self?.customCommandCoordinator.applyCustomCommandsPresence()
            }
            customCommandCoordinator.applyCustomCommandsPresence()
            applyWindowCommandsPresence()
            customWindowSizes.onChange = { [weak self] _ in
                self?.customWindowSizeCoordinator.applyCustomWindowSizesPresence()
            }
            customWindowSizeCoordinator.applyCustomWindowSizesPresence()
            windowLayouts.onChange = { [weak self] _ in
                self?.windowLayoutCoordinator.applyWindowLayoutsPresence()
            }
            windowLayoutCoordinator.applyWindowLayoutsPresence()
            rooms.onChange = { [weak self] _ in self?.roomCoordinator.applyRoomsPresence() }
            roomCoordinator.applyRoomsPresence()
            // A crash can leave windows parked off-screen; they come home before anything else.
            roomCoordinator.recoverParkedWindows()
            quicklinks.onChange = { [weak self] _ in
                self?.quicklinkCoordinator.applyQuicklinksPresence()
            }
            // Before `hotKeys.start` even when off: the prune reads it. docs/features/quicklinks.md
            quicklinks.load()
            quicklinkCoordinator.applyQuicklinksPresence()
            appleShortcutCoordinator.applyPresence()
            paletteCoordinator.onLauncherShown = { [weak self] in
                self?.appleShortcutCoordinator.refresh()
            }
            paletteCoordinator.onScreenOpening = { [weak self] mode in
                switch mode {
                case .menuSearch: self?.menuSearchCoordinator.load()
                case .switchWindows: self?.windowSwitchCoordinator.load()
                case .rooms, .roomWindows: self?.roomCoordinator.load()
                default: break
                }
            }
            calendarCoordinator.applyEnabled()
            Task { await appIndex.refresh() }
            Task { await emojiIndex.load(languages: SystemLanguages.preferred) }
            currencyRates.start()
            supportReminders.onDue = { [weak self] in self?.supportCoordinator.presentIfDue() }
            supportReminders.start()

            hyperKey.healthTicker = healthTicker
            dictationKey.healthTicker = healthTicker
            hotKeys.modifierTapMonitor.healthTicker = healthTicker
            snippetListener.healthTicker = healthTicker

            hotKeys.onTogglePalette = { [weak self] in self?.paletteCoordinator.togglePalette() }
            hotKeys.dictationEnabled = settings.dictationEnabled
            hotKeys.dictationHoldToTalk = settings.dictationMode == .pushToTalk
            hotKeys.onDictationPressed = { [weak self] in self?.dictationCoordinator.pressed() }
            hotKeys.onDictationReleased = { [weak self] in self?.dictationCoordinator.released() }
            hotKeys.onDictationCancelled = { [weak self] in self?.dictationCoordinator.cancel() }
            hotKeys.onRunCommand = { [weak self] id in self?.launcherCoordinator.runCommand(id) }
            hotKeys.onRunCustomCommand = { [weak self] id in
                self?.customCommandCoordinator.runCustomCommand(id: id)
            }
            hotKeys.onRunSystemAction = { [weak self] id in
                self?.systemActionCoordinator.runSystemAction(id: id)
            }
            hotKeys.onRunWindowCommand = { [weak self] id in
                self?.windowCommandCoordinator.runWindowCommand(id: id)
            }
            hotKeys.onRunWindowLayout = { [weak self] id in
                self?.windowLayoutCoordinator.runWindowLayout(id: id)
            }
            hotKeys.onEnterRoom = { [weak self] id in self?.roomCoordinator.enterRoom(id: id) }
            hotKeys.onRunCustomWindowSize = { [weak self] id in
                self?.windowCommandCoordinator.runCustomWindowSize(id: id)
            }
            hotKeys.onOpenQuicklink = { [weak self] id in
                self?.quicklinkCoordinator.openQuicklinkFromHotKey(id: id)
            }
            hotKeys.onRunQuickAction = { [weak self] id in
                self?.quickActionCoordinator.run(id: id)
            }
            hotKeys.onRunAppleShortcut = { [weak self] id in
                self?.appleShortcutCoordinator.run(id: id)
            }
            hotKeys.onExpandSnippet = { [weak self] id in
                self?.snippetCoordinator.expandSnippetFromHotKey(id: id)
            }
            hotKeys.onRunExtensionCommand = { [weak self] entryID in
                self?.extensionCoordinator.runExtensionCommand(entryID: entryID)
            }
            extensions.onDidUninstall = { [weak self] entryIDs in
                self?.extensionCoordinator.removeExtensionReferences(entryIDs: entryIDs)
            }
            appIndex.onScan = { [weak self] in
                guard let self else { return }
                hotKeys.removeAppBindings(where: appIndex.isUninstalled)
                // After the first scan, so the file's apps and panes have entries to match.
                if settings.settingsFileEnabled, settingsFile == nil {
                    startSettingsFile(importing: true)
                } else if let launcherSettingsFile {
                    reportSettingsFileIssues(launcherSettingsFile.applyInstalled())
                }
            }
            hotKeys.displayName = { [weak self] action in self?.hotKeyDisplayName(for: action) }
            hotKeys.allowsAction = { [weak self] action in self?.allowsHotKeyAction(action) == true }
            KeyShortcut.displayedHyperChord = { [settings] in
                guard settings.hyperKey != .none else { return nil }
                return KeyShortcut.hyperChord(includesShift: settings.hyperKeyIncludesShift)
            }
            SystemActionRunner.onAsyncFailure = { [weak self] id, failure in
                self?.systemActionCoordinator.presentSystemActionFailure(id: id, failure: failure)
            }
            hotKeys.start(
                customCommandIDs: Set(customCommands.commands.map(\.id)),
                quicklinkIDs: Set(quicklinks.quicklinks.map(\.id)),
                windowLayoutIDs: Set(windowLayouts.layouts.map(\.id)),
                windowRoomIDs: Set(rooms.rooms.map(\.id)),
                customWindowSizeIDs: Set(customWindowSizes.sizes.map(\.id)),
                quickActionIDs: Set(customQuickActions.actions.map(\.id)))
            connectWorkflows()
            trackHotKeyAllowance()
            // After `hotKeys.start`: Secure Input equivalents are built from the loaded bindings.
            hyperKey.onProblem = { [weak self] in self?.showMessage($0, tone: .danger) }
            hyperKey.start()
            dictationKey.onProblem = { [weak self] in self?.showMessage($0, tone: .danger) }
            dictationKey.start()

            snippetsStore.onSnapshot = { [weak self] snapshot in
                guard let self else { return }
                self.snippetCoordinator.applySnippetsLauncherPresence()
                self.snippetListener.update(snapshot.records)
                self.hotKeys.removeSnippetBindings(keeping: snapshot.fileIDs)
            }
            // Off out of the box, so an unused feature costs no load, watcher or tap.
            if settings.snippetsEnabled {
                Task { await snippetsStore.start() }
                snippetCoordinator.startSnippetKeywordListener()
            }
            // Unconditional: a disabled feature has to take its command rows down with it.
            snippetCoordinator.applySnippetsLauncherPresence()

            repairTranslationModel()
            observeTranslationModels()
            observeFeatureSwitches()

            // First launch binds no hotkey, so guide once; the marker is written at show-time.
            if !OnboardingState.hasOnboarded {
                OnboardingState.markShown()
                onboardingCoordinator.showOnboarding()
            } else if launchedByUser {
                paletteCoordinator.showPalette(mode: .launcher)
            }
        }
    }

    func handleReopen() {
        if settingsCoordinator.focusExisting() { return }
        if aiChatCoordinator.focusExisting() { return }
        if onboardingCoordinator.focusExisting() { return }
        if supportCoordinator.focusExisting() { return }
        if customCommandCoordinator.focusOutputWindow() { return }
        paletteCoordinator.showPalette(mode: .launcher, restoreAnyMode: true)
    }

    func handleOpenURL(_ url: URL) {
        if url.scheme == "tinycast", url.host() == "finder" {
            finderCoordinator.receive(url)
            return
        }
        guard ExtensionDeepLink.claims(url) else { return }
        guard let route = ExtensionDeepLink.route(url: url) else {
            paletteCoordinator.showPalette(mode: .launcher, restoreAnyMode: true)
            return
        }
        switch route {
        case .command(let link):
            extensionCoordinator.runDeepLink(link)
        case .storeInstall(let install):
            extensionCoordinator.showStoreInstall(install)
        }
    }

    private func connectWorkflows() {
        hotKeys.onRunWorkflow = { [weak self] id in self?.workflowsCoordinator.run(id: id) }
        workflowsCoordinator.beforeRun = { [weak self] in self?.paletteCoordinator.hidePalette(restoreFocus: false) }
        workflowsCoordinator.reportFailure = { [weak self] in self?.showMessage($0, tone: .danger) }
        workflowsCoordinator.confirmDelete = { [weak self] name in
            guard let self else { return false }
            return await self.confirm(
                title: String(localized: "Delete Workflow?"), message: name, symbol: CommandID.workflows.sfSymbol,
                confirmTitle: String(localized: "Delete"))
        }
        workflowsCoordinator.availableLayouts = { [weak self] in
            guard let self, self.settings.windowManagementEnabled else { return [] }
            return self.windowLayouts.layouts.map { WorkflowLayoutChoice(id: $0.id, name: $0.name) }
        }
        workflowsCoordinator.applyLayout = { [weak self] id in
            guard let complete = try await self?.windowLayoutCoordinator.applyLayout(id: id) else {
                throw WorkflowFailure.layoutUnavailable
            }
            guard complete else { throw WorkflowFailure.layoutFailed }
        }
        workflowsCoordinator.openCommand = { [weak self] command in
            guard let self else { return false }
            switch command {
            case .todos: self.todosCoordinator.show()
            case .notes:
                guard self.settings.notesEnabled else { return false }
                self.notesCoordinator.openEditor()
            case .pomodoro:
                guard self.settings.pomodoroEnabled else { return false }
                self.pomodoroCoordinator.startPomodoro()
            }
            return true
        }
        workflowsCoordinator.onChange = { [weak self] in
            guard let self else { return }
            self.finderCoordinator.publish()
            let workflows = self.workflowsCoordinator.workflows
            let live = Set(workflows.map(\.id))
            let removed = Set(self.appIndex.apps.compactMap { entry -> String? in
                guard let id = entry.workflowID, !live.contains(id) else { return nil }
                return entry.id
            })
            if !removed.isEmpty {
                self.favorites.remove(keys: removed)
                self.visibility.removeItemKeys(removed)
                self.aliases.removeKeys(removed)
                for key in removed { self.launcherRanking.reset(itemKey: key) }
            }
            self.hotKeys.removeWorkflowBindings(keeping: live)
            let command = CommandID.workflows
            self.appIndex.setWorkflowEntries(workflows.map { workflow in
                AppEntry(
                    id: "workflow:" + workflow.id.uuidString.lowercased(), name: workflow.name,
                    url: URL(string: "tinycast://workflow/" + workflow.id.uuidString)!,
                    bundleID: nil, kind: .command, workflowID: workflow.id, subtitle: command.name,
                    keywords: command.searchKeywords, iconOverride: .tile(symbol: command.sfSymbol, tint: command.tint))
            })
        }
        workflowsCoordinator.start()
    }

    func allowsHotKeyAction(_ action: HotKeyAction) -> Bool {
        guard visibility.allowsHotKey(action) else { return false }
        // A disabled feature drops its commands from the launcher; their shortcuts go too.
        switch action {
        case .dictation: return settings.dictationEnabled
        case .command(let id): return appIndex.isCommandEnabled(id)
        case .windowCommand, .customWindowSize, .windowLayout, .windowRoom:
            return settings.windowManagementEnabled
        case .workflow(let id): return workflowsCoordinator.workflows.contains { $0.id == id }
        case .customCommand(let id):
            return settings.customCommandsEnabled && customCommands.command(id: id)?.isEnabled == true
        // Snippets load after `start()`; observing `snippets` re-registers them once they arrive.
        case .snippet(let id):
            return settings.snippetsEnabled && snippetsStore.record(id: id)?.snippet.isEnabled == true
        case .quickAction: return settings.quickActionsEnabled
        case .quicklink(let id):
            return settings.quicklinksEnabled && quicklinks.quicklink(id: id)?.isEnabled == true
        case .appleShortcut: return settings.appleShortcutsEnabled
        case .extensionCommand: return settings.extensionsEnabled
        case .togglePalette, .app, .settingsPane, .systemAction: return true
        }
    }

    /// The store-backed half of the conflict message; `HotKeyManager` names the catalogs itself.
    private func hotKeyDisplayName(for action: HotKeyAction) -> String? {
        switch action {
        case .app(let bundleID):
            return appIndex.apps.first { $0.kind == .application && $0.bundleID == bundleID }?.name
        case .settingsPane(let bundleID):
            return appIndex.apps.first { $0.kind == .systemSettings && $0.bundleID == bundleID }?
                .name
        case .workflow(let id): return workflowsCoordinator.workflows.first { $0.id == id }?.name
        case .customCommand(let id):
            return customCommands.command(id: id)?.name
        case .quicklink(let id):
            return quicklinks.quicklink(id: id)?.name
        case .quickAction(let id):
            return customQuickActions.action(id: id)?.name
        case .windowLayout(let id):
            return windowLayouts.layout(id: id)?.name
        case .windowRoom(let id):
            return rooms.room(id: id)?.name
        case .customWindowSize(let id):
            return customWindowSizes.size(id: id)?.name
        case .appleShortcut(let id):
            return appleShortcutCoordinator.name(of: id)
        case .snippet(let id):
            return snippetsStore.record(id: id)?.snippet.name
        case .extensionCommand(let entryID):
            return appIndex.apps.first { $0.kind == .extensionCommand && $0.id == entryID }?.name
        case .togglePalette, .dictation, .command, .systemAction, .windowCommand:
            return nil
        }
    }

    func flushPendingWritesForTermination() async {
        await workflowsCoordinator.finishForTermination()
        await todosCoordinator.finishForTermination()
        await qrCodeCoordinator.finishPendingWork()
        await notesCoordinator.prepareForTermination()
        await remoteSync.finishForTermination()
    }

    private func makeTodoFocusBridge() -> TodoFocusBridge {
        TodoFocusBridge(
            readSnapshot: { [unowned self] in
                let state = pomodoroCoordinator.state
                let stats = pomodoroCoordinator.stats
                let phaseKind: TodoFocusBridge.PhaseKind = switch state.phase {
                case .focus: .focus
                case .shortBreak: .shortBreak
                case .longBreak: .longBreak
                }
                let isIdle = !state.isRunning && state.phase == .focus && pomodoroCoordinator.progress == 0
                return TodoFocusBridge.Snapshot(
                    isEnabled: settings.pomodoroEnabled,
                    isRunning: state.isRunning,
                    isIdle: isIdle,
                    phaseKind: phaseKind,
                    phaseTitle: pomodoroCoordinator.titleText,
                    remainingText: pomodoroCoordinator.remainingText,
                    progress: pomodoroCoordinator.progress,
                    activeTaskID: state.activeTaskID,
                    activeTaskTitle: state.taskName,
                    todayCount: stats.completedFocusCount,
                    todayMinutes: stats.focusSeconds / 60,
                    isWidgetVisible: pomodoroCoordinator.isWidgetVisible)
            },
            onToggleRunning: { [weak self] in self?.pomodoroCoordinator.toggleRunning() },
            onSkip: { [weak self] in self?.pomodoroCoordinator.skip() },
            onFocusTask: { [weak self] id, title in
                self?.pomodoroCoordinator.focusTask(id: id, title: title)
            },
            onUnbindTask: { [weak self] in self?.pomodoroCoordinator.unbindTask() },
            onToggleWidget: { [weak self] in self?.pomodoroCoordinator.toggleWidget() })
    }

    func stopDictationForTermination() async {
        if settings.dictationEnabled { dictationCoordinator.prepareForTermination() }
        dictationAudioDucker.restoreImmediately()
        await dictationAudioDucker.waitForTransition()
        await dictationModels.stop()
    }

    /// Idempotent: both switches are tracked, and either one flipping re-runs the whole decision.
    func applyClipboardTextSearch() {
        guard settings.clipboardEnabled, settings.clipboardTextSearchEnabled else {
            clipboardStore.onItemsChanged = nil
            clipboardStore.onSearchResultsChanged = nil
            clipboardStore.setTextSearchEnabled(false)
            clipboardTextIndexer?.stop()
            return
        }
        guard clipboardStore.setTextSearchEnabled(true) else {
            showMessage(
                String(localized: "Couldn't enable text recognition for clipboard history."),
                tone: .danger)
            return
        }
        clipboardStore.setTextSearchActive(palette.isVisible)
        // Kept across a disable: the indexer reschedules itself once a cancelled run winds down.
        let indexer =
            clipboardTextIndexer
            ?? ClipboardTextIndexer(store: clipboardStore, canRun: { ClipboardTextIndexer.isSystemIdle })
        clipboardTextIndexer = indexer
        clipboardStore.onItemsChanged = { [weak indexer] in indexer?.schedule() }
        clipboardStore.onSearchResultsChanged = { [weak self] query, previous, current in
            self?.clipboardCoordinator.followSearchResults(query: query, previous: previous, current: current)
        }
        indexer.start()
    }

    func relaunch() {
        guard !relaunchRequested else { return }
        relaunchRequested = true
        // AppKit's termination loop must start outside a Swift task or dispatch callback.
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
    }

    func prepareForTermination() {
        todayCoordinator.close()
        portCoordinator.close()
        finderCoordinator.stop()
        finderFiles.stop()
        finderInspect.close()
        fileBatchCoordinator.stop()
        localTransferCoordinator.stop()
        workflowsCoordinator.close()
        pomodoroStore.stop()
        if settings.dictationEnabled { dictationCoordinator.prepareForTermination() }
        settingsFile?.flush()
        clipboardTextIndexer?.stop()
        // HID remaps first: they outlive the process.
        hyperKey.prepareForTermination()
        dictationKey.prepareForTermination()
        windowLayoutCoordinator.prepareForTermination()
        roomCoordinator.prepareForTermination()
        inputSourceSwitcher.endSession()
        utilityCoordinator.close()
        currencyRates.stop()
        translationCoordinator.close()
        textInjector.prepareForTermination()
        snippetListener.stop()
        snippetsStore.stop()
        aiChats.reset()
        planUsageCoordinator.stop()
        chatGPTSubscription.stop()
        mcpOAuth.stop()
        mcp.stop()
        installedAI.stop()
        if relaunchRequested { RelaunchRunner.relaunchAfterExit(Bundle.main.bundleURL) }
    }

    /// Only the tool whose own path or variables changed is checked again; the rest keep running.
    private func applyInstalledLaunches() {
        let revisions = aiSettings.launchRevisions
        let enabled = installedAIEnabledKinds
        for kind in InstalledAIKind.allCases where appliedLaunchRevisions[kind] != revisions[kind] {
            guard enabled.contains(kind) else { continue }
            if kind == .codex {
                chatGPTSubscription.stop()
                chatGPTSubscription.refresh()
            } else {
                installedAI.refresh(kind: kind)
            }
        }
        appliedLaunchRevisions = revisions
    }

    @discardableResult
    func applyInstalledAILifecycle() -> Task<Void, Never> {
        let enabledKinds = installedAIEnabledKinds
        var tasks: [Task<Void, Never>] = []
        if enabledKinds.contains(.codex) {
            tasks.append(
                chatGPTSubscription.phase == .idle
                    ? chatGPTSubscription.refresh()
                    : chatGPTSubscription.currentRefreshTask())
        } else {
            chatGPTSubscription.stop()
        }
        tasks.append(installedAI.ensure(enabledKinds: enabledKinds))
        return Task { for task in tasks { await task.value } }
    }

    private var installedAIEnabledKinds: Set<InstalledAIKind> {
        if settings.aiEnabled || settings.quickActionsEnabled || translationSettingsVisible {
            return aiSettings.enabledInstalledProviders
        }
        guard let kind = translationModel?.source.installedKind else { return [] }
        var kinds: Set<InstalledAIKind> = [kind]
        if let inherited = aiSettings.defaultModel?.source.installedKind { kinds.insert(inherited) }
        return kinds.intersection(aiSettings.enabledInstalledProviders)
    }

    var translationModel: AIModelSelection? { translationSettings.model ?? aiSettings.defaultModel }

    var translationModelLabel: String? {
        guard let selection = translationModel else { return nil }
        let name: String
        switch selection.source {
        case .appleIntelligence: name = AppleIntelligence.title
        case .codex: name = chatGPTSubscription.models.first { $0.id == selection.model }?.name ?? selection.model
        case .claude, .grok, .openCode, .cursor:
            name = installedAI.models(for: selection.source)
                .first { $0.id == selection.model }?.name ?? selection.model
        case .api: name = selection.model
        }
        let effort = selection.effort ?? AIModelOption.withDefaultEffort(
            selection, settings: aiSettings, subscription: chatGPTSubscription, installedAI: installedAI).effort
        guard let effort else { return name }
        return name + " · " + ChatGPTSubscription.Effort(id: effort, detail: nil).title
    }

    func setTranslationSettingsVisible(_ visible: Bool) {
        translationSettingsVisible = visible
        if visible { aiSettings.resolveDefaultModel() }
        applyInstalledAILifecycle()
    }

    func prepareTranslationAI() -> Task<Void, Never>? {
        repairTranslationModel()
        aiSettings.resolveDefaultModel()
        guard translationModel?.source.installedKind != nil else { return nil }
        return applyInstalledAILifecycle()
    }

    func translationProvider() throws -> any AIProvider {
        reconcileInstalledTranslationModels()
        guard let selection = translationModel else {
            throw AIProviderError.unavailable(String(localized: "No AI provider configured"))
        }
        return try AIProviderFactory.make(
            selection: selection, settings: aiSettings, subscription: chatGPTSubscription,
            installedAI: installedAI, guardrails: .permissiveContentTransformations)
    }

    private func repairTranslationModel() {
        translationSettings.repairAPIModel(against: aiSettings.connections)
        guard let model = translationSettings.model, let kind = model.source.installedKind else { return }
        guard aiSettings.enabledInstalledProviders.contains(kind) else {
            translationSettings.model = nil
            return
        }

        let replacement: AIModelSelection
        if kind == .codex {
            if chatGPTSubscription.phase == .signedOut || chatGPTSubscription.phase.isUnavailable {
                translationSettings.model = nil
                return
            }
            let models = chatGPTSubscription.models
            guard let choice = models.first(where: { $0.id == model.model })
                ?? models.first(where: \.isDefault) ?? models.first
            else { return }
            replacement = .codex(
                model: choice.id, effort: choice.resolvedEffort(choice.id == model.model ? model.effort : nil))
        } else {
            let status = installedAI.status(for: kind)
            if status.phase == .signInRequired || status.phase == .notInstalled {
                translationSettings.model = nil
                return
            }
            guard let choice = status.models.first(where: { $0.id == model.model }) ?? status.models.first
            else { return }
            replacement = kind.selection(
                model: choice.id, effort: choice.resolvedEffort(choice.id == model.model ? model.effort : nil))
        }
        if replacement != model { translationSettings.model = replacement }
    }

    private func observeTranslationModels() {
        track(aiSettings, {
            _ = $0.connections
            _ = $0.defaultModel
            _ = $0.enabledInstalledProviders
        }, reproject: { $0.refreshTranslationModels() })
        track(translationSettings, { _ = $0.model }, reproject: { $0.refreshTranslationModels() })
        track(chatGPTSubscription, {
            _ = $0.phase
            _ = $0.models
        }, reproject: { $0.reconcileInstalledTranslationModels() })
        track(installedAI, { _ = $0.statuses }, reproject: { $0.reconcileInstalledTranslationModels() })
    }

    private func refreshTranslationModels() {
        reconcileInstalledTranslationModels()
        applyInstalledAILifecycle()
    }

    private func reconcileInstalledTranslationModels() {
        aiSettings.reconcile(subscription: chatGPTSubscription, installedAI: installedAI)
        repairTranslationModel()
    }

    /// Permissive guardrails: the text transformed is the reader's own, which `.default` refuses.
    func quickActionProvider(for action: QuickAction) throws -> any AIProvider {
        quickActionSettings.repairModel(
            against: aiSettings.connections, fallback: aiSettings.defaultModel)
        guard let selection = quickActionSettings.model(for: action) ?? aiSettings.defaultModel
        else {
            throw AIProviderError.unavailable(
                String(localized: "Choose a model in Settings \u{2192} Quick Actions."))
        }
        return try AIProviderFactory.make(
            selection: selection, settings: aiSettings, subscription: chatGPTSubscription,
            installedAI: installedAI,
            guardrails: .permissiveContentTransformations)
    }

    // MARK: - Feature switches

    private func observeFeatureSwitches() {
        track({ _ = $0.remoteSyncConfig }, reproject: { $0.remoteSync.configure($0.settings.remoteSyncConfig) })
        track(notesStore, { _ = $0.notesDirectory }, reproject: {
            $0.remoteSync.configure($0.settings.remoteSyncConfig, restart: true)
        })
        track(
            {
                _ = $0.windowManagementEnabled
                _ = $0.windowManagementShowInLauncher
            },
            reproject: {
                $0.applyWindowCommandsPresence()
                $0.customWindowSizeCoordinator.applyCustomWindowSizesPresence()
            })
        track(
            {
                _ = $0.windowManagementEnabled
                _ = $0.windowLayoutsShowInLauncher
            }, reproject: { $0.windowLayoutCoordinator.applyWindowLayoutsPresence() })
        track(
            {
                _ = $0.windowManagementEnabled
                _ = $0.windowRoomsShowInLauncher
            }, reproject: { $0.roomCoordinator.applyEnabled() })
        track(
            {
                _ = $0.customCommandsEnabled
                _ = $0.customCommandsShowInLauncher
            }, reproject: { $0.customCommandCoordinator.applyCustomCommandsPresence() })
        track(
            {
                _ = $0.quicklinksEnabled
                _ = $0.quicklinksShowInLauncher
            }, reproject: { $0.quicklinkCoordinator.applyQuicklinksPresence() })
        track(
            { _ = $0.appleShortcutsEnabled },
            reproject: { $0.appleShortcutCoordinator.applyPresence() })
        track(
            { _ = $0.clipboardEnabled }, reproject: { $0.clipboardCoordinator.applyEnabled() })
        track(
            { _ = $0.clipboardTextSearchEnabled }, reproject: { $0.applyClipboardTextSearch() })
        track({ _ = $0.mixedSearch }, reproject: { $0.paletteCoordinator.refreshFileSearch() })
        track({ _ = $0.fileSearchEnabled }, reproject: { $0.fileSearchCoordinator.applyEnabled() })
        track(
            { _ = $0.fileSearchShowInLauncher },
            reproject: { $0.fileSearchCoordinator.applyLauncherFiles() })
        // Two features, one switch: each coordinator gates only its own command and mode.
        track(
            { _ = $0.navigationEnabled },
            reproject: {
                $0.windowSwitchCoordinator.applyEnabled()
                $0.menuSearchCoordinator.applyEnabled()
            })
        track({ _ = $0.notesEnabled }, reproject: { $0.notesCoordinator.applyEnabled() })
        track({ _ = $0.pomodoroEnabled }, reproject: { $0.pomodoroCoordinator.applyEnabled() })
        track({ _ = $0.pomodoroConfiguration }, reproject: { $0.pomodoroCoordinator.applySettings() })
        track({ _ = $0.aiEnabled }) {
            $0.aiChatCoordinator.applyEnabled()
            $0.planUsageCoordinator.applyEnabled()
        }
        track(
            aiSettings, { _ = $0.usageMenuBarEnabled },
            reproject: { $0.planUsageCoordinator.applyEnabled() })
        track(
            { _ = $0.dictationIdleRelease },
            reproject: {
                $0.dictationModels.setIdleRelease($0.settings.dictationIdleRelease)
            })
        track(
            {
                _ = $0.dictationEnabled
                _ = $0.dictationMode
            },
            reproject: {
                $0.hotKeys.dictationHoldToTalk = $0.settings.dictationMode == .pushToTalk
                $0.hotKeys.dictationEnabled = $0.settings.dictationEnabled
            })
        track(
            {
                _ = $0.aiEnabled
                _ = $0.mcpEnabled
            }, reproject: { $0.mcpCoordinator.applyEnabled() })
        track(
            { _ = $0.quickActionsEnabled },
            reproject: { $0.quickActionCoordinator.applyEnabled() })
        track({ _ = $0.calendarEnabled }, reproject: { $0.calendarCoordinator.applyEnabled() })
        track(
            {
                _ = $0.calendarShowInLauncher
                _ = $0.calendarLauncherLimit
            }, reproject: { $0.calendarCoordinator.publishEntries() })
        track(
            { _ = $0.calendarSpan },
            reproject: { $0.calendarCoordinator.applySpan() })
        track(
            {
                _ = $0.autoJoinMeetings
                _ = $0.menuBarEvents
                _ = $0.calendarMenuBarDisplay
                _ = $0.menuBarLinkedEventsOnly
                _ = $0.hideCurrentEvent
            }, reproject: { $0.calendarCoordinator.applyClock() })
        track(
            {
                _ = $0.fileSearchScopes
                _ = $0.fileSearchIncludesHiddenFiles
                _ = $0.fileSearchIgnorePatterns
                _ = $0.fileSearchRemovedDefaultPatterns
            }, reproject: { $0.fileSearchCoordinator.applyPolicy() })
        track({ _ = $0.snippetsEnabled }, reproject: { $0.snippetCoordinator.applySnippetsEnabled() })
        // Not a feature switch, but the same re-projection: a combo has the chord's ⇧ bit baked in.
        track({ _ = $0.hyperKeyIncludesShift }, reproject: { $0.applyHyperChord() })
        track(
            { _ = $0.snippetsShowInLauncher },
            reproject: { $0.snippetCoordinator.applySnippetsLauncherPresence() })
        track({ _ = $0.appearance }, reproject: { $0.applyAppearance() })
        track({ _ = $0.animationsEnabled }, reproject: { $0.applyMotion() })
        track({ _ = $0.iconStyle }, reproject: { $0.applyIconStyle() })
        track({ _ = $0.language }, reproject: { $0.offerLanguageRelaunch() })
        track({ _ = $0.interfaceSize }, reproject: { $0.windowController.applyInterfaceSize() })
        // Settings panes did these on change; settings.json can change them with no pane open.
        track(
            { _ = $0.clipboardRetention },
            reproject: { $0.clipboardCoordinator.applyRetention($0.settings.clipboardRetention) })
        track(aiSettings, { _ = $0.retention }, reproject: { $0.aiChatCoordinator.applyRetention() })
        track(aiSettings, { _ = $0.launchRevisions }, reproject: { $0.applyInstalledLaunches() })
        track(
            { _ = $0.extensionsShowInLauncher },
            reproject: { $0.extensionCoordinator.applyExtensionsLauncherPresence() })
        track({ _ = $0.snippetsFolder }, reproject: { $0.applySnippetsFolder() })
        track({ _ = $0.notesFolder }, reproject: { $0.applyNotesFolder() })
        trackChatRoute()
    }

    /// `.system` resolves to `nil`, so AppKit follows macOS with nothing polling.
    private func applyAppearance() {
        NSApp.appearance = settings.appearance.nsAppearance
    }

    /// A built panel keeps the behaviour it was made with, so the live ones are re-pointed.
    private func applyMotion() {
        Motion.isEnabled = settings.animationsEnabled
        for case let panel as any AnimatedPanel in NSApp.windows {
            panel.followMotion()
        }
    }

    private func applyIconStyle() {
        IconCache.style.tilesFollowSystem = settings.iconStyle == .system
    }

    private var isLanguagePending: Bool { settings.language.rawValue != launchLocalization }

    private func offerLanguageRelaunch() {
        guard isLanguagePending else { return }
        Task {
            guard
                await confirm(
                    title: String(localized: "Relaunch Tinycast?"),
                    message: String(localized: "The new language applies after Tinycast relaunches."),
                    symbol: "globe", confirmTitle: String(localized: "Relaunch"), tone: .neutral,
                    confirmRole: .standard, dismissTitle: String(localized: "Later")),
                isLanguagePending
            else { return }
            relaunch()
        }
    }

    /// IconCache is told here, not from `applyAppearance()`, which never fires under `.system`.
    private func observeEffectiveAppearance() {
        // Synchronous on main, so no row can cache a tile under the outgoing appearance's key.
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.initial]) { app, _ in
            MainActor.assumeIsolated { IconCache.setDarkSurface(app.effectiveAppearance.isDark) }
        }
    }

    private func track(
        _ reads: @escaping @Sendable @MainActor (AppSettings) -> Void,
        reproject: @escaping @Sendable @MainActor (AppCore) -> Void
    ) {
        track(settings, reads, reproject: reproject)
    }

    /// Fires synchronously on main before the write lands, so the task re-arms and re-reads.
    private func track<Store: AnyObject & Sendable>(
        _ store: Store,
        _ reads: @escaping @Sendable @MainActor (Store) -> Void,
        reproject: @escaping @Sendable @MainActor (AppCore) -> Void
    ) {
        withObservationTracking {
            reads(store)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.track(store, reads, reproject: reproject)
                reproject(self)
            }
        }
    }

    /// Re-arms on whatever `allowsHotKeyAction` read: feature switches, visibility, dictation.
    private func trackHotKeyAllowance() {
        withObservationTracking {
            hotKeys.applyAllowance()
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackHotKeyAllowance() }
        }
    }

    /// A chat route that runs its own MCP client decides which servers Tinycast runs itself.
    private func trackChatRoute() {
        let runsOwnTools = withObservationTracking {
            aiChatCoordinator.everyChatRunsItsOwnTools
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackChatRoute() }
        }
        // Re-read on every streaming flush, so only a changed verdict reaches the servers.
        defer { chatsRunTheirOwnTools = runsOwnTools }
        guard let previous = chatsRunTheirOwnTools, previous != runsOwnTools else { return }
        mcpCoordinator.applyEnabled()
    }

    /// Without a Hyper key the chord means nothing, so a literal ⌃⌥⌘ combo is left as recorded.
    private func applyHyperChord() {
        guard settings.hyperKey != .none else { return }
        hotKeys.retargetHyperBindings(includesShift: settings.hyperKeyIncludesShift)
    }

    private func applySnippetsFolder() {
        let repository = Self.snippetsRepository(for: settings)
        Task { await snippetsStore.relocate(to: repository) }
    }

    private func applyNotesFolder() {
        let repository = Self.notesRepository(for: settings)
        Task { await notesStore.relocate(to: repository) }
    }

    private static func snippetsRepository(for settings: AppSettings) -> SnippetRepository {
        SnippetRepository(
            snippetsDirectory: AppPaths.contentFolder(settings.snippetsFolder, named: "Snippets"))
    }

    private static func notesRepository(for settings: AppSettings) -> NotesRepository {
        NotesRepository(notesDirectory: AppPaths.contentFolder(settings.notesFolder, named: "Notes"))
    }

    private func applyWindowCommandsPresence() {
        let visible = settings.windowManagementEnabled && settings.windowManagementShowInLauncher
        appIndex.setWindowCommandsVisible(visible)
    }

    // MARK: - Settings file

    /// Mirrors settings into settings.json from now on; `importing` applies the file's own first.
    func startSettingsFile(importing: Bool) {
        guard settingsFile == nil else { return }
        let shortcuts = HotKeySettingsFile(hotKeys: hotKeys)
        let launcher = LauncherSettingsFile(
            appIndex: appIndex, aliases: aliases, visibility: visibility, shortcuts: shortcuts)
        let file = SettingsFileRepository(
            fileURL: AppPaths.settingsFile(),
            bindings: SettingsFileSchema.bindings(
                settings: settings, ai: aiSettings, quickActions: quickActionSettings,
                translation: translationSettings, shortcuts: shortcuts, launcher: launcher,
                windowManagement: WindowManagementSettingsFile(
                    sizes: customWindowSizes, layouts: windowLayouts, rooms: rooms, aliases: aliases,
                    shortcuts: shortcuts)),
            commit: shortcuts.commit)
        file.onIssues = { [weak self] issues in self?.reportSettingsFileIssues(issues) }
        settingsFile = file
        launcherSettingsFile = launcher
        settings.settingsFileEnabled = true
        file.start(importing: importing)
    }

    /// Stops the mirror; the file stays on disk as last written.
    func stopSettingsFile() {
        settingsFile?.flush()
        settingsFile = nil
        launcherSettingsFile = nil
        settings.settingsFileEnabled = false
    }

    private func reportSettingsFileIssues(_ issues: [SettingsFileIssue]) {
        guard let summary = SettingsFileIssue.summary(issues) else { return }
        showMessage(summary, tone: .danger)
    }

    // MARK: - Interruption

    var canInterruptUser: Bool {
        !textInjector.isDelivering && extensions.running == nil && !uninstall.isTrashing
            && hotKeys.recordingAction == nil && !isShowingDialog && !paletteCoordinator.isVisible
    }

    // MARK: - Dialogs, routed here so `dialogs` stays the single owner

    func showNotice(title: String, message: String, symbol: String, tone: DialogTone) async {
        await dialogs.notice(title: title, message: message, symbol: symbol, tone: tone)
    }

    /// `tone` styles the glyph, `confirmRole` the button; separate on purpose.
    func confirm(
        title: String, message: String?, symbol: String?, confirmTitle: String,
        tone: DialogTone = .danger, confirmRole: DialogAction.Role = .destructive,
        dismissTitle: String = String(localized: "Cancel")
    ) async -> Bool {
        await dialogs.confirm(
            title: title, message: message, symbol: symbol, tone: tone, confirmTitle: confirmTitle,
            confirmRole: confirmRole, dismissTitle: dismissTitle)
    }

    /// A question with more than two answers; the returned index is into `options`.
    func choose(
        title: String, message: String?, symbol: String?, options: [DialogAction],
        defaultIndex: Int, tone: DialogTone = .neutral
    ) async -> Int {
        await dialogs.choose(
            title: title, message: message, symbol: symbol, tone: tone, options: options,
            defaultIndex: defaultIndex)
    }

    /// A failure with one usable second option; `true` when the user takes it.
    func reportFailure(
        title: String, message: String, symbol: String, recovery: String?
    ) async
        -> Bool
    {
        await dialogs.reportFailure(
            title: title, message: message, symbol: symbol, recovery: recovery)
    }

    /// The transient success/info pill, so `messageHUD` stays single-owned alongside `dialogs`.
    func showMessage(_ message: String, tone: DialogTone = .success) {
        messageHUD.show(message: message, tone: tone)
    }

    /// The same pill with a spinner, for work the reader started and cannot otherwise see running.
    func showProgress(_ message: String, onCancel: (() -> Void)? = nil) {
        messageHUD.showProgress(message: message, onCancel: onCancel)
    }

    func hideProgress() {
        messageHUD.dismissProgress()
    }

    func pickVolume(current: Float32) async -> Float32? {
        await dialogs.pickVolume(current: current)
    }

    func fillSnippetArguments(
        snippetName: String, arguments: [SnippetTemplateEngine.MissingArgument]
    ) async -> [String: String]? {
        await dialogs.fillSnippetArguments(snippetName: snippetName, arguments: arguments)
    }

    func editClipboardText(_ text: String) async -> String? {
        await dialogs.editClipboardText(text)
    }
}
