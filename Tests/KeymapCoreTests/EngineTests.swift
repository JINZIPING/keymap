import XCTest
@testable import KeymapCore

final class EngineTests: XCTestCase {
    private var engine = Engine(config: .default)
    private var clock: TimeInterval = 100

    override func setUp() {
        engine = Engine(config: .default)
        clock = 100
    }

    @discardableResult
    private func send(_ input: Engine.Input, after delay: TimeInterval = 0.05) -> Engine.Output {
        clock += delay
        return engine.handle(input, at: clock)
    }

    private func down(_ key: KeyCode, _ modifiers: Modifiers = [], isRepeat: Bool = false) -> Engine.Input {
        .keyDown(key, modifiers: modifiers, isRepeat: isRepeat)
    }

    // MARK: - Dual-role modifier (Caps Lock → Right Control)

    func testTapEmitsEscapeAfterRelease() {
        XCTAssertEqual(send(.modifier(.rightControl, isDown: true)), .pass)
        XCTAssertEqual(send(.modifier(.rightControl, isDown: false)), Engine.Output(.pass, tapsAfter: [.escape]))
    }

    func testChordsDoNotEmitEscape() {
        let chords: [(String, Engine.Input)] = [
            ("key", down(.c, .control)),
            ("pointer", .pointerActivity),
            ("modifier", .modifier(.shift, isDown: true)),
        ]
        for (name, input) in chords {
            engine.reset()
            send(.modifier(.rightControl, isDown: true))
            send(input)
            XCTAssertEqual(send(.modifier(.rightControl, isDown: false)), .pass, name)
        }
    }

    func testReleasingAnotherModifierStillAllowsTap() {
        send(.modifier(.shift, isDown: true))
        send(.modifier(.rightControl, isDown: true))
        send(.modifier(.shift, isDown: false))
        XCTAssertEqual(send(.modifier(.rightControl, isDown: false)), Engine.Output(.pass, tapsAfter: [.escape]))
    }

    func testHoldPastTimeoutDoesNotEmitEscape() {
        send(.modifier(.rightControl, isDown: true))
        XCTAssertEqual(send(.modifier(.rightControl, isDown: false), after: 1.5), .pass)
    }

    // MARK: - Layer (Tab + HJKL)

    func testTappingTriggerTypesIt() {
        XCTAssertEqual(send(down(.tab)), .drop)
        XCTAssertEqual(send(down(.tab, isRepeat: true)), .drop)
        XCTAssertEqual(send(.keyUp(.tab)), Engine.Output(.drop, tapsAfter: [.tab]))
    }

    func testLayerRewritesMappedKeysAndSwallowsTrigger() {
        send(down(.tab))
        XCTAssertEqual(send(down(.j)), Engine.Output(.rewrite(.downArrow)))
        XCTAssertEqual(send(.keyUp(.j)), Engine.Output(.rewrite(.downArrow)))
        XCTAssertEqual(send(.keyUp(.tab)), .drop)
    }

    func testChordedTriggerPassesThrough() {
        XCTAssertEqual(send(down(.tab, .command)), .pass)
        XCTAssertEqual(send(.keyUp(.tab)), .pass)
        XCTAssertEqual(send(down(.h)), .pass, "no layer may be left active")
    }

    func testRolledTypingEmitsTriggerBeforeNextKey() {
        send(down(.tab))
        XCTAssertEqual(send(down(.a)), Engine.Output(.pass, tapsBefore: [.tab]))
        XCTAssertEqual(send(.keyUp(.tab)), .pass)
        XCTAssertEqual(send(down(.h)), .pass, "layer must be inactive after rolled typing")
    }

    func testUnmappedKeyAfterLayerUsePassesWithoutTypingTrigger() {
        send(down(.tab))
        send(down(.j)); send(.keyUp(.j))
        XCTAssertEqual(send(down(.a)), .pass)
    }

    func testReleasingTriggerFirstStillReleasesTheArrow() {
        send(down(.tab))
        send(down(.h))
        send(.keyUp(.tab))
        XCTAssertEqual(send(down(.h, isRepeat: true)), Engine.Output(.rewrite(.leftArrow)))
        XCTAssertEqual(send(.keyUp(.h)), Engine.Output(.rewrite(.leftArrow)))
        XCTAssertEqual(send(down(.h)), .pass)
    }

