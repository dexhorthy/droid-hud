import Foundation

/// Chess layout: active droids are pieces on an 8x8 board, done droids are captured pieces beside it.
public enum ChessLayout {
    public enum Piece: String, CaseIterable, Sendable {
        case king, knight, pawn, rook

        /// Outline (white) chess glyph.
        public var glyph: String {
            switch self {
            case .king: return "♔"
            case .knight: return "♘"
            case .pawn: return "♙"
            case .rook: return "♖"
            }
        }

        /// Algebraic letter (pawns have none).
        public var letter: String {
            switch self {
            case .king: return "K"
            case .knight: return "N"
            case .pawn: return ""
            case .rook: return "R"
            }
        }
    }

    /// The piece a droid plays: the king is in check (needs you), knights are working, pawns idle,
    /// rooks are stuck in a corner (error). Done droids are off the board (nil).
    public static func piece(_ s: ModeStatus) -> Piece? {
        switch s {
        case .waiting: return .king
        case .working: return .knight
        case .idle: return .pawn
        case .error: return .rook
        case .done: return nil
        }
    }

    /// "a1"..."h8" for a square index 0...63 (0 is a8 at the top left, as the board is drawn).
    public static func squareName(_ i: Int, files: Int = 8, ranks: Int = 8) -> String {
        let file = i % files, rank = ranks - i / files
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        return "\(letters[file % letters.count])\(rank)"
    }

    /// Stable, well-spread square for each id: an FNV-1a hash with linear probing, so a droid keeps
    /// its square between refreshes while others come and go. Ids past `squares` are left off.
    public static func place(ids: [String], squares: Int = 64) -> [String: Int] {
        guard squares > 0 else { return [:] }
        var taken = Set<Int>()
        var result: [String: Int] = [:]
        for id in ids.sorted() where taken.count < squares {
            var h: UInt64 = 0xcbf29ce484222325
            for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
            var s = Int(h % UInt64(squares))
            while taken.contains(s) { s = (s + 1) % squares }
            taken.insert(s)
            result[id] = s
        }
        return result
    }

    /// Squares in a row for strip windows: as many as fit at `minSide`, at least 8.
    public static func stripFiles(count: Int, width: CGFloat, height: CGFloat, minSide: CGFloat = 14) -> Int {
        let side = max(min(height, 40), minSide)
        let fit = max(Int(width / side), 1)
        return min(max(count, 8), fit)
    }
}
