import Foundation

enum Catalog {
    static let drinks: [Drink] = [
        Drink(id: "beerBottle", name: "啤酒中瓶", ml: 500, abv: 5, price: 5),
        Drink(id: "beerCan", name: "罐装啤酒", ml: 350, abv: 5, price: 5),
        Drink(id: "beerSmall", name: "啤酒小杯", ml: 200, abv: 5, price: 5),
        Drink(id: "beerDraft", name: "生啤中杯", ml: 435, abv: 5, price: 5),
        Drink(id: "beerDark", name: "黑啤", ml: 330, abv: 5, price: 5),
        Drink(id: "beerIPA", name: "印度淡色艾尔", ml: 330, abv: 6.5, price: 5),
        Drink(id: "highball", name: "威士忌苏打", ml: 350, abv: 7, price: 5),
        Drink(id: "sour", name: "柠檬沙瓦", ml: 350, abv: 5, price: 5),
        Drink(id: "sourGrapefruit", name: "西柚沙瓦", ml: 350, abv: 5, price: 5),
        Drink(id: "chuhai", name: "罐装烧酒汽水", ml: 350, abv: 7, price: 5),
        Drink(id: "umeshu", name: "梅酒", ml: 90, abv: 12, price: 5),
        Drink(id: "sake", name: "清酒一合", ml: 180, abv: 15, price: 5),
        Drink(id: "sakeCup", name: "清酒小盅", ml: 45, abv: 15, price: 5),
        Drink(id: "shochu", name: "烧酒兑水", ml: 180, abv: 10, price: 5),
        Drink(id: "shochuRock", name: "烧酒加冰", ml: 90, abv: 25, price: 5),
        Drink(id: "oolong", name: "乌龙烧酒", ml: 350, abv: 5, price: 5),
        Drink(id: "soju", name: "韩式烧酒", ml: 50, abv: 16, price: 5),
        Drink(id: "wineRed", name: "红酒杯", ml: 125, abv: 13, price: 5),
        Drink(id: "wineWhite", name: "白葡萄酒", ml: 125, abv: 12, price: 5),
        Drink(id: "wineRose", name: "桃红葡萄酒", ml: 125, abv: 12, price: 5),
        Drink(id: "wineSparkle", name: "起泡酒", ml: 100, abv: 11, price: 5),
        Drink(id: "wineSangria", name: "桑格利亚", ml: 150, abv: 8, price: 5),
        Drink(id: "cider", name: "苹果酒", ml: 330, abv: 4.5, price: 5),
        Drink(id: "whisky", name: "威士忌单份", ml: 30, abv: 40, price: 5),
        Drink(id: "brandy", name: "白兰地", ml: 30, abv: 40, price: 5),
        Drink(id: "vodka", name: "伏特加", ml: 30, abv: 40, price: 5),
        Drink(id: "rum", name: "朗姆酒", ml: 30, abv: 40, price: 5),
        Drink(id: "tequila", name: "龙舌兰酒", ml: 30, abv: 38, price: 5),
        Drink(id: "gin", name: "金酒", ml: 30, abv: 40, price: 5),
        Drink(id: "baijiu", name: "白酒小杯", ml: 25, abv: 52, price: 5),
        Drink(id: "rice", name: "黄酒", ml: 100, abv: 15, price: 5),
        Drink(id: "cocktail", name: "鸡尾酒", ml: 150, abv: 10, price: 5),
        Drink(id: "ginTonic", name: "金汤力", ml: 200, abv: 8, price: 5),
        Drink(id: "mojito", name: "莫吉托", ml: 240, abv: 8, price: 5),
        Drink(id: "cassis", name: "黑醋栗橙汁酒", ml: 200, abv: 5, price: 5),
        Drink(id: "martini", name: "马天尼", ml: 75, abv: 30, price: 5)
    ]

    static let ids = Set(drinks.map(\.id))

    static func icon(for id: String) -> String {
        if id.hasPrefix("beer") || id.hasPrefix("sour") { return "mug.fill" }
        if id.hasPrefix("wine") || id == "cocktail" { return "wineglass.fill" }
        return "cup.and.saucer.fill"
    }
}

enum Growth {
    static let stages = [0, 2, 6, 15, 30]
    static let outfits = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30]
    static let rooms = [0, 3, 7, 14, 21, 30]

    static func stage(days: Int, pro: Bool) -> Int {
        min(pro ? stages.count : 2, max(1, stages.filter { days >= $0 }.count))
    }

    static func available(_ item: Int, in goals: [Int], days: Int) -> Bool {
        goals.indices.contains(item) && days >= goals[item]
    }

    static var stageNames: [String] { [L("小绒团"), L("小团子"), L("软爪爪"), L("抱抱尾"), L("暖茸茸")] }
    static var outfitNames: [String] {
        [L("原样"), L("蜜桃蝴蝶结"), L("薄荷围巾"), L("雏菊发卡"), L("橘子帽"), L("星星项链"), L("白兔耳"),
         L("圆框眼镜"), L("针织绒帽"), L("铃铛领结"), L("小芽发箍"), L("水手帽"), L("云朵围兜"), L("草莓发卡"),
         L("侦探帽"), L("爱心眼镜"), L("蓝莓贝雷帽"), L("向日葵头饰"), L("月亮睡帽"), L("天使翅膀"), L("星光王冠")]
    }
    static var roomNames: [String] { [L("奶油小屋"), L("薄荷花房"), L("海盐小筑"), L("蜜桃茶室"), L("枫糖阁楼"), L("星月阁")] }
}
