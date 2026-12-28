import XCTest

@MainActor
final class FlowUITests: XCTestCase {
    private func launch(_ state: String, language: String = "en", locale: String = "en_US") -> XCUIApplication {
        executionTimeAllowance = 900
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", state, "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        return app
    }

    private func capture(_ state: String, ready: String, name: String,
                         language: String = "en", locale: String = "en_US") {
        let app = launch(state, language: language, locale: locale)
        defer { app.terminate() }
        let element = app.descendants(matching: .any).matching(identifier: ready).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 90), state)
        sleep(1)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        if state != "paywall" { XCTAssertFalse(app.buttons["closePaywall"].exists) }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAnimatedHome() {
        executionTimeAllowance = 900
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "welcome", "-animate", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        let caption = app.descendants(matching: .any).matching(identifier: "pet.caption").firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 90))
        sleep(2)
        var pet: [Data] = []
        for number in 1...2 {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "anim-welcome-\(number)"
            attachment.lifetime = .keepAlways
            add(attachment)
            pet.append(app.buttons["pet.touch"].screenshot().pngRepresentation)
            usleep(900_000)
        }
        XCTAssertNotEqual(pet[0], pet[1], "the pet should be moving")
    }

    func testTipsy() { capture("home_tipsy", ready: "pet.caption", name: "store-01-home-tipsy") }
    func testRest() { capture("home_rest", ready: "pet.caption", name: "store-02-home-rest") }
    func testDrunk() { capture("home_drunk", ready: "pet.caption", name: "store-03-home-drunk") }
    func testSober() { capture("home_sober", ready: "pet.caption", name: "store-04-home-sober") }
    func testPick() { capture("pick", ready: "drink.create", name: "store-05-pick") }
    func testParty() { capture("party", ready: "party.water", name: "store-06-party") }
    func testCalendar() { capture("calendar", ready: "calendar.month", name: "store-07-calendar") }
    func testStats() { capture("stats", ready: "stats.summary", name: "store-08-stats") }
    func testDiary() { capture("diary", ready: "diary.image", name: "store-09-diary") }
    func testCollection() { capture("collection", ready: "collection.pet", name: "store-10-collection") }
    func testPaywall() { capture("paywall", ready: "closePaywall", name: "store-11-paywall") }
    func testAsleep() { capture("home_asleep", ready: "pet.caption", name: "store-12-home-asleep") }
    func testHangover() { capture("home_hangover", ready: "pet.caption", name: "store-13-home-hangover") }
    func testWelcome() { capture("welcome", ready: "pet.caption", name: "store-14-welcome") }

    private func localized(_ language: String, _ locale: String, _ tag: String) {
        let screens = [("home_tipsy", "pet.caption", "01-home-tipsy"),
                       ("pick", "drink.create", "05-pick"), ("stats", "stats.summary", "08-stats")]
        for (state, ready, page) in screens {
            capture(state, ready: ready, name: "store-\(tag)-\(page)", language: language, locale: locale)
        }
    }

    func testChineseScreens() { localized("zh-Hans", "zh_CN", "zh") }
    func testJapaneseScreens() { localized("ja", "ja_JP", "ja") }

    func testRestLogUndoAndCreate() {
        let app = launch("home_sober")
        let rest = app.buttons["rest.toggle"]
        XCTAssertTrue(rest.waitForExistence(timeout: 90))
        let details = app.buttons["today.details"]
        XCTAssertTrue(details.exists)
        rest.tap()
        let caption = app.staticTexts["pet.caption"]
        let stamped = caption.label
        app.buttons["log.quick"].tap()
        let undo = app.buttons["log.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertFalse(rest.exists)
        undo.tap()
        XCTAssertTrue(rest.waitForExistence(timeout: 8))
        XCTAssertEqual(caption.label, stamped)
        app.buttons["pick.open"].tap()
        let create = app.buttons["drink.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        create.tap()
        let name = app.textFields["recipe.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["recipe.save"].isEnabled)
        name.tap()
        name.typeText("Pear")
        XCTAssertTrue(app.buttons["recipe.save"].isEnabled)
        app.buttons["recipe.save"].tap()
        let save = app.buttons["pick.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertTrue(save.label.contains("Pear"))
        save.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        details.tap()
        XCTAssertTrue(app.buttons["calendar.add"].waitForExistence(timeout: 10))
    }
}
