import Foundation

struct OpeningEntry: Equatable {
    let label: String
    let key: String
}

enum OpeningBook {
    static let warningOpeningKeys: Set<String> = ["alien_gambit", "bongcloud", "dog_gambit"]

    static let whiteOpenings: [OpeningEntry] = [
        OpeningEntry(label: "Không (Mặc định)", key: ""),
        OpeningEntry(label: "Italian Game (1.e4 e5 2.Nf3 Nc6 3.Bc4)", key: "italian"),
        OpeningEntry(label: "Ruy Lopez (1.e4 e5 2.Nf3 Nc6 3.Bb5)", key: "ruy_lopez"),
        OpeningEntry(label: "Queen's Gambit (1.d4 d5 2.c4)", key: "queens_gambit"),
        OpeningEntry(label: "London System (1.d4 ... 2.Bf4 3.e3)", key: "london"),
        OpeningEntry(label: "English Opening (1.c4)", key: "english"),
        OpeningEntry(label: "Vienna Game (1.e4 e5 2.Nc3)", key: "vienna"),
        OpeningEntry(label: "Scotch Game (1.e4 e5 2.Nf3 Nc6 3.d4)", key: "scotch"),
        OpeningEntry(label: "King's Gambit (1.e4 e5 2.f4)", key: "kings_gambit"),
        OpeningEntry(label: "Evans Gambit (1.e4 e5 2.Nf3 Nc6 3.Bc4 Bc5 4.b4)", key: "evans_gambit"),
        OpeningEntry(label: "Four Knights — Tứ Mã (1.e4 e5 2.Nf3 Nc6 3.Nc3 Nf6)", key: "four_knights"),
        OpeningEntry(label: "Ponziani Opening (1.e4 e5 2.Nf3 Nc6 3.c3)", key: "ponziani"),
        OpeningEntry(label: "Sicilian Alapin (1.e4 c5 2.c3)", key: "alapin"),
        OpeningEntry(label: "Smith-Morra Gambit (1.e4 c5 2.d4 cxd4 3.c3)", key: "smith_morra"),
        OpeningEntry(label: "Grand Prix Attack (1.e4 c5 2.Nc3 ... 3.f4)", key: "grand_prix"),
        OpeningEntry(label: "Catalan Opening (1.d4 Nf6 2.c4 e6 3.g3)", key: "catalan"),
        OpeningEntry(label: "Jobava London (1.d4 ... 2.Nc3 3.Bf4)", key: "jobava_london"),
        OpeningEntry(label: "Trompowsky Attack (1.d4 Nf6 2.Bg5)", key: "trompowsky"),
        OpeningEntry(label: "Réti Opening (1.Nf3 d5 2.c4)", key: "reti"),
        OpeningEntry(label: "King's Indian Attack (1.Nf3 ... 2.g3 3.Bg2)", key: "kia"),
        OpeningEntry(label: "Nimzo-Larsen Attack (1.b3)", key: "nimzo_larsen"),
        OpeningEntry(label: "Colle System (1.d4 d5 2.Nf3 Nf6 3.e3)", key: "colle_system"),
        OpeningEntry(label: "⚠ Alien Gambit — Bắt Buộc Thí Mã (Ng5 → Nxf7!!)", key: "alien_gambit"),
        OpeningEntry(label: "⚠ Bongcloud — Troll (1.e4 ... 2.Ke2)", key: "bongcloud"),
        OpeningEntry(label: "⚠ Dog Gambit — Troll (1.c3 ... 2.Na3 3.Nc2)", key: "dog_gambit")
    ]

    static let blackOpenings: [OpeningEntry] = [
        OpeningEntry(label: "Không (Mặc định)", key: ""),
        OpeningEntry(label: "Sicilian Defense (1.e4 c5)", key: "sicilian"),
        OpeningEntry(label: "French Defense (1.e4 e6 2...d5)", key: "french"),
        OpeningEntry(label: "Caro-Kann Defense (1.e4 c6 2...d5)", key: "caro_kann"),
        OpeningEntry(label: "King's Indian Defense (1...Nf6 2...g6 3...Bg7)", key: "kings_indian"),
        OpeningEntry(label: "Queen's Gambit Declined (1.d4 d5 2...e6)", key: "queens_gambit_declined"),
        OpeningEntry(label: "Scandinavian Defense (1.e4 d5)", key: "scandinavian"),
        OpeningEntry(label: "Pirc Defense (1...d6 2...Nf6 3...g6)", key: "pirc"),
        OpeningEntry(label: "Sicilian Najdorf (1.e4 c5 ... 5...a6)", key: "sicilian_najdorf"),
        OpeningEntry(label: "Sicilian Dragon — Con Rồng (1.e4 c5 ... 5...g6)", key: "sicilian_dragon"),
        OpeningEntry(label: "Accelerated Dragon — Con Rồng Nhanh (1.e4 c5 2.Nf3 Nc6 3.d4 cxd4 4.Nxd4 g6)", key: "accelerated_dragon"),
        OpeningEntry(label: "Petrov — Phòng thủ Nga (1.e4 e5 2.Nf3 Nf6)", key: "petrov"),
        OpeningEntry(label: "Philidor Defense (1.e4 e5 2.Nf3 d6)", key: "philidor"),
        OpeningEntry(label: "Stafford Gambit (1.e4 e5 2.Nf3 Nf6 3.Nxe5 Nc6)", key: "stafford"),
        OpeningEntry(label: "Alekhine Defense (1.e4 Nf6)", key: "alekhine"),
        OpeningEntry(label: "Modern Defense (1.e4 g6 2.d4 Bg7)", key: "modern"),
        OpeningEntry(label: "Slav Defense (1.d4 d5 2.c4 c6)", key: "slav"),
        OpeningEntry(label: "Queen's Gambit Accepted (1.d4 d5 2.c4 dxc4)", key: "queens_gambit_accepted"),
        OpeningEntry(label: "Nimzo-Indian Defense (1.d4 Nf6 2.c4 e6 3.Nc3 Bb4)", key: "nimzo_indian"),
        OpeningEntry(label: "Grünfeld Defense (1.d4 Nf6 2.c4 g6 3.Nc3 d5)", key: "grunfeld"),
        OpeningEntry(label: "Dutch Defense — Phòng thủ Hà Lan (1.d4 f5)", key: "dutch"),
        OpeningEntry(label: "Budapest Gambit (1.d4 Nf6 2.c4 e5)", key: "budapest")
    ]

