import Testing
@testable import Benkei2
import Carbon
import Foundation

struct Benkei2Tests {

    // MARK: - ヘルパー

    enum KeyEvent {
        case press(Int)
        case release(Int)
    }

    /// アプリバンドル同梱の Naginata.yaml を読み込む（本番と同じ設定でテストする）
    static func loadNaginata() throws -> Naginata {
        let bundle = Bundle(for: Naginata.self)
        let path = try #require(bundle.path(forResource: "Naginata", ofType: "yaml"),
                                "Naginata.yaml がアプリバンドルに同梱されていない")
        return try #require(Naginata(filePath: path), "Naginata.yaml を読み込めない")
    }

    /// キーイベント列を流し込み、出力されたコマンドを連結して返す
    func emit(_ ng: Naginata, _ events: [KeyEvent]) -> [[String: String]] {
        var output: [[String: String]] = []
        for event in events {
            switch event {
            case .press(let kc):
                output += ng.ngPress(kc: kc)
            case .release(let kc):
                output += ng.ngRelease(kc: kc)
            }
        }
        return output
    }

    /// 単打（押して離す）
    func tap(_ ng: Naginata, _ kc: Int) -> [[String: String]] {
        return emit(ng, [.press(kc), .release(kc)])
    }

    /// 同時押し（順に押して、逆順に離す）
    func chord(_ ng: Naginata, _ kcs: [Int]) -> [[String: String]] {
        return emit(ng, kcs.map { KeyEvent.press($0) } + kcs.reversed().map { KeyEvent.release($0) })
    }

    // MARK: - 設定ファイル

    @Test func testBundledConfigLoads() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // YAMLの構文エラー（重複キーなど）があるとここで落ちる
        #expect(!ng.NGDIC.isEmpty)
    }

    @Test func testMissingConfigReturnsNil() async throws {
        #expect(Naginata(filePath: "/nonexistent/Naginata.yaml") == nil)
    }

    @Test func testUnknownKeyInYamlReturnsNil() async throws {
        let tempDir = FileManager.default.temporaryDirectory
        let badInputPath = tempDir.appendingPathComponent("bad_input_\(UUID().uuidString).yaml")
        let badActionPath = tempDir.appendingPathComponent("bad_action_\(UUID().uuidString).yaml")
        defer {
            try? FileManager.default.removeItem(at: badInputPath)
            try? FileManager.default.removeItem(at: badActionPath)
        }

        let badInputYaml = """
        - mae: []
          douji: [NonExistentKey]
          type:
            - tap: A
        """
        try badInputYaml.write(to: badInputPath, atomically: true, encoding: .utf8)
        #expect(Naginata(filePath: badInputPath.path) == nil)

        let badActionYaml = """
        - mae: []
          douji: [J]
          type:
            - tap: Kana
        """
        try badActionYaml.write(to: badActionPath, atomically: true, encoding: .utf8)
        #expect(Naginata(filePath: badActionPath.path) == nil)
    }

    @Test func testAllBundledActionsReferenceKnownKeys() async throws {
        let ng = try Benkei2Tests.loadNaginata()
        let keyModes: Set<String> = ["tap", "press", "release"]
        let validModes: Set<String> = ["tap", "press", "release", "repeat", "reset", "character", "unmatch"]

        for (_, _, actions) in ng.NGDIC {
            for action in actions {
                for (mode, value) in action {
                    #expect(validModes.contains(mode), "未知のアクション種別: \(mode)")
                    if keyModes.contains(mode) {
                        #expect(NaginataReader.keyCodeMap[value] != nil, "未定義キー名: \(value)")
                    }
                }
            }
        }
    }

    @Test func testReconversionEditModeUsesJISKana() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // 再変換 (D + F 前置 + I / C + V 前置 + I)
        #expect(chord(ng, [kVK_ANSI_D, kVK_ANSI_F, kVK_ANSI_I]) == [["tap": "JIS_Kana"], ["tap": "JIS_Kana"]])
        #expect(chord(ng, [kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_I]) == [["tap": "JIS_Kana"], ["tap": "JIS_Kana"]])
    }

    // MARK: - 単打

    @Test func testBasicKeyPress() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // あ (J)
        #expect(tap(ng, kVK_ANSI_J) == [["tap": "A"]])

        // い (K)
        #expect(tap(ng, kVK_ANSI_K) == [["tap": "I"]])

        // っ (G) 3打鍵に展開される
        #expect(tap(ng, kVK_ANSI_G) == [["tap": "X"], ["tap": "T"], ["tap": "U"]])
    }

    // MARK: - シフト面

    @Test func testSpaceShiftCombination() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // の (Space + J)
        #expect(chord(ng, [kVK_Space, kVK_ANSI_J]) == [["tap": "N"], ["tap": "O"]])
    }

    @Test func testContinuousShiftFlushesWithoutEmptyBufferLag() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // Space押下したまま V (候補が Space+V と Space+V+M の2つ) → K を連続シフト
        _ = ng.ngPress(kc: kVK_Space)
        _ = ng.ngPress(kc: kVK_ANSI_V)
        _ = ng.ngRelease(kc: kVK_ANSI_V)
        let onKPress = ng.ngPress(kc: kVK_ANSI_K)

        // K押下時点で Space+V (、) と Space+K (も) の両方が即確定しバッファが空になる
        #expect(onKPress == [["tap": "Comma"], ["tap": "Return"], ["tap": "M"], ["tap": "O"]])
        #expect(ng.nginput.isEmpty)

        _ = ng.ngRelease(kc: kVK_ANSI_K)
        _ = ng.ngRelease(kc: kVK_Space)
        #expect(ng.nginput.isEmpty)
        #expect(ng.pressedKeys.isEmpty)
    }

    // MARK: - 同時押し

    @Test func testDakutenCombination() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // が (J + F)
        #expect(chord(ng, [kVK_ANSI_J, kVK_ANSI_F]) == [["tap": "G"], ["tap": "A"]])
    }

    @Test func testEditModeCombination() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // 編集モード ・ (J + K 前置 + T)
        #expect(chord(ng, [kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_T]) == [["tap": "Slash"]])
    }

    // MARK: - IME切り替え

    @Test func testImeToggleKeys() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // IMEオン (H + J)
        #expect(chord(ng, [kVK_ANSI_H, kVK_ANSI_J]) == [["tap": "JIS_Kana"]])

        // IMEオフ (F + G)
        #expect(chord(ng, [kVK_ANSI_F, kVK_ANSI_G]) == [["tap": "JIS_Eisu"]])
    }

    // MARK: - 編集キー

    @Test func testSpecialControls() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // BS (U)
        #expect(tap(ng, kVK_ANSI_U) == [["tap": "Delete"]])

        // ← (T)
        #expect(tap(ng, kVK_ANSI_T) == [["tap": "LeftArrow"]])

        // → (Y)
        #expect(tap(ng, kVK_ANSI_Y) == [["tap": "RightArrow"]])
    }

    // MARK: - 連続入力

    @Test func testSequentialInput() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        // あい (J → K) 打鍵が重ならない場合はそれぞれ確定する
        #expect(tap(ng, kVK_ANSI_J) == [["tap": "A"]])
        #expect(tap(ng, kVK_ANSI_K) == [["tap": "I"]])
        #expect(ng.nginput.isEmpty)
    }

    @Test func testResetClearsBuffer() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        _ = ng.ngPress(kc: kVK_Space)
        ng.reset()

        #expect(ng.pressedKeys.isEmpty)
        #expect(ng.nginput.isEmpty)
    }

    // MARK: - 対象キーの判定

    @Test func testIsNaginata() async throws {
        let ng = try Benkei2Tests.loadNaginata()

        #expect(ng.isNaginata(kc: kVK_ANSI_J))
        #expect(ng.isNaginata(kc: kVK_Space))
        #expect(ng.isNaginata(kc: kVK_Return))
        #expect(!ng.isNaginata(kc: kVK_Tab))
    }

    // MARK: - キーボード配列

    @Test func testQwertyKeepsKeyCode() async throws {
        #expect(KeyboardLayout.qwerty.toPhysical(kVK_ANSI_J) == kVK_ANSI_J)
        #expect(KeyboardLayout.qwerty.toPhysical(kVK_ANSI_N) == kVK_ANSI_N)
    }

    @Test func testColemakDHMapsToPhysicalPosition() async throws {
        let layout = KeyboardLayout.colemakDH

        // 上段: Q W F P B | J L U Y ;
        #expect(layout.toPhysical(kVK_ANSI_F) == kVK_ANSI_E)
        #expect(layout.toPhysical(kVK_ANSI_B) == kVK_ANSI_T)
        #expect(layout.toPhysical(kVK_ANSI_Semicolon) == kVK_ANSI_P)
        // 中段: A R S T G | M N E I O
        #expect(layout.toPhysical(kVK_ANSI_T) == kVK_ANSI_F)
        #expect(layout.toPhysical(kVK_ANSI_M) == kVK_ANSI_H)
        #expect(layout.toPhysical(kVK_ANSI_N) == kVK_ANSI_J)
        #expect(layout.toPhysical(kVK_ANSI_O) == kVK_ANSI_Semicolon)
        // 下段: Z X C D V | K H , . /
        #expect(layout.toPhysical(kVK_ANSI_D) == kVK_ANSI_V)
        #expect(layout.toPhysical(kVK_ANSI_V) == kVK_ANSI_B)
        #expect(layout.toPhysical(kVK_ANSI_H) == kVK_ANSI_M)
        // 配列に関係ないキーはそのまま
        #expect(layout.toPhysical(kVK_Space) == kVK_Space)
        #expect(layout.toPhysical(kVK_ANSI_Comma) == kVK_ANSI_Comma)
    }

    @Test func testColemakDHIsBijectionOverNaginataKeys() async throws {
        let ng = Naginata()
        let physical = ng.NG_KEYCODE.map { KeyboardLayout.colemakDH.toPhysical($0) }

        // 2つのキーが同じ物理位置へ写ると、どちらかのかなが打てなくなる
        #expect(Set(physical) == Set(ng.NG_KEYCODE))
    }

    @Test func testColemakDHTypesKanaAtPhysicalPosition() async throws {
        let ng = try Benkei2Tests.loadNaginata()
        let layout = KeyboardLayout.colemakDH

        // QWERTY の J の位置（Colemak DH の N）で「あ」
        #expect(tap(ng, layout.toPhysical(kVK_ANSI_N)) == [["tap": "A"]])
        // QWERTY の J+F の位置（Colemak DH の N+T）で「が」
        #expect(chord(ng, [layout.toPhysical(kVK_ANSI_N), layout.toPhysical(kVK_ANSI_T)]) == [["tap": "G"], ["tap": "A"]])
    }

    // MARK: - キーボード種別（JIS / US）

    // 46 = ANSI（US配列）, 93 = JIS。KBGetLayoutType で確認できる値
    static let ansiKeyboardType: Int64 = 46
    static let jisKeyboardType: Int64 = 93

    @Test func testSyntheticEventKeepsSourceKeyboardType() async throws {
        // US配列のキーボードから来た入力を送り直しても、US配列として解釈させる
        let ansi = try #require(KeyRemapper.makeKeyEvent(keyCode: kVK_ANSI_2, keyDown: true, keyboardType: Benkei2Tests.ansiKeyboardType))
        #expect(ansi.getIntegerValueField(.keyboardEventKeyboardType) == Benkei2Tests.ansiKeyboardType)

        let jis = try #require(KeyRemapper.makeKeyEvent(keyCode: kVK_ANSI_2, keyDown: true, keyboardType: Benkei2Tests.jisKeyboardType))
        #expect(jis.getIntegerValueField(.keyboardEventKeyboardType) == Benkei2Tests.jisKeyboardType)
    }

    @Test func testSyntheticEventIsMarkedAndKeepsFlags() async throws {
        let event = try #require(KeyRemapper.makeKeyEvent(keyCode: kVK_ANSI_2, keyDown: true, flags: .maskShift, keyboardType: Benkei2Tests.ansiKeyboardType))

        // 自分で送ったイベントを再処理しないための印
        #expect(event.getIntegerValueField(.eventSourceUserData) == 1)
        #expect(event.flags.contains(.maskShift))
        #expect(event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_2))
    }

    // MARK: - 記号配列の指定（自動 / JIS / US）

    func layoutType(_ keyboardType: Int64) -> UInt32 {
        return KBGetLayoutType(Int16(keyboardType))
    }

    @Test func testAutoKeepsSourceKeyboardType() async throws {
        #expect(KeyboardType.auto.resolve(source: Benkei2Tests.ansiKeyboardType) == Benkei2Tests.ansiKeyboardType)
        #expect(KeyboardType.auto.resolve(source: Benkei2Tests.jisKeyboardType) == Benkei2Tests.jisKeyboardType)
    }

    @Test func testJISForcesJISKeyboardType() async throws {
        // Karabiner の仮想キーボード（US）経由でも、JIS配列の記号として解釈させる
        #expect(layoutType(KeyboardType.jis.resolve(source: Benkei2Tests.ansiKeyboardType)) == UInt32(kKeyboardJIS))
        #expect(layoutType(KeyboardType.jis.resolve(source: Benkei2Tests.jisKeyboardType)) == UInt32(kKeyboardJIS))
    }

    @Test func testUSForcesANSIKeyboardType() async throws {
        #expect(layoutType(KeyboardType.us.resolve(source: Benkei2Tests.jisKeyboardType)) == UInt32(kKeyboardANSI))
        #expect(layoutType(KeyboardType.us.resolve(source: Benkei2Tests.ansiKeyboardType)) == UInt32(kKeyboardANSI))
    }

    @Test func testOnlyManualTypesOverrideSource() async throws {
        #expect(!KeyboardType.auto.overridesSource)
        #expect(KeyboardType.jis.overridesSource)
        #expect(KeyboardType.us.overridesSource)
    }

    // MARK: - 初回権限チェックとイベントタップ起動フロー

    @Test func testPermissionWaitDoesNotCreateEventTapBeforeTrusted() async throws {
        let remapper = KeyRemapper(naginata: Naginata())
        defer { remapper.stop() }

        var promptCount = 0
        var tapCreateCount = 0
        var resetCount = 0
        remapper.hasPreviousTrustedSessionProvider = { false }
        remapper.resetAccessibilityPermissionProvider = {
            resetCount += 1
            return true
        }
        remapper.isAccessibilityTrustedProvider = { false }
        remapper.isAnyAccessibilityTrustedProvider = { false }
        remapper.promptAccessibilityProvider = {
            promptCount += 1
            return false
        }
        remapper.createEventTapProvider = {
            tapCreateCount += 1
            return nil
        }

        remapper.start()

        #expect(resetCount == 0)
        #expect(promptCount == 1)
        #expect(tapCreateCount == 0)
        #expect(remapper.tapState == .waitingForPermission)
        #expect(!remapper.isActive)
    }

    @Test func testStalePermissionAutoResetsBeforePromptWhenPreviouslyTrusted() async throws {
        let remapper = KeyRemapper(naginata: Naginata())
        defer { remapper.stop() }

        var events: [String] = []
        remapper.hasPreviousTrustedSessionProvider = { true }
        remapper.isAccessibilityTrustedProvider = { false }
        remapper.isAnyAccessibilityTrustedProvider = { false }
        remapper.resetAccessibilityPermissionProvider = {
            events.append("reset")
            return true
        }
        remapper.promptAccessibilityProvider = {
            events.append("prompt")
            return false
        }

        remapper.start()

        #expect(events == ["reset", "prompt"])
        #expect(!remapper.stalePermissionResetFailed)
        #expect(remapper.tapState == .waitingForPermission)
    }

    @Test func testResetPermissionAndRetryResetsAndReprompts() async throws {
        let remapper = KeyRemapper(naginata: Naginata())
        defer { remapper.stop() }

        var events: [String] = []
        remapper.hasPreviousTrustedSessionProvider = { false }
        remapper.isAccessibilityTrustedProvider = { false }
        remapper.isAnyAccessibilityTrustedProvider = { false }
        remapper.resetAccessibilityPermissionProvider = {
            events.append("reset")
            return true
        }
        remapper.promptAccessibilityProvider = {
            events.append("prompt")
            return false
        }

        remapper.start()
        #expect(events == ["prompt"])

        let succeeded = remapper.resetPermissionAndRetry()
        #expect(succeeded)
        #expect(events == ["prompt", "reset", "prompt"])
        #expect(remapper.tapState == .waitingForPermission)
    }

    @Test func testPermissionGrantedActivatesTapWithoutRelaunch() async throws {
        let remapper = KeyRemapper(naginata: Naginata())
        defer { remapper.stop() }

        var trusted = false
        var tapCreateCount = 0
        var relaunchCount = 0
        var markedTrusted = false

        remapper.hasPreviousTrustedSessionProvider = { false }
        remapper.markTrustedSessionProvider = { markedTrusted = true }
        remapper.isAccessibilityTrustedProvider = { trusted }
        remapper.isAnyAccessibilityTrustedProvider = { trusted }
        remapper.promptAccessibilityProvider = { false }
        remapper.createEventTapProvider = {
            tapCreateCount += 1
            return CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, nil)
        }
        remapper.relaunchAppProvider = {
            relaunchCount += 1
        }

        remapper.start()
        #expect(remapper.tapState == .waitingForPermission)
        #expect(tapCreateCount == 0)
        #expect(!markedTrusted)

        trusted = true
        remapper.checkPermissionAndActivateIfTrusted()

        #expect(tapCreateCount == 1)
        #expect(relaunchCount == 0)
        #expect(markedTrusted)
        #expect(remapper.tapState == .running)
        #expect(remapper.isActive)
    }

    @Test func testTapCreationFailureTriggersRelaunchOnce() async throws {
        let remapper = KeyRemapper(naginata: Naginata())
        defer { remapper.stop() }

        var tapCreateCount = 0
        var relaunchCount = 0

        remapper.tapRetryDelay = 0
        remapper.isRelaunchedAfterPermission = false
        remapper.isAccessibilityTrustedProvider = { true }
        remapper.createEventTapProvider = {
            tapCreateCount += 1
            return nil
        }
        remapper.relaunchAppProvider = {
            relaunchCount += 1
        }

        remapper.start()

        #expect(tapCreateCount == 4) // 初回 + リトライ3回
        #expect(relaunchCount == 1)
        #expect(remapper.tapState == .relaunching)
        #expect(!remapper.isActive)
    }

    @Test func testTapCreationFailureAfterRelaunchStopsAtFailed() async throws {
        let remapper = KeyRemapper(naginata: Naginata())
        defer { remapper.stop() }

        var tapCreateCount = 0
        var relaunchCount = 0

        remapper.tapRetryDelay = 0
        remapper.isRelaunchedAfterPermission = true
        remapper.isAccessibilityTrustedProvider = { true }
        remapper.createEventTapProvider = {
            tapCreateCount += 1
            return nil
        }
        remapper.relaunchAppProvider = {
            relaunchCount += 1
        }

        remapper.start()

        #expect(tapCreateCount == 4)
        #expect(relaunchCount == 0)
        #expect(remapper.tapState == .failed)
        #expect(!remapper.isActive)
    }

    @Test func testPermissionModelByOSVersion() async throws {
        let macOS15 = OperatingSystemVersion(majorVersion: 15, minorVersion: 4, patchVersion: 0)
        #expect(AccessibilityPermissionModel.forOSVersion(macOS15) == .legacyAccessibility)
        #expect(AccessibilityPermissionModel.forOSVersion(macOS15).settingsPaneName == "アクセシビリティ")
        #expect(!AccessibilityPermissionModel.forOSVersion(macOS15).requiresManualOnboarding)

        let macOS26 = OperatingSystemVersion(majorVersion: 26, minorVersion: 2, patchVersion: 0)
        #expect(AccessibilityPermissionModel.forOSVersion(macOS26) == .legacyAccessibility)

        let macOS27_0 = OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)
        #expect(AccessibilityPermissionModel.forOSVersion(macOS27_0) == .deviceControlAndDataAccess)
        #expect(AccessibilityPermissionModel.forOSVersion(macOS27_0).settingsPaneName == "デバイスの制御とデータへのアクセス")
        #expect(!AccessibilityPermissionModel.forOSVersion(macOS27_0).requiresManualOnboarding)

        let macOS27_2 = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)
        #expect(AccessibilityPermissionModel.forOSVersion(macOS27_2) == .deviceControlAndDataAccess)

        let macOS27_3 = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        #expect(AccessibilityPermissionModel.forOSVersion(macOS27_3) == .systemAndAppProtectionOverride)
        #expect(AccessibilityPermissionModel.forOSVersion(macOS27_3).settingsPaneName == "システムとアプリの保護の上書き")
        #expect(AccessibilityPermissionModel.forOSVersion(macOS27_3).requiresManualOnboarding)

        let macOS28 = OperatingSystemVersion(majorVersion: 28, minorVersion: 0, patchVersion: 0)
        #expect(AccessibilityPermissionModel.forOSVersion(macOS28) == .systemAndAppProtectionOverride)
    }

    @Test func testShouldShowOnboardingOnLaunchForMacOS27_3() async throws {
        let remapper = KeyRemapper(naginata: Naginata())
        defer { remapper.stop() }

        remapper.permissionModel = .systemAndAppProtectionOverride
        remapper.hasPreviousTrustedSessionProvider = { false }
        remapper.isAccessibilityTrustedProvider = { false }
        remapper.isAnyAccessibilityTrustedProvider = { false }
        remapper.promptAccessibilityProvider = { false }

        remapper.start()

        #expect(remapper.tapState == .waitingForPermission)
        #expect(remapper.shouldShowOnboardingOnLaunch)

        // macOS 26以前では通常時（リセット失敗なし）はOSダイアログに任せるため自動表示しない
        remapper.permissionModel = .legacyAccessibility
        #expect(!remapper.shouldShowOnboardingOnLaunch)
    }

    @Test func testScopedPermissionOnlyDetectedAndClearsWhenFullOverrideGranted() async throws {
        let remapper = KeyRemapper(naginata: Naginata())
        defer { remapper.stop() }

        var fullTrusted = false
        var anyTrusted = true
        var resetCount = 0
        var tapCreateCount = 0

        remapper.permissionModel = .systemAndAppProtectionOverride
        remapper.hasPreviousTrustedSessionProvider = { true }
        remapper.isAccessibilityTrustedProvider = { fullTrusted }
        remapper.isAnyAccessibilityTrustedProvider = { anyTrusted }
        remapper.resetAccessibilityPermissionProvider = {
            resetCount += 1
            return true
        }
        remapper.promptAccessibilityProvider = { false }
        remapper.createEventTapProvider = {
            tapCreateCount += 1
            return CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, nil)
        }

        remapper.start()

        // 一部アプリのみの許可（「アプリを選択」）では自動リセットもタップ作成も行わず待機する
        #expect(resetCount == 0)
        #expect(tapCreateCount == 0)
        #expect(remapper.hasScopedPermissionOnly)
        #expect(remapper.tapState == .waitingForPermission)
        #expect(remapper.shouldShowOnboardingOnLaunch)

        // 「システム保護を上書き」に切り替わると即座に有効化する
        fullTrusted = true
        anyTrusted = true
        remapper.checkPermissionAndActivateIfTrusted()

        #expect(!remapper.hasScopedPermissionOnly)
        #expect(tapCreateCount == 1)
        #expect(remapper.tapState == .running)
    }

    @Test func testOpenAccessibilitySettingsRepromptsOnMacOS27_3() async throws {
        let remapper = KeyRemapper(naginata: Naginata())
        defer { remapper.stop() }

        var promptCount = 0
        var openedURLs: [URL] = []

        remapper.permissionModel = .systemAndAppProtectionOverride
        remapper.settingsRepromptDelay = 0
        remapper.hasPreviousTrustedSessionProvider = { false }
        remapper.isAccessibilityTrustedProvider = { false }
        remapper.isAnyAccessibilityTrustedProvider = { false }
        remapper.promptAccessibilityProvider = {
            promptCount += 1
            return false
        }
        remapper.openURLProvider = { url in
            openedURLs.append(url)
            return true
        }

        remapper.start()
        #expect(promptCount == 1)

        remapper.openAccessibilitySettings()
        #expect(promptCount == 2)
        #expect(openedURLs == [KeyRemapper.accessibilitySettingsURL])
    }

    @Test func testResolveAllApplicationsTrustedOptionOnMacOS27_3() async throws {
        let option = KeyRemapper.resolveAllApplicationsTrustedOption()
        if #available(macOS 27.3, *) {
            let resolved = try #require(option, "macOS 27.3以降では dlsym で定数を解決できるはず")
            #expect(!resolved.key.isEmpty)
            #expect(!resolved.value.isEmpty)
        } else {
            #expect(option == nil)
        }
    }

    // MARK: - 固有名詞カスタマイズ（koyumeishi.yaml）

    private static func makeTestKoyumeishiStore() throws -> (KoyumeishiStore, URL) {
        let bundle = Bundle(for: Naginata.self)
        let basePath = try #require(bundle.path(forResource: "Naginata", ofType: "yaml"))
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Benkei2KoyumeishiTests_\(UUID().uuidString)", isDirectory: true)
        let fileURL = tempDir.appendingPathComponent("koyumeishi.yaml")
        let store = KoyumeishiStore(fileURL: fileURL, baseNaginataPath: basePath)
        return (store, tempDir)
    }

    @Test func testKoyumeishiDefaultsExtractedFromBundledNaginata() async throws {
        let (store, tempDir) = try Self.makeTestKoyumeishiStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let defaults = store.loadDefaultValues()
        #expect(defaults[KoyumeishiKeySlot(tab: .ui, keyName: "W", displayLabel: "W")] == "狂天寺")
        #expect(defaults[KoyumeishiKeySlot(tab: .ui, keyName: "X", displayLabel: "X")] == "ヒロシ")
        #expect(defaults[KoyumeishiKeySlot(tab: .er, keyName: "P", displayLabel: "P")] == "ユカ")
        #expect(defaults[KoyumeishiKeySlot(tab: .er, keyName: "N", displayLabel: "N")] == "田中")
        #expect(defaults[KoyumeishiKeySlot(tab: .ui, keyName: "Q", displayLabel: "Q")] == nil)
    }

    @Test func testKoyumeishiSaveAndMergeOverridesDefaultsAndClearsRemovedKeys() async throws {
        let (store, tempDir) = try Self.makeTestKoyumeishiStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let uiQ = KoyumeishiKeySlot(tab: .ui, keyName: "Q", displayLabel: "Q")
        let erSemicolon = KoyumeishiKeySlot(tab: .er, keyName: "Semicolon", displayLabel: ";")
        let erSlash = KoyumeishiKeySlot(tab: .er, keyName: "Slash", displayLabel: "/")

        try store.save(values: [
            uiQ: "東京",
            erSemicolon: "大阪",
            erSlash: "京都"
        ])

        // Naginata.yaml と同一形式としてデコードできる
        let savedCommands = try #require(NaginataReader.readNaginataFile(path: store.fileURL.path))
        #expect(savedCommands.count == 3)

        let current = store.loadCurrentValues()
        #expect(current[uiQ] == "東京")
        #expect(current[erSemicolon] == "大阪")
        #expect(current[erSlash] == "京都")
        // 保存時に空欄だった初期値（UI+W=狂天寺）は復活しない
        #expect(current[KoyumeishiKeySlot(tab: .ui, keyName: "W", displayLabel: "W")] == nil)

        // マージ済み Naginata でカスタム固有名詞が出力され、通常のかな入力も維持される
        let ng = try #require(store.loadMergedNaginata())
        #expect(chord(ng, [kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_Q]) == [["character": "東京"]])
        #expect(chord(ng, [kVK_ANSI_E, kVK_ANSI_R, kVK_ANSI_Semicolon]) == [["character": "大阪"]])
        #expect(chord(ng, [kVK_ANSI_E, kVK_ANSI_R, kVK_ANSI_Slash]) == [["character": "京都"]])
        #expect(chord(ng, [kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_W]) != [["character": "狂天寺"]])
        #expect(tap(ng, kVK_ANSI_J) == [["tap": "A"]])
    }

    @Test func testKoyumeishiResetRestoresBundledDefaults() async throws {
        let (store, tempDir) = try Self.makeTestKoyumeishiStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let uiQ = KoyumeishiKeySlot(tab: .ui, keyName: "Q", displayLabel: "Q")
        try store.save(values: [uiQ: "カスタム"])
        #expect(FileManager.default.fileExists(atPath: store.fileURL.path))

        try store.resetToDefaults()
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))

        let current = store.loadCurrentValues()
        #expect(current[uiQ] == nil)
        #expect(current[KoyumeishiKeySlot(tab: .ui, keyName: "W", displayLabel: "W")] == "狂天寺")
        #expect(current[KoyumeishiKeySlot(tab: .er, keyName: "P", displayLabel: "P")] == "ユカ")

        let ng = try #require(store.loadMergedNaginata())
        #expect(chord(ng, [kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_W]) == [["character": "狂天寺"]])
    }

    @Test func testKoyumeishiCorruptedYamlFallsBackToDefaults() async throws {
        let (store, tempDir) = try Self.makeTestKoyumeishiStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try "invalid: [yaml".write(to: store.fileURL, atomically: true, encoding: .utf8)

        let current = store.loadCurrentValues()
        #expect(current[KoyumeishiKeySlot(tab: .ui, keyName: "W", displayLabel: "W")] == "狂天寺")

        let ng = try #require(store.loadMergedNaginata())
        #expect(chord(ng, [kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_W]) == [["character": "狂天寺"]])
    }

    @Test func testKoyumeishiViewModelSaveAndReset() async throws {
        let (store, tempDir) = try Self.makeTestKoyumeishiStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var reloadCount = 0
        let vm = KoyumeishiViewModel(store: store, onReload: { reloadCount += 1 })

        let uiQ = KoyumeishiKeySlot(tab: .ui, keyName: "Q", displayLabel: "Q")
        let uiW = KoyumeishiKeySlot(tab: .ui, keyName: "W", displayLabel: "W")
        #expect(vm.values[uiW] == "狂天寺")

        vm.values[uiQ] = "弁慶"
        vm.values[uiW] = ""
        #expect(vm.save())
        #expect(reloadCount == 1)

        vm.reloadFromDisk()
        #expect(vm.values[uiQ] == "弁慶")
        #expect(vm.values[uiW] == nil)

        #expect(vm.resetToDefaults())
        #expect(reloadCount == 2)
        #expect(vm.values[uiQ] == nil)
        #expect(vm.values[uiW] == "狂天寺")
    }
}