    func testHoldingTriggerPastTimeoutDoesNotTypeIt() {
        send(down(.tab))
        XCTAssertEqual(send(.keyUp(.tab), after: 1.5), .drop)
    }

    func testResetForgetsHeldKeys() {
        send(down(.tab))
        send(.modifier(.rightControl, isDown: true))
        engine.reset()
        XCTAssertEqual(send(down(.h)), .pass)
        XCTAssertEqual(send(.keyUp(.tab)), .pass)
        XCTAssertEqual(send(.modifier(.rightControl, isDown: false)), .pass)
    }

    func testResetStillReleasesHeldArrow() {
        send(down(.tab))
        send(down(.h))
        engine.reset()
        XCTAssertEqual(send(.keyUp(.h)), Engine.Output(.rewrite(.leftArrow)))
    }

    func testSecondTriggerWhileLayerActiveIsOrdinaryKey() {
        engine = Engine(config: Config(layers: [
            Layer(trigger: .tab, mappings: [.h: .leftArrow]),
            Layer(trigger: .space, mappings: [.h: .home]),
        ]))
        send(down(.space))
        XCTAssertEqual(send(down(.h)), Engine.Output(.rewrite(.home)))
        send(.keyUp(.h))
        XCTAssertEqual(send(down(.tab)), .pass)
        send(.keyUp(.tab))
        XCTAssertEqual(send(.keyUp(.space)), .drop)
    }
}

final class ConfigTests: XCTestCase {
    func testDefaultConfigIsValid() {
        XCTAssertEqual(Config.default.validationErrors(), [])
    }

    func testValidationReportsEachProblem() {
        let config = Config(
            tapTimeout: 0,
            hidRemaps: [
                HIDRemap(from: .capsLock, to: .rightControl),
                HIDRemap(from: .capsLock, to: .escape),
            ],
            dualRoleModifiers: [
                DualRoleModifier(key: .a, tap: .escape),
                DualRoleModifier(key: .rightControl, tap: .escape),
                DualRoleModifier(key: .rightControl, tap: .tab),
            ],
            layers: [
                Layer(trigger: .shift, mappings: [:]),
                Layer(trigger: .tab, mappings: [.tab: .escape, .h: .leftArrow, .h: .home, .shift: .x]),
                Layer(trigger: .tab, mappings: [:]),
            ])
        XCTAssertEqual(config.validationErrors(), [
            "tapTimeout must be positive (got 0.0)",
            "HID usage caps_lock is remapped more than once",
            "dual-role key a is not a modifier; use a layer instead",
            "dual-role key right_control is defined more than once",
            "layer trigger shift is a modifier; use a dual-role modifier instead",
            "layer tab maps its own trigger key",
            "layer tab maps modifier shift, which a layer cannot rewrite",
            "layer tab maps h more than once",
            "layer trigger tab is defined more than once",
        ])
    }
}

final class UserKeyMappingTests: XCTestCase {
    private let capsToControl = HIDRemap(from: .capsLock, to: .rightControl)
    private let foreign = KeyMappingEntry(source: HIDUsage.leftOption.rawValue, destination: HIDUsage.leftCommand.rawValue)

    func testApplyKeepsForeignEntriesAndReplacesOwnSourceKey() {
        let stale = KeyMappingEntry(source: HIDUsage.capsLock.rawValue, destination: HIDUsage.escape.rawValue)
        XCTAssertFalse(UserKeyMapping.contains([capsToControl], in: [foreign, stale]))
        let result = UserKeyMapping.applying([capsToControl], to: [foreign, stale])
        XCTAssertEqual(result, [
            foreign,
            KeyMappingEntry(source: HIDUsage.capsLock.rawValue, destination: HIDUsage.rightControl.rawValue),
        ])
        XCTAssertTrue(UserKeyMapping.contains([capsToControl], in: result))
    }

    func testRemoveKeepsForeignEntries() {
        let applied = UserKeyMapping.applying([capsToControl], to: [foreign])
        XCTAssertEqual(UserKeyMapping.removing([capsToControl], from: applied), [foreign])
    }
}