    private static let bongcloudReplies = ["e7e5", "c7c5", "e7e6", "c7c6", "d7d5", "g8f6", "b8c6", "g7g6", "d7d6"]
    private static let dogReplies = ["e7e5", "d7d5", "c7c5", "e7e6", "c7c6", "g8f6", "g7g6", "d7d6", "b8c6"]

    static let alienGambitLines: [[String]] = [
        // 1. Witty_Alien's signature Caro-Kann Alien Gambit + Rxe6!! Immortal line
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "e7e6", "f1c4", "c6c5", "f3e5", "f7g8", "e1g1", "b8c6", "e5g6", "c5d4", "f1e1", "f8d6", "e1e6", "c8e6", "c4e6", "g8h7", "d1d3"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "e7e6", "f1c4", "f8d6", "e1g1", "h8e8", "f3e5", "f7g8", "f1e1"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "e7e6", "f1c4", "b8d7", "e1g1", "f8d6", "f1e1", "h8e8", "f3e5", "f7g8", "c1f4"],

        // 2. GothamChess 7...Bg4?? trap (#1 most common online blunder — wins Bishop)
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8g4", "f3e5", "f7g8", "e5g4", "f6g4", "d1g4"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8g4", "f3e5", "f7e8", "e5g4", "f6g4", "d1g4"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8g4", "f3e5", "f7e6", "f1c4", "f6d5", "d1g4"],

