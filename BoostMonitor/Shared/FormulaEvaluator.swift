import Foundation

// MARK: - Formel-Auswerter

/// Gründe, warum eine Formel keinen Messwert liefert.
enum FormulaError: Error, Equatable, Sendable {
    case empty
    case tooLong
    case tooDeep
    case unexpectedCharacter(String)
    case unexpectedEnd
    case missingByte(String)
    case divisionByZero
    case notFinite

    var message: String {
        switch self {
        case .empty: return "Die Formel ist leer."
        case .tooLong: return "Die Formel ist zu lang."
        case .tooDeep: return "Die Formel ist zu tief verschachtelt."
        case .unexpectedCharacter(let text): return "Unerwartetes Zeichen „\(text)“."
        case .unexpectedEnd: return "Die Formel ist unvollständig."
        case .missingByte(let name): return "Byte \(name) ist in der Antwort nicht vorhanden."
        case .divisionByZero: return "Division durch 0."
        case .notFinite: return "Das Ergebnis ist keine gültige Zahl."
        }
    }
}

/// Deterministischer Recursive-Descent-Auswerter für `A B C D`, Dezimalzahlen,
/// `+ - * /` und Klammern. Er wirft keine Ausnahmen und kann nicht abstürzen.
///
/// ausdruck = term { ("+" | "-") term }
/// term     = faktor { ("*" | "/") faktor }
/// faktor   = ["+" | "-"] faktor | zahl | variable | "(" ausdruck ")"
struct FormulaEvaluator {
    private static let maximumLength = 200
    private static let maximumDepth = 32
    private static let variableNames: [Character] = ["A", "B", "C", "D"]

    private let characters: [Character]
    private let bytes: [UInt8]
    /// Nur beim Prüfen der Schreibweise: Variablen gelten als 1, Division durch 0 ist erlaubt.
    private let isSyntaxCheck: Bool
    private var position = 0
    private var depth = 0

    private init(formula: String, bytes: [UInt8], isSyntaxCheck: Bool) {
        characters = Array(formula.uppercased().filter { !$0.isWhitespace })
        self.bytes = bytes
        self.isSyntaxCheck = isSyntaxCheck
    }

    static func evaluate(_ formula: String, bytes: [UInt8]) -> Result<Double, FormulaError> {
        var evaluator = FormulaEvaluator(formula: formula, bytes: bytes, isSyntaxCheck: false)
        return evaluator.run()
    }

    /// `nil`, wenn die Schreibweise stimmt.
    static func syntaxError(in formula: String) -> FormulaError? {
        var evaluator = FormulaEvaluator(formula: formula, bytes: [], isSyntaxCheck: true)
        switch evaluator.run() {
        case .success: return nil
        case .failure(let error): return error
        }
    }

    private mutating func run() -> Result<Double, FormulaError> {
        guard !characters.isEmpty else { return .failure(.empty) }
        guard characters.count <= Self.maximumLength else { return .failure(.tooLong) }
        do {
            let value = try expression()
            if let rest = current {
                return .failure(.unexpectedCharacter(String(rest)))
            }
            guard value.isFinite else { return .failure(.notFinite) }
            return .success(value)
        } catch let error as FormulaError {
            return .failure(error)
        } catch {
            return .failure(.notFinite)
        }
    }

    private var current: Character? {
        position < characters.count ? characters[position] : nil
    }

    private mutating func expression() throws -> Double {
        var value = try term()
        while let symbol = current, symbol == "+" || symbol == "-" {
            position += 1
            let right = try term()
            value = symbol == "+" ? value + right : value - right
        }
        return value
    }

    private mutating func term() throws -> Double {
        var value = try factor()
        while let symbol = current, symbol == "*" || symbol == "/" {
            position += 1
            let right = try factor()
            if symbol == "*" {
                value *= right
            } else if right != 0 {
                value /= right
            } else if !isSyntaxCheck {
                throw FormulaError.divisionByZero
            }
        }
        return value
    }

    private mutating func factor() throws -> Double {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.maximumDepth else { throw FormulaError.tooDeep }
        guard let symbol = current else { throw FormulaError.unexpectedEnd }

        if symbol == "-" {
            position += 1
            return -(try factor())
        }
        if symbol == "+" {
            position += 1
            return try factor()
        }
        if symbol == "(" {
            position += 1
            let value = try expression()
            guard current == ")" else {
                if let other = current { throw FormulaError.unexpectedCharacter(String(other)) }
                throw FormulaError.unexpectedEnd
            }
            position += 1
            return value
        }
        if let index = Self.variableNames.firstIndex(of: symbol) {
            position += 1
            if isSyntaxCheck { return 1 }
            guard bytes.indices.contains(index) else { throw FormulaError.missingByte(String(symbol)) }
            return Double(bytes[index])
        }
        return try number()
    }

    private mutating func number() throws -> Double {
        var text = ""
        while let symbol = current, "0123456789.,".contains(symbol) {
            text.append(symbol == "," ? "." : symbol)
            position += 1
        }
        if text.isEmpty {
            throw FormulaError.unexpectedCharacter(current.map { String($0) } ?? "")
        }
        guard let value = Double(text) else { throw FormulaError.unexpectedCharacter(text) }
        return value
    }
}
