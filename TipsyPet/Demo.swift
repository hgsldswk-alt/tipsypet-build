import Foundation

enum Demo {
    static let date = Day.calendar.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 20, minute: 48))!

    static func make(_ state: String) -> PetData {
        var data = PetData()
        guard state != "welcome" else { return data }
        data.settings.limit = 30
        data.settings.unitPrice = 5
        let drinks = data.menu
        let selection = [1, 6, 17, 10, 11, 19, 24]
        for offset in (1...46).reversed() {
            let day = Day.add(-offset, to: date)
            if offset % 7 == 3 || offset % 7 == 5 || offset % 7 == 6 {
                data.log(drinks[selection[offset % selection.count]], at: day)
                if offset % 7 == 5 { data.log(drinks[2], at: day.addingTimeInterval(2880)) }
                data.checkIns[Day.key(day)] = CheckIn(feeling: offset % 2, note: "")
            } else { data.setRest(true, on: day) }
        }
        data.outfit = state == "home_tipsy" ? 0 : 2
        data.room = 0
        if state == "home_rest" {
            data.setRest(true, on: date)
            data.outfit = 10
            data.room = 1
        } else if state == "home_hangover" {
            data.log(drinks[0], at: Day.add(-1, to: date))
            data.log(drinks[0], at: Day.add(-1, to: date).addingTimeInterval(2400))
        } else if state != "home_sober" {
            let times: [TimeInterval] = [-5400, -3120, -660]
            let index = state == "home_asleep" ? 11 : (state == "home_drunk" ? 1 : 2)
            for offset in times { data.log(drinks[index], at: date.addingTimeInterval(offset)) }
            if state == "party" {
                data.parties.append(Party(start: date.addingTimeInterval(-6000), lastWater: date.addingTimeInterval(-1080)))
                data.settings.waterReminder = true
            }
        }
        return data
    }
}