        // 3. GothamChess 7...Bf5 active Bishop refutation (8.Ne5+! 9.Bc4+! 10.g4! / 10.Qd3!)
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8f5", "f3e5", "f7g8", "f1c4", "e7e6", "g2g4", "f5e4", "c4e6", "g8h7", "g4g5"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8f5", "f3e5", "f7g8", "f1c4", "e7e6", "g2g4", "f5h7", "c4e6"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8f5", "f3e5", "f7g8", "f1c4", "g8h7", "d1d3", "d8c8", "c4f7"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8f5", "f3e5", "f7g8", "f1c4", "f6d5", "e1g1", "e7e6", "d1h5"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8f5", "f3e5", "f7e8", "f1c4", "e7e6", "g2g4", "f5h7", "c4e6"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8f5", "f3e5", "f7e6", "f1c4", "f6d5", "e1g1"],

        // 4. GothamChess 7...Nbd7 Turtle/Cocoon setup (8.Bd3! e6 9.O-O Bd6 10.Re1! -> Bxh6!!)
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "b8d7", "f1d3", "e7e6", "e1g1", "f8d6", "f1e1", "h8f8", "f3e5", "f7g8", "c2c4", "d6e5", "d4e5", "f6d5", "d1h5", "d8e8", "c1h6"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "b8d7", "f1d3", "e7e6", "e1g1", "f8d6", "f1e1", "h8e8", "f3e5", "f7g8", "c2c4", "d6e5", "d4e5"],

        // 5. Other 7th-move Black responses after 6.Nxf7!! Kxf7 7.Nf3
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "f7g8", "f1c4", "e7e6", "e1g1"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "f7g8", "f1c4", "f6d5", "f3e5"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "f7e8", "f3e5", "b8d7", "f1d3"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "g7g6", "f3e5", "f7g7", "f1c4"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "d8d5", "f3e5", "f7g8", "f1c4"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c6c5", "f1c4", "e7e6", "f3e5", "f7g8", "e1g1"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "c8e6", "f3e5", "f7g8", "f1d3"],

        // 6. All other 5th-move Black replies after 4...Nf6 5.Ng5 -> ALWAYS 6.Nxf7!! (or 6.Bd2 -> 7.Nxf7!! vs Qa5+)
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "c8f5", "g5f7", "e8f7", "g1f3", "b8d7", "f1c4", "e7e6", "e1g1"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "c8g4", "g5f7", "g4d1", "f7d8", "e8d8", "e1d1"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "c8g4", "g5f7", "e8f7", "g1f3"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "e7e6", "g5f7", "e8f7", "g1f3", "f8d6", "f1d3", "h8e8", "f3e5", "f7g8", "e1g1"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "b8d7", "g5f7", "e8f7", "g1f3", "e7e6", "f1c4"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "g7g6", "g5f7", "e8f7", "f1c4", "f7g7", "g1f3"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "c6c5", "g5f7", "e8f7", "f1c4", "e7e6", "g1f3"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "d8d5", "g5f7", "d5f7", "g1f3"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "d8a5", "c1d2", "a5d5", "g5f7", "d5f7", "g1f3"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "d8a5", "c1d2", "h7h6", "g5f7", "e8f7", "f1c4"],

        // 7. Classical Caro-Kann (4...Bf5) & Karpov Caro-Kann (4...Nd7) -> 5.Ng5! -> Nxf7!! / Ne6!!
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "c8f5", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "b8d7", "f1c4", "e7e6", "e1g1"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "c8f5", "e4g5", "g8f6", "g5f7", "e8f7", "g1f3", "e7e6", "f3e5", "f7g8", "f1c4"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "c8f5", "e4g5", "e7e6", "g5f7", "e8f7", "g1f3", "g8f6", "f3e5", "f7g8", "f1c4"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "c8f5", "e4g5", "b8d7", "g5f7", "e8f7", "f1c4", "e7e6", "g1f3"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "c8f5", "e4g5", "f5g6", "g5f7", "g6f7", "g1f3", "g8f6", "f1d3"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "b8d7", "e4g5", "g8f6", "g5f7", "e8f7", "g1f3", "e7e6", "f1c4"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "b8d7", "e4g5", "h7h6", "g5e6", "f7e6", "d1h5", "g7g6", "h5g6"],
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "b8d7", "e4g5", "e7e6", "g5f7", "e8f7", "g1f3", "g8f6", "f3g5", "f7g8", "f1c4"],

        // 8. Transposition support if player manually chose 3.Nd2
        ["e2e4", "c7c6", "d2d4", "d7d5", "b1d2", "d5e4", "d2e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3"],

        // 9. French Defense (1...e6) -> French Alien Gambit Nxf7!!
        ["e2e4", "e7e6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3", "f8d6", "f1d3"],
        ["e2e4", "e7e6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "b8d7", "e4g5", "g8f6", "g5f7", "e8f7", "g1f3"],
        ["e2e4", "e7e6", "d2d4", "d7d5", "b1c3", "g8f6", "e4e5", "f6d7", "g1f3", "c7c5", "f3g5", "h7h6", "g5f7", "e8f7", "f1d3"],
        ["e2e4", "e7e6", "d2d4", "d7d5", "b1c3", "f8b4", "g1f3", "d5e4", "f3g5", "g8f6", "g5f7", "e8f7", "f1c4"],
        ["e2e4", "e7e6", "d2d4", "d7d5", "b1c3", "f8b4", "g1f3", "g8f6", "f3g5", "h7h6", "g5f7", "e8f7", "f1d3"],

        // 10. Open Game (1...e5) -> Fried Liver / Cochrane / Italian Alien Nxf7!!
        ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "f3g5", "d7d5", "e4d5", "f6d5", "g5f7", "e8f7", "d1f3", "f7e6", "b1c3"],
        ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "f3g5", "d7d5", "e4d5", "c6a5", "g5f7", "e8f7", "c4b3"],
        ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "f3g5", "f8c5", "g5f7", "c5f2", "e1f2", "f6e4", "f2g1"],
        ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "f3g5", "h7h6", "g5f7", "d8e7", "f7h8"],
        ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "d2d3", "g8f6", "f3g5", "e8g8", "g5f7", "f8f7", "c4f7", "g8f7"],
        ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "d2d3", "d7d6", "f3g5", "g8h6", "g5f7", "h6f7", "c4f7", "e8f7"],
        ["e2e4", "e7e5", "g1f3", "g8f6", "f3e5", "d7d6", "e5f7", "e8f7", "f1c4", "c8e6", "c4e6", "f7e6", "d2d4"],
        ["e2e4", "e7e5", "g1f3", "g8f6", "f3e5", "b8c6", "e5f7", "e8f7", "f1c4"],
        ["e2e4", "e7e5", "g1f3", "g8f6", "f3e5", "f6e4", "e5f7", "d8e7", "f7h8"],
        ["e2e4", "e7e5", "g1f3", "d7d6", "d2d4", "e5d4", "f3g5", "g8f6", "g5f7", "e8f7", "f1c4"],
        ["e2e4", "e7e5", "g1f3", "d7d6", "d2d4", "g8f6", "f3g5", "h7h6", "g5f7", "e8f7", "f1c4"],

        // 11. Sicilian Defense (1...c5) -> Sicilian Alien Nxf7!!
        ["e2e4", "c7c5", "g1f3", "b8c6", "d2d4", "c5d4", "f3g5", "h7h6", "g5f7", "e8f7", "f1c4", "e7e6", "e1g1"],
        ["e2e4", "c7c5", "g1f3", "b8c6", "d2d4", "c5d4", "f3g5", "g8f6", "g5f7", "e8f7", "f1c4", "e7e6", "e1g1"],
        ["e2e4", "c7c5", "g1f3", "b8c6", "d2d4", "c5d4", "f3g5", "e7e6", "g5f7", "e8f7", "f1d3"],
        ["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3g5", "g8f6", "g5f7", "e8f7", "f1c4", "e7e6", "e1g1"],
        ["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3g5", "h7h6", "g5f7", "e8f7", "f1c4"],
        ["e2e4", "c7c5", "g1f3", "e7e6", "d2d4", "c5d4", "f3g5", "h7h6", "g5f7", "e8f7", "f1d3"],
        ["e2e4", "c7c5", "g1f3", "e7e6", "d2d4", "c5d4", "f3g5", "g8f6", "g5f7", "e8f7", "f1d3"],

        // 12. Scandinavian (1...d5), Pirc (1...d6), Modern (1...g6), Alekhine (1...Nf6), Nimzowitsch (1...Nc6)
        ["e2e4", "d7d5", "e4d5", "d8d5", "b1c3", "d5a5", "d2d4", "g8f6", "g1f3", "c7c6", "f3g5", "h7h6", "g5f7", "e8f7", "f1c4"],
        ["e2e4", "d7d5", "e4d5", "d8d5", "b1c3", "d5d8", "d2d4", "g8f6", "g1f3", "c7c6", "f3g5", "h7h6", "g5f7", "e8f7", "f1c4"],
        ["e2e4", "d7d5", "e4d5", "g8f6", "b1c3", "f6d5", "g1f3", "c8f5", "f3g5", "h7h6", "g5f7", "e8f7", "f1c4"],
        ["e2e4", "d7d6", "d2d4", "g8f6", "b1c3", "g7g6", "g1f3", "f8g7", "f3g5", "h7h6", "g5f7", "e8f7", "f1c4"],
        ["e2e4", "g7g6", "d2d4", "f8g7", "g1f3", "d7d6", "f3g5", "h7h6", "g5f7", "e8f7", "f1c4"],
        ["e2e4", "g8f6", "b1c3", "d7d5", "e4d5", "f6d5", "g1f3", "c8f5", "f3g5", "h7h6", "g5f7", "e8f7", "f1c4"],
        ["e2e4", "b8c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "g8f6", "e4g5", "h7h6", "g5f7", "e8f7", "g1f3"]
    ]

    static let whiteLines: [String: [[String]]] = [
        "italian": [
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "c2c3", "g8f6", "d2d4"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "d2d3", "g8f6", "e1g1"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "d2d3", "f8c5", "c2c3"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "f3g5", "d7d5", "e4d5"],
            ["e2e4", "e7e5", "g1f3", "d7d6", "f1c4", "f8e7", "d2d4"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8e7", "d2d4"]
        ],
        "ruy_lopez": [
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "a7a6", "b5a4", "g8f6", "e1g1", "f8e7", "f1e1"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "a7a6", "b5a4", "d7d6", "c2c3"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "g8f6", "e1g1", "f6e4", "d2d4"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "d7d6", "d2d4"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "f8c5", "c2c3"]
        ],
        "queens_gambit": [
            ["d2d4", "d7d5", "c2c4", "e7e6", "b1c3", "g8f6", "c1g5", "f8e7", "e2e3"],
            ["d2d4", "d7d5", "c2c4", "e7e6", "b1c3", "g8f6", "c4d5", "e6d5", "c1g5"],
            ["d2d4", "d7d5", "c2c4", "c7c6", "g1f3", "g8f6", "b1c3"],
            ["d2d4", "d7d5", "c2c4", "c7c6", "b1c3", "g8f6", "g1f3"],
            ["d2d4", "d7d5", "c2c4", "d5c4", "g1f3", "g8f6", "e2e3"],
            ["d2d4", "d7d5", "c2c4", "d5c4", "e2e3", "g8f6", "f1c4"],
            ["d2d4", "g8f6", "c2c4", "e7e6", "b1c3"],
            ["d2d4", "g8f6", "c2c4", "g7g6", "b1c3"]
        ],
        "london": [
            ["d2d4", "d7d5", "c1f4", "g8f6", "e2e3", "e7e6", "g1f3", "f8d6", "f4g3"],
            ["d2d4", "d7d5", "c1f4", "c7c5", "e2e3", "b8c6", "c2c3"],
            ["d2d4", "d7d5", "c1f4", "c7c5", "c2c3", "b8c6", "e2e3"],
            ["d2d4", "g8f6", "c1f4", "g7g6", "e2e3", "f8g7", "g1f3"],
            ["d2d4", "g8f6", "c1f4", "e7e6", "e2e3", "d7d5", "g1f3"],
            ["d2d4", "g8f6", "c1f4", "d7d5", "e2e3"]
        ],
        "english": [
            ["c2c4", "e7e5", "b1c3", "g8f6", "g2g3", "f8b4", "f1g2"],
            ["c2c4", "e7e5", "b1c3", "b8c6", "g2g3", "g7g6", "f1g2"],
            ["c2c4", "c7c5", "b1c3", "b8c6", "g2g3", "g7g6", "f1g2"],
            ["c2c4", "g8f6", "b1c3", "e7e6", "g1f3"],
            ["c2c4", "e7e6", "b1c3", "d7d5", "d2d4"]
        ],
        "vienna": [
            ["e2e4", "e7e5", "b1c3", "g8f6", "f1c4", "f6e4", "d1h5"],
            ["e2e4", "e7e5", "b1c3", "g8f6", "f2f4", "d7d5", "f4e5"],
            ["e2e4", "e7e5", "b1c3", "b8c6", "f1c4", "f8c5", "d1g4"],
            ["e2e4", "e7e5", "b1c3", "f8c5", "f1c4", "g8f6", "d2d3"]
        ],
        "scotch": [
            ["e2e4", "e7e5", "g1f3", "b8c6", "d2d4", "e5d4", "f3d4", "f8c5", "c1e3"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "d2d4", "e5d4", "f3d4", "f8c5", "d4c6"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "d2d4", "e5d4", "f3d4", "g8f6", "d4c6"]
        ],
        "kings_gambit": [
            ["e2e4", "e7e5", "f2f4", "e5f4", "g1f3", "g7g5"],
            ["e2e4", "e7e5", "f2f4", "e5f4", "f1c4", "g8f6"]
        ],
        "evans_gambit": [
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "b2b4", "c5b4"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "b2b4", "c5b6", "d2d4"]
        ],
        "four_knights": [
            ["e2e4", "e7e5", "g1f3", "b8c6", "b1c3", "g8f6", "f1b5", "f8b4"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "b1c3", "g8f6", "d2d4", "e5d4"]
        ],
        "ponziani": [
            ["e2e4", "e7e5", "g1f3", "b8c6", "c2c3", "g8f6"],
            ["e2e4", "e7e5", "g1f3", "b8c6", "c2c3", "f8c5"]
        ],
        "alapin": [
            ["e2e4", "c7c5", "c2c3", "g8f6", "e4e5", "f6d5"],
            ["e2e4", "c7c5", "c2c3", "d7d5", "e4d5", "d8d5"]
        ],
        "smith_morra": [
            ["e2e4", "c7c5", "d2d4", "c5d4", "c2c3", "d4c3", "b1c3", "b8c6"],
            ["e2e4", "c7c5", "d2d4", "c5d4", "c2c3", "d4c3", "b1c3", "d7d6"]
        ],
        "grand_prix": [
            ["e2e4", "c7c5", "b1c3", "d7d6", "f2f4", "g8f6"],
            ["e2e4", "c7c5", "b1c3", "b8c6", "f2f4", "g7g6"]
        ],
        "catalan": [
            ["d2d4", "g8f6", "c2c4", "e7e6", "g2g3", "d7d5", "f1g2", "f8e7"],
            ["d2d4", "g8f6", "c2c4", "e7e6", "g2g3", "d7d5", "f1g2", "d5c4"]
        ],
        "jobava_london": [
            ["d2d4", "g8f6", "b1c3", "d7d5", "c1f4", "c7c6"],
            ["d2d4", "g8f6", "b1c3", "e7e6", "c1f4", "d7d5"]
        ],
        "trompowsky": [
            ["d2d4", "g8f6", "c1g5", "d7d5", "e2e3", "c7c5"],
            ["d2d4", "g8f6", "c1g5", "f6e4", "g5h4", "d7d5"]
        ],
        "reti": [
            ["g1f3", "d7d5", "c2c4", "d5d4", "b2b4", "g8f6"],
            ["g1f3", "d7d5", "c2c4", "e7e6", "g2g3", "g8f6"]
        ],
        "kia": [
            ["g1f3", "d7d5", "g2g3", "g8f6", "f1g2", "e7e6"],
            ["g1f3", "g8f6", "g2g3", "g7g6", "f1g2", "f8g7"]
        ],
        "nimzo_larsen": [
            ["b2b3", "d7d5", "c1b2", "g8f6", "g1f3", "e7e6"],
            ["b2b3", "e7e5", "c1b2", "b8c6", "g1f3", "f8d6"]
        ],
        "colle_system": [
            ["d2d4", "d7d5", "g1f3", "g8f6", "e2e3", "e7e6", "f1d3", "c7c5", "c2c3", "b8c6", "b1d2"],
            ["d2d4", "g8f6", "g1f3", "d7d5", "e2e3", "c7c5", "c2c3", "b8c6", "f1d3"],
            ["d2d4", "d7d5", "g1f3", "c7c5", "e2e3", "b8c6", "c2c3", "g8f6", "f1d3"]
        ],
        "alien_gambit": alienGambitLines,
        "bongcloud": bongcloudReplies.map { ["e2e4", $0, "e1e2"] } + [
            ["e2e4", "e7e5", "e1e2", "b8c6", "e2e3", "g8f6", "d2d3"],
            ["e2e4", "e7e5", "e1e2", "g8f6", "e2e3", "b8c6", "d2d3"],
            ["e2e4", "e7e5", "e1e2", "d7d5", "e4d5", "d8d5", "e2e1"]
        ],
        "dog_gambit": dogReplies.map { ["c2c3", $0, "b1a3"] } + [
            ["c2c3", "e7e5", "b1a3", "d7d5", "a3c2", "g8f6", "d2d4"],
            ["c2c3", "e7e5", "b1a3", "g8f6", "a3c2", "b8c6", "d2d4"],
            ["c2c3", "e7e5", "b1a3", "b8c6", "a3c2", "g8f6", "d2d4"],
            ["c2c3", "d7d5", "b1a3", "e7e5", "a3c2", "g8f6", "d2d4"],
            ["c2c3", "d7d5", "b1a3", "g8f6", "a3c2", "c7c5", "d2d4"],
            ["c2c3", "c7c5", "b1a3", "b8c6", "a3c2", "g8f6", "d2d4"],
            ["c2c3", "g8f6", "b1a3", "d7d5", "a3c2", "c7c5", "d2d4"],
            ["c2c3", "g8f6", "b1a3", "e7e5", "a3c2", "b8c6", "d2d4"]
        ]
    ]

    static let blackLines: [String: [[String]]] = [
        "sicilian": [
            ["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3d4", "g8f6", "b1c3", "a7a6"],
            ["e2e4", "c7c5", "g1f3", "b8c6", "d2d4", "c5d4", "f3d4", "g8f6"],
            ["e2e4", "c7c5", "b1c3", "b8c6", "g2g3", "g7g6"]
        ],
        "french": [
            ["e2e4", "e7e6", "d2d4", "d7d5", "b1c3", "g8f6"],
            ["e2e4", "e7e6", "d2d4", "d7d5", "e4e5", "c7c5"],
            ["e2e4", "e7e6", "d2d4", "d7d5", "e4d5", "e6d5"]
        ],
        "caro_kann": [
            ["e2e4", "c7c6", "d2d4", "d7d5", "b1c3", "d5e4", "c3e4", "c8f5"],
            ["e2e4", "c7c6", "d2d4", "d7d5", "e4e5", "c8f5"],
            ["e2e4", "c7c6", "d2d4", "d7d5", "e4d5", "c6d5"]
        ],
        "kings_indian": [
            ["d2d4", "g8f6", "c2c4", "g7g6", "b1c3", "f8g7", "e2e4", "d7d6", "g1f3", "e8g8"],
            ["c2c4", "g8f6", "b1c3", "g7g6", "d2d4", "f8g7"]
        ],
        "queens_gambit_declined": [
            ["d2d4", "d7d5", "c2c4", "e7e6", "b1c3", "g8f6", "c1g5", "f8e7", "e2e3", "e8g8"],
            ["d2d4", "d7d5", "g1f3", "g8f6", "c2c4", "e7e6"]
        ],
        "scandinavian": [
            ["e2e4", "d7d5", "e4d5", "d8d5", "b1c3", "d5a5"],
            ["e2e4", "d7d5", "e4d5", "g8f6"]
        ],
        "pirc": [
            ["e2e4", "d7d6", "d2d4", "g8f6", "b1c3", "g7g6", "g1f3", "f8g7"]
        ],
        "sicilian_najdorf": [
            ["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3d4", "g8f6", "b1c3", "a7a6"],
            ["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3d4", "g8f6", "b1c3", "e7e5"]
        ],
        "sicilian_dragon": [
            ["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3d4", "g8f6", "b1c3", "g7g6", "c1e3", "f8g7"],
            ["e2e4", "c7c5", "g1f3", "d7d6", "d2d4", "c5d4", "f3d4", "g8f6", "b1c3", "g7g6", "f1e2", "f8g7"]
        ],
        "accelerated_dragon": [
            ["e2e4", "c7c5", "g1f3", "b8c6", "d2d4", "c5d4", "f3d4", "g7g6", "b1c3", "f8g7"],
            ["e2e4", "c7c5", "g1f3", "b8c6", "d2d4", "c5d4", "f3d4", "g7g6", "c2c4", "f8g7"]
        ],
        "petrov": [
            ["e2e4", "e7e5", "g1f3", "g8f6", "f3e5", "d7d6"],
            ["e2e4", "e7e5", "g1f3", "g8f6", "f3e5", "d8e7"]
        ],
        "philidor": [
            ["e2e4", "e7e5", "g1f3", "d7d6", "d2d4", "e5d4"],
            ["e2e4", "e7e5", "g1f3", "d7d6", "f1c4", "c7c6"]
        ],
        "stafford": [
            ["e2e4", "e7e5", "g1f3", "g8f6", "f3e5", "b8c6", "e5c6", "d7c6"],
            ["e2e4", "e7e5", "g1f3", "g8f6", "f3e5", "b8c6", "d2d4", "d7d6"]
        ],
        "alekhine": [
            ["e2e4", "g8f6", "e4e5", "f6d5", "d2d4", "d7d6"],
            ["e2e4", "g8f6", "e4e5", "f6d5", "g1f3", "d7d6"]
        ],
        "modern": [
            ["e2e4", "g7g6", "d2d4", "f8g7", "b1c3", "d7d6"],
            ["e2e4", "g7g6", "d2d4", "f8g7", "g1f3", "d7d6"]
        ],
        "slav": [
            ["d2d4", "d7d5", "c2c4", "c7c6", "g1f3", "g8f6"],
            ["d2d4", "d7d5", "c2c4", "c7c6", "b1c3", "g8f6"]
        ],
        "queens_gambit_accepted": [
            ["d2d4", "d7d5", "c2c4", "d5c4", "e2e3", "g8f6"],
            ["d2d4", "d7d5", "c2c4", "d5c4", "g1f3", "g8f6"]
        ],
        "nimzo_indian": [
            ["d2d4", "g8f6", "c2c4", "e7e6", "b1c3", "f8b4", "e2e3", "e8g8"],
            ["d2d4", "g8f6", "c2c4", "e7e6", "b1c3", "f8b4", "a2a3", "b4c3"]
        ],
        "grunfeld": [
            ["d2d4", "g8f6", "c2c4", "g7g6", "b1c3", "d7d5", "c4d5", "f6d5"],
            ["d2d4", "g8f6", "c2c4", "g7g6", "b1c3", "d7d5", "e2e4", "d5e4"]
        ],
        "dutch": [
            ["d2d4", "f7f5", "c2c4", "g8f6", "b1c3", "e7e6"],
            ["d2d4", "f7f5", "g1f3", "g8f6", "g2g3", "e7e6"]
        ],
        "budapest": [
            ["d2d4", "g8f6", "c2c4", "e7e5", "d4e5", "f6g4"],
            ["d2d4", "g8f6", "c2c4", "e7e5", "d4e5", "f6e4"]
        ]
    ]

    private static func buildBook(_ lines: [String: [[String]]]) -> [String: [String: String]] {
        var book: [String: [String: String]] = [:]
        for (openingKey, moveLines) in lines {
            var positions: [String: String] = [:]
            for line in moveLines {
                var pos = ChessPosition.start()
                for uci in line {
                    let key = pos.posKey()
                    guard let move = pos.parseUciMove(uci) else { break }
                    if positions[key] == nil {
                        positions[key] = uci
                    }
                    pos = pos.applyMove(move)
                }
            }
            book[openingKey] = positions
        }
        return book
    }

    private static let whiteBook = buildBook(whiteLines)
    private static let blackBook = buildBook(blackLines)

    static func preferredOpeningMoves(pos: ChessPosition, openingKey: String) -> [String] {
        guard !openingKey.isEmpty, pos.fullmoveNumber <= 16 else { return [] }
        let key = pos.posKey()
        let book = pos.whiteToMove ? whiteBook : blackBook
        if let uci = book[openingKey]?[key], pos.parseUciMove(uci) != nil {
            return [uci]
        }
        if openingKey == "alien_gambit" && pos.whiteToMove, let dyn = findDynamicAlienGambitMove(pos: pos) {
            return [dyn.uci]
        }
        return []
    }

    static func applyOpeningPreference(
        pos: ChessPosition,
        suggestions: [MoveSuggestion],
        openingKey: String
    ) -> [MoveSuggestion] {
        guard !openingKey.isEmpty else { return suggestions }

        let byMove = Dictionary(uniqueKeysWithValues: suggestions.map { ($0.move, $0) })
        let fallbackEval = suggestions.first?.evaluation

        // 1. Exact single-arrow book guidance (up to Move 16)
        if pos.fullmoveNumber <= 16 {
            let book = pos.whiteToMove ? whiteBook : blackBook
            if let uci = book[openingKey]?[pos.posKey()], let move = pos.parseUciMove(uci) {
                let existing = byMove[uci]
                let san = existing?.san ?? pos.toSan(move)
                let (cat, reason) = classifyBookGuidance(pos: pos, move: move, uci: uci, openingKey: openingKey)
                return [MoveSuggestion(
                    move: uci,
                    san: san,
                    category: cat,
                    evaluation: existing?.evaluation ?? fallbackEval,
                    depth: existing?.depth ?? 0,
                    lossCp: existing?.lossCp ?? 0,
                    reason: reason
                )]
            }
        }

        // 2. Mandatory Alien Gambit Knight-Sacrifice Guide when opponent deviates off-book
        if openingKey == "alien_gambit" && pos.whiteToMove {
            if let dyn = findDynamicAlienGambitMove(pos: pos), let move = pos.parseUciMove(dyn.uci) {
                let existing = byMove[dyn.uci]
                let san = existing?.san ?? pos.toSan(move)
                return [MoveSuggestion(
                    move: dyn.uci,
                    san: san,
                    category: dyn.category,
                    evaluation: existing?.evaluation ?? fallbackEval,
                    depth: existing?.depth ?? 0,
                    lossCp: existing?.lossCp ?? 0,
                    reason: dyn.reason
                )]
            }
            let occupiedCount = pos.occupiedBitboard.nonzeroBitCount
            if pos.fullmoveNumber <= 10 && occupiedCount >= 24, let first = suggestions.first {
                return [first]
            }
        }

        return suggestions
    }

    private struct AlienGuidedMove {
        let uci: String
        let category: MoveCategory
        let reason: String
    }

    private static let alienBrilliantSacMoves: Set<String> = [
        "g5f7", "e5f7", "g5e6", "e1e6", "c1h6", "c4f7"
    ]

    private static func classifyBookGuidance(
        pos: ChessPosition,
        move: ChessPosition.Move,
        uci: String,
        openingKey: String
    ) -> (MoveCategory, String) {
        if openingKey == "alien_gambit" {
            let piece = pos.pieceAt(move.from)
            let isSac = alienBrilliantSacMoves.contains(uci) ||
                (piece == "N" && (move.to == 53 || move.to == 44)) ||
                (uci == "c4e6" && pos.pieceAt(44) == "p")
            if isSac {
                return (.brilliant, "Alien Gambit · Bắt buộc thí Mã!!")
            }
            return (.best, "Chỉ dẫn Alien Gambit")
        }
        return (.best, "Trong sách khai cuộc")
    }

    private static func findDynamicAlienGambitMove(pos: ChessPosition) -> AlienGuidedMove? {
        guard pos.whiteToMove, pos.fullmoveNumber <= 12 else { return nil }
        let occupiedCount = pos.occupiedBitboard.nonzeroBitCount
        guard occupiedCount >= 26 else { return nil }

        let legal = pos.legalMoves()
        guard !legal.isEmpty else { return nil }
        let legalByUci = Dictionary(uniqueKeysWithValues: legal.map { ($0.uci(), $0) })

        let whiteKnights = (pos.whiteBitboard & pos.knightsBitboard).nonzeroBitCount
        let blackKingSq = pos.kingSquare(white: false)
        let sacrificePending = whiteKnights >= 2 &&
            occupiedCount >= 27 &&
            (blackKingSq == 60 || pos.pieceAt(53) == "p")

        if !sacrificePending {
            if whiteKnights == 1 && pos.fullmoveNumber <= 10 && pos.pieceAt(6) == "N" && !pos.isInCheck(white: true) {
                if let nf3 = legalByUci["g1f3"], isSafeSetupMove(pos: pos, mv: nf3) {
                    return AlienGuidedMove(uci: "g1f3", category: .best, reason: "Chỉ dẫn Alien Gambit")
                }
            }
            return nil
        }

        // 1. MANDATORY KNIGHT SACRIFICE ON f7 (sq 53)!
        if let nxf7 = legal.first(where: { pos.pieceAt($0.from) == "N" && $0.to == 53 }) {
            return AlienGuidedMove(uci: nxf7.uci(), category: .brilliant, reason: "Alien Gambit · Bắt buộc thí Mã f7!!")
        }

        // 2. Alternative Knight sacrifice on e6 (sq 44) / h7 (sq 55) if Knight is already on g5 (sq 38)
        if pos.pieceAt(38) == "N" {
            if legalByUci["g5e6"] != nil {
                return AlienGuidedMove(uci: "g5e6", category: .brilliant, reason: "Alien Gambit · Bắt buộc thí Mã e6!!")
            }
            if legalByUci["g5h7"] != nil && pos.pieceAt(55) != "." {
                return AlienGuidedMove(uci: "g5h7", category: .brilliant, reason: "Alien Gambit · Bắt buộc thí Mã h7!!")
            }
        }

        // 3. Answer check without retreating a Knight already poised on g5 or e5
        if pos.isInCheck(white: true) && (pos.pieceAt(38) == "N" || pos.pieceAt(36) == "N") {
            for pref in ["c1d2", "c2c3", "b1c3", "f1e2", "d1d2"] {
                if legalByUci[pref] != nil {
                    return AlienGuidedMove(uci: pref, category: .best, reason: "Chỉ dẫn Alien Gambit")
                }
            }
            if let keepPoised = legal.first(where: { $0.from != 38 && $0.from != 36 }) {
                return AlienGuidedMove(uci: keepPoised.uci(), category: .best, reason: "Chỉ dẫn Alien Gambit")
            }
        }

        // 4. Jump a Knight to Launchpad g5 (sq 38) or e5 (sq 36)
        let launchCandidates = ["e4g5", "f3g5", "h3g5", "f3e5", "c4e5", "d3e5", "g4e5"]
        for uci in launchCandidates {
            if let mv = legalByUci[uci], pos.pieceAt(mv.from) == "N", isSafeAlienLaunchpad(pos: pos, mv: mv) {
                return AlienGuidedMove(uci: uci, category: .best, reason: "Chỉ dẫn Alien Gambit · Đưa Mã dọa thí f7")
            }
        }
        if let anySafeLaunch = legal.first(where: {
            pos.pieceAt($0.from) == "N" && ($0.to == 38 || $0.to == 36) && isSafeAlienLaunchpad(pos: pos, mv: $0)
        }) {
            return AlienGuidedMove(uci: anySafeLaunch.uci(), category: .best, reason: "Chỉ dẫn Alien Gambit · Đưa Mã dọa thí f7")
        }

        // 5. Fastest setup moves toward Ng5 / Ne5 -> Nxf7!!
        if let e4 = legalByUci["e2e4"], isSafeSetupMove(pos: pos, mv: e4) {
            return AlienGuidedMove(uci: "e2e4", category: .best, reason: "Chỉ dẫn Alien Gambit")
        }
        for uci in ["c3e4", "d2e4", "f3e4"] {
            if let mv = legalByUci[uci], pos.pieceAt(mv.from) == "N", isSafeSetupMove(pos: pos, mv: mv) {
                return AlienGuidedMove(uci: uci, category: .best, reason: "Chỉ dẫn Alien Gambit")
            }
        }
        if pos.pieceAt(11) == "P" && pos.pieceAt(35) == "p", legalByUci["e4d5"] != nil {
            return AlienGuidedMove(uci: "e4d5", category: .best, reason: "Chỉ dẫn Alien Gambit")
        }
        for uci in ["d2d4", "g1f3", "b1c3", "f1c4", "d2d3", "b1d2", "f1d3"] {
            if let mv = legalByUci[uci], isSafeSetupMove(pos: pos, mv: mv) {
                return AlienGuidedMove(uci: uci, category: .best, reason: "Chỉ dẫn Alien Gambit")
            }
        }

        // 6. Forced Troll Knight Sacrifice Breaker against anti-g5/e5 pawn wall
        if let forcedCheckSac = legal.first(where: {
            pos.pieceAt($0.from) == "N" && ($0.to == 43 || $0.to == 45) && pos.applyMove($0).isInCheck(white: false)
        }) {
            return AlienGuidedMove(uci: forcedCheckSac.uci(), category: .brilliant, reason: "Alien Gambit · Bắt buộc lao Mã thí!!")
        }
        if let forcedCharge = legal.first(where: {
            pos.pieceAt($0.from) == "N" && ($0.to == 36 || $0.to == 38)
        }) {
            return AlienGuidedMove(uci: forcedCharge.uci(), category: .brilliant, reason: "Alien Gambit · Bắt buộc lao Mã thí!!")
        }

        return nil
    }

    private static func isSafeAlienLaunchpad(pos: ChessPosition, mv: ChessPosition.Move) -> Bool {
        let after = pos.applyMove(mv)
        let dst = mv.to
        if !after.isAttackedBy(sq: dst, byWhite: false) { return true }
        return !isAttackedByBlackNonQueen(pos: after, sq: dst) && after.isAttackedBy(sq: dst, byWhite: true)
    }

    private static func isSafeSetupMove(pos: ChessPosition, mv: ChessPosition.Move) -> Bool {
        let movedPiece = pos.pieceAt(mv.from)
        let captured = pos.pieceAt(mv.to)
        let after = pos.applyMove(mv)
        let dst = mv.to
        if !after.isAttackedBy(sq: dst, byWhite: false) { return true }
        if movedPiece == "P" {
            return captured != "." || after.isAttackedBy(sq: dst, byWhite: true)
        }
        if isAttackedByBlackPawn(pos: after, sq: dst) { return false }
        return captured != "." || after.isAttackedBy(sq: dst, byWhite: true) || !isAttackedByBlackNonQueen(pos: after, sq: dst)
    }

    private static func isAttackedByBlackPawn(pos: ChessPosition, sq: Int) -> Bool {
        let r = sq >> 3
        let f = sq & 7
        if r + 1 <= 7 {
            if f - 1 >= 0 && pos.pieceAt((r + 1) * 8 + (f - 1)) == "p" { return true }
            if f + 1 < 8 && pos.pieceAt((r + 1) * 8 + (f + 1)) == "p" { return true }
        }
        return false
    }

    private static func isAttackedByBlackNonQueen(pos: ChessPosition, sq: Int) -> Bool {
        if isAttackedByBlackPawn(pos: pos, sq: sq) { return true }
        let r = sq >> 3
        let f = sq & 7

        let knightDeltas = [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1)]
        for (dr, df) in knightDeltas {
            let nr = r + dr
            let nf = f + df
            if (0...7).contains(nr) && (0...7).contains(nf) && pos.pieceAt(nr * 8 + nf) == "n" {
                return true
            }
        }

        for dr in -1...1 {
            for df in -1...1 {
                if dr == 0 && df == 0 { continue }
                let nr = r + dr
                let nf = f + df
                if (0...7).contains(nr) && (0...7).contains(nf) && pos.pieceAt(nr * 8 + nf) == "k" {
                    return true
                }
            }
        }

        for (dr, df) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
            var nr = r + dr
            var nf = f + df
            while (0...7).contains(nr) && (0...7).contains(nf) {
                let p = pos.pieceAt(nr * 8 + nf)
                if p != "." {
                    if p == "r" { return true }
                    break
                }
                nr += dr
                nf += df
            }
        }

        for (dr, df) in [(-1, -1), (-1, 1), (1, -1), (1, 1)] {
            var nr = r + dr
            var nf = f + df
            while (0...7).contains(nr) && (0...7).contains(nf) {
                let p = pos.pieceAt(nr * 8 + nf)
                if p != "." {
                    if p == "b" { return true }
                    break
                }
                nr += dr
                nf += df
            }
        }
        return false
    }
}
