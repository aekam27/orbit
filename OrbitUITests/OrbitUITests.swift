import XCTest

/// Simulator checks deliberately avoid microphone, motion, Music authorization,
/// and paid/network API requests. Run against a fresh simulator with no AI key.
final class OrbitUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testDeskCreateEditMoveAndDeleteAcrossLaunches() throws {
        let app = XCUIApplication()
        let title = "Orbit UI thought \(UUID().uuidString.prefix(8))"
        var needsCleanup = false
        app.launch()
        var edited = ""
        defer {
            if needsCleanup {
                removeTestThoughtIfPresent(title, pocketID: "now", in: app)
                if !edited.isEmpty { removeTestThoughtIfPresent(edited, pocketID: "later", in: app) }
            }
        }

        selectWorkspace("Desk", in: app)
        selectPocket("ideas", in: app)
        XCTAssertTrue(app.buttons["pocket-ideas"].isSelected)
        selectPocket("later", in: app)
        XCTAssertTrue(app.buttons["pocket-later"].isSelected)
        selectPocket("now", in: app)
        XCTAssertTrue(app.buttons["pocket-now"].isSelected)

        let typeButton = app.buttons["Type a thought"]
        reveal(typeButton, in: app)
        typeButton.tap()
        let editor = app.textViews["thoughtEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(title)
        let save = app.buttons["saveThought"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        XCTAssertTrue(save.isEnabled)
        needsCleanup = true
        save.tap()

        let thought = app.buttons["Play \(title)"]
        reveal(thought, in: app)
        XCTAssertTrue(thought.exists, "A saved text thought should appear immediately.")

        app.terminate()
        app.launch()
        selectWorkspace("Desk", in: app)
        selectPocket("now", in: app)
        reveal(app.buttons["Play \(title)"], in: app)
        XCTAssertTrue(app.buttons["Play \(title)"].exists, "The thought should survive a full app relaunch.")

        let options = app.buttons["Options for \(title)"]
        reveal(options, in: app)
        options.tap()
        let edit = app.buttons["Edit thought"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        let input = app.textViews["editThoughtText"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        app.segmentedControls["editPocket"].buttons["Later"].tap()
        XCTAssertEqual(input.value as? String, title)
        input.tap()
        // The insertion point depends on the editor size and keyboard. Verify
        // exactly one insertion and retain the exact result for the relaunch.
        let marker = "[2]"
        input.typeText(marker)
        let changed = try XCTUnwrap(input.value as? String)
        XCTAssertEqual(changed.count, title.count + marker.count)
        XCTAssertEqual(changed.replacingOccurrences(of: marker, with: ""), title)
        edited = changed
        app.buttons["saveRevision"].tap()
        XCTAssertTrue(app.buttons["pocket-later"].isSelected)
        reveal(app.buttons["Play \(edited)"], in: app)
        app.terminate()
        app.launch()
        selectWorkspace("Desk", in: app)
        selectPocket("now", in: app)
        XCTAssertFalse(app.buttons["Play \(title)"].exists)
        selectPocket("later", in: app)
        reveal(app.buttons["Play \(edited)"], in: app)
        deleteThought(edited, in: app)
        XCTAssertFalse(app.buttons["Play \(edited)"].exists, "Confirmed deletion should remove the thought.")
        app.terminate()
        app.launch()
        selectWorkspace("Desk", in: app)
        selectPocket("later", in: app)
        XCTAssertFalse(app.buttons["Play \(edited)"].exists, "Deletion should also survive relaunch.")
        needsCleanup = false
    }

    @MainActor
    func testDriftDurationAndHeadphoneGate() throws {
        let app = XCUIApplication()
        app.launch()
        selectWorkspace("Drift", in: app)

        let fifteen = app.buttons["duration-15"]
        reveal(fifteen, in: app)
        fifteen.tap()
        XCTAssertEqual(app.staticTexts["focusClock"].label, "15:00")
        let twentyFive = app.buttons["duration-25"]
        reveal(twentyFive, in: app)
        twentyFive.tap()
        XCTAssertEqual(app.staticTexts["focusClock"].label, "25:00")

        let start = app.buttons["startFocus"]
        reveal(start, in: app)
        start.tap()
        let status = app.staticTexts["focusStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.localizedCaseInsensitiveContains("headphones"), "A simulator without headphones should explain how to connect them.")
        XCTAssertTrue(status.label.localizedCaseInsensitiveContains("connect"))
        XCTAssertFalse(app.buttons["End session"].exists)
        XCTAssertFalse(app.buttons["Continue session"].exists)
        XCTAssertEqual(app.staticTexts["focusClock"].label, "25:00")

        let clockChanged = expectation(for: NSPredicate(format: "label != %@", "25:00"), evaluatedWith: app.staticTexts["focusClock"])
        clockChanged.isInverted = true
        wait(for: [clockChanged], timeout: 2)

        let soundCheck = app.buttons["testHeadphoneSound"]
        reveal(soundCheck, in: app)
        XCTAssertTrue(soundCheck.isHittable)
        soundCheck.tap()
        XCTAssertTrue(status.label.localizedCaseInsensitiveContains("headphones"))
        XCTAssertEqual(app.staticTexts["focusClock"].label, "25:00")
        XCTAssertFalse(app.buttons["End session"].exists)
    }

    @MainActor
    func testHeadMovementSettingsPersist() throws {
        let app = XCUIApplication()
        app.launch()
        selectWorkspace("Desk", in: app)
        let settings = app.buttons["Head movement settings"]
        reveal(settings, in: app)
        settings.tap()
        // A preset can be partially exposed at the rounded bottom of the
        // iPad sheet. Bring the entire settings section into view before tapping.
        let slider = app.sliders["headTurnThreshold"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        if !app.tabBars.firstMatch.exists {
            app.scrollViews.containing(.slider, identifier: "headTurnThreshold").firstMatch.swipeUp()
        }
        reveal(slider, in: app)
        XCTAssertTrue(slider.isHittable)
        let originalValue = (slider.value as? String ?? "25%").replacingOccurrences(of: "%", with: "")
        let originalPosition = min(1, max(0, (Double(originalValue) ?? 25) / 100))
        defer {
            reveal(app.sliders["headTurnThreshold"], in: app)
            if originalPosition == 0.25 {
                app.buttons["defaultAngle"].tap()
            } else {
                app.sliders["headTurnThreshold"].adjust(toNormalizedSliderPosition: originalPosition)
            }
            app.buttons["Done"].tap()
        }
        let gentle = app.buttons["gentleAngle"]
        reveal(gentle, in: app)
        gentle.tap()
        XCTAssertTrue(app.staticTexts["6°"].waitForExistence(timeout: 5))
        attachScreenshot("Orbit – Head movement settings", in: app)
        app.buttons["Done"].tap()
        app.terminate()
        app.launch()
        selectWorkspace("Desk", in: app)
        reveal(app.buttons["Head movement settings"], in: app)
        app.buttons["Head movement settings"].tap()
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        if !app.tabBars.firstMatch.exists {
            app.scrollViews.containing(.slider, identifier: "headTurnThreshold").firstMatch.swipeUp()
        }
        reveal(slider, in: app)
        XCTAssertTrue(app.staticTexts["6°"].exists, "Head sensitivity must survive relaunch.")
        XCTAssertTrue(app.switches["reverseHeadTurns"].exists)
        XCTAssertTrue(app.switches["reverseHeadNod"].exists)
    }

    @MainActor
    func testHelpAndAINoKeyState() throws {
        let app = XCUIApplication()
        app.launch()
        let help = app.buttons["How Orbit works"]
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        help.tap()
        XCTAssertTrue(app.navigationBars["Welcome to Orbit"].waitForExistence(timeout: 5))
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        XCTAssertFalse(app.navigationBars["Welcome to Orbit"].exists)

        selectWorkspace("Parallel", in: app)
        let noKey = app.staticTexts["aiNoKeyState"]
        reveal(noKey, in: app)
        XCTAssertFalse(noKey.label.isEmpty)
        XCTAssertTrue(noKey.label.localizedCaseInsensitiveContains("key"), "AI should state that a key is needed before use.")
    }

    @MainActor
    func testIdleScreenshot() throws {
        let app = XCUIApplication()
        app.launch()
        // Capture each workspace without requesting permissions or a network call.
        for title in ["Desk", "Drift", "Music", "Parallel", "Lab"] {
            selectWorkspace(title, in: app)
            XCTAssertTrue(workspaceButton(title, in: app).isSelected)
            attachScreenshot("Orbit – \(title) at rest", in: app)
        }
    }

    @MainActor
    func testLabNoKeySheetAndKeyboardFields() throws {
        let app = XCUIApplication()
        app.launch()
        selectWorkspace("Lab", in: app)
        expandLabBriefIfNeeded(in: app)

        let generation = app.buttons["generateOpportunities"]
        XCTAssertTrue(generation.waitForExistence(timeout: 5))
        XCTAssertFalse(generation.isEnabled, "The Lab must not generate without an API key.")
        let manageKey = app.buttons["ventureAPIKey"]
        reveal(manageKey, in: app)
        XCTAssertTrue(manageKey.label.localizedCaseInsensitiveContains("add"), "Use a fresh simulator with no saved API key.")
        manageKey.tap()
        let keySheet = app.navigationBars["OpenAI connection"]
        XCTAssertTrue(keySheet.waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["ventureKeyField"].exists)
        XCTAssertFalse(app.buttons["Save key on this device"].isEnabled)
        attachScreenshot("Orbit – Lab key sheet without a key", in: app)
        keySheet.buttons["Done"].tap()
        XCTAssertFalse(keySheet.exists)

        scrollToTop(in: app)
        expandLabBriefIfNeeded(in: app)
        let profile = app.textViews["ventureProfile"]
        let constraints = app.textViews["ventureConstraints"]
        reveal(profile, in: app)
        XCTAssertTrue(constraints.waitForExistence(timeout: 3))
        let originalProfile = profile.value as? String ?? ""
        let originalConstraints = constraints.value as? String ?? ""
        try XCTSkipUnless(originalProfile.isEmpty && originalConstraints.isEmpty,
                          "The keyboard check needs an empty simulator Lab so it never overwrites an existing brief.")

        let profileText = "I make websites for local shops."
        let constraintsText = "Two hours per week."
        var needsCleanup = true
        defer {
            if needsCleanup {
                _ = removeSyntheticLabTextIfPresent(profileText, constraintsText, in: app)
            }
        }
        profile.tap()
        profile.typeText(profileText)
        XCTAssertEqual(profile.value as? String, profileText)
        attachScreenshot("Orbit – Lab profile with keyboard", in: app)
        dismissKeyboardIfPresent(in: app)

        reveal(constraints, in: app)
        constraints.tap()
        constraints.typeText(constraintsText)
        XCTAssertEqual(constraints.value as? String, constraintsText)
        attachScreenshot("Orbit – Lab constraints with keyboard", in: app)
        dismissKeyboardIfPresent(in: app)
        XCTAssertTrue(generation.waitForExistence(timeout: 5))
        XCTAssertFalse(generation.isEnabled, "A complete brief must still require a key. The test never taps Generate.")

        XCTAssertTrue(removeSyntheticLabTextIfPresent(profileText, constraintsText, in: app),
                      "The test's synthetic brief must be removed from local storage.")
        needsCleanup = false
    }

    @MainActor
    private func workspaceButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        // On iPad the floating top strip exposes nested buttons, with no
        // enclosing TabBar. Use the first exact label in that hierarchy.
        if app.tabBars.firstMatch.exists { return app.tabBars.buttons[title] }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    @MainActor
    private func selectWorkspace(_ title: String, in app: XCUIApplication) {
        let tabTitle = title == "AI" ? "Parallel" : title
        let button = workspaceButton(tabTitle, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing workspace tab: \(tabTitle)")
        XCTAssertTrue(button.isHittable, "The workspace tab should remain reachable while content scrolls.")
        button.tap()
    }

    @MainActor
    private func scrollToTop(in app: XCUIApplication) {
        let scrollView = app.scrollViews.firstMatch
        guard scrollView.waitForExistence(timeout: 3) else { return }
        for _ in 0..<4 { scrollView.swipeDown() }
    }

    @MainActor
    private func attachScreenshot(_ name: String, in app: XCUIApplication) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    private func dismissKeyboardIfPresent(in app: XCUIApplication) {
        guard app.keyboards.firstMatch.exists else { return }
        let done = app.buttons["Done"]
        if done.exists && done.isHittable { done.tap() }
    }

    @MainActor
    private func expandLabBriefIfNeeded(in app: XCUIApplication) {
        let toggle = app.buttons["ventureBriefToggle"]
        if toggle.waitForExistence(timeout: 3), (toggle.value as? String) == "Collapsed" {
            reveal(toggle, in: app)
            toggle.tap()
        }
    }

    @MainActor
    private func removeSyntheticLabTextIfPresent(_ profile: String, _ constraints: String, in app: XCUIApplication) -> Bool {
        // Relaunch dismisses sheets/keyboards and also verifies the persisted inputs.
        app.terminate()
        app.launch()
        let tab = workspaceButton("Lab", in: app)
        guard tab.waitForExistence(timeout: 5), tab.isHittable else { return false }
        tab.tap()
        let toggle = app.buttons["ventureBriefToggle"]
        if toggle.exists, (toggle.value as? String) == "Collapsed", toggle.isHittable { toggle.tap() }
        for (identifier, syntheticText) in [("ventureProfile", profile), ("ventureConstraints", constraints)] {
            let field = app.textViews[identifier]
            guard field.waitForExistence(timeout: 3) else { return false }
            let value = field.value as? String ?? ""
            if value.isEmpty { continue }
            // Never erase a pre-existing brief or text outside this test's exact fixture.
            guard value == syntheticText else { return false }
            for _ in 0..<16 where !field.isHittable {
                guard scrollToward(field, in: app) else { return false }
            }
            guard field.isHittable else { return false }
            // Tap beyond the short fixture near its first line. The lower part
            // of an otherwise hittable editor may sit behind the floating tab bar.
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.2)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: syntheticText.count))
            guard (field.value as? String ?? "").isEmpty else { return false }
            dismissKeyboardIfPresent(in: app)
        }
        app.terminate()
        app.launch()
        guard workspaceButton("Lab", in: app).waitForExistence(timeout: 5) else { return false }
        workspaceButton("Lab", in: app).tap()
        return (app.textViews["ventureProfile"].value as? String ?? "").isEmpty
            && (app.textViews["ventureConstraints"].value as? String ?? "").isEmpty
    }

    @MainActor
    private func selectPocket(_ rawValue: String, in app: XCUIApplication) {
        let button = app.buttons["pocket-\(rawValue)"]
        reveal(button, in: app)
        button.tap()
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 16) {
        if element.waitForExistence(timeout: 2), canTapCenter(element, in: app) { return }
        for _ in 0..<maxSwipes where !canTapCenter(element, in: app) {
            if !scrollToward(element, in: app) { break }
        }
        XCTAssertTrue(element.exists, "The requested control should exist: \(element)")
        XCTAssertTrue(canTapCenter(element, in: app), "The requested control should be reachable by scrolling: \(element)")
    }

    @MainActor
    private func canTapCenter(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.isHittable else { return false }
        let center = CGPoint(x: element.frame.midX, y: element.frame.midY)
        // iOS can call a partially exposed button hittable while tap() targets
        // its center beneath the floating tab bar. Scroll its center clear first.
        for overlay in [app.keyboards.firstMatch, app.tabBars.firstMatch] where overlay.exists && overlay.isHittable {
            if overlay.frame.contains(center) { return false }
        }
        return app.frame.contains(center)
    }

    @MainActor
    @discardableResult
    private func scrollToward(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let scrollView = app.scrollViews.firstMatch
        guard scrollView.exists else { return false }
        var viewport = scrollView.frame.intersection(app.frame)
        guard !viewport.isNull, viewport.width > 20, viewport.height > 40 else { return false }
        // Keyboard and tab bar frames are overlays, not usable scroll-view space.
        for overlay in [app.keyboards.firstMatch, app.tabBars.firstMatch] where overlay.exists {
            let frame = overlay.frame
            if frame.minY > viewport.minY, frame.minY < viewport.maxY {
                viewport.size.height = frame.minY - viewport.minY
            }
        }
        guard viewport.height > 40 else { return false }
        let target = element.exists ? element.frame : .zero
        let dragUp = target.isEmpty || target.midY >= viewport.midY
        let x = viewport.minX + viewport.width * 0.92
        let startY = viewport.minY + viewport.height * (dragUp ? 0.70 : 0.44)
        let endY = viewport.minY + viewport.height * (dragUp ? 0.44 : 0.70)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: x - app.frame.minX, dy: startY - app.frame.minY))
        let end = origin.withOffset(CGVector(dx: x - app.frame.minX, dy: endY - app.frame.minY))
        // Small, slow drags followed by a hold avoid flinging past narrow controls.
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
        return true
    }

    @MainActor
    private func deleteThought(_ title: String, in app: XCUIApplication) {
        let options = app.buttons["Options for \(title)"]
        reveal(options, in: app)
        options.tap()
        let delete = app.buttons["Delete thought"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        let confirmation = app.alerts["Delete this thought?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        confirmation.buttons["Delete"].tap()
    }

    @MainActor
    private func removeTestThoughtIfPresent(_ title: String, pocketID: String, in app: XCUIApplication) {
        // Relaunch also gets out of any sheet left open by a failed assertion.
        // Only this run's unique note is eligible for removal.
        app.terminate()
        app.launch()
        let desk = workspaceButton("Desk", in: app)
        guard desk.waitForExistence(timeout: 5), desk.isHittable else { return }
        desk.tap()
        let pocket = app.buttons["pocket-\(pocketID)"]
        if pocket.exists {
            for _ in 0..<4 where !pocket.isHittable { app.scrollViews.firstMatch.swipeUp() }
            if pocket.isHittable { pocket.tap() }
        }
        let options = app.buttons["Options for \(title)"]
        for _ in 0..<8 where !options.isHittable { app.scrollViews.firstMatch.swipeUp() }
        guard options.exists, options.isHittable else { return }
        options.tap()
        let delete = app.buttons["Delete thought"]
        guard delete.waitForExistence(timeout: 3) else { return }
        delete.tap()
        let confirmation = app.alerts["Delete this thought?"]
        if confirmation.waitForExistence(timeout: 3) { confirmation.buttons["Delete"].tap() }
    }
}
