import CoreGraphics

struct PetAnchor {
    let top: CGPoint
    let eyes: CGPoint
    let neck: CGPoint
    let head: CGFloat
}

extension PetAnchor {
    init(_ tx: CGFloat, _ ty: CGFloat, _ ex: CGFloat, _ ey: CGFloat,
         _ nx: CGFloat, _ ny: CGFloat, _ width: CGFloat) {
        self.init(top: CGPoint(x: tx, y: ty), eyes: CGPoint(x: ex, y: ey),
                  neck: CGPoint(x: nx, y: ny), head: width)
    }
}

enum PetAnchors {
    static let table: [String: PetAnchor] = [
        "pet_1_welcome":  PetAnchor( 83, 32,  91,  74,  93, 113, 100),
        "pet_1_sober":    PetAnchor( 91, 34,  91,  77,  91, 114,  99),
        "pet_1_tipsy":    PetAnchor( 94, 33,  91,  75,  90, 113,  98),
        "pet_1_drunk":    PetAnchor( 74, 35,  88,  79,  91, 116, 107),
        "pet_1_asleep":   PetAnchor( 67, 84,  83, 137,  90, 163,  99),
        "pet_1_rest":     PetAnchor(100, 20, 100,  55, 101,  91,  91),
        "pet_1_hangover": PetAnchor( 99, 43,  97,  84,  97, 118, 100),

        "pet_2_welcome":  PetAnchor( 74, 18,  79,  61,  80, 101, 108),
        "pet_2_sober":    PetAnchor( 79, 20,  79,  66,  79, 100, 109),
        "pet_2_tipsy":    PetAnchor( 79, 15,  78,  61,  79,  94, 108),
        "pet_2_drunk":    PetAnchor( 64, 30,  82,  74,  98, 111, 108),
        "pet_2_asleep":   PetAnchor( 56, 75,  72, 127,  73, 155, 103),
        "pet_2_rest":     PetAnchor( 94, 21,  94,  58,  94,  93,  98),
        "pet_2_hangover": PetAnchor( 90, 42,  83,  78,  81, 112, 110),

        "pet_3_welcome":  PetAnchor( 79, 18,  86,  64,  88, 100, 109),
        "pet_3_sober":    PetAnchor( 86, 20,  86,  67,  86, 101, 110),
        "pet_3_tipsy":    PetAnchor( 81, 15,  81,  62,  78,  95, 109),
        "pet_3_drunk":    PetAnchor(125, 30, 101,  74,  89, 109, 111),
        "pet_3_asleep":   PetAnchor( 58, 78,  76, 118,  82, 139, 102),
        "pet_3_rest":     PetAnchor(100, 21, 100,  56, 100,  87, 101),
        "pet_3_hangover": PetAnchor( 87, 40,  87,  78,  87, 113, 110),

        "pet_4_welcome":  PetAnchor( 83, 24,  88,  65,  90,  98, 100),
        "pet_4_sober":    PetAnchor( 86, 24,  87,  68,  88,  98, 102),
        "pet_4_tipsy":    PetAnchor( 78, 22,  78,  66,  80,  98, 105),
        "pet_4_drunk":    PetAnchor( 66, 33,  79,  72,  88, 103, 102),
        "pet_4_asleep":   PetAnchor( 54, 95,  70, 137,  74, 164,  95),
        "pet_4_rest":     PetAnchor(100, 18, 100,  49, 101,  77,  88),
        "pet_4_hangover": PetAnchor( 78, 42,  78,  75,  82, 109, 103),

        "pet_5_welcome":  PetAnchor( 94, 28, 104,  67, 106, 103, 100),
        "pet_5_sober":    PetAnchor( 83, 27,  82,  69,  82, 101, 104),
        "pet_5_tipsy":    PetAnchor( 78, 22,  78,  66,  78,  98, 105),
        "pet_5_drunk":    PetAnchor( 64, 33,  83,  74,  89, 107, 102),
        "pet_5_asleep":   PetAnchor( 61, 65,  80, 109,  81, 130,  94),
        "pet_5_rest":     PetAnchor(101, 22, 101,  56,  97,  90,  96),
        "pet_5_hangover": PetAnchor( 63, 41,  64,  80,  65, 110, 106),
    ]

    static func of(stage: Int, mood: PetMood) -> PetAnchor {
        let key = "pet_\(min(5, max(1, stage)))_\(mood.rawValue)"
        guard let anchor = table[key] else { preconditionFailure("Missing photo anchors: \(key)") }
        return anchor
    }
}
