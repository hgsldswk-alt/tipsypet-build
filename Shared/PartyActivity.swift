import ActivityKit
import Foundation

struct PartyAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let cups: Int
        let grams: Double
        let nextWater: Date
        let overLimit: Bool
        let stage: Int?
        let outfit: Int?
    }

    let sessionID: UUID
}

extension Party {
    func waterDue(minutes: Int) -> Date {
        max(lastWater ?? start, pauses.last?.end ?? start).addingTimeInterval(Double(minutes) * 60)
    }

    func activityState(in data: PetData) -> PartyAttributes.ContentState {
        let drinks = entries(in: data)
        let grams = drinks.reduce(0.0) { $0 + $1.grams }
        return PartyAttributes.ContentState(
            cups: drinks.count, grams: grams,
            nextWater: waterDue(minutes: data.settings.waterMinutes),
            overLimit: GramThreshold.reached(grams, data.settings.limit),
            stage: data.stage(pro: true), outfit: data.visibleOutfit(pro: true)
        )
    }
}

extension PetData {
    mutating func resolvePause(_ id: UUID, resume: Bool, pro: Bool, at now: Date) throws {
        if !resume, let index = parkedParties.firstIndex(where: { $0.id == id && $0.paused }) {
            parkedParties[index].paused = false
            return
        }
        guard let index = parties.firstIndex(where: { $0.id == id && $0.paused }),
              let stop = parties[index].end else { throw PetFailure.conflict }
        if resume {
            guard pro, index == parties.count - 1, stop <= now else { throw PetFailure.conflict }
            parties[index].pauses.append(DateInterval(start: stop, end: now))
            parties[index].end = nil
        }
        parties[index].paused = false
    }

    mutating func beginParty(at date: Date) throws {
        guard activeParty == nil else { throw PetFailure.conflict }
        if let previous = parties.last?.end, date <= previous { throw PetFailure.conflict }
        parties.append(Party(start: date))
    }

    mutating func markWater(for sessionID: UUID, at date: Date) throws {
        guard let party = activeParty, party.id == sessionID, let index = parties.indices.last,
              date >= max(party.lastWater ?? party.start, party.pauses.last?.end ?? party.start)
        else { throw PetFailure.conflict }
        parties[index].lastWater = date
    }

    mutating func finishParty(_ sessionID: UUID, at date: Date) throws {
        guard let party = activeParty, party.id == sessionID, let index = parties.indices.last,
              date >= max(party.lastWater ?? party.start, party.pauses.last?.end ?? party.start)
        else { throw PetFailure.conflict }
        parties[index].end = date
    }
}
