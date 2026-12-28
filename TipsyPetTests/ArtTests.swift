import XCTest
import UIKit
@testable import TipsyPet

final class ArtTests: XCTestCase {
    func testHomeDemosUseTheirNamedExpressions() async {
        await MainActor.run {
            let scenes: [(String, PetMood)] = [
                ("welcome", .welcome), ("home_sober", .sober), ("home_tipsy", .tipsy),
                ("home_drunk", .drunk), ("home_asleep", .asleep), ("home_rest", .rest),
                ("home_hangover", .hangover)
            ]
            for (name, expected) in scenes {
                let store = PetStore(arguments: ["TipsyPet", "-demo", name])
                let mood = store.welcome ? PetMood.welcome : store.data.mood(on: store.now)
                XCTAssertEqual(mood, expected, name)
                if expected == .tipsy { XCTAssertEqual(store.data.entries(on: store.now).count, 3) }
            }
        }
    }

    func testAllPhotoAssetsAndThumbnailsLoad() async {
        await MainActor.run {
            XCTAssertEqual(Growth.stages.count, 5)
            XCTAssertEqual(PetMood.allCases.count, 7)
            XCTAssertEqual(Growth.rooms.count, 6)
            XCTAssertEqual(Growth.outfits.count, 21)
            var names = (1...5).flatMap { stage in
                PetMood.allCases.map { "pet_\(stage)_\($0.rawValue)" }
            }
            names += (0...5).map { "room_\($0)" }
            names += (1...20).map { "outfit_\($0)" }
            XCTAssertEqual(Set(names).count, 61)
            for name in names {
                autoreleasepool {
                    guard let image = UIImage(named: name), let bitmap = image.cgImage else {
                        XCTFail("Missing catalog image: \(name)")
                        return
                    }
                    XCTAssertGreaterThan(min(bitmap.width, bitmap.height), 0, name)
                    guard let small = PetImage.load(name, pixels: 96)?.cgImage else {
                        XCTFail("Cannot prepare thumbnail: \(name)")
                        return
                    }
                    XCTAssertGreaterThan(min(small.width, small.height), 0, name)
                    XCTAssertLessThanOrEqual(max(small.width, small.height), 97, name)
                }
            }
        }
    }

    func testEveryPortraitHasAnchorsInItsPhoto() {
        XCTAssertEqual(PetAnchors.table.count, 35)
        for stage in 1...5 {
            for mood in PetMood.allCases {
                let name = "pet_\(stage)_\(mood.rawValue)"
                guard PetAnchors.table[name] != nil else {
                    XCTFail("Missing anchors: \(name)")
                    continue
                }
                let anchor = PetAnchors.of(stage: stage, mood: mood)
                for point in [anchor.top, anchor.eyes, anchor.neck] {
                    XCTAssertTrue((0...200).contains(point.x), name)
                    XCTAssertTrue((0...200).contains(point.y), name)
                }
                XCTAssertTrue(anchor.head > 0 && anchor.head <= 200, name)
            }
        }
    }

    func testAllAccessoriesHavePhotoPlacements() async {
        await MainActor.run {
            let anchor = PetAnchors.of(stage: 3, mood: .sober)
            XCTAssertNil(PetOutfit(id: 0, anchor: anchor, pixels: 96))
            for id in 1...20 {
                guard let item = PetOutfit(id: id, anchor: anchor, pixels: 96) else {
                    XCTFail("Unplaced accessory: \(id)")
                    continue
                }
                XCTAssertTrue(item.fit > 0 && item.fit <= 1)
                XCTAssertTrue(item.size.width > 0 && item.size.height > 0)
                if id == 7 || id == 15 {
                    XCTAssertEqual(item.center, anchor.eyes)
                    XCTAssertEqual(item.size.width, 0.75 * anchor.head, accuracy: 0.001)
                }
                if id == 19 {
                    XCTAssertTrue(item.behind)
                    XCTAssertEqual(item.center, anchor.neck)
                }
            }
        }
    }

    func testAnimationLoopsShipWithTheApp() async throws {
        try await MainActor.run {
            let keys = PetMood.allCases.map { "pet_1_\($0.rawValue)" } + (2...5).map { "pet_\($0)_welcome" }
            for key in keys {
                guard let loop = PetLoop(key: key) else {
                    XCTFail("Missing loop: \(key)")
                    continue
                }
                XCTAssertGreaterThan(loop.frames, 60, key)
                for index in [0, loop.frames / 2, loop.frames - 1] {
                    XCTAssertNotNil(UIImage(contentsOfFile: loop.url(index).path), key)
                }
                XCTAssertEqual(loop.motion(0), .still, key)
                XCTAssertEqual(loop.index(at: 0), 0, key)
            }
            let photo = try XCTUnwrap(UIImage(named: "pet_1_welcome"))
            let contact = try XCTUnwrap(PetContact.measure(photo))
            XCTAssertEqual(contact.floor, 0.92, accuracy: 0.03)
            XCTAssertGreaterThan(contact.width, 0.3)
        }
    }

    func testStillPosesCanBlink() async {
        await MainActor.run {
            XCTAssertEqual(PetPose.lids(at: 0), 0)
            XCTAssertEqual(PetPose.lids(at: 1.7), 1)
            XCTAssertEqual(PetPose.lids(at: 2.5), 0)
            let blinking = (2...5).flatMap { ["pet_\($0)_sober", "pet_\($0)_hangover"] }
                + ["pet_2_tipsy", "pet_5_tipsy", "pet_2_rest", "pet_3_rest", "pet_5_rest"]
            for key in blinking {
                XCTAssertNotNil(UIImage(named: "blink_\(key)"), key)
            }
        }
    }

    func testBreathingAndOneShotEffects() {
        func pose(_ time: TimeInterval, logged: Bool = false) -> PetPose {
            PetPose(mood: .tipsy, cups: 3, now: time, touched: 10, logged: logged, grew: 10)
        }
        XCTAssertNotEqual(pose(0).height, pose(0.75).height)
        XCTAssertNotEqual(pose(0.5).turn, pose(1.5).turn)
        let sip = pose(10.34, logged: true)
        XCTAssertEqual(sip.gulp, 1, accuracy: 0.0001)
        XCTAssertEqual(sip.pat, 0)
        let tap = pose(10.34)
        XCTAssertEqual(tap.gulp, 0)
        XCTAssertEqual(tap.pat, 1, accuracy: 0.0001)
        XCTAssertEqual(pose(10.8).upgrade, 0.5, accuracy: 0.0001)
        XCTAssertEqual(pose(12).pat, 0)
        XCTAssertEqual(pose(12).upgrade, 1)
    }
}
