import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:ui' show AppExitType;

import 'package:apollo/agent/data/shared_preferences_agent_name_repository.dart';
import 'package:apollo/agent/presentation/agent_name_controller.dart';
import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/app.dart';
import 'package:apollo/appearance/data/shared_preferences_appearance_repository.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/data/shared_preferences_assistant_bubble.dart';
import 'package:apollo/assistant/data/shared_preferences_assistant_preferences.dart';
import 'package:apollo/assistant/data/shared_preferences_assistant_switch.dart';
import 'package:apollo/assistant/data/shared_preferences_assistant_view.dart';
import 'package:apollo/assistant/data/shared_preferences_auto_dismiss.dart';
import 'package:apollo/assistant/data/shared_preferences_chat_shelf.dart';
import 'package:apollo/assistant/data/shared_preferences_live_introduction.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/assistant/presentation/assistant_settings_screen.dart';
import 'package:apollo/assistant/presentation/assistant_surface.dart';
import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/assistant/presentation/assistant_window.dart';
import 'package:apollo/assistant/presentation/auto_dismiss_controller.dart';
import 'package:apollo/assistant/presentation/beside_pip.dart';
import 'package:apollo/assistant/presentation/drop_target_view.dart';
import 'package:apollo/assistant/presentation/message_window.dart';
import 'package:apollo/assistant/presentation/pip_picture.dart';
import 'package:apollo/assistant/presentation/pip_view.dart';
import 'package:apollo/assistant_parts.dart';
import 'package:apollo/chat/data/copied_files.dart';
import 'package:apollo/chat/data/drift_chat_local_store.dart';
import 'package:apollo/chat/data/drift_conversation_repository.dart';
import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/data/drift_outbox_repository.dart';
import 'package:apollo/chat/data/file_attachment_store.dart';
import 'package:apollo/chat/data/native_attachment_files.dart';
import 'package:apollo/chat/data/native_background_sending.dart';
import 'package:apollo/chat/data/native_chat_connectivity.dart';
import 'package:apollo/chat/data/native_voice_playback.dart';
import 'package:apollo/chat/data/native_voice_recorder.dart';
import 'package:apollo/chat/data/random_chat_id_generator.dart';
import 'package:apollo/chat/data/rpc_chat_gateway_client.dart';
import 'package:apollo/chat/data/shared_content_receiver.dart';
import 'package:apollo/chat/domain/attachment_cache.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:apollo/chat/presentation/attachments/attachment_scope.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:apollo/config/data/developer_log_sink.dart';
import 'package:apollo/config/data/file_log.dart';
import 'package:apollo/config/data/uncaught_errors.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/presentation/copy_logs_button.dart';
import 'package:apollo/desktop/data/app_window_views.dart';
import 'package:apollo/desktop/data/mac_computer_state.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/presentation/app_windows.dart';
import 'package:apollo/desktop/presentation/assistant_entrances.dart';
import 'package:apollo/desktop/presentation/desktop_assistant_section.dart';
import 'package:apollo/desktop/presentation/keyless_window.dart';
import 'package:apollo/desktop/presentation/reduced_motion.dart';
import 'package:apollo/desktop/presentation/window_view.dart';
import 'package:apollo/live/data/chat_gpt_voice_call.dart';
import 'package:apollo/live/data/hermes_live_chat.dart';
import 'package:apollo/live/data/rpc_call_starter.dart';
import 'package:apollo/live/data/rpc_live_setup.dart';
import 'package:apollo/live/data/rpc_telling_judge.dart';
import 'package:apollo/live/data/shared_preferences_live_preferences.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/notifications/data/android_notifications.dart';
import 'package:apollo/notifications/data/android_push_handler.dart';
import 'package:apollo/notifications/data/approval_response.dart';
import 'package:apollo/notifications/data/firebase_push_messaging.dart';
import 'package:apollo/notifications/data/mac_notifications.dart';
import 'package:apollo/notifications/data/push_consent.dart';
import 'package:apollo/notifications/data/rpc_push_revocation.dart';
import 'package:apollo/notifications/domain/local_notifications.dart';
import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_installation.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/notifications/domain/push_service.dart';
import 'package:apollo/overlay/data/android_bubbles.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/pairing/data/android_local_network.dart';
import 'package:apollo/pairing/data/platform_device_name_provider.dart';
import 'package:apollo/pairing/data/rpc_pairing_gateway_connector.dart';
import 'package:apollo/pairing/data/secure_storage_credential_repository.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_service.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/pilot/data/rpc_pilot_starter.dart';
import 'package:apollo/pilot/data/skydive_call.dart';
import 'package:apollo/pilot/presentation/ink_view.dart';
import 'package:apollo/pilot/presentation/pilot_windows.dart';
import 'package:apollo/rpc/data/isolate_gateway_connector.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/data/noise_gateway_connector.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/shared/crypto/background_sha256.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';
import 'package:apollo/shared/current_device_platform.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:apollo/shared/native/open_side.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:apollo/updates/data/github_desktop_releases.dart';
import 'package:apollo/updates/data/native_updates.dart';
import 'package:apollo/updates/data/shared_preferences_update_store.dart';
import 'package:apollo/updates/domain/desktop_updates.dart';
import 'package:apollo/updates/domain/update_platform.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

Stream<LicenseEntry> _androidLicenses() async* {
  final data = await rootBundle.loadString(
    'android_licenses.json',
    cache: false,
  );
  final notices = jsonDecode(data) as Map<String, dynamic>;
  for (final entry in notices.entries) {
    final packages = (entry.value as List<dynamic>).cast<String>();
    yield LicenseEntryWithLineBreaks(packages, entry.key);
  }
}

void _logStart(AppLogger logger, AppConfig config) => logger
  ..info(
    'Starting ${config.appName} (${config.appId}) '
    'in ${config.environment.name} environment',
    tag: 'bootstrap',
  )
  ..debug(
    'Debug logging enabled (cleartextRelay=${config.allowCleartextRelay})',
    tag: 'bootstrap',
  );

Future<PairingController> _loadPairing(
  AppConfig config,
  GatewayConnectionService connections,
  Sha256Digest sha256,
) async {
  final previewGroup = defaultTargetPlatform == TargetPlatform.iOS
      ? await const MethodChannel('apollo/preview-keychain')
            .invokeMethod<String>('accessGroup')
      : null;
  final controller = PairingController(
    service: PairingService(
      credentialRepository: SecureStorageCredentialRepository(
        storage: FlutterSecureStorage(
          mOptions: MacOsOptions(
            accountName: config.appId,
            usesDataProtectionKeychain: false,
          ),
          iOptions: const IOSOptions(
            accessibility: KeychainAccessibility.unlocked_this_device,
          ),
        ),
        previewGroup: previewGroup,
      ),
      gatewayConnector: RpcPairingGatewayConnector(
        connectionService: connections,
      ),
      sha256: sha256,
      deviceNameProvider: const PlatformDeviceNameProvider(),
      allowCleartextRelay: config.allowCleartextRelay,
      localNetwork: defaultTargetPlatform == TargetPlatform.android
          ? const AndroidLocalNetwork(MethodChannel('apollo/local-network'))
          : null,
    ),
  );
  await controller.load();
  return controller;
}

/// Leaves the first frame alone. Null when the device can't receive pushes.
Future<PushService?> _startPush({
  required PairedGateway? gateway,
  required ChatGatewayClient client,
  required ChatService chat,
  required GatewayConnectionService connections,
  required SharedPreferencesAsync preferences,
  required Sha256Digest sha256,
}) async {
  await WidgetsBinding.instance.endOfFrame;
  final android = defaultTargetPlatform == TargetPlatform.android;
  final messaging = await FirebasePushMessaging.initialize(
    notifications: android
        ? AndroidNotifications(
            FlutterLocalNotificationsPlugin(),
            preferences,
            onAction: receiveApprovalAction,
          )
        : null,
  );
  if (messaging == null) return null;
  if (android) FirebaseMessaging.onBackgroundMessage(receiveBackgroundPush);
  final random = Random.secure();
  final consent = PushConsent(preferences);
  try {
    final push = PushService(
      installation: PushInstallation(
        messaging: messaging,
        binding: PushBinding(sha256),
        state: await consent.load(),
        save: consent.save,
      ),
      client: client,
      chat: chat,
      unregister: RpcPushRevocation(connectionService: connections).unregister,
      newRequestId: () => newPushRequestId(random),
      now: _utcNow,
    );
    await push.restore(gateway);
    return push;
  } on MessagingUnavailable {
    return null;
  }
}

Future<LocalNotifications?> _startLocalNotifications({
  required PairedGateway? gateway,
  required ChatService chat,
  required SharedPreferencesAsync preferences,
  required Sha256Digest sha256,
  required bool Function() sheetFocused,
  required Future<void> Function() openWindow,
}) async {
  final center = MacNotifications(preferences);
  final service = LocalNotifications(
    center: center,
    chat: chat,
    sha256: sha256,
    sheetFocused: sheetFocused,
    openWindow: openWindow,
  );
  try {
    await center.initialize();
    await service.restore(gateway);
    return service;
  } on MessagingUnavailable {
    return null;
  }
}

DateTime _utcNow() => DateTime.now().toUtc();

/// Keeps a test with the real Skydive from using up the allowance, as only the
/// app can end it.
final _debugPilotLimit = Duration(
  seconds: min(
    const int.fromEnvironment('APOLLO_PILOT_SECONDS', defaultValue: 120),
    300,
  ),
);

/// The Mac starts this in an engine of its own.
@pragma('vm:entry-point')
Future<void> compileShaders() => runShaderCompiler();

Future<void> main() async {
  // Flutter pins the first registered license above the alphabetical list.
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('LICENSE');
    yield LicenseEntryWithLineBreaks(const ['Apollo'], text);
  });
  if (defaultTargetPlatform == TargetPlatform.macOS) {
    MacBinding();
  } else {
    WidgetsFlutterBinding.ensureInitialized();
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    LicenseRegistry.addLicense(_androidLicenses);
  }

  final environment = AppEnvironment.fromFlavor(appFlavor);
  final config = AppConfig.forEnvironment(
    environment,
    isReleaseMode: kReleaseMode,
  );
  final deviceLog = openDeviceLog();
  final logger = AppLogger(
    minimumLevel: config.minimumLogLevel,
    sink: FanOutLogSink([const DeveloperLogSink(), deviceLog]),
  );
  logUncaughtErrors(logger);
  _logStart(logger, config);

  final preferences = SharedPreferencesAsync();
  final appearanceController = AppearanceController(
    repository: SharedPreferencesAppearanceRepository(preferences: preferences),
  );

  final sha256 = CryptographySha256Digest();
  final gatewayConnectionService = GatewayConnectionService(
    connector: const IsolateGatewayConnector(webSocketGatewayConnector),
    rpcClientFactory: JsonRpcClientFactory(log: logger),
    log: logger,
  );
  final database = ApolloDatabase.open(
    databaseDirectory: isDesktop ? getApplicationSupportDirectory : null,
  );
  final gatewayClient = RpcChatGatewayClient(
    connectionService: gatewayConnectionService,
  );
  final android = defaultTargetPlatform == TargetPlatform.android;
  final attachmentStore = FileAttachmentStore(
    cacheDirectory: getApplicationCacheDirectory,
    now: _utcNow,
  );
  final idGenerator = RandomChatIdGenerator();
  final chatService = ChatService(
    conversations: DriftConversationRepository(database),
    messages: DriftMessageRepository(database, sha256: sha256),
    outbox: DriftOutboxRepository(database),
    localStore: DriftChatLocalStore(database),
    gatewayClient: gatewayClient,
    attachments: AttachmentCache(
      download: gatewayClient.downloadAttachment,
      sha256: sha256OfBytes,
      store: attachmentStore,
    ),
    idGenerator: idGenerator,
    now: _utcNow,
    startTimer: Timer.new,
    connectivity: NativeChatConnectivity(Connectivity()),
    backgroundSending: isDesktop
        ? null
        : const NativeBackgroundSending(MethodChannel('apollo/sending')),
  );
  final chatController = ChatController(service: chatService);
  final chatLists = chatController.loadLists();
  final sharedContentReceiver = isDesktop
      ? null
      : MethodChannelSharedContentReceiver(
          const MethodChannel('apollo/share'),
          publishDestinations: !android,
        );
  const bubbleChannel = MethodChannel('apollo/bubbles');
  final bubbles = android
      ? BubbleController(const AndroidBubbles(bubbleChannel))
      : null;
  final voiceDirectory = isDesktop
      ? getApplicationCacheDirectory
      : getTemporaryDirectory;
  if (android) unawaited(AudioPlayer.global.setAudioContext(voiceAudio));
  final VoicePlayback playback;
  if (defaultTargetPlatform == TargetPlatform.windows) {
    playback = WindowsVoicePlayback(createPlayer: AudioPlayer.new);
  } else {
    final native = NativeVoicePlayback(
      const MethodChannel('apollo/voice-waveform'),
      temporaryDirectory: voiceDirectory,
      createPlayer: AudioPlayer.new,
    );
    unawaited(native.clearInterruptedPlayback());
    playback = native;
  }
  AssistantController? assistantController;
  final windowContent = <AppWindow, WidgetBuilder>{};
  Future<Uint8List?> takeScreenshot() async {
    final assistant = assistantController;
    return assistant != null && assistant.isOpen
        ? await assistant.takeScreenshot()
        : await bubbleChannel.invokeMethod<Uint8List>('screenshot');
  }

  DesktopSheet? desktopSheet;
  final files = NativeAttachmentFiles(
    FilePickerPlatform.instance,
    camera: ImagePicker(),
    now: _utcNow,
    clearTemporaryFiles: !isDesktop,
    storage: isDesktop
        ? const DesktopDownloads(getDownloadsDirectory)
        : const MobileAttachmentStorage(
            MethodChannel('apollo/attachments'),
            getTemporaryDirectory,
          ),
    screenshot: takeScreenshot,
    onPickerVisibility: android
        ? (visible) => bubbleChannel.invokeMethod<void>('filePicker', visible)
        : (visible) async =>
              await desktopSheet?.setHasDialog(hasDialog: visible),
    copied: defaultTargetPlatform == TargetPlatform.macOS
        ? () => readCopiedFiles(const MethodChannel('apollo/clipboard'))
        : null,
  );

  final agent = AgentNameController(
    SharedPreferencesAgentNameRepository(
      android ? openAssistantFile() : preferences,
    ),
  );
  final microphone = Microphone();
  const window = MethodChannel('apollo/window');
  Future<void> openWindow() => window.invokeMethod('open');
  final assistantBubble = SharedPreferencesAssistantBubble();
  late final AppWindowViews? windows;
  final computer = defaultTargetPlatform == TargetPlatform.macOS
      ? MacComputerState(const MethodChannel('apollo/computer-state'))
      : null;
  final parts = assistantParts(
    preferences: preferences,
    microphone: microphone,
    pausePlayback: playback.pause,
    appName: config.appName,
    openWindow: openWindow,
    bubble: assistantBubble,
    agentName: () => agent.name,
    newId: idGenerator.nextClientMessageId,
    sheetPixelRatio: () =>
        windows?.open.value[AppWindow.sheet]?.devicePixelRatio ?? 1,
    computer: computer,
  );
  final shelf = parts == null
      ? null
      : ChatShelf.load(SharedPreferencesChatShelf(preferences), now: _utcNow);
  final (pairingController, _, _, _) = await (
    _loadPairing(config, gatewayConnectionService, sha256),
    appearanceController.load(),
    agent.load(),
    bubbles?.initialize() ?? Future<void>.value(),
  ).wait;
  if (pairingController.state is PairingReady) await chatLists;

  AssistantSettingsPorts? assistant;
  if (parts != null) {
    final AssistantParts(:platform, :androidControl, :headset) = parts;
    final assistantPreferences = SharedPreferencesAssistantPreferences(
      preferences,
    );
    final liveSettings = await LiveSettings.load(
      SharedPreferencesLivePreferences(openAssistantFile()),
    );
    String language() => PlatformDispatcher.instance.locale.toLanguageTag();
    Future<String?> timeZone() =>
        const MethodChannel('apollo/time-zone').invokeMethod<String>('name');
    final autoDismiss = await AutoDismissController.load(
      SharedPreferencesAutoDismiss(preferences),
    );
    assistantController = AssistantController(
      createChat: chatController.createView,
      platform: platform,
      preferences: assistantPreferences,
      isPaired: () => pairingController.state is PairingReady,
      shelf: await shelf!,
      lastView: await LastAssistantView.load(
        SharedPreferencesAssistantView(openAssistantFile()),
      ),
      appearance: appearanceController,
      androidControl: androidControl,
      autoDismiss: autoDismiss,
      startTimer: Timer.new,
      callKinds: parts.callKinds,
      live: AssistantLive(
        platform: platform,
        microphone: parts.microphone,
        headset: headset,
        openChat: (kind, conversationId) => HermesLiveChat.open(
          service: chatService,
          idGenerator: idGenerator,
          conversationId: conversationId,
          startTimer: Timer.new,
          describeStep: formatLiveActivityLabel,
          isTranscribed: kind.isTranscribed,
        ),
        createVoice: (kind, conversationId) => switch (kind) {
          CallKind.live => ChatGptVoiceCall(
            openLine: parts.openVoiceLine,
            starter: RpcCallStarter(
              () => gatewayClient.rpcClient,
              language: language,
              timeZone: timeZone,
              agentName: () => agent.name,
              conversationId: conversationId,
            ),
            voice: liveSettings.preferences.voice,
            startTimer: Timer.new,
            log: logger,
          ),
          CallKind.pilot => SkydiveCall(
            device: parts.pilotDevice,
            starter: RpcPilotStarter(
              () => gatewayClient.rpcClient,
              platform: currentDevicePlatform(),
              language: language,
              timeZone: timeZone,
              agentName: () => agent.name,
              conversationId: conversationId,
            ),
            newId: idGenerator.nextClientMessageId,
            startTimer: Timer.new,
            log: logger,
            timeLimit: kDebugMode ? _debugPilotLimit : null,
          ),
        },
        judge: RpcTellingJudge(() => gatewayClient.rpcClient),
        service: chatService,
        introduction: SharedPreferencesLiveIntroduction(preferences),
        settings: liveSettings,
        startTimer: Timer.new,
        now: DateTime.now,
        agentName: () => agent.name,
      ),
    );
    if (parts.desktop case final desktop?) {
      final sheet = desktopSheet = desktop.sheet;
      final pip = desktop.pip;
      Widget pictureIn(AppWindow window, {bool isCopy = false}) =>
          SizedBox.square(
            dimension: 2 * Pip.reach,
            child: PipPicture(
              player: pip.player,
              draw: pip.draw,
              repaint: pip.figure,
              window: window,
              shownIn: pip.handover.shownIn,
              leftIn: pip.handover.leftIn,
              isCopy: isCopy,
            ),
          );
      final controller = assistantController;
      final surface = AssistantSurface(
        assistant: controller,
        primary: chatController,
      );
      controller.addListener(surface.report);
      windowContent[AppWindow.sheet] = (_) => AssistantWindow(
        controller: controller,
        surface: surface,
        appearance: appearanceController,
        place: sheet.place,
        onMoved: sheet.showAt,
        onLeft: sheet.left,
        fileDrags: sheet.fileDrags,
        bubble: (
          lives: pictureIn(AppWindow.sheet),
          dragged: pictureIn(AppWindow.sheet, isCopy: true),
        ),
      );
      final callSide = desktop.callSide;
      windowContent[AppWindow.beside] = (_) => BesidePip(
        side: callSide.side,
        appearance: appearanceController,
        pause: touchPause,
        onChosen: callSide.choose,
        onAnswered: callSide.answer,
        onMoved: callSide.showAt,
      );
      windowContent[AppWindow.message] = (_) => MessageWindow(
        text: desktop.messages.text,
        appearance: appearanceController,
      );
      windowContent[AppWindow.ink] = (_) => KeylessWindow(
        appearance: appearanceController,
        child: InkView(pilot: desktop.pilot.pilot),
      );
      windowContent[AppWindow.pilotBanner] = (_) => PilotBannerWindow(
        screen: desktop.pilotScreen,
        appearance: appearanceController,
      );
      windowContent[AppWindow.pilotQuestion] = (_) => PilotQuestionWindow(
        screen: desktop.pilotScreen,
        appearance: appearanceController,
        pause: touchPause,
      );
      agent.addListener(pip.describe);
      windowContent[AppWindow.pip] = (_) => KeylessWindow(
        appearance: appearanceController,
        child: PipView(
          picture: pictureIn(AppWindow.pip),
          diameter: Pip.diameter,
          description: pip.description,
          onTap: pip.press,
          shownIn: pip.handover.shownIn,
          onPointer: pip.onPointer,
        ),
      );
      windowContent[AppWindow.dropTarget] = (_) =>
          DropTargetView(look: pip.dropTarget.look);
    }
    await assistantController.initialize();
    DesktopAssistantPorts? desktopAssistant;
    if (parts.desktop case final desktop?) {
      final assistantSwitch = await AssistantSwitchController.load(
        SharedPreferencesAssistantSwitch(preferences),
      );
      void followSwitch() => desktop.pip.turn(on: assistantSwitch.isOn);
      assistantSwitch.addListener(followSwitch);
      followSwitch();
      await desktop.shortcut.load();
      final controller = assistantController;
      desktop.onDeparture(controller.hangUpLive);
      final call = ValueNotifier<CallKind?>(null);
      controller.addListener(
        () => call.value = controller.isLive ? controller.callKind : null,
      );
      AssistantEntrances(
        assistant: assistantSwitch,
        icon: desktop.statusIcon,
        shortcut: desktop.shortcut,
        call: call,
        hangUp: () async => controller.hangUpLive(),
        openAssistant: controller.openSheet,
        toggleAssistant: desktop.sheet.toggle,
        openApp: openWindow,
        quit: () =>
            ServicesBinding.instance.exitApplication(AppExitType.cancelable),
        stopAssistant: controller.turnOff,
      );
      desktopAssistant = (
        assistant: assistantSwitch,
        shortcut: desktop.shortcut,
        loginItem: desktop.loginItem,
      );
    }
    assistant = (
      platform: platform,
      preferences: assistantPreferences,
      bubble: assistantBubble,
      autoDismiss: autoDismiss,
      live: (
        settings: liveSettings,
        setup: RpcLiveSetup(() => gatewayClient.rpcClient),
        headset: headset,
      ),
      androidControl: androidControl,
      desktop: desktopAssistant,
    );
  }

  Future<bool> launch(Uri uri) async {
    if (assistantController != null && assistantController.isOpen) {
      return await assistantController.openLink(uri);
    }
    if (bubbles != null && bubbles.expanded) {
      final opened = await bubbleChannel.invokeMethod<bool>(
        'openLink',
        uri.toString(),
      );
      if (opened != null) return opened;
    }
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  UpdatePlatform? updates;
  if (config.isProd &&
      (android || defaultTargetPlatform == TargetPlatform.macOS)) {
    updates = const NativeUpdates(MethodChannel('apollo/updates'));
  } else if (config.isProd && defaultTargetPlatform == TargetPlatform.windows) {
    final releases = GitHubDesktopReleases(
      createClient: http.Client.new,
      cacheDirectory: getApplicationCacheDirectory,
      launch: launch,
    );
    updates = DesktopUpdates(
      installedVersion: () async =>
          (await window.invokeMethod<String>('appVersion'))!,
      store: SharedPreferencesUpdateStore(preferences),
      latestRelease: releases.latest,
      packages: releases,
      now: DateTime.now,
    );
  }

  windows =
      defaultTargetPlatform == TargetPlatform.macOS ||
          (isDesktop && parts != null)
      ? (AppWindowViews(
          const MethodChannel('apollo/windows'),
          find: PlatformDispatcher.instance.view,
        )..start())
      : null;
  final app = ApolloApp(
    config: config,
    appearanceController: appearanceController,
    windowBuilder: isDesktop ? desktopTitleBar(window) : null,
    pairingController: pairingController,
    chatController: chatController,
    sharedContentReceiver: sharedContentReceiver,
    notifications: switch (defaultTargetPlatform) {
      TargetPlatform.macOS when parts?.desktop != null =>
        _startLocalNotifications(
          gateway: pairingController.currentGateway,
          chat: chatService,
          preferences: preferences,
          sha256: sha256,
          sheetFocused: () =>
              windows!.states[AppWindow.sheet]!.value?.hasFocus ?? false,
          openWindow: openWindow,
        ),
      _ when isDesktop => null,
      _ => _startPush(
        gateway: pairingController.currentGateway,
        client: gatewayClient,
        chat: chatService,
        connections: gatewayConnectionService,
        preferences: preferences,
        sha256: sha256,
      ),
    },
    bubbles: bubbles,
    assistant: assistant,
    assistantController: assistantController,
    updates: updates,
  );

  final allWindows = windows == null
      ? app
      : AppWindows(
          open: windows.open,
          states: windows.states,
          content: windowContent,
          child: app,
        );
  final root = AttachmentScope(
    files: files,
    openPdf: files.openPdf,
    download: chatController.downloadAttachment,
    videos: VideoFiles(
      open: (file, progress) => attachmentStore.video(
        file,
        gatewayClient.downloadAttachment,
        progress,
      ),
      save: files.saveVideo,
      poster: attachmentStore.poster,
      remember: attachmentStore.rememberPoster,
      temporaryDirectory: getTemporaryDirectory,
    ),
    playback: playback,
    recorder: NativeVoiceRecorder(
      microphone: microphone,
      pausePlayback: playback.pause,
      now: _utcNow,
      temporaryDirectory: voiceDirectory,
      createRecorder: AudioRecorder.new,
      onMicrophoneUse: android
          ? (active) => bubbleChannel.invokeMethod<void>('microphone', active)
          : null,
    ),
    child: ExternalLinks(
      launch: launch,
      child: PhysicalKeyboardScope(
        connected: android
            ? watchPhysicalKeyboard(const EventChannel('apollo/keyboard'))
            : null,
        child: LogScope(
          history: deviceLog,
          device:
              '${config.appName} on ${Platform.operatingSystem} '
              '${Platform.operatingSystemVersion}',
          child: AgentNameScope(
            notifier: agent,
            child: computer == null
                ? allWindows
                : ReducedMotion(computer: computer, child: allWindows),
          ),
        ),
      ),
    ),
  );
  if (parts?.desktop == null) return runApp(root);
  runWidget(
    WindowView(view: PlatformDispatcher.instance.implicitView!, child: root),
  );
}
